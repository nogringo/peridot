import 'package:material_ui/material_ui.dart';

/// The end of a paged list, which asks for the next page once shown.
class NextPageLoader extends StatelessWidget {
  final VoidCallback onShown;

  const NextPageLoader({super.key, required this.onShown});

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => onShown());
    return const Padding(
      padding: EdgeInsets.all(16),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}
