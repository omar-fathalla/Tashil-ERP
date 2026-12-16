import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';

/// Maximum consecutive wrong PIN attempts before locking the member
/// (`core-schema §2.5`).
const int kMaxFailedPinAttempts = 5;

/// Lockout window after [kMaxFailedPinAttempts] consecutive wrong PINs
/// (`core-schema §2.5`).
const Duration kPinLockoutDuration = Duration(minutes: 5);

/// Result outcomes for an offline PIN login attempt.
enum PinLoginOutcome { success, invalidPin, locked, memberUnavailable }

/// Immutable outcome returned by [MemberSessionService.signInWithPin].
class PinLoginResult {
  const new _({
    required this.outcome,
    this.member,
    this.attemptsRemaining,
    this.lockoutRemaining,
    this.messageAr,
  });

  factory success(Member member) =>
      PinLoginResult._(outcome: PinLoginOutcome.success, member: member);

  factory invalidPin({required int attemptsRemaining}) => PinLoginResult._(
    outcome: PinLoginOutcome.invalidPin,
    attemptsRemaining: attemptsRemaining,
    messageAr:
        'رمز PIN غير صحيح — متبقي $attemptsRemaining '
        '${attemptsRemaining == 1 ? 'محاولة' : 'محاولات'}',
  );

  factory locked({required Duration remaining}) => PinLoginResult._(
    outcome: PinLoginOutcome.locked,
    lockoutRemaining: remaining,
    messageAr:
        'تم قفل الحساب مؤقتاً لمدة ${formatLockoutCountdown(remaining)} '
        'بعد $kMaxFailedPinAttempts محاولات خاطئة',
  );

  factory memberUnavailable([String? message]) => PinLoginResult._(
    outcome: PinLoginOutcome.memberUnavailable,
    messageAr: message ?? 'هذا المستخدم غير متاح للدخول بالـ PIN حالياً.',
  );

  final PinLoginOutcome outcome;
  final Member? member;
  final int? attemptsRemaining;
  final Duration? lockoutRemaining;
  final String? messageAr;

  bool get isSuccess => outcome == PinLoginOutcome.success;
  bool get isLocked => outcome == PinLoginOutcome.locked;
}

/// Formats [remaining] as `MM:SS` using Western ASCII digits (`0-9`).
String formatLockoutCountdown(Duration remaining) {
  final totalSeconds = remaining.inSeconds < 0 ? 0 : remaining.inSeconds;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  final secStr = seconds.toString().padLeft(2, '0');
  return '$minutes:$secStr';
}

/// Signature for async PIN verification (defaults to [verifyPinAsync] via
/// `Isolate.run`).
typedef PinVerifier = Future<bool> Function(String pin, String encodedHash);

/// Signature for async PIN hashing (defaults to [hashPinAsync] via
/// `Isolate.run`).
typedef PinHasherFn = Future<String> Function(String pin, {int iterations});

/// Offline PIN authentication, persistent per-member lockout enforcement, and
/// temporary first-run local manager onboarding (`TAS2-6` / `core-schema §2.5`).
///
/// PBKDF2-HMAC-SHA256 hashing and verification execute off the UI thread via
/// `Isolate.run` ([hashPinAsync] / [verifyPinAsync]) so 100k iterations never
/// freeze the SUNMI V3 keypad or frame pipeline.
class MemberSessionService {
  new({
    required this.repository,
    required this.lockoutStore,
    DateTime Function()? now,
    UlidFactory? ulidFactory,
    this.hashIterations = kDefaultPinIterations,
    PinVerifier? pinVerifier,
    PinHasherFn? pinHasher,
  }) : _now = now ?? DateTime.now,
       _ulidFactory = ulidFactory ?? UlidFactory(),
       _verifyPin = pinVerifier ?? verifyPinAsync,
       _hashPin = pinHasher ?? _defaultHashPinAsync;

  static Future<String> _defaultHashPinAsync(
    String pin, {
    int iterations = kDefaultPinIterations,
  }) => hashPinAsync(pin, iterations: iterations);

  final MemberRepository repository;
  final PinLockoutStore lockoutStore;
  final DateTime Function() _now;
  final UlidFactory _ulidFactory;
  final int hashIterations;
  final PinVerifier _verifyPin;
  final PinHasherFn _hashPin;

