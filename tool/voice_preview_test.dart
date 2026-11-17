// Render the actual Flutter talkie screen with a simulated peer, without hardware.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/mesh/router.dart';
import 'package:nexobluth/ui/nexo_app.dart';
import 'package:nexobluth/ui/voice_controls.dart';
import 'package:nexobluth/voice/live_controller.dart';

import '../test/mesh_helpers.dart';
import '../test/voice_test.dart' show FakeLiveAudio;

void main() {
  testWidgets('Capture the actual talkie interface', (tester) async {
    late MeshRouter ra, rb;
    late MemoryLink la, lb;
    late LiveController a, b;
    await tester.runAsync(() async {
      final sdk = Platform.environment['FLUTTER_ROOT'] ?? '.tooling/flutter';
      for (final entry in {
        'Roboto': 'roboto-regular.ttf',
        'MaterialIcons': 'materialicons-regular.otf',
      }.entries) {
        final loader = FontLoader(entry.key)
          ..addFont(
            File('$sdk/bin/cache/artifacts/material_fonts/${entry.value}')
                .readAsBytes()
                .then(ByteData.sublistView),
          );
        await loader.load();
      }
      ra = await MeshRouter.open(MemoryStore());
      rb = await MeshRouter.open(MemoryStore());
      rb.identity.contact.name = 'Amina';
      await ra.addContact(rb.identity.contact);
      await rb.addContact(ra.identity.contact);
      la = MemoryLink('ble:${ra.identity.contact.id}');
      lb = MemoryLink('ble:${rb.identity.contact.id}');
      la.connect(lb);
      a = LiveController(ra, la, FakeLiveAudio());
      b = LiveController(rb, lb, FakeLiveAudio());
      await a.call(rb.identity.contact.id);
      await eventually(() => b.session != null);
      await b.accept();
      await eventually(() => a.session?.state == LiveState.active);
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      NexoApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('NexoBluth')),
          body: LiveVoiceSheet(controller: a),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(NexoApp),
      matchesGoldenFile('../artifacts/nexobluth-v2.2-talkie.png'),
    );
    await tester.runAsync(() async {
      await a.shutdown();
      await b.shutdown();
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      a.dispose();
      b.dispose();
      await ra.shutdown();
      await rb.shutdown();
      ra.dispose();
      rb.dispose();
      await la.close();
      await lb.close();
    });
  });
}
