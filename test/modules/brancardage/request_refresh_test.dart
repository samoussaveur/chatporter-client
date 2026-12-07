import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:twake_chat/modules/brancardage/request_refresh.dart';

void main() {
  testWidgets('automatic refresh only runs while visible and allowed', (
    tester,
  ) async {
    var calls = 0;
    var allowed = true;
    final refresh = RequestRefresh(
      load: (_) async => calls++,
      canPoll: () => allowed,
    );
    addTearDown(refresh.dispose);

    refresh.setVisible(true);
    await tester.pump(const Duration(seconds: 5));
    expect(calls, 1);

    refresh.setVisible(false);
    await tester.pump(const Duration(seconds: 15));
    expect(calls, 1);

    refresh.setVisible(true);
    await refresh.refresh();
    expect(calls, 2);

    allowed = false;
    await tester.pump(const Duration(seconds: 5));
    expect(calls, 2);
    refresh.dispose();
  });

  testWidgets('manual refreshes take precedence over a delayed poll', (
    tester,
  ) async {
    final releasePoll = Completer<void>();
    final applied = <int>[];
    var calls = 0;
    final refresh = RequestRefresh(
      load: (isCurrent) async {
        final call = ++calls;
        if (call == 1) await releasePoll.future;
        if (isCurrent()) applied.add(call);
      },
      canPoll: () => true,
    );
    addTearDown(refresh.dispose);

    refresh.setVisible(true);
    await tester.pump(const Duration(seconds: 5));
    refresh.invalidate();
    final search = refresh.refresh();
    final filter = refresh.refresh();
    await tester.pump(const Duration(seconds: 10));
    expect(calls, 1);

    releasePoll.complete();
    await Future.wait([search, filter]);
    expect(calls, 2);
    expect(applied, [2]);
    refresh.dispose();
  });

  testWidgets('hiding the page discards an unfinished automatic refresh', (
    tester,
  ) async {
    final releasePoll = Completer<void>();
    var applied = false;
    final refresh = RequestRefresh(
      load: (isCurrent) async {
        await releasePoll.future;
        applied = isCurrent();
      },
      canPoll: () => true,
    );
    addTearDown(refresh.dispose);

    refresh.setVisible(true);
    await tester.pump(const Duration(seconds: 5));
    refresh.setVisible(false);
    releasePoll.complete();
    await tester.pump();
    expect(applied, isFalse);
    refresh.dispose();
  });
}
