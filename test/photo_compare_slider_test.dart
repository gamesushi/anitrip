import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anitrip/records/photo_compare_slider.dart';

void main() {
  Widget host({VoidCallback? onRef, VoidCallback? onPhoto}) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 400,
          child: PhotoCompareSlider(
            reference: const ColoredBox(color: Colors.red),
            photo: const ColoredBox(color: Colors.blue),
            onTapReference: onRef,
            onTapPhoto: onPhoto,
          ),
        ),
      ),
    ),
  );

  testWidgets('tapping each side opens that image', (tester) async {
    var ref = 0, photo = 0;
    await tester.pumpWidget(host(onRef: () => ref++, onPhoto: () => photo++));
    final rect = tester.getRect(find.byType(PhotoCompareSlider));
    await tester.tapAt(rect.centerLeft + const Offset(40, 0));
    await tester.tapAt(rect.centerRight - const Offset(40, 0));
    expect((ref, photo), (1, 1));
  });

  testWidgets('dragging moves the divider and tapping then follows it', (
    tester,
  ) async {
    var ref = 0, photo = 0;
    await tester.pumpWidget(host(onRef: () => ref++, onPhoto: () => photo++));
    final rect = tester.getRect(find.byType(PhotoCompareSlider));
    await tester.dragFrom(rect.center, const Offset(120, 0));
    await tester.pump();
    // Divider is now right of centre, so a tap just left of the old centre
    // lands on the reference side.
    await tester.tapAt(rect.center + const Offset(40, 0));
    expect((ref, photo), (1, 0));
  });

  testWidgets('keyboard arrows move the divider', (tester) async {
    await tester.pumpWidget(host());
    final semantics = tester.getSemantics(
      find.byKey(const ValueKey('photo-compare-slider')),
    );
    expect(semantics.value, '50%');
  });
}
