import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../storage/vault.dart';
import 'envelope.dart';
import 'identity.dart';
import 'mesh_link.dart';

enum MessageState { waiting, relayed, radio, delivered, expired }

final class MailMessage {
  MailMessage(
    this.id,
    this.contactId,
    this.text,
    this.mine,
    this.created,
    this.expires, {
    this.state = MessageState.waiting,
  });
  final String id, contactId, text;
  final bool mine;
  final int created, expires;
  MessageState state;
  Map<String, Object?> toJson() => {
    'id': id,
    'contact': contactId,
    'text': text,
    'mine': mine,
    'created': created,
    'expires': expires,
    'state': state.name,
  };
  factory MailMessage.fromJson(Map<String, dynamic> j) => MailMessage(
    j['id'] as String,
    j['contact'] as String,
    j['text'] as String,
    j['mine'] as bool,
    j['created'] as int,
    j['expires'] as int,
    state: MessageState.values.byName(j['state'] as String),
  );
}

final class StoredEnvelope {
  StoredEnvelope(this.envelope, this.hops, {this.receiptFor});
  final Envelope envelope;
  final int hops;
  final String? receiptFor;
  final Set<String> copiedTo = {};
  int radioAttempts = 0;
  int lastRadio = 0;
  Map<String, Object?> toJson() => {
    'wire': base64Encode(envelope.bytes),
    'hops': hops,
    'receiptFor': receiptFor,
    'copies': copiedTo.toList(),
    'radioAttempts': radioAttempts,
    'lastRadio': lastRadio,
  };
}

/// Bounded store/carry/forward. Only a signed, encrypted recipient receipt marks delivery.
final class MeshRouter extends ChangeNotifier {
  MeshRouter._(this.store, this.identity, this.clock);
  final StateStore store;
  final NodeIdentity identity;
  final DateTime Function() clock;
  final Map<String, Contact> contacts = {};
  final List<MailMessage> messages = [];
  final Map<String, StoredEnvelope> bundles = {};
  final Map<String, int> seen = {};
  bool relayEnabled = false;
  bool loraEnabled = false;
  int lifetimeHours = 24;
  String? error;
  MeshLink? _link;
  StreamSubscription<MeshArrival>? _arrivals;
  StreamSubscription<void>? _changes;
  Timer? _timer;
  Future<void> _work = Future.value();
  int _queued = 0;
  bool _disposed = false;
  bool _storageFailed = false;
  final Map<String, (int, int)> _rates = {};
  final Map<String, Set<String>> _offered = {};
  int _inventoryOffset = 0;
  int _nextRadio = 0;
  int get seconds => clock().millisecondsSinceEpoch ~/ 1000;
  int get relayCount => bundles.values
      .where((b) => b.envelope.sender.id != identity.contact.id)
      .length;

