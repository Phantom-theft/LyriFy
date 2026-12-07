import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lyrify_app/ui/widgets/no_overscroll_scroll_behavior.dart';

void main() {
  testWidgets('NoOverscrollScrollBehavior clamps and hides overscroll glow',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const NoOverscrollScrollBehavior(),
        home: ListView(
          children: List.generate(
            30,
            (i) => SizedBox(height: 80, child: Text('Row $i')),
          ),
        ),
      ),
    );

    final behavior = ScrollConfiguration.of(
      tester.element(find.text('Row 0')),
    );
    expect(behavior, isA<NoOverscrollScrollBehavior>());
    expect(
      behavior.getScrollPhysics(tester.element(find.text('Row 0'))),
      isA<ClampingScrollPhysics>(),
    );

    await tester.drag(find.byType(ListView), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(find.text('Row 0'), findsOneWidget);
  });

  testWidgets('Downloads-style ListView inherits global no-overscroll',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const NoOverscrollScrollBehavior(),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: List.generate(
              20,
              (i) => ListTile(title: Text('Download $i')),
            ),
          ),
        ),
      ),
    );

    final physics = ScrollConfiguration.of(
      tester.element(find.text('Download 0')),
    ).getScrollPhysics(tester.element(find.text('Download 0')));
    expect(physics, isA<ClampingScrollPhysics>());

    await tester.drag(find.byType(ListView), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(find.text('Download 0'), findsOneWidget);
  });

  test('kClampedAlwaysScrollablePhysics uses clamping parent', () {
    expect(
      kClampedAlwaysScrollablePhysics,
      isA<AlwaysScrollableScrollPhysics>(),
    );
    expect(
      (kClampedAlwaysScrollablePhysics as AlwaysScrollableScrollPhysics).parent,
      isA<ClampingScrollPhysics>(),
    );
  });
}
