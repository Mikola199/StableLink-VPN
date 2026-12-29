import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/diagnostics/local_event_log.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await LocalEventLog().record(DiagnosticEventCode.appStarted);
  } catch (_) {
    // Local diagnostics are optional and must never prevent startup.
  }
  runApp(const StableLinkApp());
}
