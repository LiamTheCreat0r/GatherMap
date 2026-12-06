import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/logging/logs.dart';

/// App entry point: configures logging and Supabase from the compile-time
/// environment, then runs [MyApp].
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Logs.init();

  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );

  runApp(const MyApp());

  // Android and iOS drop the native launch screen on the first frame by
  // themselves; the web one is an <img> in index.html that only goes once
  // asked (after the next frame, so there is no blank flash). No-op elsewhere.
  FlutterNativeSplash.remove();
}
