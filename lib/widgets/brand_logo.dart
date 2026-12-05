import 'package:material_ui/material_ui.dart';

class BrandLogo extends StatelessWidget {
  final double size;

  const BrandLogo({super.key, this.size = 32});

  @override
  Widget build(BuildContext context) {
    return Icon(
      Icons.album,
      color: Theme.of(context).colorScheme.primary,
      size: size,
    );
  }
}
