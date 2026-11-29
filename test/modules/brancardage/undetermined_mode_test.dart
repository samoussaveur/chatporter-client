import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twake_chat/modules/brancardage/brancardage_api.dart';
import 'package:twake_chat/modules/brancardage/create_transport_request.dart';

void main() {
  testWidgets('À déterminer peut être sélectionné explicitement', (
    tester,
  ) async {
    final api = BrancardageApi('fictitious-test-token');
    await tester.pumpWidget(
      MaterialApp(home: CreateTransportRequest(api: api)),
    );
    final mode = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Mode de transport *',
    );
    await tester.ensureVisible(mode);
    await tester.tap(mode);
    await tester.pumpAndSettle();
    await tester.tap(find.text('À déterminer').last);
    await tester.pumpAndSettle();
    expect(find.text('À déterminer'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    api.close();
  });
}
