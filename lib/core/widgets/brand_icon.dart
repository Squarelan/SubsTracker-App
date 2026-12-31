import 'package:material_ui/material_ui.dart';

class BrandIcon extends StatelessWidget {
  const BrandIcon({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 4),
      child: ColoredBox(
        color: dark ? Colors.black : Colors.white,
        child: Image.asset(
          dark ? 'assets/icon_dark.png' : 'assets/icon.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}
