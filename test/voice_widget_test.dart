import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/mesh/identity.dart';
import 'package:nexobluth/mesh/router.dart';
import 'package:nexobluth/ui/nexo_app.dart';
import 'package:nexobluth/ui/voice_controls.dart';
import 'package:nexobluth/voice/live_controller.dart';

import 'mesh_helpers.dart';
import 'voice_test.dart' show FakeLiveAudio;

void main() {
  testWidgets(
    'talkie invitation, acceptance and press/release on a small phone',
    (tester) async {
      late MeshRouter ra, rb;
      late MemoryLink la, lb;
      late LiveController a, b;
      final aa = FakeLiveAudio(), ab = FakeLiveAudio();
      await tester.runAsync(() async {
        ra = await MeshRouter.open(MemoryStore());
        rb = await MeshRouter.open(MemoryStore());
        await ra.addContact(await Contact.parse(rb.identity.contact.code));
        await rb.addContact(await Contact.parse(ra.identity.contact.code));
        la = MemoryLink('ble:${ra.identity.contact.id}');
        lb = MemoryLink('ble:${rb.identity.contact.id}');
        la.connect(lb);
        a = LiveController(ra, la, aa);
        b = LiveController(rb, lb, ab);
        await a.call(rb.identity.contact.id);
        await eventually(() => b.session != null);
      });
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        NexoApp(
          home: Scaffold(body: LiveVoiceSheet(controller: b)),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pumpAndSettle();
      expect(find.text('Accepter le direct'), findsOneWidget);
      expect(ab.recording, isFalse);
      await tester.runAsync(() async {
        await tester.tap(find.text('Accepter le direct'));
        await eventually(() => a.session?.state == LiveState.active);
      });
      await tester.pumpAndSettle();
      expect(find.text('Maintenir pour parler'), findsOneWidget);
      late TestGesture gesture;
      await tester.runAsync(() async {
        gesture = await tester.startGesture(
          tester.getCenter(find.text('Maintenir pour parler')),
        );
        await eventually(() => ab.recording);
      });
      await tester.pump();
      await tester.runAsync(() async {
        await gesture.up();
        await eventually(() => !ab.recording && a.session!.owner == 0);
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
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
    },
  );
}
