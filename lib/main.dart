import 'package:material_ui/material_ui.dart';

import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/color_schemes.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/features/home/home_screen.dart';

/// Default entry point (delegates to the `dev` flavor so plain `flutter run`
/// never accidentally targets production).
Future<void> main() =>
    bootstrapAndRun(AppConfig.fromEnvironment(AppFlavor.dev));

class TashilApp extends StatefulWidget {
  const new({super.key, this.config});

  final AppConfig? config;

  @override
  State<TashilApp> createState() => _TashilAppState();
}

class _TashilAppState extends State<TashilApp> {
  final _colors = TashilColorController();

  @override
  void dispose() {
    _colors.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
