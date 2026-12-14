import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:twake_chat/widgets/layouts/adaptive_layout/adaptive_scaffold_primary_navigation_view.dart';

void main() {
  testWidgets('Les libellés français tiennent dans la navigation de bureau', (
    tester,
  ) async {
    final profile = ValueNotifier(
      Profile(userId: '@recette:chatporter.test', displayName: 'Compte fictif'),
    );
    addTearDown(profile.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdaptiveScaffoldPrimaryNavigationView(
            getNavigationRailDestinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.forum_outlined),
                label: Text('Discussions'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.local_shipping_outlined),
                label: Text('Brancardage'),
              ),
            ],
            profileNotifier: profile,
            selectedIndex: 0,
            onDestinationSelected: (_) {},
          ),
        ),
      ),
    );

    for (final label in ['Discussions', 'Brancardage']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      expect(paragraph.didExceedMaxLines, isFalse, reason: label);
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: label.length),
      );
      expect(boxes, isNotEmpty, reason: label);
      for (final box in boxes) {
        expect(box.left, greaterThanOrEqualTo(0), reason: label);
        expect(
          box.right,
          lessThanOrEqualTo(paragraph.size.width),
          reason: label,
        );
        expect(
          box.bottom,
          lessThanOrEqualTo(paragraph.size.height),
          reason: label,
        );
      }
    }
    await tester.pumpWidget(const SizedBox());
  });
}
