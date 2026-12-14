import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:twake_chat/modules/brancardage/brancardage_api.dart';
import 'package:twake_chat/modules/directory/staff_directory.dart';
import 'package:twake_chat/modules/directory/staff_directory_section.dart';

void main() {
  testWidgets(
    'filtre par poste et Pool sans nom et affiche le profil sur deux lignes',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final queries = <Map<String, String>>[];
      final directory = StaffDirectory(
        BrancardageApi(
          'fixture',
          client: MockClient((request) async {
            if (request.url.path.endsWith('professional-catalog')) {
              return http.Response(
                '{"jobs":[{"name":"Infirmier"}],"services":["Pool","Médecine"]}',
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            queries.add(request.url.queryParameters);
            return http.Response(
              '{"results":[{"user_id":"@alex:example.test","display_name":"Alex Exemple","professional_profile":{"job_title":"Infirmier","service_name":"Pool"}}],"limited":false}',
              200,
            );
          }),
        ),
        delay: Duration.zero,
      );
      addTearDown(directory.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StaffDirectorySection(directory: directory, onTap: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Poste : Tous'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Infirmier'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Service : Tous'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pool'));
      await tester.pumpAndSettle();
      expect(queries.last, containsPair('q', ''));
      expect(queries.last, containsPair('job', 'Infirmier'));
      expect(queries.last, containsPair('service', 'Pool'));
      expect(find.text('Alex Exemple'), findsOneWidget);
      expect(find.text('Infirmier · Pool'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'person name and identifier open the same contact on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final directory = StaffDirectory(
        BrancardageApi(
          'fixture',
          client: MockClient(
            (_) async => http.Response('{"results":[],"limited":false}', 200),
          ),
        ),
      );
      addTearDown(directory.dispose);
      directory.query = 'Camille';
      directory.users = [
        const StaffMember('@camille:example.test', 'Camille Exemple'),
      ];
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StaffDirectorySection(
              directory: directory,
              onTap: (person) => selected = person.id,
            ),
          ),
        ),
      );
      expect(find.text('Personnel de l’établissement'), findsOneWidget);
      expect(find.text('Camille Exemple'), findsOneWidget);
      expect(find.text('@camille:example.test'), findsOneWidget);
      await tester.tap(find.text('Camille Exemple'));
      expect(selected, '@camille:example.test');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('empty query hides the directory and a failure offers retry', (
    tester,
  ) async {
    final directory = StaffDirectory(
      BrancardageApi(
        'fixture',
        client: MockClient(
          (_) async => http.Response('{"results":[],"limited":false}', 200),
        ),
      ),
    );
    addTearDown(directory.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StaffDirectorySection(directory: directory, onTap: (_) {}),
        ),
      ),
    );
    expect(find.text('Personnel de l’établissement'), findsNothing);
    directory.query = 'Martin';
    directory.error = 'Annuaire indisponible';
    directory.notifyListeners();
    await tester.pump();
    expect(find.text('Annuaire indisponible'), findsOneWidget);
    expect(find.text('Réessayer'), findsOneWidget);
    expect(
      find.text('Aucun collègue trouvé pour cette recherche.'),
      findsNothing,
    );
  });
}
