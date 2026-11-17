import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/mesh/identity.dart';
import 'package:nexobluth/mesh/router.dart';
import 'package:nexobluth/ui/mesh_home.dart';
import 'package:nexobluth/ui/nexo_app.dart';

import 'mesh_helpers.dart';

void main() {
  testWidgets(
    'Mesh home, network and settings remain usable on small screens',
    (tester) async {
      late MeshRouter router;
      await tester.runAsync(() async {
        router = await MeshRouter.open(MemoryStore());
      });
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(NexoApp(home: MeshHome(router: router)));
      await tester.pumpAndSettle();
      expect(find.text('Démarrer le réseau'), findsOneWidget);
      expect(find.textContaining('0 en attente'), findsOneWidget);
      await tester.tap(find.text('Réseau'));
      await tester.pumpAndSettle();
      expect(find.text('Chaque rencontre compte.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Autoriser les envois LoRa'),
        200,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Réglages'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Aider en devenant relais'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Aider en devenant relais'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'Chat displays durable pending message without claiming delivery',
    (tester) async {
      late MeshRouter router;
      late Contact friend;
      await tester.runAsync(() async {
        router = await MeshRouter.open(MemoryStore());
        friend = (await NodeIdentity.create('Amina')).contact;
        await router.addContact(friend);
        await router.sendText(friend.id, 'À la prochaine rencontre 🌿');
      });
      addTearDown(router.dispose);
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        NexoApp(
          home: MeshConversation(router: router, contact: friend),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('À la prochaine rencontre 🌿'), findsOneWidget);
      expect(find.textContaining('En attente d’un passage'), findsOneWidget);
      expect(find.textContaining('Reçu par le destinataire'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
