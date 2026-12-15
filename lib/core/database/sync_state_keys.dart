/// Canonical `sync_state` key names (`core-schema §6.3`).
abstract final class SyncStateKeys {
  static const String deviceId = 'device_id';
  static const String branchId = 'branch_id';
  static const String invoicePrefix = 'invoice_prefix';
  static const String nextSeq = 'next_seq';
  static const String lastHash = 'last_hash';
  static const String ulidLastMs = 'ulid_last_ms';
  static const String lastPullAt = 'last_pull_at';
  static const String lastFullSnapshotAt = 'last_full_snapshot_at';
  static const String lastPushAt = 'last_push_at';
  static const String clockOffsetMs = 'clock_offset_ms';
  static const String clockSkew = 'clock_skew';
  static const String memberSession = 'member_session';
}
