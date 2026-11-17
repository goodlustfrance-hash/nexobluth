import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';
import 'package:opus_codec/opus_codec.dart' as loader;
import 'package:opus_codec_dart/opus_codec_dart.dart' as opus;
import 'package:record/record.dart' hide IosAudioCategory;

import 'live_crypto.dart';

abstract interface class LiveAudio {
  Future<bool> permission({bool request = false});
  Future<void> prepare();
  Future<void> capture(
    void Function(Uint8List) frame,
    void Function() interrupted,
  );
  Future<void> stopCapture();
  Future<void> play(Uint8List packet, int turn);
  Future<void> close();
}

/// Native mic/speaker, but Opus frames have the same format on Android and iOS.
final class NativeLiveAudio implements LiveAudio {
  AudioRecorder? _recorder;
  opus.SimpleOpusEncoder? _encoder;
  opus.SimpleOpusDecoder? _decoder;
  static Future<void>? _loaded;
  StreamSubscription<Uint8List>? _input;
  StreamSubscription<RecordState>? _state;
  bool _ready = false, _capturing = false;
  int _turn = -1, _buffered = 0;
  DateTime _bufferTime = DateTime.now();
  @override
  Future<bool> permission({bool request = false}) =>
      (_recorder ??= AudioRecorder()).hasPermission(request: request);
  @override
  Future<void> prepare() async {
    _loaded ??= () async {
      opus.initOpus(await loader.load());
    }();
    try {
      await _loaded;
    } catch (_) {
      _loaded = null;
      rethrow;
    }
    if (_ready) return;
    await FlutterPcmSound.setLogLevel(LogLevel.none);
    await FlutterPcmSound.setup(
      sampleRate: 16000,
      channelCount: 1,
      iosAudioCategory: IosAudioCategory.playAndRecord,
    );
    if (Platform.isIOS) {
      // PCM's default playAndRecord category otherwise uses the quiet earpiece.
      await (await AudioSession.instance).configure(
        const AudioSessionConfiguration(
          avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
          avAudioSessionCategoryOptions:
              AVAudioSessionCategoryOptions.defaultToSpeaker,
          avAudioSessionMode: AVAudioSessionMode.defaultMode,
        ),
      );
    }
    await FlutterPcmSound.setFeedThreshold(1280);
    FlutterPcmSound.setFeedCallback((remaining) {
      _buffered = remaining;
      _bufferTime = DateTime.now();
    });
    _ready = true;
  }

  @override
  Future<void> capture(
    void Function(Uint8List) frame,
    void Function() interrupted,
  ) async {
    if (_capturing) return;
    await prepare();
    if (!await permission()) {
      throw StateError('Autorisez le microphone avant de parler.');
    }
    _encoder?.destroy();
    _encoder = opus.SimpleOpusEncoder(
      sampleRate: 16000,
      channels: 1,
      application: opus.Application.voip,
    );
    final input = await _recorder!.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        streamBufferSize: liveSamples * 2,
      ),
    );
    _capturing = true;
    final pending = Uint8List(liveSamples * 2);
    var used = 0;
    _state = _recorder!.onStateChanged().listen((s) {
      if (_capturing && s != RecordState.record) interrupted();
    });
    _input = input.listen(
      (bytes) {
        if (!_capturing) return;
        try {
          var offset = 0;
          while (offset < bytes.length) {
            final count = (bytes.length - offset).clamp(
              0,
              pending.length - used,
            );
            pending.setRange(used, used + count, bytes, offset);
            used += count;
            offset += count;
            if (used == pending.length) {
              final samples = Int16List(liveSamples),
                  view = ByteData.sublistView(pending);
              for (var i = 0; i < liveSamples; i++) {
                samples[i] = view.getInt16(i * 2, Endian.little);
              }
              frame(_encoder!.encode(input: samples, maxOutputSizeBytes: 100));
              used = 0;
            }
          }
        } catch (_) {
          interrupted();
        }
      },
      onError: (Object _) => interrupted(),
      onDone: () {
        if (_capturing) interrupted();
      },
    );
  }

  @override
  Future<void> stopCapture() async {
    _capturing = false;
    await _input?.cancel();
    _input = null;
    await _state?.cancel();
    _state = null;
    await _recorder?.stop();
    _encoder?.destroy();
    _encoder = null;
  }

  @override
  Future<void> play(Uint8List packet, int turn) async {
    if (!_ready || _capturing) return;
    if (_turn != turn) {
      _decoder?.destroy();
      _decoder = opus.SimpleOpusDecoder(sampleRate: 16000, channels: 1);
      _turn = turn;
    }
    final samples = _decoder!.decode(input: packet);
    if (samples.length != liveSamples) {
      throw const FormatException('Durée audio incompatible.');
    }
    final remaining =
        (_buffered -
                DateTime.now().difference(_bufferTime).inMicroseconds *
                    16000 ~/
                    1000000)
            .clamp(0, 64000);
    if (remaining > liveSamples * 4) {
      return; // Never accumulate seconds of stale voice.
    }
    await FlutterPcmSound.feed(PcmArrayInt16.fromList(samples));
    _buffered = remaining + samples.length;
    _bufferTime = DateTime.now();
  }

  @override
  Future<void> close() async {
    await stopCapture();
    await _recorder?.dispose();
    _recorder = null;
    _decoder?.destroy();
    _decoder = null;
    _turn = -1;
    if (_ready) {
      _ready = false;
      FlutterPcmSound.setFeedCallback(null);
      await FlutterPcmSound.release();
    }
  }
}
