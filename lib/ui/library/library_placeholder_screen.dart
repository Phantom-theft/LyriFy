import 'package:material_ui/material_ui.dart';

import '../widgets/empty_state.dart';

class LibraryPlaceholderScreen extends StatelessWidget {
  const LibraryPlaceholderScreen({
    super.key,
    required this.title,
    required this.icon,
    required this.message,
  });

  final String title;
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: EmptyState(
        icon: icon,
        title: title,
        message: message,
      ),
    );
  }
}
