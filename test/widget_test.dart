import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/ui/nexo_app.dart';

void main() {
  testWidgets('Home is offline and usable on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const NexoApp());
    await tester.scrollUntilVisible(find.text('Créer une conversation'), 120);
    expect(find.text('Créer une conversation'), findsOneWidget);
    expect(find.text('J’ai une invitation'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('J’ai une invitation'));
    await tester.pumpAndSettle();
    expect(find.text('Invitation secrète'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
  });
}
