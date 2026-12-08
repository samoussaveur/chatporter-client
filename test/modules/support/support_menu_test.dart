import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twake_chat/modules/support/support_menu.dart';
import 'package:twake_chat/modules/brancardage/brancardage_api.dart';
import 'package:twake_chat/modules/brancardage/create_transport_request.dart';

void main() {
  testWidgets('ouvre un signalement prérempli et conserve la saisie', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: _RequestScreen()));
    await tester.enterText(
      find.byKey(const ValueKey('original-draft')),
      'Saisie en cours',
    );
    await tester.tap(find.byTooltip('Aide et signalement'));
    await tester.pumpAndSettle();
    expect(find.text('Suivre mes tickets'), findsOneWidget);
    expect(find.text('Aide Twake'), findsNothing);
    await tester.tap(find.text('Signaler un dysfonctionnement'));
    await tester.pumpAndSettle();
    expect(find.text('Nouveau ticket'), findsOneWidget);
    expect(find.text('Signalement d’un dysfonctionnement'), findsOneWidget);
    expect(find.text('Brancardage'), findsOneWidget);
    Navigator.of(tester.element(find.text('Nouveau ticket'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Saisie en cours'), findsOneWidget);
    expect(find.text('Envoyer la demande'), findsOneWidget);
  });
  testWidgets('conserve le départ et la destination dans le vrai formulaire', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = BrancardageApi('fictif');
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: CreateTransportRequest(
          api: api,
          requestType: TransportRequestType.equipment,
        ),
      ),
    );
    final origin = find.widgetWithText(TextField, 'Lieu de départ *');
    final destination = find.widgetWithText(TextField, 'Destination *');
    await tester.ensureVisible(origin);
    await tester.enterText(origin, 'Origine fictive');
    await tester.ensureVisible(destination);
    await tester.enterText(destination, 'Destination fictive');
    await tester.tap(find.byTooltip('Aide et signalement'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demander de l’aide'));
    await tester.pumpAndSettle();
    expect(find.text('Demande d’aide'), findsOneWidget);
    Navigator.of(tester.element(find.text('Nouveau ticket'))).pop();
    await tester.pumpAndSettle();
    await tester.ensureVisible(destination);
    expect(find.text('Destination fictive'), findsOneWidget);
    await tester.ensureVisible(origin);
    expect(find.text('Origine fictive'), findsOneWidget);
    final review = find.text('Vérifier avant de valider');
    await tester.ensureVisible(review);
    expect(review.hitTestable(), findsOneWidget);
  });
  testWidgets('ouvre l’aide dans un dialogue intégré sur ordinateur', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: _RequestScreen()));
    await tester.tap(find.byTooltip('Aide et signalement'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demander de l’aide'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Demande d’aide'), findsOneWidget);
    Navigator.of(tester.element(find.text('Nouveau ticket'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Envoyer la demande'), findsOneWidget);
  });
}

class _RequestScreen extends StatelessWidget {
  const _RequestScreen();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: const [SupportMenu(token: 'fictif', area: 'transport')],
    ),
    body: Column(
      children: [
        const TextField(key: ValueKey('original-draft')),
        FilledButton(onPressed: () {}, child: const Text('Envoyer la demande')),
      ],
    ),
  );
}
