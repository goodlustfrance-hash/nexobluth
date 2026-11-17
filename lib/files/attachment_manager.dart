import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import '../core/invitation.dart';
import '../mesh/envelope.dart';
import '../mesh/identity.dart';
import '../mesh/mesh_link.dart';
import '../mesh/router.dart';
import '../storage/vault.dart';
import 'attachment.dart';
import 'blob_store.dart';

/// Direct, consent-based BLE files. No attachment packet enters the mesh queue.
/// Stop-and-wait: the receiver requests only the next durable block.
final class AttachmentManager extends ChangeNotifier {
  AttachmentManager._(this.router, this.store, this.blobs);
  final MeshRouter router;
  final StateStore store;
  final BlobStore blobs;
  final Map<String, Attachment> transfers = {};
  final Map<String, Uint8List> _sessions = {};
  final Map<String, int> _activity = {};
  final Map<String, (int, int)> _rates = {};
  MeshLink? _link;
  StreamSubscription<MeshArrival>? _arrivals;
  StreamSubscription<void>? _changes;
  Timer? _timer;
  Future<void> _work = Future.value();
  int _queued = 0;
  bool _closed = false, _failed = false;
  String? error;
  bool suspended = false;
  void suspendForVoice(bool value) {
    if (suspended == value) return;
    suspended = value;
    if (!value) {
      _activity.clear();
      _background(_tick);
    }
    _notify();
  }

  int get _seconds => router.seconds;
  bool get available => !_closed && !_failed;

  static Future<AttachmentManager> open(
    MeshRouter router,
    StateStore store,
    BlobStore blobs,
  ) async {
    final manager = AttachmentManager._(router, store, blobs);
    final data = await store.load();
    if (data != null) {
      if (data['version'] != 1 || data['owner'] != router.identity.contact.id) {
        throw const FormatException('Coffre de fichiers incompatible.');
      }
      final items = data['files'] as List;
      if (items.length > 256) throw const FormatException('Trop de fichiers.');
      for (final item in items) {
        final j = item as Map<String, dynamic>;
        final raw = base64Decode(j['wire'] as String);
        if (raw.length < Envelope.headerLength) {
          throw const FormatException('Fichier corrompu.');
        }
        // Also validate signatures of completed files whose delivery window expired.
        final env = await Envelope.decode(
          raw,
          now: DateTime.fromMillisecondsSinceEpoch(
            (ByteData.sublistView(raw).getUint32(22) + 1) * 1000,
          ),
        );
        final mine = env.sender.id == router.identity.contact.id;
        if (env.kind != 3 || !mine && env.to != router.identity.contact.id) {
          throw const FormatException('Destinataire de fichier incohérent.');
        }
        final m = FileManifest.fromJson(j['manifest'] as Map<String, dynamic>);
        final a = Attachment(
          env,
          m,
          mine,
          state: FileState.values.byName(j['state'] as String),
          blocks: j['blocks'] as int,
        );
        a.error = j['error'] as String?;
        a.received = j['received'] == true;
        if (a.blocks < 0 || a.blocks > m.chunks) {
          throw const FormatException('Progression invalide.');
        }
        manager.transfers[a.id] = a;
      }
    }
    await blobs.initialize(manager.transfers.keys.toSet());
    for (final a in manager.transfers.values) {
      if (a.state == FileState.removed) continue;
      try {
        final actual = await blobs.recover(a.id, a.manifest);
        if (a.mine || a.state == FileState.complete) {
          if (actual != a.manifest.chunks) {
            throw const FormatException('Copie locale incomplète.');
          }
        } else if (a.state == FileState.active || a.state == FileState.paused) {
          a.blocks = actual;
          if (actual == a.manifest.chunks) await manager._finish(a);
        }
      } catch (e) {
        if (manager._failed) rethrow;
        a.state = FileState.failed;
        a.error = '$e';
      }
    }
    await manager._expire();
    await manager._persist();
    return manager;
  }

