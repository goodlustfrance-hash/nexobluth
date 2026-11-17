import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/mesh/envelope.dart';
import 'package:nexobluth/mesh/identity.dart';
import 'package:nexobluth/mesh/mesh_link.dart';
import 'package:nexobluth/mesh/router.dart';

import 'mesh_helpers.dart';

void main() {
  late MeshRouter a, b, c;
  late MemoryStore sa, sb, sc;
  late MemoryLink la, lb, lc;
  late DateTime now;
  setUp(() async {
    now = DateTime.utc(2026, 11, 16, 12);
    sa = MemoryStore();
    sb = MemoryStore();
    sc = MemoryStore();
    a = await MeshRouter.open(sa, clock: () => now);
    b = await MeshRouter.open(sb, clock: () => now);
    c = await MeshRouter.open(sc, clock: () => now);
    await a.addContact(c.identity.contact);
    await c.addContact(a.identity.contact);
    la = MemoryLink('a');
    lb = MemoryLink('b');
    lc = MemoryLink('c');
    a.attach(la);
    b.attach(lb);
    c.attach(lc);
    await a.tick();
    await b.tick();
    await c.tick();
  });
  tearDown(() async {
    for (final r in [a, b, c]) {
      r.dispose();
    }
    await la.close();
    await lb.close();
    await lc.close();
  });
  test(
    'History cleanup frees persisted receipts but preserves outgoing queue',
    () async {
      la.connect(lc);
      await a.sendText(c.identity.contact.id, 'Reçu puis nettoyé');
      await eventually(() => a.messages.single.state == MessageState.delivered);
      la.disconnect(lc);
      await c.sendText(a.identity.contact.id, 'Encore en attente');
      await c.shutdown();
      c.dispose();
      c = await MeshRouter.open(sc, clock: () => now);
      expect(c.bundles.values.where((b) => b.receiptFor != null), hasLength(1));
      await c.clearHistory();
      expect(c.messages.single.text, 'Encore en attente');
      expect(c.bundles, hasLength(1));
      expect(c.bundles.values.single.receiptFor, isNull);
    },
  );
  test(
    'A to B to C mesh: only recipient receipt marks delivery, no duplicates',
    () async {
      await b.configure(relay: true);
      la.connect(lb);
      lb.connect(lc);
      await a.sendText(c.identity.contact.id, 'Bonjour via le relais');
      await eventually(() => a.messages.single.state == MessageState.delivered);
      expect(c.messages.single.text, 'Bonjour via le relais');
      expect(b.messages, isEmpty);
      expect(b.relayCount, greaterThan(0));
      await a.tick();
      await b.tick();
      await c.tick();
      expect(c.messages, hasLength(1));
      expect(a.bundles, isEmpty);
    },
  );
  test(
    'Carry-forward persists across relay restart and returns delayed receipt',
    () async {
      await b.configure(relay: true);
      la.connect(lb);
      await a.sendText(c.identity.contact.id, 'À travers deux rencontres');
      await eventually(() => a.messages.single.state == MessageState.relayed);
      expect(c.messages, isEmpty);
      la.disconnect(lb);
      await b.shutdown();
      b.dispose();
      await lb.close();
      lb = MemoryLink('b');
      b = await MeshRouter.open(sb, clock: () => now);
      expect(b.relayCount, 1);
      b.attach(lb);
      lb.connect(lc);
      await eventually(
        () =>
            c.messages.length == 1 &&
            b.bundles.values.any((e) => e.envelope.kind == 2),
      );
      expect(a.messages.single.state, MessageState.relayed);
      lb.disconnect(lc);
      lb.connect(la);
      await eventually(() => a.messages.single.state == MessageState.delivered);
      expect(c.messages.single.text, 'À travers deux rencontres');
    },
  );
  test(
    'Relay requires consent; blocking recipient halts local pending mail',
    () async {
      la.connect(lb);
      lb.connect(lc);
      await a.sendText(c.identity.contact.id, 'Ne passe pas sans consentement');
      await a.tick();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await b.tick();
      expect(b.bundles, isEmpty);
      expect(c.messages, isEmpty);
      await a.block(c.identity.contact.id, true);
      expect(a.bundles, isEmpty);
      await expectLater(
        a.sendText(c.identity.contact.id, 'Bloqué'),
        throwsStateError,
      );
    },
  );
  test(
    'Unverified sender and wrong recipient receipt cannot claim delivery',
    () async {
      la.connect(lc);
      await c.block(a.identity.contact.id, true);
      await a.sendText(c.identity.contact.id, 'Message retenu');
      final id = a.messages.single.id;
      await a.addContact(b.identity.contact);
      final forged = await Envelope.seal(
        b.identity,
        a.identity.contact,
        unhex(id),
        kind: 2,
        now: now,
      );
      la.incoming.add(
        MeshArrival(
          const MeshPeer('b', 'B', Bearer.bluetooth),
          Uint8List.fromList([4, 1, ...forged.bytes]),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await a.tick();
      expect(a.messages.single.state, isNot(MessageState.delivered));
      expect(c.messages, isEmpty);
    },
  );
  test(
    'Storage failure never acknowledges an undurable envelope, even replayed',
    () async {
      await b.configure(relay: true);
      la.connect(lb);
      await b.tick();
      sb.fail = true;
      await a.sendText(c.identity.contact.id, 'Le disque du relais est plein');
      await eventually(() => b.error != null);
      final env = a.bundles.values.single.envelope;
      for (var i = 0; i < 2; i++) {
        lb.incoming.add(
          MeshArrival(
            const MeshPeer('a', 'A', Bearer.bluetooth),
            Uint8List.fromList([4, 1, ...env.bytes]),
          ),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(lb.sent.where((p) => p[0] == 5), isEmpty);
      expect(a.messages.single.state, MessageState.waiting);
      expect((sb.data!['bundles'] as List), isEmpty);
    },
  );
  test('Expiration purges queues and survives sender restart', () async {
    await a.configure(hours: 1);
    await a.sendText(c.identity.contact.id, 'Court');
    now = now.add(const Duration(hours: 2));
    await a.tick();
    expect(a.bundles, isEmpty);
    expect(a.messages.single.state, MessageState.expired);
    await a.shutdown();
    a.dispose();
    a = await MeshRouter.open(sa, clock: () => now);
    expect(a.bundles, isEmpty);
    expect(a.messages.single.text, 'Court');
    expect(a.messages.single.state, MessageState.expired);
  });
  test(
    'LoRa is opt-in, byte-limited and bounded to three spaced attempts',
    () async {
      final radio = MemoryLink('radio', bearer: Bearer.lora);
      addTearDown(radio.close);
      la.connect(radio);
      await a.sendText(c.identity.contact.id, 'Radio');
      await a.tick();
      expect(la.sent, isEmpty);
      await a.configure(lora: true);
      await expectLater(
        a.sendText(c.identity.contact.id, List.filled(41, '🌍').join()),
        throwsFormatException,
      );
      await a.tick();
      expect(la.sent, hasLength(1));
      expect(a.messages.single.state, MessageState.radio);
      await a.tick();
      expect(la.sent, hasLength(1));
      for (var i = 0; i < 4; i++) {
        now = now.add(const Duration(minutes: 6));
        await a.tick();
      }
      expect(la.sent, hasLength(3));
      expect(a.messages.single.state, isNot(MessageState.delivered));
    },
  );
  test('Hop limit rejects a relay at its terminal hop', () async {
    await b.configure(relay: true);
    final env = await Envelope.seal(
      a.identity,
      c.identity.contact,
      Uint8List.fromList(utf8.encode('Limite')),
      now: now,
    );
    lb.incoming.add(
      MeshArrival(
        const MeshPeer('a', 'A', Bearer.bluetooth),
        Uint8List.fromList([4, env.maxHops, ...env.bytes]),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await b.tick();
    expect(b.bundles, isEmpty);
    lb.incoming.add(
      MeshArrival(
        const MeshPeer('a', 'A', Bearer.bluetooth),
        Uint8List.fromList([4, env.maxHops - 1, ...env.bytes]),
      ),
    );
    await eventually(() => b.bundles.length == 1);
  });
}
