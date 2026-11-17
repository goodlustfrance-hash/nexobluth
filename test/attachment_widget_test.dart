import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/files/attachment.dart';
import 'package:nexobluth/files/attachment_manager.dart';
import 'package:nexobluth/files/blob_store.dart';
import 'package:nexobluth/mesh/identity.dart';
import 'package:nexobluth/mesh/router.dart';
import 'package:nexobluth/ui/mesh_home.dart';
import 'package:nexobluth/ui/nexo_app.dart';

import 'mesh_helpers.dart';

void main() {
  testWidgets(
    'small-screen file consent and receipt UI is usable alongside text input',
    (tester) async {
      late Directory root;
      late MeshRouter sender, receiver;
      late AttachmentManager outgoing, incoming;
      late MemoryLink left, right;
      late Attachment file;
      await tester.runAsync(() async {
        root = await Directory.systemTemp.createTemp('nexo-files-ui-');
        sender = await MeshRouter.open(MemoryStore());
        receiver = await MeshRouter.open(MemoryStore());
        await sender.addContact(
          await Contact.parse(receiver.identity.contact.code),
        );
        await receiver.addContact(
          await Contact.parse(sender.identity.contact.code),
        );
        outgoing = await AttachmentManager.open(
          sender,
          MemoryStore(),
          BlobStore(Directory('${root.path}/a')),
        );
        incoming = await AttachmentManager.open(
          receiver,
          MemoryStore(),
          BlobStore(Directory('${root.path}/b')),
        );
        left = MemoryLink('ble:${sender.identity.contact.id}');
        right = MemoryLink('ble:${receiver.identity.contact.id}');
        outgoing.attach(left);
        incoming.attach(right);
        left.connect(right);
        file = await outgoing.sendFile(
          receiver.identity.contact.id,
          'Photo de famille.jpg',
          64,
          Stream.value(Uint8List(64)),
        );
        await eventually(() => incoming.transfers.isNotEmpty);
      });
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        NexoApp(
          home: MeshConversation(
            router: receiver,
            contact: receiver.contacts[sender.identity.contact.id]!,
            files: incoming,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recevoir'), findsOneWidget);
      expect(find.text('Refuser'), findsOneWidget);
      expect(
        find.byTooltip('Joindre une photo, un document ou une vidéo'),
        findsOneWidget,
      );
      expect(find.text('Ouvrir'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        await tester.tap(find.text('Recevoir'));
        await eventually(() => file.received);
      });
      await tester.pumpAndSettle();
      expect(find.text('Reçu · intégrité vérifiée'), findsOneWidget);
      expect(find.text('Ouvrir'), findsOneWidget);
      expect(find.text('Enregistrer'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await outgoing.shutdown();
        await incoming.shutdown();
        outgoing.dispose();
        incoming.dispose();
        await sender.shutdown();
        await receiver.shutdown();
        sender.dispose();
        receiver.dispose();
        await left.close();
        await right.close();
        await root.delete(recursive: true);
      });
    },
  );
}
