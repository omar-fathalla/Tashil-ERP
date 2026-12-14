import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';

/// Production flavor entry point (`tashil-erp-prod`).
Future<void> main() =>
    bootstrapAndRun(AppConfig.fromEnvironment(AppFlavor.prod));
