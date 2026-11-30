import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart' show Profile;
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
}

Future<void> showCreatorProfile(WidgetTester tester, Profile? profile) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              builder: (_) => ProfileBottomSheet(
                userId: '@soignant:chatporter.test',
                outerContext: context,
                readOnly: true,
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
