import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twake_chat/modules/brancardage/brancardage_api.dart';
import 'package:twake_chat/modules/brancardage/create_transport_request.dart';

void main() {
  for (final type in [
    TransportRequestType.specimen,
    TransportRequestType.equipment,
  ]) {
    testWidgets('Identité patient facultative : ${type.label}', (tester) async {
      final api = BrancardageApi('fictitious-test-token');
      await tester.pumpWidget(
        MaterialApp(
          home: CreateTransportRequest(api: api, requestType: type),
        ),
      );
      final option = find.widgetWithText(
        SwitchListTile,
        'Ajouter les informations patient',
      );
      final lastName = find.widgetWithText(TextFormField, 'Nom de naissance *');
      final mode = find.text('Mode de transport *');
      expect(tester.widget<SwitchListTile>(option).value, isFalse);
      expect(lastName, findsNothing);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(lastName, findsOneWidget);
      expect(mode, findsNothing);
      await tester.enterText(lastName, 'FICTIF');
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(lastName, findsNothing);

      final origin = find.widgetWithText(TextField, 'Lieu de départ *');
      final destination = find.widgetWithText(TextField, 'Destination *');
      await tester.ensureVisible(origin);
      await tester.enterText(origin, 'Départ fictif');
      await tester.ensureVisible(destination);
      await tester.enterText(destination, 'Destination fictive');
      await tester.tap(find.text('Nouvelle demande'));
      await tester.pumpAndSettle();
      final verify = find.text('Vérifier avant de valider');
      await tester.ensureVisible(verify);
      await tester.tap(verify);
      await tester.pumpAndSettle();
      expect(find.text('Vérifier la demande'), findsOneWidget);
      expect(find.textContaining('FICTIF'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      api.close();
    });
  }

  testWidgets(
    'Les prélèvements conservent les destinations restantes dans leur ordre',
    (tester) async {
      final api = BrancardageApi('fictitious-test-token');
      await tester.pumpWidget(
        MaterialApp(
          home: CreateTransportRequest(
            api: api,
            requestType: TransportRequestType.specimen,
          ),
        ),
      );

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> enter(String label, String value) async {
        final input = find.widgetWithText(TextField, label);
        await tester.ensureVisible(input);
        await tester.enterText(input, value);
        await tester.pumpAndSettle();
      }

      await enter('Lieu de départ *', 'Retrait fictif');
      await enter('Destination *', 'Laboratoire fictif');
      final add = find.text('Ajouter une destination');
      await tap(add);
      await enter('Destination 2 *', 'Destination à retirer');
      await tap(add);
      await enter('Destination 3 *', 'Réception fictive');
      await tap(find.byTooltip('Retirer la destination 2'));
      expect(find.widgetWithText(TextField, 'Destination 3 *'), findsNothing);
      await tap(find.text('Vérifier avant de valider'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Nouvelle demande'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Quitter la demande ?'), findsOneWidget);
      await tap(find.text('Continuer la saisie'));
      await tap(find.text('Vérifier avant de valider'));
      final recap = find.textContaining('Destination 2 : Réception fictive');
      expect(recap, findsOneWidget);
      expect(find.textContaining('Destination à retirer'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      api.close();
    },
  );

  testWidgets(
    'La chambre proposée peut être sélectionnée avec les sémantiques actives',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final api = BrancardageApi('fictitious-test-token');
      await tester.pumpWidget(
        MaterialApp(home: CreateTransportRequest(api: api)),
      );
      final origin = find.widgetWithText(TextField, 'Lieu de départ *');
      await tester.ensureVisible(origin);
      await tester.tap(origin);
      await tester.pumpAndSettle();
      await tester.enterText(origin, 'Demo service A');
      await tester.pumpAndSettle();
      final chamber = find.text('Demo service A · Demo room').hitTestable();
      expect(chamber, findsOneWidget);
      await tester.tap(chamber);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(origin).controller!.text,
        contains('Demo room'),
      );
      expect(chamber, findsNothing);
      await tester.pumpWidget(const SizedBox());
      api.close();
      semantics.dispose();
    },
  );

  testWidgets('Les champs obligatoires hors écran bloquent le récapitulatif', (
    tester,
  ) async {
    final api = BrancardageApi('fictitious-test-token');
    await tester.pumpWidget(
      MaterialApp(home: CreateTransportRequest(api: api)),
    );
    final verify = find.text('Vérifier avant de valider');
    await tester.ensureVisible(verify);
    await tester.tap(verify);
    await tester.pumpAndSettle();
    expect(find.text('Vérifier la demande'), findsNothing);
    expect(find.text('Champ obligatoire'), findsWidgets);
    expect(find.text('Choix obligatoire'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    api.close();
  });
  testWidgets('Le rendez-vous conserve sa saisie lorsqu’il est masqué', (
    tester,
  ) async {
    final api = BrancardageApi('fictitious-test-token');
    await tester.pumpWidget(
      MaterialApp(home: CreateTransportRequest(api: api)),
    );
    final timing = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Délai *',
    );
    await tester.ensureVisible(timing);
    await tester.tap(timing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rendez-vous programmé').last);
    await tester.pumpAndSettle();
    final date = find.widgetWithText(
      TextFormField,
      'Date du rendez-vous * — AAAA-MM-JJ',
    );
    await tester.ensureVisible(date);
    await tester.enterText(date, '2026-10-13');
    await tester.ensureVisible(timing);
    await tester.tap(timing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transport immédiat').last);
    await tester.pumpAndSettle();
    expect(date, findsNothing);
    await tester.tap(timing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rendez-vous programmé').last);
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(date).controller!.text, '2026-10-13');
    await tester.pumpWidget(const SizedBox());
    api.close();
  });
}
