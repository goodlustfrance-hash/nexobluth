import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../ble/chat_link.dart';
import '../core/invitation.dart';
import '../core/framing.dart';
import '../core/session_crypto.dart';

enum Delivery { sending, delivered, unconfirmed }

final class ChatMessage {
  ChatMessage({
    required this.id,
    required this.text,
    required this.mine,
    required this.time,
    this.delivery = Delivery.delivered,
  });
  final String id;
  final String text;
  final bool mine;
  final DateTime time;
  Delivery delivery;
}

/// Three-message mutual PSK authentication, then AES-GCM chat and encrypted ACKs.
final class ChatSession extends ChangeNotifier {
  ChatSession({
    required this.link,
    required Invitation invitation,
    required this.host,
    this.ackTimeout = const Duration(seconds: 8),
    this.handshakeTimeout = const Duration(seconds: 20),
    this.heartbeatInterval = const Duration(seconds: 15),
  }) : _crypto = SessionCrypto(invitation) {
    _subscription = link.packets.listen(
      _enqueue,
      onError: (Object _) {
        fail('Connexion interrompue.');
      },
    );
    _handshakeTimer = Timer(handshakeTimeout, () {
      fail(
        'Authentification expirée. Vérifiez l’invitation et reconnectez-vous.',
      );
    });
  }

  final ChatLink link;
  final bool host;
  final Duration ackTimeout;
  final Duration handshakeTimeout;
  final Duration heartbeatInterval;
  final SessionCrypto _crypto;
  final List<ChatMessage> _messages = [];
  final Set<String> _seen = {};
  final Map<String, Completer<bool>> _acks = {};
  late final StreamSubscription<Uint8List> _subscription;
  Timer? _handshakeTimer;
  Timer? _heartbeat;
  Uint8List? _clientNonce;
  Uint8List? _hostNonce;
  Future<void> _receiveQueue = Future.value();
  Future<void> _sendQueue = Future.value();
  int _queued = 0;
  String _stage = 'new';
  bool _closed = false;
  bool _disposed = false;
  bool ready = false;
  bool sending = false;
  String? error;
  DateTime _lastRx = DateTime.now();

