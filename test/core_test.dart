import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/core/invitation.dart';
import 'package:nexobluth/core/framing.dart';
import 'package:nexobluth/core/session_crypto.dart';

void main() {
  test('Invitation round trip and strict validation', () {
    final invite = Invitation.create();
    expect(Invitation.parse(invite.code).secret, invite.secret);
    expect(Invitation.parse(invite.code).serviceUuid, invite.serviceUuid);
    expect(invite.code.length, 69);
    expect(Invitation.create().code, isNot(invite.code));
    expect(() => Invitation.parse('123456'), throwsFormatException);
    expect(() => Invitation.parse('${invite.code}A'), throwsFormatException);
  });

  test('Fragmentation at minimum MTU, out of order, duplicate fragments', () {
    final packet = Uint8List.fromList(List.generate(7000, (i) => i % 256));
    final frames = Framing.split(packet, 123, 20);
    final assembler = Reassembler();
    expect(frames.every((f) => f.length <= 20), isTrue);
    expect(assembler.add(frames.last), isNull);
    expect(assembler.add(frames.last), isNull);
    Uint8List? result;
    for (final frame in frames.take(frames.length - 1).toList().reversed) {
      result = assembler.add(frame);
    }
    expect(result, packet);
  });

  test('Malformed fragments, memory bounds and expiry', () {
    final assembler = Reassembler();
    expect(() => assembler.add(Uint8List(10)), throwsFormatException);
    final packet = Uint8List(25);
    final time = DateTime.utc(2026);
    for (var i = 0; i < 4; i++) {
      expect(
        assembler.add(Framing.split(packet, i, 20).first, now: time),
        isNull,
      );
    }
    expect(
      () => assembler.add(Framing.split(packet, 5, 20).first, now: time),
      throwsFormatException,
    );
    expect(
      assembler.add(
        Framing.split(packet, 5, 20).first,
        now: time.add(const Duration(seconds: 16)),
      ),
      isNull,
    );
    expect(() => Framing.split(Uint8List(9000), 1, 20), throwsFormatException);
  });

  test(
    'AES rejects tampering, wrong key, reflection, replay and previous session',
    () async {
      final invite = Invitation.create();
      final a = SessionCrypto(invite);
      final b = SessionCrypto(invite);
      final c = secureBytes(32), h = secureBytes(32);
      await a.derive(c, h, host: true);
      await b.derive(c, h, host: false);
      final packet = await a.encrypt({
        'type': 'text',
        'text': 'Bonjour 🌍 مرحبا',
      });
      final corrupted = Uint8List.fromList(packet)..[6] ^= 1;
      await expectLater(b.decrypt(corrupted), throwsA(anything));
      await expectLater(a.decrypt(packet), throwsA(anything));
      expect((await b.decrypt(packet))['text'], 'Bonjour 🌍 مرحبا');
      await expectLater(b.decrypt(packet), throwsFormatException);
      final wrongKey = SessionCrypto(Invitation.create());
      await wrongKey.derive(c, h, host: false);
      await expectLater(wrongKey.decrypt(packet), throwsA(anything));
      await b.derive(c, secureBytes(32), host: false);
      await expectLater(b.decrypt(packet), throwsA(anything));
    },
  );

  test('Proof is bound to roles, both challenges and invitation', () async {
    final crypto = SessionCrypto(Invitation.create());
    final c = secureBytes(32), h = secureBytes(32);
    final proof = await crypto.proof('host', c, h);
    expect(await crypto.verify('host', c, h, proof), isTrue);
    expect(await crypto.verify('client', c, h, proof), isFalse);
    expect(await crypto.verify('host', secureBytes(32), h, proof), isFalse);
  });

  test('Slow but progressing transfer survives the idle timeout', () {
    final assembler = Reassembler();
    final frames = Framing.split(Uint8List(30), 44, 20);
    final time = DateTime.utc(2026);
    expect(assembler.add(frames[0], now: time), isNull);
    expect(
      assembler.add(frames[1], now: time.add(const Duration(seconds: 10))),
      isNull,
    );
    expect(
      assembler.add(frames[2], now: time.add(const Duration(seconds: 20))),
      Uint8List(30),
    );
  });
}
