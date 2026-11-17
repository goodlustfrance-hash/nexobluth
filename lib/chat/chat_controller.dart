import 'dart:async';

import 'package:flutter/foundation.dart';

import '../ble/ble_transport.dart';
import '../core/invitation.dart';
import 'chat_session.dart';

enum ChatStage { home, hosting, scanning, connecting, chat, ended }

final class ChatController extends ChangeNotifier {
  ChatStage stage = ChatStage.home;
  Invitation? invitation;
  ChatSession? session;
  String? error;
  bool busy = false;
  bool host = false;
  final Map<String, NearbyPeer> nearby = {};
  BleTransport? _transport;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Future<void>? _closing;
  bool _disposed = false;
  int _generation = 0;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> create() => _start(Invitation.create(), isHost: true);

  Future<void> join(String code) async {
    try {
      await _start(Invitation.parse(code), isHost: false);
    } on FormatException catch (e) {
      error = e.message;
      _notify();
    }
  }

  Future<void> _start(Invitation value, {required bool isHost}) async {
    if (busy) return;
    busy = true;
    error = null;
    _notify();
    await _closeResources();
    final generation = ++_generation;
    session?.dispose();
    session = null;
    invitation = value;
    nearby.clear();
    host = isHost;
    stage = isHost ? ChatStage.hosting : ChatStage.scanning;
    final transport = _transport = BleTransport();
    _subscriptions.add(
      transport.peers.listen((peer) {
        if (generation != _generation ||
            nearby.length >= 20 && !nearby.containsKey(peer.id)) {
          return;
        }
        nearby[peer.id] = peer;
        _notify();
      }),
    );
    _subscriptions.add(
      transport.errors.listen((message) {
        if (generation == _generation) _end(message);
      }),
    );
    _subscriptions.add(
      transport.links.listen((connected) {
        if (generation != _generation) return;
        if (!connected) {
          _end('Connexion Bluetooth interrompue.');
          return;
        }
        if (session != null) return;
        stage = ChatStage.connecting;
        final current = session = ChatSession(
          link: transport,
          invitation: value,
          host: isHost,
        );
        current.addListener(() {
          if (generation != _generation) return;
          if (current.error != null) {
            _end(current.error!);
            return;
          }
          if (current.ready) stage = ChatStage.chat;
          _notify();
        });
        unawaited(current.start());
        _notify();
      }),
    );
    _notify();
    try {
      if (isHost) {
        await transport.host(value.serviceUuid);
      } else {
        await transport.scan(value.serviceUuid);
      }
    } catch (_) {
      if (generation == _generation) {
        _end(
          'Impossible de démarrer le Bluetooth. Vérifiez les permissions, le Bluetooth '
          'et, sur Android 7 à 11, la localisation système.',
        );
      }
    } finally {
      if (generation == _generation) {
        busy = false;
        _notify();
      }
    }
  }

  Future<void> connect(NearbyPeer peer) async {
    if (busy || stage != ChatStage.scanning) return;
    final generation = _generation;
    busy = true;
    stage = ChatStage.connecting;
    error = null;
    _notify();
    try {
      await _transport!.connect(peer);
    } catch (_) {
      if (generation == _generation) {
        _end(
          'Connexion impossible. Relancez la recherche à proximité du téléphone.',
        );
      }
    } finally {
      if (generation == _generation) {
        busy = false;
        _notify();
      }
    }
  }

  void _end(String reason) {
    if (stage == ChatStage.ended || _disposed) return;
    stage = ChatStage.ended;
    error = reason;
    session?.fail(reason);
    unawaited(_closeResources());
    _notify();
  }

  Future<void> send(String text) async {
    try {
      await session?.sendText(text);
    } on FormatException catch (e) {
      error = e.message;
      _notify();
    } on StateError catch (e) {
      error = e.message;
      _notify();
    }
  }

  Future<void> openSettings() async {
    try {
      await _transport?.openSettings();
    } catch (_) {
      error = 'Ouvrez Réglages > NexoBluth > Bluetooth.';
      _notify();
    }
  }

  /// Foreground-only contract: backgrounding ends the radio session explicitly.
  void suspend() {
    if (stage != ChatStage.home && stage != ChatStage.ended) {
      _end(
        'Conversation suspendue. Revenez au premier plan et reconnectez-vous.',
      );
    }
  }

  Future<void> restart() async {
    final current = invitation;
    if (current != null) await _start(current, isHost: host);
  }

  Future<void> leave() async {
    if (busy) return;
    busy = true;
    ++_generation;
    _notify();
    await _closeResources();
    session?.dispose();
    session = null;
    invitation = null;
    nearby.clear();
    stage = ChatStage.home;
    error = null;
    busy = false;
    _notify();
  }

  Future<void> _closeResources() {
    return _closing ??= _doClose().whenComplete(() => _closing = null);
  }

  Future<void> _doClose() async {
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    await _transport?.close();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    session?.dispose();
    unawaited(_closeResources());
    super.dispose();
  }
}
