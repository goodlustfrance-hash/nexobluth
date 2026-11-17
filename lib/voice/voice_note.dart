import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../core/invitation.dart';
import '../mesh/identity.dart';

abstract interface class NoteRecorder {
  Stream<void> get interruptions;
  Future<bool> permission({bool request = false});
  Future<void> start(String path);
  Future<void> stop();
  Future<void> dispose();
}

final class NativeNoteRecorder implements NoteRecorder {
  final AudioRecorder _recorder = AudioRecorder();
  bool _ongoing = false;
  @override
  Stream<void> get interruptions => _recorder
      .onStateChanged()
      .where((state) => _ongoing && state != RecordState.record)
      .map((_) {});
  @override
  Future<bool> permission({bool request = false}) =>
      _recorder.hasPermission(request: request);
  @override
  Future<void> start(String path) async {
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 24000,
        sampleRate: 16000,
        numChannels: 1,
      ),
      path: path,
    );
    _ongoing = true;
  }

  @override
  Future<void> stop() async {
    _ongoing = false;
    await _recorder.stop();
  }

  @override
  Future<void> dispose() => _recorder.dispose();
}

enum NoteState { idle, starting, recording, sending }

/// Release-to-send with race-safe cancellation while native startup is pending.
final class VoiceNote extends ChangeNotifier {
  VoiceNote(
    this.recorder,
    this.directory,
    this.send, {
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now {
    _interruptions = recorder.interruptions.listen((_) {
      unawaited(cancel());
    });
  }
  StreamSubscription<void>? _interruptions;
  final NoteRecorder recorder;
  final Directory directory;
  final Future<void> Function(File file) send;
  final DateTime Function() clock;
  NoteState state = NoteState.idle;
  String? error;
  int sent = 0;
  bool held = false, _disposed = false, _cancelled = false;
  DateTime? _started;
  File? _file;
  Timer? _timer;
  Future<void> _work = Future.value();
  Duration get elapsed =>
      _started == null ? Duration.zero : clock().difference(_started!);
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _serial(Future<void> Function() action) {
    final next = _work.then((_) => action());
    _work = next.catchError((Object e) {
      error = '$e';
      _notify();
    });
    return next;
  }

  Future<bool> enableMicrophone() => recorder.permission(request: true);
  Future<void> press() async {
    if (_disposed || state != NoteState.idle || held) return;
    held = true;
    _cancelled = false;
    state = NoteState.starting;
    error = null;
    _notify();
    await _serial(() async {
      try {
        if (!await recorder.permission()) {
          throw StateError('Autorisez le microphone avant d’enregistrer.');
        }
        if (!held || _disposed || _cancelled) {
          state = NoteState.idle;
          return;
        }
        await directory.create(recursive: true);
        _file = File('${directory.path}/${hex(secureBytes(16))}.m4a');
        await recorder.start(_file!.path);
        _started = clock();
        if (!held || _disposed || _cancelled) {
          await _finish(false);
          return;
        }
        state = NoteState.recording;
        _notify();
        _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
          _notify();
          if (elapsed.inSeconds >= 60) unawaited(release());
        });
      } catch (e) {
        error = '$e';
        await _finish(false);
      } finally {
        _notify();
      }
    });
  }

  Future<void> release() {
    if (!held) return Future.value();
    held = false;
    return _serial(() => _finish(!_cancelled && !_disposed));
  }

  Future<void> cancel() {
    held = false;
    _cancelled = true;
    return _serial(() => _finish(false));
  }

  Future<void> _finish(bool deliver) async {
    _timer?.cancel();
    _timer = null;
    final file = _file;
    final duration = elapsed;
    try {
      await recorder.stop();
      if (deliver &&
          file != null &&
          duration.inMilliseconds >= 500 &&
          await file.exists() &&
          await file.length() > 0) {
        state = NoteState.sending;
        _notify();
        await send(file);
        sent++;
      } else if (deliver && duration.inMilliseconds < 500) {
        error =
            'Maintenez au moins une demi-seconde pour enregistrer un vocal.';
      }
    } catch (e) {
      error = '$e';
    } finally {
      if (file != null && await file.exists()) await file.delete();
      _file = null;
      _started = null;
      held = false;
      state = NoteState.idle;
      _notify();
    }
  }

  Future<void> shutdown() async {
    _disposed = true;
    _timer?.cancel();
    await _interruptions?.cancel();
    await cancel();
    await recorder.dispose();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
