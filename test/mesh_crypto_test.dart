import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/mesh/envelope.dart';
import 'package:nexobluth/mesh/identity.dart';
import 'package:nexobluth/storage/vault.dart';

void main() {
  final now = DateTime.utc(2026, 11, 16, 12);
  late NodeIdentity alice, bob, relay;
  setUpAll(() async {
    alice = await NodeIdentity.create('Alice');
    bob = await NodeIdentity.create('Bob');
    relay = await NodeIdentity.create('Relais');
  });
  test(
    'Public contact card roundtrip and stable identity restoration',
    () async {
      final parsed = await Contact.parse(alice.contact.code);
      final restored = await NodeIdentity.restore(alice.toJson());
      expect(parsed.id, alice.contact.id);
      expect(parsed.name, 'Alice');
      expect(restored.contact.code, alice.contact.code);
      expect(() => Contact.parse('NX2-broken'), throwsFormatException);
      expect(() => Contact.parse('NXB1-obsolete'), throwsFormatException);
    },
  );
  test(
    'Only recipient decrypts; signature, nonce and content-derived IDs',
    () async {
      final text = Uint8List.fromList(utf8.encode('Bonjour 🌍، مرحبا'));
      final a = await Envelope.seal(alice, bob.contact, text, now: now);
      final b = await Envelope.seal(alice, bob.contact, text, now: now);
      final decoded = await Envelope.decode(a.bytes, now: now);
      expect(await decoded.open(bob), text);
      expect(() => decoded.open(relay), throwsStateError);
      expect(a.id, isNot(b.id));
      expect(a.bytes, isNot(b.bytes));
      expect(a.id, hex((await Sha256().hash(a.bytes)).bytes.sublist(0, 16)));
      for (final offset in [4, 5, 22, 94, 110, 142, 154, a.bytes.length - 1]) {
        final bad = Uint8List.fromList(a.bytes)..[offset] ^= 1;
        await expectLater(
          Envelope.decode(bad, now: now),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'Expiration, future clocks, malformed lengths and receipt size rejected',
    () async {
      final env = await Envelope.seal(
        alice,
        bob.contact,
        Uint8List.fromList([65]),
        now: now,
        lifetime: const Duration(hours: 1),
      );
      await expectLater(
        Envelope.decode(env.bytes, now: now.add(const Duration(hours: 1))),
        throwsFormatException,
      );
      await expectLater(
        Envelope.decode(
          env.bytes,
          now: now.subtract(const Duration(minutes: 6)),
        ),
        throwsFormatException,
      );
      await expectLater(
        Envelope.decode(Uint8List(5), now: now),
        throwsFormatException,
      );
      await expectLater(
        Envelope.seal(alice, bob.contact, Uint8List(20), kind: 2),
        throwsFormatException,
      );
      await expectLater(
        Envelope.seal(alice, bob.contact, Uint8List(1025)),
        throwsFormatException,
      );
    },
  );
  test('Encrypted vault survives restart, rejects wrong key and recovers torn slot', () async {
    final dir = await Directory.systemTemp.createTemp('nexo-vault-test-');
    addTearDown(() => dir.delete(recursive: true));
    final key = await AesGcm.with256bits().newSecretKey();
    final vault = EncryptedVault(dir, key);
    expect(await vault.load(), isNull);
    await vault.save({'message': 'secret-message-one'});
    await vault.save({'message': 'secret-message-two'});
    expect((await vault.load())!['message'], 'secret-message-two');
    final reopened = EncryptedVault(dir, key);
    expect((await reopened.load())!['message'], 'secret-message-two');
    for (final name in ['state0', 'state1']) {
      final bytes = await File('${dir.path}/$name').readAsBytes();
      expect(latin1.decode(bytes), isNot(contains('secret-message')));
    }
    final wrong = EncryptedVault(
      dir,
      await AesGcm.with256bits().newSecretKey(),
    );
    await expectLater(wrong.load(), throwsStateError);
    await File('${dir.path}/state0').writeAsBytes([0, 1, 2]);
    final recovered = EncryptedVault(dir, key);
    expect((await recovered.load())!['message'], 'secret-message-one');
    await recovered.save({'message': 'after-recovery'});
    expect(
      (await EncryptedVault(dir, key).load())!['message'],
      'after-recovery',
    );
  });
}
