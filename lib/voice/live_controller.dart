import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/invitation.dart';
import '../mesh/envelope.dart';
import '../mesh/mesh_link.dart';
import '../mesh/router.dart';
import 'live_audio.dart';
import 'live_crypto.dart';

enum LiveState { outgoing, incoming, connecting, active }

final class LiveSession {
  LiveSession(
    this.offer,
    this.crypto,
    this.contactId,
    this.state,
    this.started,
  );
  final Envelope offer;
  final LiveCrypto crypto;
  final String contactId;
  LiveState state;
  final DateTime started;
  DateTime lastHeard = DateTime.now(),
      lastSent = DateTime.fromMillisecondsSinceEpoch(0);
  int turn = 0, owner = 0;
  bool grantConfirmed = true;
  int get me => crypto.caller ? 1 : 2;
}

/// One direct half-duplex call. The caller arbitrates the floor; a fresh signed
/// invite and recipient consent are required before any speaker or mic is used.
final class LiveController extends ChangeNotifier {
  LiveController(this.router, this.link, this.audio) {
    _input = link.arrivals.listen(_arrival);
    _changes = link.changes.listen((_) {
      final s = session;
      if (s != null && !nearby(s.contactId)) {
        unawaited(end('Bluetooth déconnecté. Relancez le direct.'));
      }
    });
    router.addListener(_contactChanged);
    _timer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _enqueue(_tick),
    );
  }
  final MeshRouter router;
  final MeshLink link;
  final LiveAudio audio;
  LiveSession? session;
  String? error;
  bool held = false, microphone = false;
  int dropped = 0, transmitted = 0;
  bool _disposed = false, _sendingAudio = false;
  int _queued = 0, _generation = 0;
  Future<void> _work = Future.value(), _audioWork = Future.value();
  StreamSubscription<MeshArrival>? _input;
  StreamSubscription<void>? _changes;
  Timer? _timer;
  DateTime? _talkStarted;
  final Map<String, DateTime> _seen = {};
  final Map<String, (int, int)> _offers = {};
  bool get busy => session != null;

  bool nearby(String id) =>
      router.contacts[id]?.blocked == false &&
      link.peers.any((p) => p.bearer == Bearer.bluetooth && p.id == 'ble:$id');
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _contactChanged() {
    final s = session;
    if (s != null && router.contacts[s.contactId]?.blocked != false) {
      unawaited(end('Contact bloqué.'));
    }
  }

  void _enqueue(Future<void> Function() task) {
    if (_disposed || _queued >= 16) return;
    _queued++;
    final next = _work.then((_) async {
      if (!_disposed) await task();
    });
    _work = next
        .catchError((Object e) {
          error = '$e';
          _notify();
        })
        .whenComplete(() => _queued--);
  }

  Future<void> _audioTask(Future<void> Function() action) {
    final next = _audioWork.then((_) => action());
    _audioWork = next.catchError((Object e) {
      error = 'Audio indisponible : $e';
      _notify();
    });
    return next;
  }

  Future<bool> enableMicrophone() => audio.permission(request: true);

  Future<void> call(String contactId) async {
    if (busy || !nearby(contactId)) {
      throw StateError(
        'Le contact doit être connecté directement en Bluetooth.',
      );
    }
    final generation = ++_generation;
    final key = secureBytes(32);
    final offer = await Envelope.seal(
      router.identity,
      router.contacts[contactId]!,
      Uint8List.fromList(
        utf8.encode(
          jsonEncode({'v': 1, 'codec': liveCodec, 'key': base64Encode(key)}),
        ),
      ),
      kind: 4,
      lifetime: const Duration(seconds: 60),
      now: router.clock(),
    );
    if (_disposed || generation != _generation || busy) return;
    final s = session = LiveSession(
      offer,
      LiveCrypto(offer.id, key, true),
      contactId,
      LiveState.outgoing,
      DateTime.now(),
    );
    error = null;
    dropped = 0;
    transmitted = 0;
    _notify();
    await _offer(s);
  }

  Future<void> accept() async {
    final s = session;
    if (s == null || s.state != LiveState.incoming) return;
    s.state = LiveState.connecting;
    _notify();
    try {
      await _audioTask(audio.prepare);
      if (session != s) return;
      await _control(s, 1);
    } catch (e) {
      await end('Impossible d’ouvrir le haut-parleur : $e');
    }
  }

  Future<void> end([String? reason]) async {
    ++_generation;
    final s = session;
    session = null;
    held = false;
    microphone = false;
    _talkStarted = null;
    if (reason != null) error = reason;
    _notify();
    final closing = _audioTask(audio.close).catchError((Object _) {});
    if (s != null) {
      await _control(s, 4).catchError((Object _) {});
    }
    await closing;
  }

  Future<void> press() async {
    final s = session;
    if (s == null || s.state != LiveState.active || s.owner != 0 || held) {
      return;
    }
    held = true;
    _talkStarted = DateTime.now();
    _notify();
    if (!await audio.permission()) {
      held = false;
      _notify();
      throw StateError('Appuyez sur Activer le micro puis réessayez.');
    }
    if (!held || session != s) return;
    if (s.crypto.caller) {
      await _grant(s, 1);
    } else {
      await _control(s, 5);
    }
  }

  Future<void> release() async {
    held = false;
    microphone = false;
    _talkStarted = null;
    _notify();
    final stop = _audioTask(audio.stopCapture).catchError((Object _) {});
    final s = session;
    if (s != null && s.state == LiveState.active) {
      if (s.crypto.caller && s.owner == 1) {
        await _grant(s, 0);
      } else if (!s.crypto.caller) {
        await _control(s, 8);
      }
    }
    await stop;
  }

  Future<void> _send(
    LiveSession s,
    Uint8List packet, {
    bool finalSignal = false,
  }) async {
    if (!nearby(s.contactId) &&
        !(finalSignal &&
            link.peers.any(
              (p) =>
                  p.bearer == Bearer.bluetooth && p.id == 'ble:${s.contactId}',
            ))) {
      return;
    }
    await link
        .send('ble:${s.contactId}', packet)
        .timeout(const Duration(seconds: 3));
    s.lastSent = DateTime.now();
  }

  Future<void> _offer(LiveSession s) =>
      _send(s, Uint8List.fromList([11, ...s.offer.bytes]));
  Future<void> _control(LiveSession s, int op) async {
    if (s.crypto.nonce == null && op != 4) return;
    await _send(
      s,
      await s.crypto.control(op, turn: s.turn, owner: s.owner),
      finalSignal: op == 4,
    );
  }

  Future<void> _grant(LiveSession s, int owner) async {
    if (session != s) return;
    s.turn++;
    s.owner = owner;
    s.grantConfirmed = false;
    _notify();
    await _control(s, 6);
  }

  Future<void> _capture(LiveSession s) async {
    if (!held || session != s || s.owner != s.me || microphone) return;
    microphone = true;
    _notify();
    await _audioTask(() async {
      if (!held || session != s || s.owner != s.me) return;
      try {
        await audio.capture(
          (packet) {
            if (held && session == s && s.owner == s.me) _frame(s, packet);
          },
          () {
            unawaited(release());
          },
        );
        if (!held || session != s) await audio.stopCapture();
      } catch (e) {
        held = false;
        microphone = false;
        error = 'Microphone indisponible : $e';
        _notify();
      }
    });
    if (!held && session == s) await release();
  }

  void _frame(LiveSession s, Uint8List opus) {
    if (_sendingAudio) {
      dropped++;
      return;
    }
    _sendingAudio = true;
    final turn = s.turn;
    unawaited(() async {
      try {
        final packet = await s.crypto.audio(opus, turn);
        if (session == s && held && s.turn == turn) {
          await _send(s, packet);
          transmitted++;
        }
      } catch (_) {
        dropped++;
      } finally {
        _sendingAudio = false;
      }
    }());
  }

  void _arrival(MeshArrival arrival) {
    final b = arrival.bytes;
    if (_disposed ||
        arrival.peer.bearer != Bearer.bluetooth ||
        b.isEmpty ||
        ![11, 12, 13].contains(b[0])) {
      return;
    }
    if (b[0] == 11) {
      if (b.length < 236 || b.length > Envelope.maxLength + 1) return;
      final minute = DateTime.now().millisecondsSinceEpoch ~/ 60000;
      final previous = _offers[arrival.peer.id];
      final count = previous?.$1 == minute ? previous!.$2 + 1 : 1;
      if (_offers.length > 32) _offers.clear();
      _offers[arrival.peer.id] = (minute, count);
      if (count > 16) return;
      _enqueue(() async {
        try {
          await _incoming(arrival);
        } catch (_) {
          /* Invalid untrusted invitation. */
        }
      });
      return;
    }
    final s = session;
    if (b[0] == 12) {
      if (b.length != 75) return;
      // An offer may still be undergoing signature verification. Preserve
      // ordering for a cancellation immediately following that offer.
      _enqueue(() async {
        final current = session;
        if (current != null && arrival.peer.id == 'ble:${current.contactId}') {
          await _receiveControl(current, b);
        }
      });
      return;
    }
    if (s == null ||
        arrival.peer.id != 'ble:${s.contactId}' ||
        b.length > 141) {
      return;
    }
    if (b[0] == 13 && _queued >= 4) {
      return; // Fresh live sound wins over a backlog.
    }
    final arrived = DateTime.now();
    _enqueue(() async {
      if (session != s) return;
      if (b[0] == 13) {
        if (s.state != LiveState.active ||
            s.owner == 0 ||
            s.owner == s.me ||
            DateTime.now().difference(arrived).inMilliseconds > 300) {
          return;
        }
        final opus = await s.crypto.openAudio(b, s.turn);
        if (opus != null && session == s && s.state == LiveState.active) {
          s.lastHeard = DateTime.now();
          try {
            await audio.play(opus, s.turn);
          } catch (_) {
            await end('Format audio reçu non pris en charge.');
          }
        }
      } else {
        await _receiveControl(s, b);
      }
    });
  }

  Future<void> _incoming(MeshArrival arrival) async {
    final env = await Envelope.decode(
      Uint8List.sublistView(arrival.bytes, 1),
      now: router.clock(),
    );
    if (env.kind != 4 ||
        env.to != router.identity.contact.id ||
        !nearby(env.sender.id) ||
        arrival.peer.id != 'ble:${env.sender.id}' ||
        env.expires - env.created != 60) {
      return;
    }
    final existing = session;
    if (existing?.offer.id == env.id) {
      if (existing!.state == LiveState.connecting) await _control(existing, 1);
      return;
    }
    if (busy || _seen.containsKey(env.id)) return;
    final j = jsonDecode(
      utf8.decode(await env.open(router.identity)),
    ) as Map<String, dynamic>;
    if (j['v'] != 1 || j['codec'] != liveCodec) return;
    final key = base64Decode(j['key'] as String);
    final crypto = LiveCrypto(env.id, key, false)..nonce = secureBytes(16);
    _seen.removeWhere(
      (_, date) => DateTime.now().difference(date).inMinutes > 2,
    );
    if (_seen.length >= 128) return;
    _seen[env.id] = DateTime.now();
    session = LiveSession(
      env,
      crypto,
      env.sender.id,
      LiveState.incoming,
      DateTime.now(),
    );
    error = null;
    dropped = 0;
    transmitted = 0;
    _notify();
  }

  Future<void> _receiveControl(LiveSession s, Uint8List bytes) async {
    final c = await s.crypto.openControl(bytes);
    if (c == null || session != s) return;
    s.lastHeard = DateTime.now();
    switch (c.operation) {
      case 1: // Accept: receiver nonce and key possession proven.
        if (!s.crypto.caller ||
            s.state != LiveState.outgoing && s.state != LiveState.connecting) {
          return;
        }
        s.state = LiveState.connecting;
        try {
          await _audioTask(audio.prepare);
        } catch (e) {
          await end('Audio indisponible : $e');
          return;
        }
        if (session == s) await _control(s, 2);
      case 2:
        if (s.crypto.caller || s.state == LiveState.incoming) return;
        s.state = LiveState.active;
        await _control(s, 3);
      case 3:
        if (s.crypto.caller && s.state == LiveState.connecting) {
          s.state = LiveState.active;
        }
      case 4:
        await end('Direct terminé ou invitation refusée.');
      case 5:
        if (s.state == LiveState.active && s.crypto.caller && s.owner == 0) {
          await _grant(s, 2);
        }
      case 6:
        if (s.crypto.caller || s.state != LiveState.active || c.turn < s.turn) {
          return;
        }
        s.turn = c.turn;
        s.owner = c.owner;
        await _control(s, 7);
        if (s.owner == 2 && held) {
          await _capture(s);
        } else if (s.owner == 2) {
          await _control(s, 8);
        } else if (microphone) {
          await release();
        }
      case 7:
        if (s.crypto.caller && c.turn == s.turn && c.owner == s.owner) {
          s.grantConfirmed = true;
          if (s.owner == 1 && held) await _capture(s);
        }
      case 8:
        if (s.crypto.caller && s.owner == 2 && c.turn == s.turn) {
          await _grant(s, 0);
        }
      case 9:
        await _control(s, 10);
      case 10:
        break;
    }
    _notify();
  }

  Future<void> _tick() async {
    final s = session;
    if (s == null) return;
    final now = DateTime.now();
    if (!nearby(s.contactId)) {
      await end('Bluetooth déconnecté.');
      return;
    }
    if (now.difference(s.started).inMinutes >= 15 ||
        s.state != LiveState.active &&
            now.difference(s.started).inSeconds > 45 ||
        s.state == LiveState.active &&
            now.difference(s.lastHeard).inSeconds > 10) {
      await end(
        'Direct expiré ou contact silencieux. Relancez une invitation.',
      );
      return;
    }
    if (_talkStarted != null && now.difference(_talkStarted!).inSeconds >= 30) {
      await release();
      error = '30 secondes maximum par prise de parole.';
    }
    final idle = now.difference(s.lastSent).inMilliseconds;
    if (s.state == LiveState.outgoing && idle > 4000) {
      await _offer(s);
    } else if (s.state == LiveState.connecting && idle > 1000) {
      await _control(s, s.crypto.caller ? 2 : 1);
    } else if (s.state == LiveState.active) {
      if (s.crypto.caller && !s.grantConfirmed && idle > 500) {
        await _control(s, 6);
      } else if (!s.crypto.caller && held && s.owner == 0 && idle > 500) {
        await _control(s, 5);
      } else if (!s.crypto.caller && !held && s.owner == 2 && idle > 500) {
        await _control(s, 8);
      }
      // Heartbeats must also go back to a continuously speaking peer.
      else if (idle > 2000) {
        await _control(s, 9);
      }
    }
    _notify();
  }

  Future<void> shutdown() async {
    _timer?.cancel();
    router.removeListener(_contactChanged);
    await _input?.cancel();
    await _changes?.cancel();
    await end();
    await _work;
    await _audioWork;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    router.removeListener(_contactChanged);
    unawaited(_input?.cancel());
    unawaited(_changes?.cancel());
    unawaited(end());
    super.dispose();
  }
}
