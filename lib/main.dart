import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/providers/app_providers.dart';
import 'core/theme/rm_tokens.dart';
import 'features/home/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: RouteMapApp()));
}

class RouteMapApp extends ConsumerStatefulWidget {
  const RouteMapApp({super.key});

  @override
  ConsumerState<RouteMapApp> createState() => _RouteMapAppState();
}

class _RouteMapAppState extends ConsumerState<RouteMapApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(cloudSyncServiceProvider).tryInitialize();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RouteMap',
      debugShowCheckedModeBanner: false,
      theme: RmTokens.buildLightTheme(),
      darkTheme: RmTokens.buildTheme(),
      themeMode: ThemeMode.system,
      home: const HomeShell(),
    );
  }
}
