import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:twake_chat/modules/support/support_admin_page.dart';

const _ticket = {
  'id': 'ticket-id',
  'reference': 'SUP-0001',
  'title': 'Connexion bloquée',
  'description': 'La page reste figée.',
  'status': 'in_progress',
  'kind': 'issue',
  'area': 'login',
  'assignee': '@admin:chatporter.test',
  'assignee_name': 'Admin',
  'priority': 'normal',
  'version': 1,
};

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  testWidgets('la file déclenche le triage et garde la recherche au retour', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final queries = <Map<String, String>>[];
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/support/access':
          return _json({'admin': true, 'id': '@admin:chatporter.test'});
        case '/api/support/tickets':
          queries.add(request.url.queryParameters);
          return _json({
            'items': [_ticket],
            'counts': {'in_progress': 1},
            'more': false,
          });
        case '/api/support/tickets/ticket-id':
          return _json({'ticket': _ticket, 'messages': [], 'history': []});
      }
      fail('Appel inattendu : ${request.url}');
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(home: SupportAdminPage(token: 'test')),
      );
      await tester.pumpAndSettle();
      expect(queries.single, {'scope': 'all', 'triage': 'true'});

      await tester.enterText(find.byType(TextField), 'Connexion');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(queries.last['q'], 'Connexion');

      await tester.tap(find.text('Connexion bloquée'));
      await tester.pumpAndSettle();
      expect(find.text('Détail du ticket'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Connexion'), findsOneWidget);
      expect(find.text('Traitement des tickets'), findsOneWidget);
    }, () => client);
  });

  testWidgets('un profil non administrateur ne charge pas la file', (
    tester,
  ) async {
    final called = <String>[];
    final client = MockClient((request) async {
      called.add(request.url.path);
      return _json({'admin': false, 'id': '@soignant:chatporter.test'});
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(home: SupportAdminPage(token: 'test')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Cette console est réservée aux administrateurs.'),
        findsOneWidget,
      );
      expect(called, ['/api/support/access']);
    }, () => client);
  });
  testWidgets('la clôture groupée confirme le texte et les tickets choisis', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1250, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const incident = {
      'id': 'incident-id',
      'title': 'Accès suspendu',
      'description': 'Diagnostic interne',
      'status': 'open',
      'ticket_count': 2,
    };
    final actions = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/support/access':
          return _json({'admin': true, 'id': '@admin:chatporter.test'});
        case '/api/support/tickets':
          return _json({'items': [], 'counts': {}, 'more': false});
        case '/api/support/incidents':
          return _json({
            'items': [incident],
          });
        case '/api/support/incidents/incident-id':
          return _json({
            'incident': incident,
            'tickets': [
              _ticket,
              {..._ticket, 'id': 'other-id', 'reference': 'SUP-0002'},
            ],
            'history': [],
          });
        case '/api/support/incidents/incident-id/action':
          actions.add(jsonDecode(request.body) as Map<String, dynamic>);
          return _json({
            'incident': {...incident, 'status': 'archived'},
            'tickets': [],
            'history': [],
          });
      }
      fail('Appel inattendu : ${request.url}');
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(home: SupportAdminPage(token: 'test')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Incidents'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accès suspendu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clôturer l’incident'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('SUP-0001 · Connexion bloquée').last);
      await tester.enterText(find.byType(TextFormField).last, 'Accès rétabli.');
      await tester.tap(find.text('Prévisualiser'));
      await tester.pumpAndSettle();
      expect(actions, isEmpty);
      expect(find.text('Vérifier l’action'), findsOneWidget);
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      expect(actions.single['ticket_ids'], ['ticket-id']);
      expect(actions.single['text'], 'Accès rétabli.');
      expect(actions.single['action'], 'archive');
    }, () => client);
  });
}
