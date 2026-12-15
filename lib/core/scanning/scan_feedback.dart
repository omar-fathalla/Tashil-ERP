import 'package:flutter/services.dart';

/// Audio & haptic feedback abstraction triggered on accepted barcode scans
/// (`TAS2-10` AC #3).
abstract interface class ScanFeedbackPlayer {
  /// Plays haptic vibration and (when [soundEnabled] is `true`) a system scan
  /// click sound. Never throws if platform audio/haptics are unavailable.
  Future<void> playScanSuccess({required bool soundEnabled});
}

/// Default production [ScanFeedbackPlayer] using Flutter's built-in
/// [SystemSound] and [HapticFeedback] (zero extra native audio dependencies).
class SystemScanFeedbackPlayer implements ScanFeedbackPlayer {
  const new();

  @override
  Future<void> playScanSuccess({required bool soundEnabled}) async {
    try {
      await HapticFeedback.mediumImpact();
    } on Object {
      // Ignore on platforms without a vibrator.
    }
    if (soundEnabled) {
      try {
        await SystemSound.play(SystemSoundType.click);
      } on Object {
        // Ignore on headless / muted platforms.
      }
    }
  }
}
