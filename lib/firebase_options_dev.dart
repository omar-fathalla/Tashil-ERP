import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Public Firebase configuration for the `dev` flavor (`tashil-erp-dev`).
///
/// Only non-secret client identifiers live here; native `google-services.json`
/// files remain git-ignored and are injected locally or from GitHub Secrets.
class DefaultFirebaseOptionsDev {
  const new _();

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError(
        'DefaultFirebaseOptionsDev has not been configured for web.',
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
          'DefaultFirebaseOptionsDev is only configured for Android '
          '(SUNMI V3 target), not $defaultTargetPlatform.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAjunZHVBAuECC7zBQFVv0D1hXWizqDb1c',
    appId: '1:1093726331788:android:35e40ce23ada4bea772ca9',
    messagingSenderId: '1093726331788',
    projectId: 'tashil-erp-dev',
    storageBucket: 'tashil-erp-dev.firebasestorage.app',
  );
}