  /// Lists active members eligible for PIN login on this device.
  Future<List<Member>> listAvailableMembers({String? branchId}) async {
    final active = await repository.listActiveMembers(branchId: branchId);
    return active.where((m) => m.canLoginWithPin).toList(growable: false);
  }

  /// Returns the active lockout duration remaining for [memberId], or `null` if
  /// not locked (automatically clearing any expired lockout in [lockoutStore]).
  Future<Duration?> lockoutRemaining(String memberId) async {
    final record = await lockoutStore.read(memberId);
    if (record == null || record.lockedUntilMs == null) return null;

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final remainingMs = record.lockedUntilMs! - nowMs;
    if (remainingMs <= 0) {
      await lockoutStore.clear(memberId);
      return null;
    }
    return Duration(milliseconds: remainingMs);
  }

  /// Verifies [pin] offline for [memberId] on a background isolate, enforcing
  /// a persistent 5-try / 5-minute lockout independently per member.
  Future<PinLoginResult> signInWithPin({
    required String memberId,
    required String pin,
  }) => verifyMemberPin(memberId: memberId, pin: pin);

  /// Verifies [pin] for [memberId] without mutating any active UI session.
  ///
  /// Shared by both offline cashier sign-in and Manager PIN Override
  /// (`TAS2-36`) so the 5-attempt / 5-minute lockout is enforced uniformly.
  Future<PinLoginResult> verifyMemberPin({
    required String memberId,
    required String pin,
  }) async {
    final member = await repository.findById(memberId);
    if (member == null || !member.canLoginWithPin) {
      return PinLoginResult.memberUnavailable();
    }

    final lockedFor = await lockoutRemaining(memberId);
    if (lockedFor != null) {
      return PinLoginResult.locked(remaining: lockedFor);
    }

    final matched = await _verifyPin(pin, member.pinHash!);
    if (matched) {
      await lockoutStore.clear(memberId);
      return PinLoginResult.success(member);
    }

    final previous = await lockoutStore.read(memberId);
    final nextAttempts = (previous?.failedAttempts ?? 0) + 1;

    if (nextAttempts >= kMaxFailedPinAttempts) {
      final nowMs = _now().toUtc().millisecondsSinceEpoch;
      final lockedUntilMs = nowMs + kPinLockoutDuration.inMilliseconds;
      await lockoutStore.write(
        memberId,
        PinLockoutRecord(
          failedAttempts: nextAttempts,
          lockedUntilMs: lockedUntilMs,
        ),
      );
      return PinLoginResult.locked(remaining: kPinLockoutDuration);
    }

    await lockoutStore.write(
      memberId,
      PinLockoutRecord(failedAttempts: nextAttempts),
    );
    return PinLoginResult.invalidPin(
      attemptsRemaining: kMaxFailedPinAttempts - nextAttempts,
    );
  }

  /// Temporary local-only first-run manager bootstrap for **unactivated**
  /// devices until Step 05 pull syncs `companies/{cid}/members` (`TAS2-6`).
  ///
  /// Mints a monotonic ULID, hashes [pin] with `pbkdf2-sha256` on a worker
  /// isolate, persists the active `owner` member in [repository], and returns
  /// it. Never called once the device is activated against a company.
  Future<Member> createInitialManager({
    required String displayName,
    required String pin,
    String? phone,
  }) async {
    final trimmedName = displayName.trim();
    if (trimmedName.isEmpty) {
      throw const FormatException('يرجى إدخال اسم المدير.');
    }
    if (!isValidPin(pin)) {
      throw const FormatException('رمز PIN يجب أن يكون من 4 إلى 6 أرقام.');
    }

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final hashed = await _hashPin(pin, iterations: hashIterations);
    final approvalParams = generatePinApprovalParams(
      iterations: hashIterations,
    );
    final member = Member(
      id: _ulidFactory.next(nowMs),
      displayName: trimmedName,
      phone: phone?.trim().isEmpty ?? true ? null : phone!.trim(),
      roleId: SystemRoleId.owner,
      pinHash: hashed,
      pinApprovalParams: approvalParams,
      status: MemberStatus.active,
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );

    await repository.saveMember(member);
    return member;
  }
}
