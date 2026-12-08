import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:twake_chat/modules/support/support_api.dart';
import 'package:twake_chat/modules/support/support_user_page.dart';

const _ticket = {
  'id': 'support-a',
  'reference': 'SUP-0001',
  'title': 'Session bloquée',
  'description': 'La page ne répond plus.',
  'kind': 'help',
  'area': 'login',
  'status': 'waiting',
  'version': 1,
};
const _detail = {'ticket': _ticket, 'messages': [], 'history': []};

http.Response _json(Object data, {int status = 200}) => http.Response.bytes(
  utf8.encode(jsonEncode(data)),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  testWidgets('Un invité envoie sans adresse et garde le code après un échec', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(480, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final submissions = <Map<String, dynamic>>[];
    final api = SupportApi(
      null,
      client: MockClient((request) async {
        expect(request.headers['authorization'], isNull);
        expect(request.url.query, isEmpty);
        expect(request.url.path, '/api/support/tickets');
        submissions.add(jsonDecode(request.body) as Map<String, dynamic>);
        return submissions.length == 1
            ? _json({'error': 'Envoi à vérifier.'}, status: 503)
            : _json({'ticket': _ticket});
      }),
    );
    addTearDown(api.close);

    await tester.pumpWidget(MaterialApp(home: SupportUserPage(api: api)));
    await tester.tap(find.text('Créer un ticket'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Type de ticket'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demande d’aide').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fonction concernée'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connexion').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Titre'),
      'Session bloquée',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'La page ne répond plus.',
    );
    expect(find.text('Adresse e-mail (facultative)'), findsOneWidget);
    await tester.tap(find.text('Envoyer le ticket'));
    await tester.pumpAndSettle();
    expect(find.text('Envoi à vérifier.'), findsOneWidget);
    final retry = find.text('Réessayer le même envoi');
    final scroll = find
        .ancestor(of: retry, matching: find.byType(Scrollable))
        .first;
    await tester.drag(scroll, const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(retry.hitTestable());
    await tester.pumpAndSettle();

    expect(submissions, hasLength(2));
    expect(submissions.first, submissions.last);
    expect(submissions.first.containsKey('email'), isFalse);
    expect(find.text('Ticket enregistré'), findsOneWidget);
    expect(find.text('SUP-0001'), findsOneWidget);
    expect(find.text(submissions.first['code'] as String), findsOneWidget);
  });

  testWidgets(
    'Le suivi invité charge le dossier et envoie une réponse privée',
    (tester) async {
      const code = '7614fa82-5743-4f34-883a-c3beab784725';
      final requests = <http.Request>[];
      final api = SupportApi(
        null,
        client: MockClient((request) async {
          requests.add(request);
          expect(request.method, 'POST');
          expect(request.url.query, isEmpty);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['reference'], 'SUP-0001');
          expect(body['code'], code);
          if (request.url.path == '/api/support/guest/message') {
            return _json({
              ..._detail,
              'messages': [
                {'text': body['text'], 'author': 'Vous', 'internal': false},
              ],
            });
          }
          expect(request.url.path, '/api/support/guest');
          return _json(_detail);
        }),
      );
      addTearDown(api.close);
      await tester.pumpWidget(MaterialApp(home: SupportUserPage(api: api)));
      await tester.tap(find.text('Suivre un ticket'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Référence'),
        'sup-0001',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Code privé'),
        code,
      );
      await tester.tap(find.text('Ouvrir le ticket'));
      await tester.pumpAndSettle();

      expect(find.text('Session bloquée'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Votre réponse'),
        'Je peux donner une précision.',
      );
      await tester.pump();
      final send = find.text('Envoyer la réponse');
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(requests, hasLength(2));
      expect(find.text('Je peux donner une précision.'), findsOneWidget);
    },
  );

  testWidgets('Mes tickets interroge la portée personnelle et les archives', (
    tester,
  ) async {
    final states = <String>[];
    final api = SupportApi(
      'matrix-token',
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer matrix-token');
        expect(request.url.queryParameters['scope'], 'mine');
        states.add(request.url.queryParameters['state']!);
        return _json({'items': [], 'more': false});
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: SupportUserPage(token: 'matrix-token', api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aucun ticket actif.'), findsOneWidget);
    await tester.tap(find.text('Archivés'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun ticket archivé.'), findsOneWidget);
    expect(states, ['active', 'archived']);
  });
  testWidgets(
    'Un ticket archivé reste consultable et signale une réouverture',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final archived = {..._ticket, 'status': 'archived'};
      final actions = <Map<String, dynamic>>[];
      final api = SupportApi(
        'matrix-token',
        client: MockClient((request) async {
          expect(request.url.queryParameters['scope'], 'mine');
          if (request.url.path == '/api/support/tickets') {
            return _json({
              'items': request.url.queryParameters['state'] == 'archived'
                  ? [archived]
                  : [],
              'more': false,
            });
          }
          final pending = request.method == 'POST';
          if (pending) {
            expect(request.url.path, '/api/support/tickets/support-a/action');
            actions.add(jsonDecode(request.body) as Map<String, dynamic>);
          }
          return _json({
            'ticket': {...archived, 'requested_reopen': pending},
            'messages': [
              {'text': 'Résolution publique', 'internal': false},
              {'text': 'Note interne de contrôle', 'internal': true},
            ],
            'history': [],
          });
        }),
      );
      addTearDown(api.close);
      await tester.pumpWidget(
        MaterialApp(
          home: SupportUserPage(token: 'matrix-token', api: api),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archivés'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Session bloquée'));
      await tester.pumpAndSettle();
      expect(find.text('Résolution publique'), findsOneWidget);
      expect(find.text('Note interne de contrôle'), findsNothing);
      expect(find.text('Envoyer la réponse'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, 'Motif de réouverture'),
        'Le défaut persiste.',
      );
      await tester.pump();
      await tester.tap(find.text('Demander une réouverture'));
      await tester.pumpAndSettle();
      expect(actions.single['action'], 'request_reopen');
      expect(actions.single['version'], 1);
      expect(actions.single['text'], 'Le défaut persiste.');
      expect(find.text('Réouverture demandée au support.'), findsOneWidget);
    },
  );
}
