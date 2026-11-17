// Run explicitly: flutter test tool/preview_test.dart --update-goldens
import 'dart:io';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/ui/nexo_app.dart';
import 'package:nexobluth/ui/mesh_home.dart';
import 'package:nexobluth/mesh/router.dart';
import 'package:nexobluth/mesh/identity.dart';
import 'package:nexobluth/mesh/envelope.dart';
import 'package:nexobluth/files/attachment.dart';
import 'package:nexobluth/files/attachment_manager.dart';
import 'package:nexobluth/files/blob_store.dart';
import 'package:nexobluth/voice/live_controller.dart';

import '../test/mesh_helpers.dart';
import '../test/voice_test.dart' show FakeLiveAudio;

void main() {
  testWidgets('Capture the real Flutter home screen', (tester) async {
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? '.tooling/flutter';
    final font = File(
      '$sdk/bin/cache/artifacts/material_fonts/roboto-regular.ttf',
    );
    late MeshRouter router;
    late Contact friend;
    late AttachmentManager files;
    late Directory directory;
    late LiveController live;
    late MemoryLink link;
    await tester.runAsync(() async {
      final loader = FontLoader('Roboto')
        ..addFont(font.readAsBytes().then(ByteData.sublistView));
      await loader.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          File(
            '$sdk/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
          ).readAsBytes().then(ByteData.sublistView),
        );
      await icons.load();
      router = await MeshRouter.open(MemoryStore());
      final other = await NodeIdentity.create('Amina');
      friend = other.contact;
      await router.addContact(friend);
      link = MemoryLink('ble:${router.identity.contact.id}');
      live = LiveController(router, link, FakeLiveAudio());
      await router.sendText(
        friend.id,
        'Je suis arrivé au refuge. À tout à l’heure !',
      );
      directory = await Directory.systemTemp.createTemp('nexo-preview-');
      files = await AttachmentManager.open(
        router,
        MemoryStore(),
        BlobStore(directory),
      );
      // Demonstration of an incoming offer, not a claim of a physical BLE transfer.
      final manifest = FileManifest(
        name: 'Photo du sentier.jpg',
        size: 185000,
        digest: Uint8List(32),
        key: Uint8List(32),
        salt: Uint8List(16),
      );
      final envelope = await Envelope.seal(
        other,
        router.identity.contact,
        Uint8List.fromList(utf8.encode(jsonEncode(manifest.toJson()))),
        kind: 3,
      );
      files.transfers[envelope.id] = Attachment(envelope, manifest, false);
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(NexoApp(home: MeshHome(router: router)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(NexoApp),
      matchesGoldenFile('../artifacts/nexobluth-v2.2-accueil.png'),
    );
    await tester.pumpWidget(
      NexoApp(
        home: MeshConversation(
          router: router,
          contact: friend,
          files: files,
          live: live,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(NexoApp),
      matchesGoldenFile('../artifacts/nexobluth-v2.2-chat.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    router.dispose();
    await tester.runAsync(() async {
      await live.shutdown();
      live.dispose();
      await link.close();
      await files.shutdown();
      files.dispose();
      await directory.delete(recursive: true);
    });
  });
}
