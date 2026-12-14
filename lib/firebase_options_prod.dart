import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Public Firebase configuration for the `prod` flavor (`tashil-erp-prod`).
///
/// Only non-secret client identifiers live here; native `google-services.json`
/// files remain git-ignored and are injected locally or from GitHub Secrets.
class DefaultFirebaseOptionsProd {
  const new _();

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError(
        'DefaultFirebaseOptionsProd has not been configured for web.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.fuchsia:
      case TargetPlatform.iOS:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        throw UnsupportedError(
          'DefaultFirebaseOptionsProd is only configured for Android '
          '(SUNMI V3 target), not $defaultTargetPlatform.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyARWoemGI9x0jUrvErp8kqQhXyMKI3f-wM',
    appId: '1:419105044872:android:f04b97a08fa5ecedb0e23d',
    messagingSenderId: '419105044872',
    projectId: 'tashil-erp-prod',
    storageBucket: 'tashil-erp-prod.firebasestorage.app',
  );
}
