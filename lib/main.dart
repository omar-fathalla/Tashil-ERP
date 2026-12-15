import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/color_schemes.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/providers.dart' show syncLifecycleProvider;
import 'package:tashil_erp/features/home/home_screen.dart';

/// Default entry point (delegates to the `dev` flavor so plain `flutter run`
/// never accidentally targets production).
Future<void> main() =>
    bootstrapAndRun(AppConfig.fromEnvironment(AppFlavor.dev));

class TashilApp extends ConsumerStatefulWidget {
  const new({super.key, this.config});

  final AppConfig? config;

  @override
  ConsumerState<TashilApp> createState() => _TashilAppState();
}

class _TashilAppState extends ConsumerState<TashilApp>
    with WidgetsBindingObserver {
  final _colors = TashilColorController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(syncLifecycleProvider).onAppResumed());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _colors.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep periodic + connectivity push lifecycle active while device is
    // activated and torn down automatically when unactivated/revoked.
    ref.watch(syncLifecycleProvider);

    final isDev = widget.config?.isDev ?? false;
    return TashilColorScope(
      controller: _colors,
      builder: (context, themes) => MaterialApp(
        title: isDev ? 'تسهيل ERP (Dev)' : 'تسهيل ERP',
        debugShowCheckedModeBanner: false,
        theme: themes.light,
        darkTheme: themes.dark,
        // System high-contrast setting (M3: three contrast levels).
        highContrastTheme: themes.highContrastLight,
        highContrastDarkTheme: themes.highContrastDark,
        // Arabic-first UI on the SUNMI device; the `ar` locale makes it RTL.
        locale: TashilLocale.arabic,
        supportedLocales: TashilLocale.supported,
        localizationsDelegates: TashilLocale.delegates,
        home: const HomeScreen(),
      ),
    );
  }
}
