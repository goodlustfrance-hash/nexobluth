import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/core/invitation.dart';
import 'package:nexobluth/mesh/identity.dart';
import 'package:nexobluth/mesh/router.dart';
import 'package:nexobluth/voice/live_audio.dart';
import 'package:nexobluth/voice/live_controller.dart';
import 'package:nexobluth/voice/live_crypto.dart';
import 'package:nexobluth/voice/voice_note.dart';
import 'package:opus_codec_dart/opus_codec_dart.dart' as opus;

import 'mesh_helpers.dart';

class FakeLiveAudio implements LiveAudio {
  bool allowed = true, recording = false, prepared = false;
  int captures = 0, closed = 0;
  void Function(Uint8List)? frame;
  void Function()? interrupt;
  Completer<void>? startGate;
  final heard = <Uint8List>[];
  @override
  Future<bool> permission({bool request = false}) async => allowed;
  @override
  Future<void> prepare() async {
    prepared = true;
  }

  @override
  Future<void> capture(
    void Function(Uint8List) frame,
    void Function() interrupted,
  ) async {
    captures++;
    await startGate?.future;
    recording = true;
    this.frame = frame;
    interrupt = interrupted;
  }

  @override
  Future<void> stopCapture() async {
    recording = false;
  }

  @override
  Future<void> play(Uint8List packet, int turn) async {
    heard.add(packet);
  }

  @override
  Future<void> close() async {
    closed++;
    recording = false;
    prepared = false;
  }
}

class FakeNoteRecorder implements NoteRecorder {
  final interrupted = StreamController<void>.broadcast();
  @override
  Stream<void> get interruptions => interrupted.stream;
  bool allowed = true, recording = false;
  int starts = 0;
  Completer<void>? gate;
  @override
  Future<bool> permission({bool request = false}) async => allowed;
  @override
  Future<void> start(String path) async {
    starts++;
    await gate?.future;
    recording = true;
    await File(path).writeAsBytes([1, 2, 3, 4]);
  }

  @override
  Future<void> stop() async {
    recording = false;
  }

  @override
  Future<void> dispose() async {
    recording = false;
    await interrupted.close();
  }
}