  Future<void> _persist() async {
    if (_failed) {
      throw StateError(
        'Coffre de fichiers indisponible. Redémarrez NexoBluth.',
      );
    }
    try {
      await store.save({
        'version': 1,
        'owner': router.identity.contact.id,
        'files': transfers.values.map((a) => a.toJson()).toList(),
      });
    } catch (_) {
      _failed = true;
      error =
          'Stockage indisponible. Transferts arrêtés : redémarrez NexoBluth.';
      _notify();
      rethrow;
    }
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<void> _serial(Future<void> Function() action) {
    if (!available) {
      return Future.error(StateError(error ?? 'Transferts arrêtés.'));
    }
    final next = _work.then((_) async {
      if (available) await action();
    });
    _work = next.catchError((Object e) {
      error = '$e';
      _notify();
    });
    return next;
  }

  void _background(Future<void> Function() action) {
    if (!available || _queued >= 16) return;
    _queued++;
    unawaited(
      _serial(action).catchError((Object _) {}).whenComplete(() => _queued--),
    );
  }

  void attach(MeshLink link) {
    if (_link != null) throw StateError('Transport déjà associé.');
    _link = link;
    _arrivals = link.arrivals.listen((arrival) {
      if (arrival.peer.bearer != Bearer.bluetooth ||
          arrival.bytes.isEmpty ||
          ![8, 9, 10].contains(arrival.bytes[0]) ||
          arrival.bytes.length > 4200) {
        return;
      }
      final minute = _seconds ~/ 60;
      final rate = _rates[arrival.peer.id];
      final count = rate?.$1 == minute ? rate!.$2 + 1 : 1;
      if (_rates.length > 32) _rates.clear();
      _rates[arrival.peer.id] = (minute, count);
      if (count > 900) return;
      _background(() async {
        try {
          await _receive(arrival);
        } on FormatException {
          /* Untrusted malformed packet: no state change. */
        } on SecretBoxAuthenticationError {
          /* Forged ciphertext: retry later. */
        }
      });
    });
    _changes = link.changes.listen((_) {
      _background(() async {
        final present = link.peers.map((p) => p.id).toSet();
        for (final a in transfers.values) {
          if (!present.contains('ble:${a.contactId}')) {
            _sessions.remove(a.id);
            _activity.remove(a.id);
          }
        }
        await _tick();
      });
    });
    _timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _background(_tick),
    );
    _background(_tick);
  }

  bool connected(Attachment a) => _peer(a) != null;
  MeshPeer? _peer(Attachment a) {
    final contact = router.contacts[a.contactId];
    if (contact == null || contact.blocked) return null;
    for (final p in _link?.peers ?? <MeshPeer>[]) {
      if (p.bearer == Bearer.bluetooth && p.id == 'ble:${a.contactId}') {
        return p;
      }
    }
    return null;
  }

  int get reservedBytes => transfers.values
      .where(
        (a) =>
            a.state != FileState.removed &&
            (a.mine ||
                [
                  FileState.active,
                  FileState.paused,
                  FileState.complete,
                ].contains(a.state)),
      )
      .fold(0, (sum, a) => sum + a.manifest.encryptedSize);
  void _room(int bytes) {
    if (reservedBytes + bytes > maxAttachmentStorage) {
      throw StateError(
        'Limite de 200 Mo atteinte. Supprimez des copies locales.',
      );
    }
  }

  void _countRoom() {
    if (transfers.length >= 256 ||
        transfers.values
                .where(
                  (a) =>
                      a.state != FileState.removed &&
                      ![
                        FileState.cancelled,
                        FileState.declined,
                        FileState.expired,
                        FileState.failed,
                      ].contains(a.state),
                )
                .length >=
            32) {
      throw StateError(
        '32 fichiers maximum. Supprimez des copies locales avant de continuer.',
      );
    }
  }

