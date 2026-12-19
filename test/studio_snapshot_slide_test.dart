import 'package:dice_next_app/widgets/studio_snapshot_slide.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A rail that disappears together with the page change, as on the group
/// and player detail pages.
Widget _page({required bool detail, required bool forward, bool animate = true}) {
  return MaterialApp(
    home: Center(
      child: SizedBox(
        width: 800,
        height: 400,
        child: StudioSnapshotSlide(
          pageKey: detail ? 'detail' : null,
          forward: forward,
          animate: animate,
          surfaceColor: const Color(0xFF111216),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!detail)
                const SizedBox(width: 200, child: Text('rail')),
              Expanded(
                child: Text(
                  detail ? 'detail' : 'list',
                  key: const ValueKey('content'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

double _dx(WidgetTester tester, Finder layerChild) {
  final transform = tester.widget<Transform>(
    find.ancestor(of: layerChild, matching: find.byType(Transform)).first,
  );
  return transform.transform.getTranslation().x;
}

void main() {
  testWidgets('the old page slides away as captured, rail included',
      (tester) async {
    await tester.pumpWidget(_page(detail: false, forward: true));
    expect(find.byType(RawImage), findsNothing);

    await tester.pumpWidget(_page(detail: true, forward: true));
    // The new layout is live at once; the old one is a still image.
    expect(find.text('rail'), findsNothing);
    expect(find.text('list'), findsNothing);
    expect(find.byType(RawImage), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 130));
    final image = _dx(tester, find.byType(RawImage));
    final live = _dx(tester, find.text('detail'));
    // Old page shifts a little left; new page comes in from the right.
    expect(image, lessThan(0));
    expect(image, greaterThan(-800 * 0.08 - 0.01));
    expect(live, greaterThan(0));
    expect(live, lessThan(800));

    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);
    expect(_dx(tester, find.text('detail')), 0);
  });

  testWidgets('back slides the captured detail off to the right',
      (tester) async {
    await tester.pumpWidget(_page(detail: true, forward: true));
    await tester.pumpWidget(_page(detail: false, forward: false));
    expect(find.text('rail'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 130));
    expect(_dx(tester, find.byType(RawImage)), greaterThan(0));
    expect(_dx(tester, find.text('rail')), lessThan(0));
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('a change that is already animated is not slid again',
      (tester) async {
    await tester.pumpWidget(_page(detail: true, forward: true));
    await tester.pumpWidget(_page(detail: false, forward: false, animate: false));
    expect(find.byType(RawImage), findsNothing);
    expect(_dx(tester, find.text('rail')), 0);
  });
}
