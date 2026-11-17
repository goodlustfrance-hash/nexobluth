import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../files/attachment.dart';
import '../files/attachment_manager.dart';
import '../core/invitation.dart';
import '../mesh/identity.dart';

Future<Directory> voiceCache() async =>
    Directory('${(await getTemporaryDirectory()).path}/nexobluth_voice');
Future<void> cleanVoiceCache() async {
  final root = await voiceCache();
  if (!await root.exists()) return;
  await for (final item in root.list(followLinks: false)) {
    if (item is Directory &&
        RegExp(r'^play_[a-f0-9]{32}$')
            .hasMatch(item.uri.pathSegments.where((s) => s.isNotEmpty).last)) {
      await for (final child in item.list(followLinks: false)) {
        if (child is File &&
            RegExp(r'^[a-f0-9]{32}\.[a-z0-9]+$')
                .hasMatch(child.uri.pathSegments.last)) {
          await child.delete();
        }
      }
      if (await item.list().isEmpty) await item.delete();
    }
    if (item is File &&
        RegExp(r'^[a-f0-9]{32}\.[a-z0-9]+$')
            .hasMatch(item.uri.pathSegments.last)) {
      await item.delete();
    }
  }
}

/// Only local files, no URL, proxy, autoplay or background playback.
final class AudioPlayback extends ChangeNotifier {
  static final instance = AudioPlayback();
  AudioPlayer? _player;
  File? _file;
  StreamSubscription<PlayerState>? _state;
  StreamSubscription<Duration>? _position;
  int _generation = 0;
  String? id, error;
  Duration position = Duration.zero, duration = Duration.zero;
  bool loading = false;
  bool get playing => _player?.playing == true;

  Future<void> toggle(AttachmentManager manager, Attachment attachment) async {
    if (id == attachment.id && loading) return;
    if (id == attachment.id && _player != null && !loading) {
      if (playing) {
        await _player!.pause();
      } else {
        unawaited(_player!.play().catchError((Object _) {}));
      }
      notifyListeners();
      return;
    }
    final generation = ++_generation;
    await _stopCurrent();
    if (generation != _generation) return;
    id = attachment.id;
    loading = true;
    error = null;
    notifyListeners();
    File? decoded;
    try {
      final cache = await voiceCache();
      decoded = await manager.export(
        attachment.id,
        Directory('${cache.path}/play_${hex(secureBytes(16))}'),
      );
      // Restore playback routing after a previous microphone/talkie session.
      await (await AudioSession.instance).configure(
        const AudioSessionConfiguration.music(),
      );
      if (_generation != generation) {
        await _erase(decoded);
        return;
      }
      _file = decoded;
      final player = _player = AudioPlayer(useProxyForRequestHeaders: false);
      _state = player.playerStateStream.listen((s) {
        if (_player != player) return;
        notifyListeners();
        if (s.processingState == ProcessingState.completed) unawaited(stop());
      });
      _position = player.positionStream.listen((p) {
        if (_player != player) return;
        position = p;
        notifyListeners();
      });
      duration = await player.setFilePath(decoded.path) ?? Duration.zero;
      if (_generation != generation) return;
      loading = false;
      notifyListeners();
      unawaited(
        player.play().catchError((Object e) {
          if (_generation != generation) return;
          error = '$e';
          unawaited(stop());
        }),
      );
    } catch (e) {
      if (_generation == generation) {
        error = 'Lecture impossible : $e';
        await stop();
        rethrow;
      }
      if (decoded != null) await _erase(decoded);
    }
  }

  Future<void> stop() async {
    ++_generation;
    await _stopCurrent();
  }

  Future<void> _erase(File file) async {
    if (await file.exists()) await file.delete();
    if (await file.parent.exists() && await file.parent.list().isEmpty) {
      await file.parent.delete();
    }
  }

  Future<void> _stopCurrent() async {
    final player = _player, file = _file;
    final state = _state, positionStream = _position;
    _state = null;
    _position = null;
    _player = null;
    _file = null;
    id = null;
    loading = false;
    position = Duration.zero;
    duration = Duration.zero;
    await state?.cancel();
    await positionStream?.cancel();
    await player?.dispose();
    if (file != null) await _erase(file);
    notifyListeners();
  }
}