  Future<Attachment> sendFile(
    String contactId,
    String name,
    int size,
    Stream<List<int>> bytes,
  ) async {
    late Attachment result;
    await _serial(() async {
      final contact = router.contacts[contactId];
      if (contact == null || contact.blocked) {
        throw StateError('Contact absent ou bloqué.');
      }
      _countRoom();
      if (size < 1 || size > maxAttachmentBytes) {
        throw StateError('Choisissez un fichier de 1 octet à 25 Mo.');
      }
      _room(size + ((size + fileChunkSize - 1) ~/ fileChunkSize) * 28);
      final (manifest, staging) = await blobs.import(name, size, bytes);
      try {
        final env = await Envelope.seal(
          router.identity,
          contact,
          Uint8List.fromList(utf8.encode(jsonEncode(manifest.toJson()))),
          kind: 3,
          lifetime: Duration(hours: router.lifetimeHours),
          now: router.clock(),
        );
        await staging.rename(blobs.file(env.id).path);
        result = Attachment(env, manifest, true);
        transfers[result.id] = result;
        await _persist();
        _notify();
        await _offer(result);
      } finally {
        if (await staging.exists()) await staging.delete();
      }
    });
    return result;
  }

  Future<void> accept(String id) => _serial(() async {
    final a = transfers[id]!;
    if (a.mine ||
        a.state != FileState.offered ||
        a.envelope.expired(router.clock())) {
      return;
    }
    if (_peer(a) == null && router.contacts[a.contactId]?.blocked != false) {
      return;
    }
    _room(a.manifest.encryptedSize);
    a.blocks = await blobs.recover(a.id, a.manifest);
    a.state = FileState.active;
    await _persist();
    _notify();
    if (a.blocks == a.manifest.chunks) {
      await _finish(a);
      if (a.received) await _control(a, 2, a.blocks);
    } else {
      await _control(a, 1, a.blocks);
    }
  });
  Future<void> pause(String id) => _serial(() async {
    final a = transfers[id]!;
    if (a.terminal || a.state == FileState.offered && !a.mine) return;
    a.state = FileState.paused;
    await _persist();
    _notify();
    await _control(a, 5, a.blocks);
  });
  Future<void> resume(String id) => _serial(() async {
    final a = transfers[id]!;
    if (a.state != FileState.paused || a.envelope.expired(router.clock())) {
      return;
    }
    a.state = FileState.active;
    await _persist();
    _notify();
    if (a.mine) {
      await _offer(a);
    } else {
      await _control(a, 1, a.blocks);
    }
  });
  Future<void> cancel(String id, {bool decline = false}) => _serial(() async {
    final a = transfers[id]!;
    if (a.terminal) return;
    a.state = decline ? FileState.declined : FileState.cancelled;
    await _persist();
    if (!a.mine) await blobs.remove(a.id);
    _notify();
    await _control(a, decline ? 3 : 4, a.blocks);
  });
  Future<void> remove(String id) => _serial(() async {
    final a = transfers[id]!;
    if (!a.terminal) {
      throw StateError('Arrêtez le transfert avant de supprimer sa copie.');
    }
    a.state = FileState.removed;
    await _persist();
    await blobs.remove(a.id);
    _notify();
    await _control(
      a,
      a.received ? 2 : 4,
      a.received ? a.manifest.chunks : a.blocks,
    );
  });

  Future<File> export(String id, Directory directory) async {
    late File output;
    await _serial(() async {
      output = await blobs.export(transfers[id]!, directory);
    });
    return output;
  }

  Future<void> _tick() async {
    if (suspended) return;
    await _expire();
    for (final a in transfers.values) {
      if (_peer(a) == null || a.envelope.expired(router.clock())) continue;
      if (_seconds - (_activity[a.id] ?? 0) < 15) continue;
      if (a.mine && !a.received && a.state != FileState.paused) {
        await _offer(a);
      } else if (!a.mine && a.state == FileState.active) {
        await _control(a, 1, a.blocks);
      }
    }
    _notify();
  }

