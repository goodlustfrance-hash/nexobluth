import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/ble/chat_link.dart';
import 'package:nexobluth/chat/chat_session.dart';
import 'package:nexobluth/core/invitation.dart';
import 'package:nexobluth/core/framing.dart';

class MemoryLink implements ChatLink {
  final stream = StreamController<Uint8List>.broadcast();
  final assembler = Reassembler();
  late MemoryLink other;
  bool drop = false;
  int dropNext = 0;
  int id = 0;
  @override
  Stream<Uint8List> get packets => stream.stream;
  @override
  Future<void> send(Uint8List packet) async {
    if (drop) return;
    if (dropNext > 0) {
      dropNext--;
      return;
    }
    for (final frame in Framing.split(packet, id++, 20)) {
      final complete = other.assembler.add(frame);
      if (complete != null) other.stream.add(complete);
    }
  }
}

Future<void> eventually(bool Function() check) async {
  for (var i = 0; i < 400; i++) {
    if (check()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('Condition not reached');
}

void main() {
  late MemoryLink a, b;
  late ChatSession host, client;
  setUp(() {
    a = MemoryLink();
    b = MemoryLink();
    a.other = b;
    b.other = a;
    final invite = Invitation.create();
    host = ChatSession(
      link: a,
      invitation: invite,
      host: true,
      ackTimeout: const Duration(milliseconds: 40),
    );
    client = ChatSession(
      link: b,
      invitation: invite,
      host: false,
      ackTimeout: const Duration(milliseconds: 40),
    );
  });
  tearDown(() async {
    host.dispose();
    client.dispose();
    await a.stream.close();
    await b.stream.close();
  });

  test(
    'Mutual authentication then bidirectional unicode messages over MTU 23',
    () async {
      await client.start();
      await eventually(() => host.ready && client.ready);
      await Future.wait([
        host.sendText('Bonjour 🌍'),
        client.sendText('مرحبا 👋'),
      ]);
      expect(host.messages.length, 2);
      expect(client.messages.length, 2);
      expect(host.messages.firstWhere((m) => !m.mine).text, 'مرحبا 👋');
      expect(client.messages.firstWhere((m) => !m.mine).text, 'Bonjour 🌍');
      expect(
        host.messages.firstWhere((m) => m.mine).delivery,
        Delivery.delivered,
      );
      expect(
        client.messages.firstWhere((m) => m.mine).delivery,
        Delivery.delivered,
      );
    },
  );

  test('Lost ACK retries without duplicating recipient message', () async {
    await client.start();
    await eventually(() => host.ready && client.ready);
    a.dropNext = 1;
    await client.sendText('Une seule fois');
    expect(host.messages.length, 1);
    expect(client.messages.single.delivery, Delivery.delivered);
  });

  test('All ACKs lost means unconfirmed, never delivered', () async {
    await client.start();
    await eventually(() => host.ready && client.ready);
    a.drop = true;
    await client.sendText('Reçu mais sans accusé');
    expect(host.messages.length, 1);
    expect(client.messages.single.delivery, Delivery.unconfirmed);
  });

  test('Wrong invitation cannot establish a session', () async {
    client.dispose();
    client = ChatSession(link: b, invitation: Invitation.create(), host: false);
    await client.start();
    await eventually(() => client.error != null);
    expect(client.ready, isFalse);
    expect(host.ready, isFalse);
  });

  test('Oversized Unicode message rejected before transmission', () async {
    await client.start();
    await eventually(() => host.ready && client.ready);
    await expectLater(
      client.sendText(List.filled(513, '🌍').join()),
      throwsFormatException,
    );
    expect(host.messages, isEmpty);
  });

  test(
    'Escaped control characters cannot exceed the wire packet bound',
    () async {
      await client.start();
      await eventually(() => host.ready && client.ready);
      await expectLater(
        client.sendText(List.filled(2000, '\u0001').join()),
        throwsFormatException,
      );
      expect(host.messages, isEmpty);
    },
  );

  test(
    'Closing while waiting for an ACK settles the outgoing message',
    () async {
      await client.start();
      await eventually(() => host.ready && client.ready);
      a.drop = true;
      final pending = client.sendText('En transit');
      await eventually(() => host.messages.isNotEmpty);
      client.fail('Déconnecté');
      await pending;
      expect(client.messages.single.delivery, Delivery.unconfirmed);
      expect(client.sending, isFalse);
    },
  );
}
