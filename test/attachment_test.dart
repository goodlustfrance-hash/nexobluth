import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/files/attachment.dart';
import 'package:nexobluth/files/attachment_manager.dart';
import 'package:nexobluth/files/blob_store.dart';
import 'package:nexobluth/mesh/envelope.dart';
import 'package:nexobluth/mesh/identity.dart';
import 'package:nexobluth/mesh/mesh_link.dart';
import 'package:nexobluth/mesh/router.dart';
import 'package:nexobluth/storage/vault.dart';

import 'mesh_helpers.dart';

class _InterceptLink implements MeshLink {
  _InterceptLink(this.raw);
  final MemoryLink raw;
  Future<Uint8List?> Function(Uint8List)? intercept;
  @override
  List<MeshPeer> get peers => raw.peers;
  @override
  Stream<MeshArrival> get arrivals => raw.arrivals;
  @override
  Stream<void> get changes => raw.changes;
  @override
  Future<void> send(String peerId, Uint8List bytes) async {
    final packet = intercept == null ? bytes : await intercept!(bytes);
    if (packet != null) await raw.send(peerId, packet);
  }
}

void main() {
  late Directory root;
  late MeshRouter ra, rb;
  late MemoryStore sa, sb;
  late AttachmentManager a, b;
  late MemoryLink la, lb;
  late _InterceptLink wire;
  late _InterceptLink back;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('nexobluth-files-test-');
    ra = await MeshRouter.open(MemoryStore());
    rb = await MeshRouter.open(MemoryStore());
    await ra.addContact(await Contact.parse(rb.identity.contact.code));
    await rb.addContact(await Contact.parse(ra.identity.contact.code));
    sa = MemoryStore();
    sb = MemoryStore();
    a = await AttachmentManager.open(
      ra,
      sa,
      BlobStore(Directory('${root.path}/a')),
    );
    b = await AttachmentManager.open(
      rb,
      sb,
      BlobStore(Directory('${root.path}/b')),
    );
    la = MemoryLink('ble:${ra.identity.contact.id}');
    lb = MemoryLink('ble:${rb.identity.contact.id}');
    wire = _InterceptLink(la);
    back = _InterceptLink(lb);
    ra.attach(wire);
    rb.attach(back);
    a.attach(wire);
    b.attach(back);
    la.connect(lb);
  });
  tearDown(() async {
    await a.shutdown();
    await b.shutdown();
    a.dispose();
    b.dispose();
    await ra.shutdown();
    await rb.shutdown();
    ra.dispose();
    rb.dispose();
    await la.close();
    await lb.close();
    await root.delete(recursive: true);
  });

  Future<Attachment> offer(String name, Uint8List bytes) async {
    final sent = await a.sendFile(
      rb.identity.contact.id,
      name,
      bytes.length,
      Stream.fromIterable([
        bytes.sublist(0, bytes.length ~/ 2),
        bytes.sublist(bytes.length ~/ 2),
      ]),
    );
    await eventually(() => b.transfers.containsKey(sent.id));
    return sent;
  }

  for (final name in ['photo.jpg', 'document.pdf', 'video.mp4', 'vocal.m4a']) {
    test(
      '$name: explicit acceptance, encrypted chunks and authenticated delivery',
      () async {
        final plain = Uint8List.fromList(List.generate(10003, (i) => i % 251));
        final sent = await offer(name, plain);
        expect(b.transfers[sent.id]!.state, FileState.offered);
        expect(la.sent.where((p) => p[0] == 9), isEmpty);
        final encrypted = await a.blobs.file(sent.id).readAsBytes();
        expect(encrypted.length, sent.manifest.encryptedSize);
        expect(encrypted, isNot(plain));
        final offerPacket = la.sent.firstWhere((p) => p[0] == 8);
        expect(
          utf8.decode(offerPacket, allowMalformed: true),
          isNot(contains(name)),
        );
        await b.accept(sent.id);
        await eventually(() => sent.state == FileState.complete);
        expect(b.transfers[sent.id]!.received, isTrue);
        final exported = await b.export(
          sent.id,
          Directory('${root.path}/preview'),
        );
        expect(await exported.readAsBytes(), plain);
        expect(ra.bundles.values.where((e) => e.envelope.kind == 3), isEmpty);
        expect(rb.messages, isEmpty);
      },
    );
  }

  test('reject oversized, empty, executable and changed files; no orphan ciphertext', () async {
    for (final size in [0, maxAttachmentBytes + 1]) {
      await expectLater(
        a.sendFile(
          rb.identity.contact.id,
          'photo.jpg',
          size,
          const Stream.empty(),
        ),
        throwsStateError,
      );
    }
    await expectLater(
      a.sendFile(rb.identity.contact.id, 'bad.apk', 1, Stream.value([1])),
      throwsFormatException,
    );
    await expectLater(
      a.sendFile(rb.identity.contact.id, 'short.pdf', 10, Stream.value([1])),
      throwsFormatException,
    );
    await expectLater(
      a.sendFile(rb.identity.contact.id, 'long.pdf', 1, Stream.value([1, 2])),
      throwsFormatException,
    );
    expect(a.transfers, isEmpty);
    expect(await a.blobs.directory.list().length, 0);
    expect(safeAttachmentName('../../report.pdf'), 'report.pdf');
  });

  test('tampering, wrong chunk index and cross-file substitution fail GCM authentication', () async {
    final m = FileManifest(
      name: 'test.pdf',
      size: 8192,
      digest: Uint8List(32),
      key: Uint8List(32),
      salt: Uint8List(16),
    );
    final block = await m.encrypt(0, Uint8List(4096));
    await expectLater(
      m.decrypt(1, block),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
    final other = FileManifest(
      name: 'other.pdf',
      size: 8192,
      digest: Uint8List(32),
      key: Uint8List(32),
      salt: Uint8List.fromList([1, ...List.filled(15, 0)]),
    );
    await expectLater(
      other.decrypt(0, block),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
    block[20] ^= 1;
    await expectLater(
      m.decrypt(0, block),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('corrupt wire chunk is neither stored nor acknowledged; authentic retry succeeds', () async {
    final plain = Uint8List.fromList(List.generate(250, (i) => i));
    Uint8List? original;
    wire.intercept = (packet) async {
      if (packet[0] != 9) return packet;
      original = Uint8List.fromList(packet);
      return Uint8List.fromList(packet)..[50] ^= 1;
    };
    final sent = await offer('photo.png', plain);
    await b.accept(sent.id);
    await eventually(() => original != null);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(b.transfers[sent.id]!.blocks, 0);
    expect(sent.received, isFalse);
    expect(await b.blobs.file(sent.id).exists(), isFalse);
    await la.send(lb.id, original!);
    await eventually(() => sent.received);
  });

  test('disconnect + process restart resumes durable prefix and truncates partial tail', () async {
    var interrupted = false;
    wire.intercept = (packet) async {
      if (packet[0] == 9 &&
          ByteData.sublistView(packet).getUint32(17) == 1 &&
          !interrupted) {
        interrupted = true;
        la.disconnect(lb);
        return null;
      }
      return packet;
    };
    final plain = Uint8List.fromList(List.generate(12000, (i) => i % 199));
    final sent = await offer('video.mov', plain);
    await b.accept(sent.id);
    await eventually(() => interrupted && !b.connected(b.transfers[sent.id]!));
    await b.shutdown();
    b.dispose();
    final partial = File('${root.path}/b/${sent.id}.bin');
    await partial.writeAsBytes([1, 2, 3], mode: FileMode.append, flush: true);
    b = await AttachmentManager.open(
      rb,
      sb,
      BlobStore(Directory('${root.path}/b')),
    );
    expect(b.transfers[sent.id]!.blocks, 1);
    expect(await partial.length(), fileChunkSize + 28);
    b.attach(back);
    la.connect(lb);
    await eventually(() => sent.received);
    final blocks = la.sent
        .where((p) => p[0] == 9)
        .map((p) => ByteData.sublistView(p).getUint32(17));
    expect(blocks.where((i) => i == 0).length, 1);
    expect(
      await (await b.export(
        sent.id,
        Directory('${root.path}/out'),
      )).readAsBytes(),
      plain,
    );
  });

  test(
    'forged completion and reflected request cannot mark delivery',
    () async {
      final sent = await offer('private.pdf', Uint8List(100));
      final token = la.sent.firstWhere((p) => p[0] == 8).sublist(1, 17);
      final fake = Uint8List(70)..[0] = 10;
      fake.setRange(1, 17, unhex(sent.id));
      fake[17] = 2;
      ByteData.sublistView(fake).setUint32(18, sent.manifest.chunks);
      fake.setRange(22, 38, token);
      await lb.send(la.id, fake);
      // Even a valid MAC for the opposite direction cannot be reflected.
      final wrongDirection = await Hmac.sha256().calculateMac([
        ...utf8.encode('NexoBluth/to-recipient/v1'),
        ...fake.sublist(0, 38),
      ], secretKey: await sent.manifest.controlKey);
      fake.setRange(38, 70, wrongDirection.bytes);
      await lb.send(la.id, fake);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(sent.received, isFalse);
      expect(sent.state, FileState.offered);
    },
  );

  test(
    'refusal, deletion tombstone and contact blocking do not trigger downloads',
    () async {
      final sent = await offer('photo.jpg', Uint8List(100));
      await b.cancel(sent.id, decline: true);
      await eventually(() => sent.state == FileState.declined);
      await b.remove(sent.id);
      await la.send(lb.id, la.sent.firstWhere((p) => p[0] == 8));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(b.transfers[sent.id]!.state, FileState.removed);
      expect(la.sent.where((p) => p[0] == 9), isEmpty);
      await rb.block(ra.identity.contact.id, true);
      final blocked = await a.sendFile(
        rb.identity.contact.id,
        'blocked.pdf',
        1,
        Stream.value([42]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(b.transfers.containsKey(blocked.id), isFalse);
    },
  );

  test('storage failure on acceptance fails closed without requesting file content', () async {
    final sent = await offer('photo.jpg', Uint8List(100));
    sb.fail = true;
    await expectLater(b.accept(sent.id), throwsStateError);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(b.available, isFalse);
    expect(la.sent.where((p) => p[0] == 9), isEmpty);
    expect(sent.received, isFalse);
  });

  test('no file packets over LoRa and file traffic does not consume mesh text quota', () async {
    final lora = MemoryLink('radio', bearer: Bearer.lora);
    la.connect(lora);
    try {
      for (var i = 0; i < 200; i++) {
        await la.send(lb.id, Uint8List.fromList([9, 0]));
      }
      await ra.sendText(rb.identity.contact.id, 'texte toujours disponible');
      await eventually(
        () => rb.messages.any((m) => m.text == 'texte toujours disponible'),
      );
      await offer('document.pdf', Uint8List(50));
      expect(lora.sent.where((p) => [8, 9, 10].contains(p[0])), isEmpty);
      expect(a.transfers.values.single.state, FileState.offered);
    } finally {
      await lora.close();
    }
  });

  test('lost final receipt is recovered after recipient restart without re-downloading', () async {
    var lost = false;
    back.intercept = (p) async {
      if (p[0] == 10 && p[17] == 2 && !lost) {
        lost = true;
        return null;
      }
      return p;
    };
    final sent = await offer('rapport.pdf', Uint8List(100));
    await b.accept(sent.id);
    await eventually(() => lost);
    expect(sent.received, isFalse);
    expect(b.transfers[sent.id]!.received, isTrue);
    la.disconnect(lb);
    await b.shutdown();
    b.dispose();
    b = await AttachmentManager.open(
      rb,
      sb,
      BlobStore(Directory('${root.path}/b')),
    );
    b.attach(back);
    la.connect(lb);
    await eventually(() => sent.received);
    expect(la.sent.where((p) => p[0] == 9).length, 1);
  });

  test(
    'pause survives restart; a new session rejects old authenticated requests',
    () async {
      wire.intercept = (p) async => p[0] == 9 ? null : p;
      final sent = await offer('video.mp4', Uint8List(200));
      await b.accept(sent.id);
      await eventually(() => lb.sent.any((p) => p[0] == 10 && p[17] == 1));
      final oldRequest = lb.sent.firstWhere((p) => p[0] == 10 && p[17] == 1);
      await b.pause(sent.id);
      await a.shutdown();
      a.dispose();
      a = await AttachmentManager.open(
        ra,
        sa,
        BlobStore(Directory('${root.path}/a')),
      );
      a.attach(wire);
      await eventually(() => la.sent.where((p) => p[0] == 8).length >= 2);
      expect(
        la.sent.where((p) => p[0] == 8).last.sublist(1, 17),
        isNot(oldRequest.sublist(22, 38)),
      );
      wire.intercept = null;
      await lb.send(la.id, oldRequest);
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(la.sent.where((p) => p[0] == 9), isEmpty);
      await b.resume(sent.id);
      await eventually(() => a.transfers[sent.id]!.received);
    },
  );

  test('valid encrypted bytes with a wrong whole-file hash never produce a delivery receipt', () async {
    final (original, staged) = await a.blobs.import(
      'wrong.pdf',
      100,
      Stream.value(Uint8List(100)),
    );
    final wrong = FileManifest(
      name: original.name,
      size: original.size,
      digest: Uint8List(32),
      key: original.key,
      salt: original.salt,
    );
    final env = await Envelope.seal(
      ra.identity,
      rb.identity.contact,
      Uint8List.fromList(utf8.encode(jsonEncode(wrong.toJson()))),
      kind: 3,
    );
    final token = Uint8List(16);
    await la.send(lb.id, Uint8List.fromList([8, ...token, ...env.bytes]));
    await eventually(() => b.transfers.containsKey(env.id));
    await b.accept(env.id);
    final data = Uint8List(37 + wrong.encryptedSize)..[0] = 9;
    data.setRange(1, 17, unhex(env.id));
    data.setRange(21, 37, token);
    data.setRange(37, data.length, await staged.readAsBytes());
    await la.send(lb.id, data);
    await eventually(() => b.transfers[env.id]!.state == FileState.failed);
    expect(b.transfers[env.id]!.received, isFalse);
    expect(lb.sent.where((p) => p[0] == 10 && p[17] == 2), isEmpty);
    await expectLater(
      b.export(env.id, Directory('${root.path}/bad')),
      throwsStateError,
    );
  });

  test(
    'storage failure at final receipt never claims verified delivery to sender',
    () async {
      final sent = await offer('document.pdf', Uint8List(100));
      wire.intercept = (p) async {
        if (p[0] == 9) sb.fail = true;
        return p;
      };
      await b.accept(sent.id);
      await eventually(() => !b.available);
      expect(sent.received, isFalse);
      expect(lb.sent.where((p) => p[0] == 10 && p[17] == 2), isEmpty);
    },
  );

  test('v2 encrypted vault, identity, contacts and history survive the separate file vault', () async {
    final vaultDir = Directory('${root.path}/migration');
    await vaultDir.create(recursive: true);
    final key = SecretKey(List.generate(32, (i) => i));
    final old = await MeshRouter.open(EncryptedVault(vaultDir, key));
    await old.addContact(await Contact.parse(rb.identity.contact.code));
    await old.sendText(rb.identity.contact.id, 'Conserver ce message');
    final id = old.identity.contact.id;
    await old.shutdown();
    old.dispose();
    final upgraded = await MeshRouter.open(EncryptedVault(vaultDir, key));
    final files = await AttachmentManager.open(
      upgraded,
      EncryptedVault(
        Directory('${vaultDir.path}/files'),
        key,
        domain: 'NexoBluth/files/state/v1',
      ),
      BlobStore(Directory('${vaultDir.path}/files/blobs')),
    );
    await files.sendFile(
      rb.identity.contact.id,
      'preuve.pdf',
      3,
      Stream.value([1, 2, 3]),
    );
    expect(upgraded.identity.contact.id, id);
    expect(upgraded.messages.single.text, 'Conserver ce message');
    expect(upgraded.contacts.containsKey(rb.identity.contact.id), isTrue);
    await files.shutdown();
    files.dispose();
    await upgraded.shutdown();
    upgraded.dispose();
    final reread = await MeshRouter.open(EncryptedVault(vaultDir, key));
    expect(reread.identity.contact.id, id);
    expect(reread.messages.single.text, 'Conserver ce message');
    await reread.shutdown();
    reread.dispose();
  });
}
