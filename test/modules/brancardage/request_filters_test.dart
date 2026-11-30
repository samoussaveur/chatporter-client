import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twake_chat/modules/brancardage/request_filters.dart';

void main() {
  test(
    'Les paramètres combinent les critères et gardent les dates civiles',
    () {
      final filters = RequestFilters(
        origin: 'origine-fictive',
        destination: 'destination-fictive',
        kinds: const {'specimen', 'equipment'},
        timing: 'scheduled',
        period: DateTimeRange(
          start: DateTime(2026, 11, 24),
          end: DateTime(2026, 11, 30),
        ),
        byAppointment: true,
      );
      expect(filters.parameters(), {
        'origin': 'origine-fictive',
        'destination': 'destination-fictive',
        'kinds': 'specimen,equipment',
        'timing': 'scheduled',
        'from': '2026-11-24',
        'to': '2026-11-30',
        'sort': 'appointment',
      });
      expect(filters.parameters(archived: true).containsKey('sort'), isFalse);
      expect(
        filters.without('destination').parameters().containsKey('destination'),
        isFalse,
      );
      expect(
        filters.without('timing').parameters().containsKey('sort'),
        isFalse,
      );
    },
  );

  testWidgets('Sélectionner un type puis appliquer valide le filtre', (
    tester,
  ) async {
    RequestFilters? applied;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                applied = await chooseRequestFilters(
                  context,
                  const RequestFilters(),
                  archived: false,
                );
              },
              child: const Text('Filtres'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Filtres'));
    await tester.pumpAndSettle();
    final specimen = find.widgetWithText(
      FilterChip,
      'Transport de prélèvement',
    );
    await tester.ensureVisible(specimen);
    await tester.tap(specimen);
    await tester.tap(find.text('Appliquer'));
    await tester.pumpAndSettle();
    expect(applied?.parameters(), {'kinds': 'specimen'});
  });
}
