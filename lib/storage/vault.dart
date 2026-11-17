import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

abstract interface class StateStore {
  Future<Map<String, dynamic>?> load();
  Future<void> save(Map<String, Object?> data);
}

/// Two authenticated snapshots. One valid snapshot survives interrupted writes.
final class EncryptedVault implements StateStore {
  EncryptedVault(
    this.directory,
    this.key, {
    this.domain = 'NexoBluth/vault/v2',
  });
  final Directory directory;
  final SecretKey key;
  final String domain;
  int _generation = 0;
  final _cipher = AesGcm.with256bits();
  Future<void> _writes = Future.value();

  static Future<EncryptedVault> open() async {
    const secure = FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
      ),
    );
    final root = Platform.isIOS
        ? Directory(
            (await const MethodChannel('nexobluth/vault')
                .invokeMethod<String>('prepare'))!,
          )
        : Directory(
            '${(await getApplicationSupportDirectory()).path}/nexobluth2',
          );
    await root.create(recursive: true);
    var encoded = await secure.read(key: 'nexobluth.v2.vault');
    if (encoded == null) {
      if (await File('${root.path}/state0').exists() ||
          await File('${root.path}/state1').exists()) {
        throw StateError(
          'Clé du coffre absente. Les données existantes ne seront pas écrasées.',
        );
      }
      encoded = base64Encode(
        await (await AesGcm.with256bits().newSecretKey()).extractBytes(),
      );
      await secure.write(key: 'nexobluth.v2.vault', value: encoded);
    }
    final bytes = base64Decode(encoded);
    if (bytes.length != 32) {
      throw const FormatException('Clé de coffre invalide.');
    }
    return EncryptedVault(root, SecretKey(bytes));
  }

  @override
  Future<Map<String, dynamic>?> load() async {
    Map<String, dynamic>? latest;
    var bestGeneration = -1;
    var existing = false;
    for (var slot = 0; slot < 2; slot++) {
      final file = File('${directory.path}/state$slot');
      if (!await file.exists()) continue;
      existing = true;
      try {
        if (await file.length() > 4 * 1024 * 1024) continue;
        final bytes = await file.readAsBytes();
        if (bytes.length < 29) continue;
        final plain = await _cipher.decrypt(
          SecretBox.fromConcatenation(bytes, nonceLength: 12, macLength: 16),
          secretKey: key,
          aad: utf8.encode(domain),
        );
        final state = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
        final generation = state['generation'] as int;
        if (generation > bestGeneration) {
          bestGeneration = generation;
          latest = state['state'] as Map<String, dynamic>;
        }
      } catch (_) {
        /* The other committed snapshot may still be valid. */
      }
    }
    if (existing && latest == null) {
      throw StateError('Coffre illisible. Aucune donnée ne sera remplacée.');
    }
    _generation = bestGeneration < 0 ? 0 : bestGeneration;
    return latest;
  }

  @override
  Future<void> save(Map<String, Object?> data) {
    // Freeze immediately; later caller mutations cannot change this transaction.
    final snapshot = jsonEncode(data);
    final next = _writes.then((_) async {
      final generation = _generation + 1;
      final plain = utf8.encode('{"generation":$generation,"state":$snapshot}');
      if (plain.length > 3 * 1024 * 1024) throw StateError('Coffre plein.');
      final box = await _cipher.encrypt(
        plain,
        secretKey: key,
        aad: utf8.encode(domain),
      );
      final target = File('${directory.path}/state${generation % 2}');
      final temporary = File('${target.path}.tmp');
      await temporary.writeAsBytes(box.concatenation(), flush: true);
      // The other slot remains valid, including on Windows where rename cannot replace.
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
      _generation = generation;
    });
    _writes = next.catchError((Object _) {});
    return next;
  }
}
