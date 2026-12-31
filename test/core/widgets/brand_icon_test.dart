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
        final image = tester.widget<Image>(find.byType(Image));
        expect(
          (image.image as AssetImage).assetName,
          brightness == Brightness.dark
              ? 'assets/icon_dark.png'
              : 'assets/icon.png',
        );
        expect(tester.getSize(find.byType(Image)), Size.square(size));
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('B02: brand icon ignores orange accent theme and stays untinted', (
    tester,
  ) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Theme(
            data: ThemeData(
              brightness: brightness,
              colorScheme: ColorScheme.fromSeed(
                seedColor: Colors.deepOrange,
                brightness: brightness,
              ),
            ),
            child: const Center(child: BrandIcon(size: 72)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.color, isNull);
      expect(
        (image.image as AssetImage).assetName,
        brightness == Brightness.dark ? 'assets/icon_dark.png' : 'assets/icon.png',
      );
      expect(tester.takeException(), isNull);
    }
  });
}
