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

  /// Last observed company `permissionsVersion` (`core-schema §2.7`,
  /// `TAS2-73` AC #1) used to detect server-side module/permission bumps and
  /// refresh device ID token claims within a single pull.
  static const String permissionsVersion = 'permissions_version';

  /// JSON array of enabled company module IDs extracted from the device's
  /// refreshed Firebase Auth custom claims (`mods`).
  static const String enabledModules = 'enabled_modules';

  /// Tracks the normalization version currently indexed in `products_fts`
  /// so existing installs re-index once after normalization updates
  /// (`TAS2-12`).
  static const String productsFtsVersion = 'products_fts_version';

  /// Tracks the normalization version currently indexed in `customers_fts` and
  /// `suppliers_fts` (`TAS2-113`).
  static const String partiesFtsVersion = 'parties_fts_version';

  /// Device-local JSON array of pinned quick-pick favorite product ULIDs for
  /// the POS grid (`TAS2-22`). Never synced to Firestore.
  static const String posFavoriteProductIds = 'pos_favorite_product_ids';

  /// Device-local JSON array of parked/held POS carts (`TAS2-22`,
  /// `docs/plan/steps/11-pos-shifts.md`). Never synced to Firestore.
  static const String posHeldCarts = 'pos_held_carts';

  /// Last successful `listCompanyBranches` directory refresh timestamp (epoch
  /// ms UTC) used to throttle sibling branch directory pulls (`TAS2-41`).
  static const String lastBranchDirectoryPullAt =
      'last_branch_directory_pull_at';

  /// Per-collection full-snapshot completion timestamp key
  /// (`last_full_snapshot_at:<collection>`) so a single failing collection
  /// never forces re-snapshotting healthy collections (`TAS2-78`).
  static String lastFullSnapshotAtFor(String collection) =>
      '$lastFullSnapshotAt:$collection';
}