  static Future<MeshRouter> open(
    StateStore store, {
    DateTime Function()? clock,
  }) async {
    final data = await store.load();
    final identity = data == null
        ? await NodeIdentity.create('Moi')
        : await NodeIdentity.restore(data['identity'] as Map<String, dynamic>);
    final router = MeshRouter._(store, identity, clock ?? DateTime.now);
    if (data != null) {
      if (data['version'] != 2) {
        throw const FormatException('Version du coffre inconnue.');
      }
      for (final item in data['contacts'] as List) {
        final c = await Contact.fromJson(item as Map<String, dynamic>);
        router.contacts[c.id] = c;
      }
      router.messages.addAll(
        (data['messages'] as List).map(
          (e) => MailMessage.fromJson(e as Map<String, dynamic>),
        ),
      );
      router.seen.addAll(
        (data['seen'] as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, v as int),
        ),
      );
      for (final item in data['bundles'] as List) {
        final j = item as Map<String, dynamic>;
        final wire = base64Decode(j['wire'] as String);
        // Expired entries are discarded; corruption is not silently replaced.
        if (ByteData.sublistView(wire).getUint32(26) <= router.seconds) {
          continue;
        }
        final envelope = await Envelope.decode(wire, now: router.clock());
        final entry = StoredEnvelope(
          envelope,
          j['hops'] as int,
          receiptFor: j['receiptFor'] as String?,
        );
        entry.copiedTo.addAll((j['copies'] as List).cast<String>());
        entry.radioAttempts = j['radioAttempts'] as int;
        entry.lastRadio = j['lastRadio'] as int;
        router.bundles[envelope.id] = entry;
      }
      router.relayEnabled = data['relay'] == true;
      router.loraEnabled = data['lora'] == true;
      router.lifetimeHours = (data['lifetimeHours'] as int?) ?? 24;
      // Cap a restored future deadline in case the user corrected the clock.
      router._nextRadio = ((data['nextRadio'] as int?) ?? 0).clamp(
        0,
        router.seconds + 60,
      );
    }
    router._expire();
    await router._persist();
    return router;
  }

  Future<void> _persist() async {
    if (_storageFailed) {
      throw StateError('Coffre indisponible. Redémarrez l’application.');
    }
    try {
      await store.save({
        'version': 2,
        'identity': identity.toJson(),
        'contacts': contacts.values.map((e) => e.toJson()).toList(),
        'messages': messages.map((e) => e.toJson()).toList(),
        'bundles': bundles.values.map((e) => e.toJson()).toList(),
        'seen': seen,
        'relay': relayEnabled,
        'lora': loraEnabled,
        'lifetimeHours': lifetimeHours,
        'nextRadio': _nextRadio,
      });
    } catch (_) {
      // No ACK or subsequent send may claim durability after a failed commit.
      _storageFailed = true;
      rethrow;
    }
  }

  Future<void> _serial(Future<void> Function() task) {
    if (_disposed) return Future.value();
    final result = _work.then((_) async {
      if (_storageFailed) {
        throw StateError(
          'Écriture du coffre impossible. Redémarrez l’application.',
        );
      }
      if (!_disposed) await task();
    });
    _work = result.catchError((Object e) {
      error = 'Opération interrompue : $e';
      if (!_disposed) notifyListeners();
    });
    return result;
  }

  void _background(Future<void> work) =>
      unawaited(work.catchError((Object _) {}));

  Future<void> addContact(Contact contact) => _serial(() async {
    if (contact.id == identity.contact.id) {
      throw StateError('Cette carte est la vôtre.');
    }
    if (contacts.length >= 128 && !contacts.containsKey(contact.id)) {
      throw StateError('128 contacts maximum.');
    }
    contacts[contact.id] = contact;
    await _persist();
    notifyListeners();
  });

  Future<void> configure({bool? relay, bool? lora, int? hours, String? name}) =>
      _serial(() async {
        if (name != null) {
          if (name.trim().isEmpty || utf8.encode(name).length > 64) {
            throw const FormatException('Nom trop long ou vide.');
          }
          identity.contact.name = name.trim();
        }
        if (hours != null && ![1, 24, 168].contains(hours)) {
          throw const FormatException('Durée invalide.');
        }
        relayEnabled = relay ?? relayEnabled;
        loraEnabled = lora ?? loraEnabled;
        lifetimeHours = hours ?? lifetimeHours;
        if (!relayEnabled) {
          bundles.removeWhere(
            (_, e) => e.envelope.sender.id != identity.contact.id,
          );
        }
        await _persist();
        notifyListeners();
      });

  Future<void> block(String contactId, bool blocked) => _serial(() async {
    contacts[contactId]?.blocked = blocked;
    if (blocked) {
      bundles.removeWhere(
        (_, b) =>
            b.envelope.sender.id == contactId || b.envelope.to == contactId,
      );
      for (final m in messages.where(
        (m) =>
            m.mine &&
            m.contactId == contactId &&
            m.state != MessageState.delivered,
      )) {
        m.state = MessageState.expired;
      }
    }
    await _persist();
    notifyListeners();
  });

  Future<void> clearHistory() => _serial(() async {
    final removed = messages
        .where(
          (m) =>
              !m.mine ||
              m.state == MessageState.delivered ||
              m.state == MessageState.expired,
        )
        .map((m) => m.id)
        .toSet();
    messages.removeWhere(
      (m) =>
          !m.mine ||
          m.state == MessageState.delivered ||
          m.state == MessageState.expired,
    );
    // Explicit cleanup also frees receipts tied to removed incoming messages.
    // Otherwise 128 received messages could fill the queue for seven days.
    bundles.removeWhere(
      (_, b) => b.receiptFor != null && removed.contains(b.receiptFor),
    );
    await _persist();
    notifyListeners();
  });

  Future<void> cancel(String id) => _serial(() async {
    bundles.remove(id);
    for (final m in messages.where(
      (m) => m.id == id && m.mine && m.state != MessageState.delivered,
    )) {
      m.state = MessageState.expired;
    }
    await _persist();
    notifyListeners();
  });

  Future<void> sendText(String contactId, String input) => _serial(() async {
    final contact = contacts[contactId];
    final bytes = Uint8List.fromList(utf8.encode(input.trim()));
    if (contact == null || contact.blocked) {
      throw StateError('Contact absent ou bloqué.');
    }
    if (bytes.isEmpty || bytes.length > (loraEnabled ? 160 : 1024)) {
      throw FormatException(
        loraEnabled
            ? '160 octets maximum avec LoRa activé.'
            : '1 024 octets maximum.',
      );
    }
    _expire();
    if (bundles.length >= 128 ||
        messages.length >= 1000 ||
        seen.length >= 4096) {
      throw StateError('Stockage plein. Effacez les messages terminés.');
    }
    final env = await Envelope.seal(
      identity,
      contact,
      bytes,
      now: clock(),
      lifetime: Duration(hours: lifetimeHours),
    );
    bundles[env.id] = StoredEnvelope(env, 0);
    seen[env.id] = env.expires;
    messages.add(
      MailMessage(
        env.id,
        contact.id,
        utf8.decode(bytes),
        true,
        env.created,
        env.expires,
      ),
    );
    await _persist();
    notifyListeners();
    await _advertise([env.id]);
  });

  void attach(MeshLink link) {
    _link = link;
    _arrivals = link.arrivals.listen((event) {
      if (event.bytes.isEmpty || ![2, 3, 4, 5].contains(event.bytes[0])) return;
      if (_queued >= 48 || !_allowRate(event.peer.id)) return;
      _queued++;
      _background(
        _serial(() async {
          try {
            await _receive(event.peer, event.bytes);
          } on FormatException {
            /* Drop malformed, expired or unauthenticated traffic. */
          } finally {
            _queued--;
          }
        }),
      );
    });
    _changes = link.changes.listen((_) => _background(tick()));
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _background(tick()),
    );
    _background(tick());
  }

  bool _allowRate(String peer) {
    if (_rates.length > 32) _rates.clear();
    final window = seconds ~/ 60;
    final old = _rates[peer];
    final count = old?.$1 == window ? old!.$2 + 1 : 1;
    _rates[peer] = (window, count);
    return count <= 180;
  }

  bool _canForward(StoredEnvelope b) =>
      b.hops < b.envelope.maxHops &&
      (relayEnabled || b.envelope.sender.id == identity.contact.id) &&
      b.copiedTo.length <
          (b.envelope.sender.id == identity.contact.id ? 32 : 8);

  Uint8List _ids(int type, Iterable<String> ids) =>
      Uint8List.fromList([type, ...ids.expand(unhex)]);

  Future<void> _send(MeshPeer peer, Uint8List packet) async {
    try {
      await _link?.send(peer.id, packet);
    } catch (_) {
      /* Keep durable mail for the next encounter. */
    }
  }

  Future<void> _advertise(List<String> ids) async {
    for (final peer in _link?.peers ?? <MeshPeer>[]) {
      if (peer.bearer != Bearer.bluetooth) continue;
      final eligible = ids
          .where((id) => bundles[id] != null && _canForward(bundles[id]!))
          .take(32)
          .toList();
      if (eligible.isNotEmpty) await _send(peer, _ids(2, eligible));
    }
  }

  Future<void> _receive(MeshPeer peer, Uint8List packet) async {
    if (packet.isEmpty || packet.length > Envelope.maxLength + 2) return;
    final type = packet[0];
    if (type == 2 || type == 3 || type == 5) {
      if (peer.bearer != Bearer.bluetooth ||
          (packet.length - 1) % 16 != 0 ||
          packet.length > 513) {
        return;
      }
      final ids = [
        for (var i = 1; i < packet.length; i += 16)
          hex(packet.sublist(i, i + 16)),
      ];
      if (type == 2) {
        if (bundles.length >= 128 || seen.length >= 4096) return;
        final wanted = ids
            .where((id) => !seen.containsKey(id) && !bundles.containsKey(id))
            .take(8)
            .toList();
        if (wanted.isNotEmpty) await _send(peer, _ids(3, wanted));
      } else if (type == 3) {
        for (final id in ids.take(8)) {
          final b = bundles[id];
          if (b == null || !_canForward(b)) continue;
          final offered = _offered.putIfAbsent(peer.id, () => <String>{});
          if (offered.length >= 128) offered.clear();
          offered.add(id);
          await _send(
            peer,
            Uint8List.fromList([4, b.hops + 1, ...b.envelope.bytes]),
          );
        }
      } else {
        for (final id in ids) {
          final b = bundles[id];
          if (b == null || _offered[peer.id]?.remove(id) != true) continue;
          b.copiedTo.add(peer.id);
          for (final m in messages.where(
            (m) => m.id == id && m.state == MessageState.waiting,
          )) {
            m.state = MessageState.relayed;
          }
        }
        await _persist();
        notifyListeners();
      }
      return;
    }
    if (type != 4 || packet.length < 237) return;
    final env = await Envelope.decode(
      Uint8List.fromList(packet.sublist(2)),
      now: clock(),
    );
    // Attachment manifests have their own direct-only protocol and storage.
    if (env.kind >= 3) return;
    if (packet[1] < 1 ||
        packet[1] > env.maxHops ||
        contacts[env.sender.id]?.blocked == true) {
      return;
    }
    _expire();
    if (seen.containsKey(env.id)) {
      if (peer.bearer == Bearer.bluetooth &&
          (bundles.containsKey(env.id) ||
              messages.any((m) => m.id == env.id && !m.mine))) {
        await _send(peer, _ids(5, [env.id]));
      }
      return;
    }
    if (seen.length >= 4096) return;
    if (env.to == identity.contact.id) {
      final contact = contacts[env.sender.id];
      if (contact == null || contact.blocked) {
        return; // Only explicitly verified contacts can deliver mail.
      }
      final plain = await env.open(identity);
      if (env.kind == 1) {
        if (messages.length >= 1000 ||
            bundles.length >= 128 ||
            seen.length > 4094) {
          return;
        }
        final text = utf8.decode(plain);
        final receipt = await Envelope.seal(
          identity,
          contact,
          unhex(env.id),
          kind: 2,
          now: clock(),
          lifetime: const Duration(days: 7),
        );
        messages.add(
          MailMessage(
            env.id,
            contact.id,
            text,
            false,
            env.created,
            env.expires,
            state: MessageState.delivered,
          ),
        );
        bundles[receipt.id] = StoredEnvelope(receipt, 0, receiptFor: env.id);
        seen[receipt.id] = receipt.expires;
        seen[env.id] = env.expires;
        await _persist();
        notifyListeners();
        if (peer.bearer == Bearer.bluetooth) {
          await _send(peer, _ids(5, [env.id]));
        }
        await _advertise([receipt.id]);
      } else {
        final original = hex(plain);
        final matching = messages.where(
          (m) => m.mine && m.id == original && m.contactId == contact.id,
        );
        if (matching.isEmpty) return;
        for (final message in matching) {
          message.state = MessageState.delivered;
        }
        bundles.remove(original);
        seen[env.id] = env.expires;
        await _persist();
        notifyListeners();
        if (peer.bearer == Bearer.bluetooth) {
          await _send(peer, _ids(5, [env.id]));
        }
      }
    } else if (relayEnabled &&
        bundles.length < 128 &&
        relayCount < 96 &&
        packet[1] < env.maxHops) {
      bundles[env.id] = StoredEnvelope(env, packet[1]);
      seen[env.id] = env.expires;
      await _persist();
      notifyListeners();
      if (peer.bearer == Bearer.bluetooth) await _send(peer, _ids(5, [env.id]));
      await _advertise([env.id]);
    }
  }

  void _expire() {
    bundles.removeWhere((_, b) => b.envelope.expired(clock()));
    seen.removeWhere((_, expires) => expires <= seconds);
    for (final m in messages) {
      if (m.mine && m.state != MessageState.delivered && m.expires <= seconds) {
        m.state = MessageState.expired;
      }
    }
  }

  Future<void> tick() => _serial(() async {
    _expire();
    await _persist();
    final active = _link?.peers ?? <MeshPeer>[];
    _offered.removeWhere((id, _) => !active.any((p) => p.id == id));
    final ids = bundles.keys.toList();
    if (ids.isNotEmpty) {
      _inventoryOffset %= ids.length;
      final batch = List.generate(
        ids.length.clamp(0, 32),
        (i) => ids[(_inventoryOffset + i) % ids.length],
      );
      _inventoryOffset += batch.length;
      await _advertise(batch);
    }
    if (loraEnabled && seconds >= _nextRadio) {
      for (final peer in active.where((p) => p.bearer == Bearer.lora)) {
        for (final b in bundles.values) {
          if (!_canForward(b) ||
              b.envelope.bytes.length > 600 ||
              b.radioAttempts >= 3 ||
              b.lastRadio != 0 && seconds - b.lastRadio < 300) {
            continue;
          }
          // Persist attempt before emission so process death cannot reset airtime budgets.
          b.radioAttempts++;
          b.lastRadio = seconds;
          _nextRadio = seconds + 60;
          await _persist();
          try {
            await _link!.send(
              peer.id,
              Uint8List.fromList([4, b.hops + 1, ...b.envelope.bytes]),
            );
            for (final m in messages.where(
              (m) => m.id == b.envelope.id && m.state != MessageState.delivered,
            )) {
              m.state = MessageState.radio;
            }
            await _persist();
          } catch (_) {
            error = 'Envoi LoRa interrompu ; l’enveloppe reste en attente.';
          }
          break; // At most one envelope per radio every tick.
        }
      }
    }
    notifyListeners();
  });

  Future<void> shutdown() async {
    _timer?.cancel();
    await _arrivals?.cancel();
    await _changes?.cancel();
    await _work;
    await _persist();
    _link = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_arrivals?.cancel());
    unawaited(_changes?.cancel());
    super.dispose();
  }
}
