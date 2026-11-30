import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:twake_chat/modules/brancardage/archive_list.dart';
import 'package:twake_chat/modules/brancardage/brancardage_api.dart';

void main() {
  testWidgets(
    'Les archives personnelles gardent les demandes actives au-dessus',
    (tester) async {
      final queries = <Uri>[];
      final api = BrancardageApi(
        'test',
        client: MockClient((request) async {
          queries.add(request.url);
          final isGroup = !request.url.queryParameters.containsKey('period');
          return http.Response(
            jsonEncode({
              if (isGroup)
                'groups': [
                  {'period': '2026-11-30', 'count': 1},
                ]
              else
                'items': [
                  {'reference': 'Archive fictive'},
                ],
              'more': false,
            }),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ArchiveList(
              api: api,
              query: 'fictif',
              personal: true,
              beforeArchives: const [ListTile(title: Text('Demande active'))],
              requestTile: (item) =>
                  ListTile(title: Text(item['reference'] as String)),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(queries.length, 2);
      expect(
        queries.map((query) => query.queryParameters['mine']),
        everyElement('true'),
      );
      expect(
        queries.map((query) => query.queryParameters['q']),
        everyElement('fictif'),
      );
      expect(find.text('Archive fictive'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Demande active')).dy,
        lessThan(tester.getTopLeft(find.text('Archives')).dy),
      );
      await tester.pumpWidget(const SizedBox());
      api.close();
    },
  );
}
