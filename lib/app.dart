import 'package:material_ui/material_ui.dart';

import 'core/accessibility/no_motion_page_transitions_builder.dart';
import 'core/engine/sing_box_diagnostics.dart';
import 'core/preferences/app_preferences.dart';
import 'core/platform/vpn_platform.dart';
import 'features/home/home_page.dart';

class StableLinkApp extends StatefulWidget {
  const StableLinkApp({
    super.key,
    this.preferences,
    this.vpnPlatform,
    this.engineProcessInspector,
  });

  /// Injection point for deterministic preference tests.
  final AppPreferences? preferences;

  /// Optional VPN platform adapter for deterministic tests.
  final VpnPlatform? vpnPlatform;

  /// Optional process inspector for deterministic widget tests.
  final EngineProcessInspector? engineProcessInspector;

  @override
  State<StableLinkApp> createState() => _StableLinkAppState();
}

class _StableLinkAppState extends State<StableLinkApp>
    with WidgetsBindingObserver {
  late final AppPreferences _preferences;
  bool _reduceMotion = false;
  bool _systemReduceMotion = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _systemReduceMotion = _readSystemReducedMotion();
    _preferences = widget.preferences ?? AppPreferences();
    _loadAccessibilityPreferences();
  }

  Future<void> _loadAccessibilityPreferences() async {
    try {
      final bool reduceMotion = await _preferences.loadReduceMotion();
      if (!mounted) return;
      setState(() => _reduceMotion = reduceMotion);
    } catch (_) {
      // Accessibility preference loading must never prevent app startup.
    }
  }

  bool _readSystemReducedMotion() {
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    // Android exposes disableAnimations; iOS exposes reduceMotion.
    return features.disableAnimations || features.reduceMotion;
  }

  @override
  void didChangeAccessibilityFeatures() {
    final bool nextValue = _readSystemReducedMotion();
    if (!mounted || _systemReduceMotion == nextValue) return;
    setState(() => _systemReduceMotion = nextValue);
  }

  void _onReduceMotionChanged(bool value) {
    if (!mounted || _reduceMotion == value) return;
    setState(() => _reduceMotion = value);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool shouldReduceMotion = _reduceMotion || _systemReduceMotion;
    final PageTransitionsTheme transitionsTheme = shouldReduceMotion
        ? PageTransitionsTheme(
            builders: <TargetPlatform, PageTransitionsBuilder>{
              for (final TargetPlatform platform in TargetPlatform.values)
                platform: const NoMotionPageTransitionsBuilder(),
            },
          )
        : const PageTransitionsTheme();

    return MaterialApp(
      title: 'StableLink VPN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4778E8),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        scaffoldBackgroundColor: const Color(0xFF101522),
        pageTransitionsTheme: transitionsTheme,
      ),
      home: HomePage(
        vpnPlatform: widget.vpnPlatform,
        preferences: _preferences,
        engineProcessInspector: widget.engineProcessInspector,
        onReduceMotionChanged: _onReduceMotionChanged,
      ),
    );
  }
}
