import 'core/config/app_flavor.dart';
import 'core/firebase/firebase_bootstrap.dart';

/// Development flavor entry point (`tashil-erp-dev`).
///
/// Run against the local Firebase Emulator Suite with:
/// `flutter run --flavor dev -t lib/main_dev.dart --dart-define=USE_EMULATOR=true`
Future<void> main() =>
    bootstrapAndRun(AppConfig.fromEnvironment(AppFlavor.dev));