  List<ChatMessage> get messages => List.unmodifiable(_messages);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    if (host || _closed || _stage != 'new') return;
    _clientNonce = secureBytes(32);
    _stage = 'hello';
    try {
      await link.send(Uint8List.fromList([1, ..._clientNonce!]));
    } catch (_) {
      fail('Impossible de démarrer la connexion sécurisée.');
    }
  }

  void _enqueue(Uint8List packet) {
    if (_closed) return;
    if (++_queued > 32) {
      fail('Trop de données reçues. Recréez une conversation.');
      return;
    }
    _receiveQueue = _receiveQueue.then((_) async {
      try {
        if (!_closed) await _receive(packet);
      } catch (_) {
        fail('Authentification invalide ou message altéré. Reconnectez-vous.');
      } finally {
        _queued--;
      }
    });
  }

  Future<void> _receive(Uint8List packet) async {
    if (packet.isEmpty) throw const FormatException();
    if (host && _stage == 'new' && packet[0] == 1 && packet.length == 33) {
      _clientNonce = Uint8List.fromList(packet.sublist(1));
      _hostNonce = secureBytes(32);
      _stage = 'challenge';
      final proof = await _crypto.proof('host', _clientNonce!, _hostNonce!);
      await link.send(Uint8List.fromList([2, ..._hostNonce!, ...proof]));
      return;
    }
    if (!host && _stage == 'hello' && packet[0] == 2 && packet.length == 65) {
      _hostNonce = Uint8List.fromList(packet.sublist(1, 33));
      if (!await _crypto.verify(
        'host',
        _clientNonce!,
        _hostNonce!,
        packet.sublist(33),
      )) {
        throw const FormatException();
      }
      await _crypto.derive(_clientNonce!, _hostNonce!, host: false);
      _stage = 'finish';
      final proof = await _crypto.proof('client', _clientNonce!, _hostNonce!);
      await link.send(Uint8List.fromList([3, ...proof]));
      return;
    }
    if (host &&
        _stage == 'challenge' &&
        packet[0] == 3 &&
        packet.length == 33) {
      if (!await _crypto.verify(
        'client',
        _clientNonce!,
        _hostNonce!,
        packet.sublist(1),
      )) {
        throw const FormatException();
      }
      await _crypto.derive(_clientNonce!, _hostNonce!, host: true);
      _stage = 'confirm';
      await _sendEncrypted({'type': 'ready'});
      return;
    }
    final message = await _crypto.decrypt(packet);
    if (_closed) return;
    _lastRx = DateTime.now();
    final type = message['type'];
    if (!host && _stage == 'finish' && type == 'ready') {
      await _sendEncrypted({'type': 'ready-ack'});
      _markReady();
      return;
    }
    if (host && _stage == 'confirm' && type == 'ready-ack') {
      _markReady();
      return;
    }
    if (!ready) throw const FormatException();
    switch (type) {
      case 'text':
        final id = message['id'];
        final text = message['text'];
        if (id is! String ||
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(id) ||
            text is! String ||
            text.trim().isEmpty ||
            utf8.encode(text).length > 2048) {
          throw const FormatException();
        }
        if (!_seen.contains(id)) {
          if (_messages.length >= 500) {
            fail(
              'Limite de 500 messages atteinte. Ouvrez une nouvelle conversation.',
            );
            return;
          }
          _seen.add(id);
          _messages.add(
            ChatMessage(id: id, text: text, mine: false, time: DateTime.now()),
          );
          _notify();
        }
        await _sendEncrypted({'type': 'ack', 'id': id});
      case 'ack':
        final pending = _acks[message['id']];
        if (pending != null && !pending.isCompleted) pending.complete(true);
      case 'ping':
        await _sendEncrypted({'type': 'pong'});
      case 'pong':
        break;
      default:
        throw const FormatException();
    }
  }

  void _markReady() {
    if (_closed) return;
    _stage = 'ready';
    ready = true;
    _handshakeTimer?.cancel();
    _lastRx = DateTime.now();
    _heartbeat = Timer.periodic(heartbeatInterval, (_) {
      if (DateTime.now().difference(_lastRx) > heartbeatInterval * 4) {
        fail(
          'Le téléphone ne répond plus. Rapprochez-vous et reconnectez-vous.',
        );
        return;
      }
      unawaited(
        _sendEncrypted({'type': 'ping'}).catchError((Object _) {
          fail('Connexion Bluetooth perdue.');
        }),
      );
    });
    _notify();
  }

  Future<void> _sendEncrypted(Map<String, Object?> message) {
    final operation = _sendQueue.then((_) async {
      if (_closed) throw StateError('Session fermée.');
      final packet = await _crypto.encrypt(message);
      if (_closed) throw StateError('Session fermée.');
      await link.send(packet);
    });
    _sendQueue = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> sendText(String input) async {
    final text = input.trim();
    if (!ready || sending || text.isEmpty) return;
    if (utf8.encode(text).length > 2048) {
      throw const FormatException(
        'Le message dépasse 2 048 octets. Raccourcissez-le.',
      );
    }
    if (_messages.length >= 500) {
      throw StateError(
        'Limite de 500 messages. Ouvrez une nouvelle conversation.',
      );
    }
    final id = secureBytes(16)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    if (utf8
            .encode(jsonEncode({'type': 'text', 'id': id, 'text': text}))
            .length >
        Framing.maxPacketSize - 21) {
      throw const FormatException(
        'Trop de caractères de contrôle dans ce message.',
      );
    }
    final message = ChatMessage(
      id: id,
      text: text,
      mine: true,
      time: DateTime.now(),
      delivery: Delivery.sending,
    );
    _messages.add(message);
    final ack = Completer<bool>();
    _acks[id] = ack;
    sending = true;
    _notify();
    try {
      for (var attempt = 0; attempt < 3 && !_closed; attempt++) {
        // Fresh nonce/counter on each retry; same message ID avoids duplicate display.
        await _sendEncrypted({'type': 'text', 'id': id, 'text': text});
        if (await ack.future.timeout(ackTimeout, onTimeout: () => false)) {
          message.delivery = Delivery.delivered;
          break;
        }
      }
    } catch (_) {
      fail('L’envoi a été interrompu. La réception n’est pas confirmée.');
    } finally {
      if (message.delivery == Delivery.sending) {
        message.delivery = Delivery.unconfirmed;
      }
      _acks.remove(id);
      sending = false;
      _notify();
    }
  }

  void fail(String reason) {
    if (_closed) return;
    error = reason;
    _closed = true;
    ready = false;
    _handshakeTimer?.cancel();
    _heartbeat?.cancel();
    for (final ack in _acks.values) {
      if (!ack.isCompleted) ack.complete(false);
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    fail('Session terminée.');
    _handshakeTimer?.cancel();
    _heartbeat?.cancel();
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
