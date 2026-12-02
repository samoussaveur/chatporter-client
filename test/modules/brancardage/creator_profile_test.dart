import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart' show Profile;
import 'package:twake_chat/generated/l10n/app_localizations.dart';
import 'package:twake_chat/widgets/profile_bottom_sheet.dart';

void main() {
  testWidgets('La fiche du créateur privilégie le nom Matrix', (tester) async {
    await showCreatorProfile(
      tester,
      Profile(
        userId: '@soignant:chatporter.test',
        displayName: 'Soignant · Recette',
      ),
    );

    expect(find.text('Soignant · Recette'), findsOneWidget);
    expect(find.text('Soignant de recette'), findsNothing);
    expect(find.text('@soignant:chatporter.test'), findsOneWidget);
    expect(
      tester.getSize(find.byType(ProfileBottomSheet)).height,
      lessThan(280),
    );
  });

  testWidgets('La fiche conserve le nom connu si Matrix ne le fournit pas', (
    tester,
  ) async {
    await showCreatorProfile(tester, null);

    expect(find.text('Soignant de recette'), findsOneWidget);
    expect(find.text('@soignant:chatporter.test'), findsOneWidget);
  });
  testWidgets('La fiche compacte expose les actions fournies', (tester) async {
    var added = false;
    var sent = false;
    await showCreatorProfile(
      tester,
      null,
      readOnly: false,
      onAddContact: () => added = true,
      onSendMessage: () => sent = true,
    );
    await tester.tap(find.text('Ajouter aux contacts'));
    await tester.tap(find.text('Envoyer un message'));
    expect(added, isTrue);
    expect(sent, isTrue);
  });
}

Future<void> showCreatorProfile(
  WidgetTester tester,
  Profile? profile, {
  bool readOnly = true,
  VoidCallback? onAddContact,
  VoidCallback? onSendMessage,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale("fr"),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              builder: (_) => ProfileBottomSheet(
                userId: '@soignant:chatporter.test',
                outerContext: context,
                readOnly: readOnly,
                compact: true,
                onAddContact: onAddContact,
                onSendMessage: onSendMessage,
                fallbackName: 'Soignant de recette',
                profileFuture: Future.value(profile),
              ),
            ),
            child: const Text('Consulter le profil'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Consulter le profil'));
  await tester.pumpAndSettle();
}
