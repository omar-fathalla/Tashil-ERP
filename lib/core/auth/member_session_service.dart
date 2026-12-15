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

/// Offline PIN authentication, per-member lockout enforcement, and first-run
/// local manager onboarding (`TAS2-6` / `core-schema §2.5`).
class MemberSessionService {
  new({
    required this.repository,
    required this.lockoutStore,
    DateTime Function()? now,
    UlidFactory? ulidFactory,
    this.hashIterations = kDefaultPinIterations,
  }) : _now = now ?? DateTime.now,
       _ulidFactory = ulidFactory ?? UlidFactory();

  final MemberRepository repository;
  final PinLockoutStore lockoutStore;
  final DateTime Function() _now;
  final UlidFactory _ulidFactory;
  final int hashIterations;

  /// Lists active members eligible for PIN login on this device.
  Future<List<Member>> listAvailableMembers({String? branchId}) async {
    final active = await repository.listActiveMembers(branchId: branchId);
    return active.where((m) => m.canLoginWithPin).toList(growable: false);
  }

  /// Returns the active lockout duration remaining for [memberId], or `null` if
  /// not locked (automatically clearing any expired lockout).
  Duration? lockoutRemaining(String memberId) {
    final record = lockoutStore.read(memberId);
    if (record == null || record.lockedUntilMs == null) return null;

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final remainingMs = record.lockedUntilMs! - nowMs;
    if (remainingMs <= 0) {
      lockoutStore.clear(memberId);
      return null;
    }
    return Duration(milliseconds: remainingMs);
  }

  /// Verifies [pin] offline for [memberId], enforcing 5-try / 5-minute lockout
  /// independently per member.
  Future<PinLoginResult> signInWithPin({
    required String memberId,
    required String pin,
  }) async {
    final member = await repository.findById(memberId);
    if (member == null || !member.canLoginWithPin) {
      return PinLoginResult.memberUnavailable();
    }

    final lockedFor = lockoutRemaining(memberId);
    if (lockedFor != null) {
      return PinLoginResult.locked(remaining: lockedFor);
    }

    if (verifyPin(pin, member.pinHash!)) {
      lockoutStore.clear(memberId);
      return PinLoginResult.success(member);
    }

    final previous = lockoutStore.read(memberId);
    final nextAttempts = (previous?.failedAttempts ?? 0) + 1;

    if (nextAttempts >= kMaxFailedPinAttempts) {
      final nowMs = _now().toUtc().millisecondsSinceEpoch;
      final lockedUntilMs = nowMs + kPinLockoutDuration.inMilliseconds;
      lockoutStore.write(
        memberId,
        PinLockoutRecord(
          failedAttempts: nextAttempts,
          lockedUntilMs: lockedUntilMs,
        ),
      );
      return PinLoginResult.locked(remaining: kPinLockoutDuration);
    }

    lockoutStore.write(
      memberId,
      PinLockoutRecord(failedAttempts: nextAttempts),
    );
    return PinLoginResult.invalidPin(
      attemptsRemaining: kMaxFailedPinAttempts - nextAttempts,
    );
  }

  /// First-run local manager setup when no synced members exist yet (`TAS2-6`).
  ///
  /// Mints a monotonic ULID, hashes [pin] with `pbkdf2-sha256`, saves the
  /// active `owner` member, and returns it.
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
    final member = Member(
      id: _ulidFactory.next(nowMs),
      displayName: trimmedName,
      phone: phone?.trim().isEmpty ?? true ? null : phone!.trim(),
      roleId: SystemRoleId.owner,
      pinHash: hashPin(pin, iterations: hashIterations),
      status: MemberStatus.active,
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );

    await repository.saveMember(member);
    return member;
  }
}
