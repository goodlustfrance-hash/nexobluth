import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nexobluth/voice/live_audio.dart';
import 'package:opus_codec_dart/opus_codec_dart.dart' as opus;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS loads the real Opus codec and native PCM output', (
    tester,
  ) async {
    expect(
      Platform.isIOS,
      isTrue,
      reason: 'Run this test on an iOS simulator or iPhone.',
    );
    final audio = NativeLiveAudio();
    opus.SimpleOpusEncoder? encoder;
    opus.SimpleOpusDecoder? decoder;
    try {
      // No microphone capture and no audio playback: setup only, then a real
      // FFI codec round-trip using the production loader and frame dimensions.
      await audio.prepare();
      encoder = opus.SimpleOpusEncoder(
        sampleRate: 16000,
        channels: 1,
        application: opus.Application.voip,
      );
      decoder = opus.SimpleOpusDecoder(sampleRate: 16000, channels: 1);
      final pcm = Int16List.fromList(
        List.generate(
          640,
          (i) => (sin(2 * pi * 440 * i / 16000) * 8000).round(),
        ),
      );
      final encoded = encoder.encode(input: pcm, maxOutputSizeBytes: 100);
      expect(encoded.length, inInclusiveRange(1, 100));
      final decoded = decoder.decode(input: encoded);
      expect(decoded.length, 640);
      expect(decoded.any((sample) => sample != 0), isTrue);
    } finally {
      encoder?.destroy();
      decoder?.destroy();
      await audio.close();
    }
  });
}
