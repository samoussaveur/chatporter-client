import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:twake_chat/modules/support/support_api.dart';
import 'package:twake_chat/modules/support/support_attachment_gallery.dart';
import 'package:twake_chat/modules/support/support_user_detail.dart';

final _image = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgNUoBAADbAJxDK+10AAAAAElFTkSuQmCC',
);

const _attachments = [
  {'id': 'image-1', 'width': 1, 'height': 1},
];

void main() {
  testWidgets('ouvre la capture autorisée et confirme le retrait', (
    tester,
  ) async {
    final removed = <String>[];
    final loads = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SupportAttachmentGallery(
            attachments: _attachments,
            load: (id) async {
              loads.add(id);
              return _image;
            },
            remove: (id) async => removed.add(id),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(loads, ['image-1']);

    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Agrandir l’image'), findsOneWidget);
    expect(find.byType(CloseButton), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Retirer image 1'));
    await tester.pumpAndSettle();
    expect(removed, isEmpty);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(removed, isEmpty);

    await tester.tap(find.byTooltip('Retirer image 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retirer l’image'));
    await tester.pumpAndSettle();
    expect(removed, ['image-1']);
    expect(find.byTooltip('Retirer image 1'), findsNothing);
  });

  testWidgets('envoie le code du visiteur dans le corps et masque le retrait', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final api = SupportApi(
      null,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response.bytes(
          _image,
          200,
          headers: {'content-type': 'image/png'},
        );
      }),
    );
    addTearDown(api.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SupportUserDetail(
            api: api,
            reference: 'SUP-000001',
            code: 'code-de-test',
            initial: const {
              'ticket': {
                'reference': 'SUP-000001',
                'title': 'Ticket fictif',
                'status': 'archived',
                'requested_reopen': true,
              },
              'attachments': _attachments,
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final request = requests.single;
    expect(request.url.path, '/api/support/guest/attachment');
    expect(request.url.query, isEmpty);
    expect(request.method, 'POST');
    expect(jsonDecode(request.body), {
      'reference': 'SUP-000001',
      'code': 'code-de-test',
      'id': 'image-1',
    });
    expect(find.text('Images jointes'), findsOneWidget);
    expect(find.byTooltip('Retirer image 1'), findsNothing);
  });
}
