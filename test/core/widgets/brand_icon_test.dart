import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:substracker_app/core/widgets/brand_icon.dart';

void main() {
  for (final size in [32.0, 56.0]) {
    testWidgets('Brand icon theme switch at $size', (tester) async {
      for (final brightness in [
        Brightness.light,
        Brightness.dark,
        Brightness.light,
      ]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Theme(
              data: ThemeData(brightness: brightness),
              child: Center(child: BrandIcon(size: size)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final bg = find.descendant(
          of: find.byType(BrandIcon),
          matching: find.byType(ColoredBox),
        );
        expect(
          tester.widget<ColoredBox>(bg).color,
          brightness == Brightness.dark ? Colors.black : Colors.white,
        );
        expect(tester.getSize(find.byType(Image)), Size.square(size));
        expect(tester.takeException(), isNull);
      }
    });
  }
}
