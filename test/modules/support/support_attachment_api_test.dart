import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:twake_chat/modules/support/support_api.dart';

void main() {
  test('une image privée connectée reçoit le jeton Matrix', () async {
    final api = SupportApi(
      'jeton-fictif',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.headers['authorization'], 'Bearer jeton-fictif');
        expect(request.url.hasQuery, isFalse);
        expect(request.headers['accept'], 'image/png');
        return http.Response.bytes(
          [137, 80, 78, 71],
          200,
          headers: {'content-type': 'image/png'},
        );
      }),
    );
    addTearDown(api.close);
    expect(await api.image('support/tickets/id/attachments/image'), [
      137,
      80,
      78,
      71,
    ]);
  });

  test(
    'le code privé invité reste dans le corps et le refus est préservé',
    () async {
      final api = SupportApi(
        null,
        client: MockClient((request) async {
          expect(request.url.hasQuery, isFalse);
          expect(request.method, 'POST');
          expect(request.headers['authorization'], isNull);
          expect(jsonDecode(request.body)['code'], 'code-fictif');
          return http.Response('{"error":"Image indisponible."}', 404);
        }),
      );
      addTearDown(api.close);
      await expectLater(
        api.image('support/guest/attachment', body: {'code': 'code-fictif'}),
        throwsA(
          isA<SupportFailure>().having((error) => error.status, 'status', 404),
        ),
      );
    },
  );
}
