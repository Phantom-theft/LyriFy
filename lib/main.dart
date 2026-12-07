import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/supabase_config.dart';
import 'data/remote/supabase_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseConfig.load();
  await LyrifySupabase.initialize();
  runApp(const LyrifyApp());
}
