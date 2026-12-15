import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/printing/network_escpos_receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/printing/sunmi_receipt_printer.dart';

/// Build-time printer transport override
/// (`--dart-define=TASHIL_PRINTER=network`).
///
/// Only honored when [isDevFlavorProvider] is `true`; `prod` builds always use
/// [SunmiReceiptPrinter].
const String kTashilPrinterDefine = String.fromEnvironment('TASHIL_PRINTER');

/// Default host for the dev-only fake ESC/POS printer on the host Mac as seen
/// from the Android emulator (`10.0.2.2`).
const String kDefaultFakePrinterHost = '10.0.2.2';

/// Default TCP port for the dev-only fake ESC/POS printer (`19100`).
const int kDefaultFakePrinterPort = 19100;

/// Build-time host override for the dev-only network printer transport.
const String kTashilFakePrinterHost = String.fromEnvironment(
  'TASHIL_FAKE_PRINTER_HOST',
  defaultValue: kDefaultFakePrinterHost,
);

/// Build-time port override for the dev-only network printer transport.
const int kTashilFakePrinterPort = int.fromEnvironment(
  'TASHIL_FAKE_PRINTER_PORT',
  defaultValue: kDefaultFakePrinterPort,
);

/// Resolves the sanitized dev-only network printer host.
String resolveFakePrinterHost(String rawHost) {
  final trimmed = rawHost.trim();
  return trimmed.isEmpty ? kDefaultFakePrinterHost : trimmed;
}

/// Resolves the sanitized dev-only network printer TCP port.
int resolveFakePrinterPort(int rawPort) {
  return (rawPort > 0 && rawPort <= 65535) ? rawPort : kDefaultFakePrinterPort;
}

/// Pure selector for [receiptPrinterProvider] (`TAS2-114`).
///
/// Returns [NetworkEscPosReceiptPrinter] ONLY when [isDevFlavor] is `true` AND
/// [printerDefine] equals `'network'`. Production builds
/// (`isDevFlavor == false`) NEVER select the network transport regardless of
/// build defines.
ReceiptPrinter selectReceiptPrinter({
  required bool isDevFlavor,
  String printerDefine = kTashilPrinterDefine,
  String fakePrinterHost = kTashilFakePrinterHost,
  int fakePrinterPort = kTashilFakePrinterPort,
  NetworkEscPosReceiptPrinter Function()? networkPrinter,
}) {
  if (isDevFlavor && printerDefine.trim().toLowerCase() == 'network') {
    return networkPrinter != null
        ? networkPrinter()
        : NetworkEscPosReceiptPrinter(
            host: resolveFakePrinterHost(fakePrinterHost),
            port: resolveFakePrinterPort(fakePrinterPort),
          );
  }
  return SunmiReceiptPrinter();
}

/// Build-time printer transport define provider
/// (`--dart-define=TASHIL_PRINTER`).
///
/// Overridable in tests so [receiptPrinterProvider] selection can be verified
/// across `dev` and `prod` flavors directly.
final tashilPrinterDefineProvider = Provider<String>(
  (ref) => kTashilPrinterDefine,
);

/// True only when the app is bootstrapped with [AppFlavor.dev].
///
/// Works in debug, profile, and release builds of `--flavor dev` so AOT
/// printer benchmarks can run on hardware without leaking into `prod`, while
/// returning `false` cleanly if `appConfigProvider` is unoverridden in unit
/// tests.
final isDevFlavorProvider = Provider<bool>((ref) {
  try {
    return ref.watch(appConfigProvider).flavor == AppFlavor.dev;
  } on Object {
    return false;
  }
});

/// Provides the 58mm thermal bitmap renderer.
final receiptRendererProvider = Provider<ReceiptRenderer>(
  (ref) => const ReceiptRenderer(),
);

/// Provides the dev-only TCP ESC/POS printer instance configured via
/// `TASHIL_FAKE_PRINTER_HOST` / `TASHIL_FAKE_PRINTER_PORT` (`TAS2-114`).
final networkEscPosPrinterProvider = Provider<NetworkEscPosReceiptPrinter>(
  (ref) => NetworkEscPosReceiptPrinter(
    host: resolveFakePrinterHost(kTashilFakePrinterHost),
    port: resolveFakePrinterPort(kTashilFakePrinterPort),
  ),
);

/// Provides the active [ReceiptPrinter] implementation:
/// - In `dev` flavor with `--dart-define=TASHIL_PRINTER=network`:
///   [networkEscPosPrinterProvider] (`NetworkEscPosReceiptPrinter`).
/// - Otherwise (and ALWAYS in `prod`): [SunmiReceiptPrinter].
final receiptPrinterProvider = Provider<ReceiptPrinter>((ref) {
  return selectReceiptPrinter(
    isDevFlavor: ref.watch(isDevFlavorProvider),
    printerDefine: ref.watch(tashilPrinterDefineProvider),
    networkPrinter: () => ref.watch(networkEscPosPrinterProvider),
  );
});
