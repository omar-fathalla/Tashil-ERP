import type { DeviceSummary } from '../models/admin.models';

export const DAY_MS = 24 * 60 * 60 * 1000;
export const STALE_SYNC_THRESHOLD_MS = DAY_MS;

/** Formats epoch ms into `yyyyMMdd` in `Africa/Cairo` timezone. */
export function cairoBusinessDayFromMs(ms: number): string {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Cairo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(new Date(ms));
  const y = parts.find((p) => p.type === 'year')?.value ?? '1970';
  const m = parts.find((p) => p.type === 'month')?.value ?? '01';
  const d = parts.find((p) => p.type === 'day')?.value ?? '01';
  return `${y}${m}${d}`;
}

/** Shifts a `yyyyMMdd` business day by `deltaDays` (calendar UTC arithmetic on noon). */
export function shiftBusinessDay(businessDay: string, deltaDays: number): string {
  if (businessDay.length !== 8) {
    return businessDay;
  }
  const y = Number(businessDay.slice(0, 4));
  const m = Number(businessDay.slice(4, 6)) - 1;
  const d = Number(businessDay.slice(6, 8));
  const shifted = new Date(Date.UTC(y, m, d + deltaDays, 12, 0, 0));
  const yy = String(shifted.getUTCFullYear()).padStart(4, '0');
  const mm = String(shifted.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(shifted.getUTCDate()).padStart(2, '0');
  return `${yy}${mm}${dd}`;
}

/** Formats epoch ms into `YYYY-MM-DD HH:mm` (Africa/Cairo, Western digits). */
export function formatCairoDateTime(ms: number | null | undefined): string {
  if (ms == null || !Number.isFinite(ms) || ms <= 0) {
    return 'لم يزامن بعد';
  }
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Cairo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).formatToParts(new Date(ms));
  const y = parts.find((p) => p.type === 'year')?.value ?? '1970';
  const m = parts.find((p) => p.type === 'month')?.value ?? '01';
  const d = parts.find((p) => p.type === 'day')?.value ?? '01';
  const hh = parts.find((p) => p.type === 'hour')?.value ?? '00';
  const mm = parts.find((p) => p.type === 'minute')?.value ?? '00';
  return `${y}-${m}-${d} ${hh}:${mm}`;
}

/**
 * Returns `true` when an active POS device has never synced or has not pushed
 * in more than 24 hours (`TAS2-51` AC #3).
 */
export function isDeviceSyncStale(device: DeviceSummary, nowMs: number): boolean {
  if (device.status !== 'active') {
    return false;
  }
  const lastPush = device.lastPushAtMs;
  if (lastPush == null || !Number.isFinite(lastPush) || lastPush <= 0) {
    return true;
  }
  return nowMs - lastPush > STALE_SYNC_THRESHOLD_MS;
}

/** Human-readable Arabic elapsed time since last sync (Western digits). */
export function formatSyncAgeLabel(
  lastPushAtMs: number | null | undefined,
  nowMs: number,
): string {
  if (lastPushAtMs == null || !Number.isFinite(lastPushAtMs) || lastPushAtMs <= 0) {
    return 'لم يرفع بعد';
  }
  const diffMs = Math.max(0, nowMs - lastPushAtMs);
  const diffMinutes = Math.floor(diffMs / 60_000);
  if (diffMinutes < 1) {
    return 'الآن';
  }
  if (diffMinutes < 60) {
    return `منذ ${diffMinutes} دقيقة`;
  }
  const diffHours = Math.floor(diffMinutes / 60);
  if (diffHours < 24) {
    return `منذ ${diffHours} ساعة`;
  }
  const diffDays = Math.floor(diffHours / 24);
  return `منذ ${diffDays} يوم`;
}
