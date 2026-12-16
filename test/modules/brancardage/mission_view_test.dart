import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twake_chat/modules/brancardage/create_transport_request.dart';
import 'package:twake_chat/modules/brancardage/mission_view.dart';

const data = <String, dynamic>{
  'origin': 'Médecine · Unité A · Bâtiment principal · Chambre 301',
  'destination': 'Scanner 2',
  'additional_destinations': [
    {'name': 'Accueil'},
  ],
  'mode': 'a_determiner',
  'timing': 'scheduled',
  'appointment_date': '18/12/2026',
  'appointment_time': '10:30',
  'oxygen': true,
  'oxygen_setting': '2 L/min',
  'perfused': false,
  'protocol': 'Consigne fictive',
};
void main() {
  testWidgets('Aide au transfert conserve la couleur de son état', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MissionTile(
            data: data,
            reference: 'BR-TEST',
            type: TransportRequestType.transferAssistance,
            iconColor: Colors.green,
            selected: false,
            onTap: () {},
          ),
        ),
      ),
    );
    final icon = tester.widget<ImageIcon>(find.byType(ImageIcon));
    expect(
      icon.image,
      const AssetImage('assets/icons/transfer_assistance.png'),
    );
    expect(icon.color, Colors.green);
    expect(icon.size, 24);
    expect(find.text('Aide au transfert'), findsOneWidget);
  });
  for (final width in [390, 820, 1440]) {
    for (final brightness in Brightness.values) {
      testWidgets('Mission $width $brightness', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width.toDouble(), 1000);
        addTearDown(tester.view.reset);
        var opened = false;
        const type = TransportRequestType.patientTransfer;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(width == 390 ? 1.5 : 1),
                ),
                child: ListView(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: 380,
                        child: MissionTile(
                          data: data,
                          reference: 'BR-TEST',
                          type: type,
                          iconColor: Colors.blue,
                          selected: true,
                          onTap: () {
                            opened = true;
                          },
                          status: 'En cours de traitement',
                          assignee: 'Agent fictif',
                        ),
                      ),
                    ),
                    const MissionDetails(data: data, type: type),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(find.text('À déterminer'), findsNWidgets(2));
        expect(find.text('Scanner 2 (+1 destination)'), findsOneWidget);
        expect(find.text('Arrivée le 18/12/2026 à 10:30'), findsNWidgets(2));
        expect(
          find.text('En cours de traitement · Agent fictif'),
          findsOneWidget,
        );
        await tester.tap(find.text('BR-TEST'));
        expect(opened, isTrue);
        await tester.drag(find.byType(ListView), const Offset(0, -700));
        await tester.pumpAndSettle();
        expect(find.text('Arrivée 2'), findsOneWidget);
        expect(find.text('Oxygène : Oui — 2 L/min'), findsOneWidget);
        expect(find.text('Perfusé : Non'), findsOneWidget);
        expect(find.text('Protocole : Consigne fictive'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
  for (final type in [
    TransportRequestType.equipment,
    TransportRequestType.specimen,
  ]) {
    testWidgets('Sans mode patient : ${type.code}', (tester) async {
      const item = <String, dynamic>{
        'timing': 'immediate',
        'origin': 'A',
        'destination': 'B',
        'mode': 'lit',
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                MissionTile(
                  data: item,
                  reference: 'BR-TEST',
                  type: type,
                  iconColor: Colors.blue,
                  selected: false,
                  onTap: () {},
                ),
                MissionDetails(data: item, type: type),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Lit'), findsNothing);
      expect(find.text('Mode'), findsNothing);
      expect(find.text('Transport immédiat'), findsOneWidget);
      expect(find.textContaining('Oxygène'), findsNothing);
      expect(find.textContaining('null'), findsNothing);
    });
  }
}
