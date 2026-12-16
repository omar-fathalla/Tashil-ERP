import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show immutable;

/// Schema version for cryptographic manager PIN override proofs (`TAS2-44`).
const int kManagerApprovalProofVersion = 1;

/// Client-clock sanity window for an on-device Manager PIN Override
/// verification before committing the operation (5 minutes).
///
/// Note: replay and substitution protection is enforced cryptographically by
/// binding `movementId` + `auditLogId` + `shiftId` + `amount` + `type` into
/// the HMAC signature (paired with immutable Firestore `tx.create`), NOT by
/// comparing client-supplied timestamps.
const int kManagerApprovalTtlMs = 5 * 60 * 1000;

/// Small backward clock tolerance between verification and commit (1 minute).
const int kManagerApprovalClockSlackMs = 60 * 1000;

/// Ephemeral in-memory proof issued exclusively by `AuthorizationService`
/// immediately after verifying a manager/owner's PIN on-device (`TAS2-44`).
///
/// Holds [approvalKeyB64] — a 32-byte key derived from the plaintext PIN the
/// manager just typed and the member's public `pinApprovalParams` salt. This
/// key is NEVER stored on the device; it is used once to sign the movement
/// payload and dropped immediately.
@immutable
class ManagerPinVerification {
  const new({
    required this.approverMemberId,
    required this.approverName,
    required this.approvalKeyB64,
    required this.verifiedAtMs,
    required this.expiresAtMs,
  });

  final String approverMemberId;
  final String approverName;

  /// Ephemeral 32-byte base64 key derived from the typed PIN + separate
  /// `approvalSalt`. Never persisted to Drift or disk.
  final String approvalKeyB64;
  final int verifiedAtMs;
  final int expiresAtMs;

  /// Client-clock sanity check for whether this ephemeral verification is
  /// still within its commit window at [nowMs].
  bool isExpiredAt(int nowMs) =>
      expiresAtMs <= verifiedAtMs ||
      expiresAtMs - verifiedAtMs > kManagerApprovalTtlMs ||
      nowMs > expiresAtMs ||
      nowMs < verifiedAtMs - kManagerApprovalClockSlackMs;
}

/// Serializable, movement-bound cryptographic approval proof embedded in the
/// `cashMovements/{id}` outbox payload and verified server-side by `syncPush`
/// (`functions/src/core/shifts.ts`) against the server-only
/// `companies/{cid}/memberApprovalSecrets/{approverId}.approvalKeyB64`.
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

/// Computes the hex HMAC-SHA256 signature binding the manager's ephemeral
/// PIN-derived 32-byte [approvalKeyB64] to one specific cash movement and its
/// accompanying `auditLogs/{auditLogId}` entry.
///
/// Mirrors `computeCashMovementApprovalSignature` in
/// `functions/src/core/shifts.ts` byte-for-byte.
String computeCashMovementApprovalSignature({
  required String approvalKeyB64,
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
  final keyBytes = base64Decode(approvalKeyB64);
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
  final hmac = Hmac(sha256, keyBytes);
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
    approvalKeyB64: verification.approvalKeyB64,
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