void main() {
  group('Live wire protocol', () {
    late MeshRouter ra, rb;
    late MemoryLink la, lb;
    late FakeLiveAudio aa, ab;
    late LiveController a, b;
    setUp(() async {
      ra = await MeshRouter.open(MemoryStore());
      rb = await MeshRouter.open(MemoryStore());
      await ra.addContact(await Contact.parse(rb.identity.contact.code));
      await rb.addContact(await Contact.parse(ra.identity.contact.code));
      la = MemoryLink('ble:${ra.identity.contact.id}');
      lb = MemoryLink('ble:${rb.identity.contact.id}');
      la.connect(lb);
      aa = FakeLiveAudio();
      ab = FakeLiveAudio();
      a = LiveController(ra, la, aa);
      b = LiveController(rb, lb, ab);
    });
    tearDown(() async {
      await a.shutdown();
      await b.shutdown();
      a.dispose();
      b.dispose();
      await ra.shutdown();
      await rb.shutdown();
      ra.dispose();
      rb.dispose();
      await la.close();
      await lb.close();
    });
    Future<void> connect() async {
      await a.call(rb.identity.contact.id);
      await eventually(() => b.session?.state == LiveState.incoming);
      await b.accept();
      await eventually(
        () =>
            a.session?.state == LiveState.active &&
            b.session?.state == LiveState.active,
      );
    }

    test('consent before playback; both parties can talk and audio stays encrypted', () async {
      await a.call(rb.identity.contact.id);
      await eventually(() => b.session?.state == LiveState.incoming);
      expect(ab.prepared, isFalse);
      expect(aa.recording, isFalse);
      await a.press();
      expect(aa.captures, 0);
      await b.accept();
      await eventually(() => a.session?.state == LiveState.active);
      await a.press();
      await eventually(() => aa.recording);
      expect(ab.recording, isFalse);
      final voice = Uint8List.fromList(List.generate(70, (i) => i + 30));
      aa.frame!(voice);
      await eventually(() => ab.heard.isNotEmpty);
      expect(ab.heard.single, voice);
      final packet = la.sent.firstWhere((p) => p[0] == 13);
      expect(packet.sublist(25, 25 + voice.length), isNot(voice));
      await a.release();
      await eventually(() => b.session!.owner == 0 && !aa.recording);
      await b.press();
      await eventually(() => ab.recording);
      ab.frame!(Uint8List.fromList([3, 7, 10]));
      await eventually(() => aa.heard.isNotEmpty);
      await b.release();
      await eventually(() => a.session!.owner == 0 && !ab.recording);
      await b.end();
      await eventually(() => a.session == null);
    });
    test('simultaneous press never opens both microphones', () async {
      await connect();
      await Future.wait([a.press(), b.press()]);
      await eventually(() => aa.recording || ab.recording);
      expect(aa.recording && ab.recording, isFalse);
      await a.release();
      await b.release();
      await eventually(() => a.session!.owner == 0 && b.session!.owner == 0);
    });
    test('release during native startup cannot leave mic open or transmit later frames', () async {
      await connect();
      aa.startGate = Completer<void>();
      await a.press();
      await eventually(() => aa.captures == 1);
      final stopping = a.release();
      aa.startGate!.complete();
      await stopping;
      await eventually(() => !aa.recording && b.session!.owner == 0);
      aa.frame?.call(Uint8List.fromList([1, 2, 3]));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(ab.heard, isEmpty);
      expect(a.held, isFalse);
    });
    test(
      'lost/forged/replayed frames and wrong turn do not reach speaker',
      () async {
        await connect();
        await a.press();
        await eventually(() => aa.recording);
        aa.frame!(Uint8List.fromList([10, 20, 30]));
        await eventually(() => ab.heard.length == 1);
        final packet = la.sent.firstWhere((p) => p[0] == 13);
        await la.send(lb.id, packet); // replay
        final forged = Uint8List.fromList(packet)..[17] ^= 1;
        await la.send(lb.id, forged);
        await a.release();
        await eventually(() => b.session!.owner == 0);
        await la.send(lb.id, packet);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(ab.heard.length, 1);
      },
    );
    test('disconnection and contact blocking close mic; offers do not restart automatically', () async {
      await connect();
      await a.press();
      await eventually(() => aa.recording);
      final offer = la.sent.firstWhere((p) => p[0] == 11);
      la.disconnect(lb);
      await eventually(
        () => a.session == null && b.session == null && !aa.recording,
      );
      la.connect(lb);
      await la.send(lb.id, offer);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(b.session, isNull);
      await connect();
      await rb.block(ra.identity.contact.id, true);
      await eventually(() => b.session == null && a.session == null);
    });
    test(
      'permission refusal and declined invite never start capture',
      () async {
        await a.call(rb.identity.contact.id);
        await eventually(() => b.session != null);
        await b.end();
        await eventually(() => a.session == null);
        expect(aa.captures + ab.captures, 0);
        await connect();
        aa.allowed = false;
        await expectLater(a.press(), throwsStateError);
        expect(aa.captures, 0);
        expect(a.held, isFalse);
      },
    );
    test('caller can cancel immediately before recipient accepts', () async {
      await a.call(rb.identity.contact.id);
      await a.end();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(a.session, isNull);
      expect(b.session, isNull);
      expect(aa.captures + ab.captures, 0);
    });
    test('silent remote timeout terminates a session', () async {
      await connect();
      a.session!.lastHeard = DateTime.now().subtract(
        const Duration(seconds: 11),
      );
      await eventually(() => a.session == null && b.session == null);
      expect(aa.recording || ab.recording, isFalse);
    });
  });

  test('control direction, session nonce, counter, audio turn and AEAD bind the call', () async {
    final id = hex(secureBytes(16)), key = secureBytes(32);
    final a = LiveCrypto(id, key, true),
        b = LiveCrypto(id, key, false)..nonce = secureBytes(16);
    final accept = await b.control(1);
    expect(await a.openControl(accept), isNotNull);
    expect(await a.openControl(accept), isNull);
    expect(await b.openControl(accept), isNull); // reflection
    final data = await a.audio(Uint8List.fromList([1, 2, 3]), 5);
    expect(await b.openAudio(data, 4), isNull);
    final tampered = Uint8List.fromList(data)..[27] ^= 1;
    expect(await b.openAudio(tampered, 5), isNull);
    expect(await b.openAudio(data, 5), [1, 2, 3]);
    expect(await b.openAudio(data, 5), isNull);
    final stale = LiveCrypto(id, key, false)..nonce = secureBytes(16);
    expect(await stale.openAudio(data, 5), isNull);
  });

  group('Voice note capture', () {
    late Directory directory;
    late FakeNoteRecorder recorder;
    late VoiceNote note;
    late DateTime now;
    var sends = 0;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('nexo-note-');
      recorder = FakeNoteRecorder();
      now = DateTime.now();
      sends = 0;
      note = VoiceNote(recorder, directory, (file) async {
        expect(await file.readAsBytes(), [1, 2, 3, 4]);
        sends++;
      }, clock: () => now);
    });
    tearDown(() async {
      await note.shutdown();
      note.dispose();
      await directory.delete(recursive: true);
    });
    test('release queues one note then erases temporary cleartext', () async {
      await note.press();
      now = now.add(const Duration(seconds: 2));
      await note.release();
      await note.release();
      expect(sends, 1);
      expect(recorder.recording, isFalse);
      expect(await directory.list().length, 0);
    });
    test('cancel while native start is pending does not deliver or leave mic active', () async {
      recorder.gate = Completer<void>();
      final starting = note.press();
      await eventually(() => recorder.starts == 1);
      final stopping = note.cancel();
      recorder.gate!.complete();
      await starting;
      await stopping;
      expect(sends, 0);
      expect(recorder.recording, isFalse);
      expect(await directory.list().length, 0);
    });
    test('permission refusal and very short taps do not send notes', () async {
      recorder.allowed = false;
      await note.press();
      await note.release();
      expect(recorder.starts, 0);
      recorder.allowed = true;
      await note.press();
      now = now.add(const Duration(milliseconds: 100));
      await note.release();
      expect(sends, 0);
      expect(await directory.list().length, 0);
    });
    test('an OS audio interruption cancels and erases the recording', () async {
      await note.press();
      recorder.interrupted.add(null);
      await eventually(
        () => !recorder.recording && note.state == NoteState.idle,
      );
      expect(sends, 0);
      expect(await directory.list().length, 0);
    });
    test('shutdown during capture cancels and erases the recording', () async {
      await note.press();
      now = now.add(const Duration(seconds: 2));
      await note.cancel();
      expect(sends, 0);
      expect(recorder.recording, isFalse);
      expect(await directory.list().length, 0);
    });
  });

  test(
    'bundled native Opus encodes bounded 40 ms frames and decodes real PCM',
    () {
      if (!Platform.isWindows) return;
      opus.initOpus(
        DynamicLibrary.open(
          '.tooling/pub-cache/hosted/pub.dev/opus_codec_windows-3.0.5/assets/libopus_x64.dll.blob',
        ),
      );
      final encoder = opus.SimpleOpusEncoder(
        sampleRate: 16000,
        channels: 1,
        application: opus.Application.voip,
      );
      final decoder = opus.SimpleOpusDecoder(sampleRate: 16000, channels: 1);
      try {
        final pcm = Int16List.fromList(
          List.generate(
            liveSamples,
            (i) => (sin(i * 2 * pi * 440 / 16000) * 12000).round(),
          ),
        );
        final packet = encoder.encode(input: pcm, maxOutputSizeBytes: 100);
        expect(packet.length, inInclusiveRange(1, 100));
        final decoded = decoder.decode(input: packet);
        expect(decoded.length, liveSamples);
        expect(decoded.any((sample) => sample.abs() > 100), isTrue);
      } finally {
        encoder.destroy();
        decoder.destroy();
      }
    },
  );
}