  Future<void> _expire() async {
    var changed = false;
    for (final a in transfers.values) {
      if (!a.terminal && a.envelope.expired(router.clock())) {
        a.state = FileState.expired;
        if (!a.mine) await blobs.remove(a.id);
        changed = true;
      }
    }
    final obsolete = transfers.values
        .where(
          (a) =>
              a.state == FileState.removed &&
              a.envelope.expired(router.clock()),
        )
        .map((a) => a.id)
        .toList();
    for (final id in obsolete) {
      transfers.remove(id);
      _sessions.remove(id);
      _activity.remove(id);
      changed = true;
    }
    if (changed) {
      await _persist();
      _notify();
    }
  }

  Future<void> _send(Attachment a, Uint8List bytes) async {
    if (suspended) return;
    final peer = _peer(a);
    if (peer == null || !available) return;
    try {
      await _link!.send(peer.id, bytes);
      _activity[a.id] = _seconds;
    } catch (_) {
      /* Disconnects keep the durable state, retry at next encounter. */
    }
  }

  Future<void> _offer(Attachment a) async {
    if (!a.mine ||
        a.received ||
        a.state == FileState.paused ||
        _peer(a) == null) {
      return;
    }
    final token = _sessions.putIfAbsent(a.id, () => secureBytes(16));
    await _send(a, Uint8List.fromList([8, ...token, ...a.envelope.bytes]));
  }

  Future<void> _control(Attachment a, int opcode, int index) async {
    final token = _sessions[a.id];
    if (token == null) return;
    final body = Uint8List(38)..[0] = 10;
    body.setRange(1, 17, unhex(a.id));
    body[17] = opcode;
    ByteData.sublistView(body).setUint32(18, index);
    body.setRange(22, 38, token);
    final mac = await Hmac.sha256().calculateMac([
      ...utf8.encode(
        a.mine ? 'NexoBluth/to-recipient/v1' : 'NexoBluth/to-sender/v1',
      ),
      ...body,
    ], secretKey: await a.manifest.controlKey);
    await _send(a, Uint8List.fromList([...body, ...mac.bytes]));
  }

