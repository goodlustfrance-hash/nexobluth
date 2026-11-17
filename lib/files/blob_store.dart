import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../core/invitation.dart';
import '../mesh/identity.dart';
import 'attachment.dart';

/// Only ciphertext is kept in this directory. Never accepts a remote path.
final class BlobStore {
  BlobStore(this.directory);
  final Directory directory;
  File file(String id) {
    unhex(id); // Strict 32 hex digits, no path traversal.
    return File('${directory.path}/$id.bin');
  }

  Future<void> initialize(Set<String> keep) async {
    await directory.create(recursive: true);
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is File) {
        final name = entity.uri.pathSegments.last;
        if (name.endsWith('.part') ||
            RegExp(r'^[a-f0-9]{32}\.bin$').hasMatch(name) &&
                !keep.contains(name.substring(0, 32))) {
          await entity.delete();
        }
      }
    }
  }

  Future<(FileManifest, File)> import(
    String name,
    int size,
    Stream<List<int>> source,
  ) async {
    final manifest = FileManifest(
      name: safeAttachmentName(name),
      size: size,
      digest: Uint8List(32),
      key: secureBytes(32),
      salt: secureBytes(16),
    );
    final staging = File('${directory.path}/${hex(secureBytes(16))}.part');
    final handle = await staging.open(mode: FileMode.write);
    final hash = Sha256().newHashSink();
    final pending = Uint8List(fileChunkSize);
    var used = 0, total = 0, index = 0;
    try {
      await for (final bytes in source) {
        total += bytes.length;
        if (total > size) {
          throw const FormatException(
            'Le fichier a changé pendant la préparation.',
          );
        }
        hash.add(bytes);
        var offset = 0;
        while (offset < bytes.length) {
          final count = (bytes.length - offset).clamp(0, fileChunkSize - used);
          pending.setRange(used, used + count, bytes, offset);
          used += count;
          offset += count;
          if (used == fileChunkSize) {
            await handle.writeFrom(await manifest.encrypt(index++, pending));
            used = 0;
          }
        }
      }
      if (total != size) {
        throw const FormatException('Lecture du fichier incomplète.');
      }
      if (used > 0) {
        await handle.writeFrom(
          await manifest.encrypt(index, pending.sublist(0, used)),
        );
      }
      hash.close();
      final digest = Uint8List.fromList((await hash.hash()).bytes);
      await handle.flush();
      await handle.close();
      return (
        FileManifest(
          name: manifest.name,
          size: size,
          digest: digest,
          key: manifest.key,
          salt: manifest.salt,
        ),
        staging,
      );
    } catch (_) {
      await handle.close();
      if (await staging.exists()) await staging.delete();
      rethrow;
    }
  }

  Future<int> recover(String id, FileManifest m) async {
    final target = file(id);
    if (!await target.exists()) return 0;
    final length = await target.length();
    if (length > m.encryptedSize) {
      throw const FormatException('Fichier chiffré corrompu.');
    }
    if (length == m.encryptedSize) return m.chunks;
    final blocks = length ~/ (fileChunkSize + 28);
    final valid = blocks * (fileChunkSize + 28);
    if (length != valid) {
      final h = await target.open(mode: FileMode.append);
      try {
        await h.truncate(valid);
        await h.flush();
      } finally {
        await h.close();
      }
    }
    return blocks;
  }

  Future<Uint8List> readBlock(String id, FileManifest m, int index) async {
    final h = await file(id).open();
    try {
      await h.setPosition(index * (fileChunkSize + 28));
      final bytes = await h.read(m.plainLength(index) + 28);
      if (bytes.length != m.plainLength(index) + 28) {
        throw const FormatException('Fichier local incomplet.');
      }
      return bytes;
    } finally {
      await h.close();
    }
  }

  Future<void> append(
    String id,
    FileManifest m,
    int index,
    Uint8List encrypted,
  ) async {
    await m.decrypt(
      index,
      encrypted,
    ); // Authentication before durability or acknowledgement.
    final h = await file(id).open(mode: FileMode.append);
    try {
      if (await h.length() != index * (fileChunkSize + 28)) {
        throw const FormatException('Position du fichier incohérente.');
      }
      await h.writeFrom(encrypted);
      await h.flush();
    } finally {
      await h.close();
    }
  }

  Future<void> verify(String id, FileManifest m, {IOSink? output}) async {
    final hash = Sha256().newHashSink();
    final h = await file(id).open();
    try {
      if (await h.length() != m.encryptedSize) {
        throw const FormatException('Fichier incomplet.');
      }
      for (var i = 0; i < m.chunks; i++) {
        final plain = await m.decrypt(i, await h.read(m.plainLength(i) + 28));
        hash.add(plain);
        output?.add(plain);
        if (i % 32 == 0) await output?.flush();
      }
      hash.close();
      if (!constantBytesEqual((await hash.hash()).bytes, m.digest)) {
        throw const FormatException('Empreinte du fichier incorrecte.');
      }
    } finally {
      await h.close();
    }
  }

  Future<File> export(Attachment attachment, Directory destination) async {
    if (!attachment.readable) throw StateError('Fichier indisponible.');
    await destination.create(recursive: true);
    final output = File(
      '${destination.path}/${attachment.id}.${attachment.manifest.extension}',
    );
    final sink = output.openWrite();
    try {
      await verify(attachment.id, attachment.manifest, output: sink);
      await sink.flush();
      await sink.close();
      return output;
    } catch (_) {
      await sink.close();
      if (await output.exists()) await output.delete();
      rethrow;
    }
  }

  Future<void> remove(String id) async {
    final target = file(id);
    if (await target.exists()) await target.delete();
  }
}
