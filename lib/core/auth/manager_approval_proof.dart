import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show immutable;

/// Schema version for cryptographic manager PIN override proofs (`TAS2-44`).
const int kManagerApprovalProofVersion = 1;

/// Maximum lifetime of an on-device Manager PIN Override verification before
/// the operation must be committed (5 minutes, offline-safe against
/// `deviceTime`).
const int kManagerApprovalTtlMs = 5 * 60 * 1000;

/// Small backward clock tolerance between verification and commit (1 minute).
const int kManagerApprovalClockSlackMs = 60 * 1000;

/// Short-lived proof issued exclusively by `AuthorizationService` immediately
/// after verifying a manager/owner's PIN against their stored PBKDF2
/// `pinHash` on-device (`TAS2-44`).
@immutable
class ManagerPinVerification {
  const new({
    required this.approverMemberId,
    required this.approverName,
    required this.approverPinHash,
    required this.verifiedAtMs,
    required this.expiresAtMs,
  });

  final String approverMemberId;
  final String approverName;
  final String approverPinHash;
  final int verifiedAtMs;
  final int expiresAtMs;

  /// Returns `true` when this verification window is invalid or expired at
  /// [nowMs].
  bool isExpiredAt(int nowMs) =>
      expiresAtMs <= verifiedAtMs ||
      expiresAtMs - verifiedAtMs > kManagerApprovalTtlMs ||
      nowMs > expiresAtMs ||
      nowMs < verifiedAtMs - kManagerApprovalClockSlackMs;
}

/// Serializable, movement-bound cryptographic approval proof embedded in the
/// `cashMovements/{id}` outbox payload and verified server-side by `syncPush`
/// (`functions/src/core/shifts.ts`).
@immutable
class ManagerApprovalProof {
  const new({
    required this.approverId,
    required this.auditLogId,
    required this.approvedAtMs,
    required this.expiresAtMs,
    required this.signature,
    this.version = kManagerApprovalProofVersion,
  });

  final int version;
  final String approverId;
  final String auditLogId;
  final int approvedAtMs;
  final int expiresAtMs;
  final String signature;

  Map<String, Object?> toJson() => <String, Object?>{
    'version': version,
    'approverId': approverId,
    'auditLogId': auditLogId,
    'approvedAtMs': approvedAtMs,
    'expiresAtMs': expiresAtMs,
    'signature': signature,
  };
}

/// Builds the exact domain-separated canonical signing string shared
/// byte-for-byte with `functions/src/core/shifts.ts`.
String buildCashMovementApprovalSigningMessage({
  required String branchId,
  required String deviceId,
  required String shiftId,
  required String movementId,
  required String typeCode,
  required int amount,
  required String actorId,
  required String approverId,
  required String auditLogId,
  required int approvedAtMs,
  required int expiresAtMs,
}) {
  return 'tashil-approval-v1'
      '|$branchId'
      '|$deviceId'
      '|$shiftId'
      '|$movementId'
      '|$typeCode'
      '|$amount'
      '|$actorId'
      '|$approverId'
      '|$auditLogId'
      '|$approvedAtMs'
      '|$expiresAtMs';
}

/// Computes the hex HMAC-SHA256 signature binding a verified manager PIN
/// override (`approverPinHash`) to one specific cash movement and its
/// accompanying `auditLogs/{auditLogId}` entry.
String computeCashMovementApprovalSignature({
  required String approverPinHash,
  required String branchId,
  required String deviceId,
  required String shiftId,
  required String movementId,
  required String typeCode,
  required int amount,
  required String actorId,
  required String approverId,
  required String auditLogId,
  required int approvedAtMs,
  required int expiresAtMs,
}) {
  final message = buildCashMovementApprovalSigningMessage(
    branchId: branchId,
    deviceId: deviceId,
    shiftId: shiftId,
    movementId: movementId,
    typeCode: typeCode,
    amount: amount,
    actorId: actorId,
    approverId: approverId,
    auditLogId: auditLogId,
    approvedAtMs: approvedAtMs,
    expiresAtMs: expiresAtMs,
  );
  final hmac = Hmac(sha256, utf8.encode(approverPinHash));
  return hmac.convert(utf8.encode(message)).toString();
}

/// Builds a [ManagerApprovalProof] bound to one cash movement and audit row.
ManagerApprovalProof buildCashMovementApprovalProof({
  required ManagerPinVerification verification,
  required String branchId,
  required String deviceId,
  required String shiftId,
  required String movementId,
  required String typeCode,
  required int amount,
  required String actorId,
  required String auditLogId,
}) {
  final signature = computeCashMovementApprovalSignature(
    approverPinHash: verification.approverPinHash,
    branchId: branchId,
    deviceId: deviceId,
    shiftId: shiftId,
    movementId: movementId,
    typeCode: typeCode,
    amount: amount,
    actorId: actorId,
    approverId: verification.approverMemberId,
    auditLogId: auditLogId,
    approvedAtMs: verification.verifiedAtMs,
    expiresAtMs: verification.expiresAtMs,
  );
  return ManagerApprovalProof(
    approverId: verification.approverMemberId,
    auditLogId: auditLogId,
    approvedAtMs: verification.verifiedAtMs,
    expiresAtMs: verification.expiresAtMs,
    signature: signature,
  );
}