  Future<void> _receive(MeshArrival arrival) async {
    if (suspended) return;
    final b = arrival.bytes;
    if (b[0] == 8) {
      if (b.length < 252 || b.length > Envelope.maxLength + 17) return;
      final env = await Envelope.decode(
        Uint8List.sublistView(b, 17),
        now: router.clock(),
      );
      final contact = router.contacts[env.sender.id];
      if (env.kind != 3 ||
          env.to != router.identity.contact.id ||
          contact == null ||
          contact.blocked ||
          arrival.peer.id != 'ble:${env.sender.id}') {
        return;
      }
      var a = transfers[env.id];
      if (a == null) {
        _countRoom();
        final m = FileManifest.fromJson(
          jsonDecode(utf8.decode(await env.open(router.identity)))
              as Map<String, dynamic>,
        );
        a = Attachment(env, m, false);
        transfers[a.id] = a;
        await _persist();
        _notify();
      }
      if (a.mine) return;
      _sessions[a.id] = Uint8List.sublistView(b, 1, 17);
      if (a.received) {
        await _control(a, 2, a.manifest.chunks);
      } else if (a.state == FileState.active) {
        await _control(a, 1, a.blocks);
      } else if (a.state == FileState.declined) {
        await _control(a, 3, a.blocks);
      } else if (a.terminal) {
        await _control(a, 4, a.blocks);
      } else if (a.state == FileState.paused) {
        await _control(a, 5, a.blocks);
      }
      return;
    }
    if (b.length < 38) return;
    final a = transfers[hex(b.sublist(1, 17))];
    if (a == null ||
        _peer(a)?.id != arrival.peer.id ||
        a.envelope.expired(router.clock())) {
      return;
    }
    final token = _sessions[a.id];
    if (token == null) return;
    if (b[0] == 9) {
      if (a.mine ||
          a.state != FileState.active ||
          b.length < 65 ||
          !constantBytesEqual(token, b.sublist(21, 37))) {
        return;
      }
      final index = ByteData.sublistView(b).getUint32(17);
      if (index != a.blocks) {
        await _control(a, 1, a.blocks);
        return;
      }
      try {
        await blobs.append(
          a.id,
          a.manifest,
          index,
          Uint8List.sublistView(b, 37),
        );
        a.blocks++;
        _activity[a.id] = _seconds;
        if (a.blocks == a.manifest.chunks) {
          await _finish(a);
          if (a.received) await _control(a, 2, a.manifest.chunks);
        } else {
          if (a.blocks % 16 == 0) await _persist();
          _notify();
          await _control(a, 1, a.blocks);
        }
      } on FileSystemException catch (e) {
        a.state = FileState.failed;
        a.error = 'Stockage : ${e.message}';
        await _persist();
        _notify();
        await _control(a, 4, a.blocks);
      }
      return;
    }
    if (b[0] != 10 ||
        b.length != 70 ||
        !constantBytesEqual(token, b.sublist(22, 38))) {
      return;
    }
    final mac = await Hmac.sha256().calculateMac([
      ...utf8.encode(
        a.mine ? 'NexoBluth/to-sender/v1' : 'NexoBluth/to-recipient/v1',
      ),
      ...b.sublist(0, 38),
    ], secretKey: await a.manifest.controlKey);
    if (!constantBytesEqual(mac.bytes, b.sublist(38))) return;
    final opcode = b[17], index = ByteData.sublistView(b).getUint32(18);
    if (index > a.manifest.chunks) return;
    _activity[a.id] = _seconds;
    if (opcode == 2 && a.mine && index == a.manifest.chunks) {
      if (a.state == FileState.removed || a.state == FileState.complete) return;
      a.state = FileState.complete;
      a.blocks = index;
      a.received = true;
      await _persist();
      _notify();
    } else if ((opcode == 3 || opcode == 4) && !a.terminal) {
      a.state = opcode == 3 ? FileState.declined : FileState.cancelled;
      await _persist();
      if (!a.mine) await blobs.remove(a.id);
      _notify();
    } else if (opcode == 5) {
      // A peer pause never overrides the local pause state. Timers keep probing.
      _notify();
    } else if (opcode == 1 && a.mine && a.terminal) {
      await _control(a, 4, a.blocks);
    } else if (opcode == 1 &&
        a.mine &&
        !a.terminal &&
        a.state != FileState.paused &&
        index < a.manifest.chunks) {
      a.state = FileState.active;
      a.blocks = index;
      if (index % 16 == 0) await _persist();
      _notify();
      try {
        final block = await blobs.readBlock(a.id, a.manifest, index);
        final packet = Uint8List(37 + block.length)..[0] = 9;
        packet.setRange(1, 17, unhex(a.id));
        ByteData.sublistView(packet).setUint32(17, index);
        packet.setRange(21, 37, token);
        packet.setRange(37, packet.length, block);
        await _send(a, packet);
      } on FileSystemException catch (e) {
        a.state = FileState.failed;
        a.error = e.message;
        await _persist();
        _notify();
        await _control(a, 4, a.blocks);
      }
    }
  }

  Future<void> _finish(Attachment a) async {
    try {
      await blobs.verify(a.id, a.manifest);
    } on FormatException catch (e) {
      a.state = FileState.failed;
      a.error = e.message;
      await _persist();
      _notify();
      await _control(a, 4, a.blocks);
      return;
    } on SecretBoxAuthenticationError {
      a.state = FileState.failed;
      a.error = 'Vérification du fichier impossible.';
      await _persist();
      _notify();
      await _control(a, 4, a.blocks);
      return;
    }
    a.state = FileState.complete;
    a.received = true;
    a.blocks = a.manifest.chunks;
    await _persist();
    _notify();
  }

  Future<void> shutdown() async {
    _timer?.cancel();
    await _arrivals?.cancel();
    await _changes?.cancel();
    await _work;
    _closed = true;
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    unawaited(_arrivals?.cancel());
    unawaited(_changes?.cancel());
    super.dispose();
  }
}
