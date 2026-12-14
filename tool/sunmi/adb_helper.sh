#!/usr/bin/env bash
# =============================================================================
# Tashil ERP — SUNMI V3 Manual QA ADB Helper (TAS2-99)
# =============================================================================
# Portable Bash 3.2+ helper for installing APKs, granting runtime permissions,
# measuring cold start / RAM, and collecting logcat, screen recordings, and
# battery stats from a USB-connected SUNMI V3 (Mac or Zeiad laptop via ADB).
#
# Usage:
#   ./tool/sunmi/adb_helper.sh [global options] <command> [command options]
#   ./tool/sunmi/adb_helper.sh help
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

FLAVOR="dev"
PACKAGE_OVERRIDE=""
SERIAL=""
OUT_DIR=""
DRY_RUN=0

usage() {
  cat <<'EOF'
Tashil ERP — SUNMI V3 ADB Helper (TAS2-99)

Usage:
  ./tool/sunmi/adb_helper.sh [global options] <command> [command options]

Global options:
  -s, --serial <id>       Target ADB device serial (optional if only 1 device connected)
      --flavor <dev|prod> App flavor: dev -> com.tashil.erp.dev (default), prod -> com.tashil.erp
      --package <id>      Explicit Android applicationId (overrides --flavor)
      --out-dir <dir>     Output folder for logs/captures (default: build/sunmi-qa/<timestamp>)
      --dry-run           Print adb commands without executing them
  -h, --help              Show this help message

Commands:
  install [apk-path]      Install APK with `adb install -r -d`. Defaults to
                          build/app/outputs/flutter-apk/app-dev-debug.apk (dev) or
                          build/app/outputs/flutter-apk/app-prod-release.apk (prod).
  grant-permissions       Grant runtime POS permissions (CAMERA, BLUETOOTH_*, POST_NOTIFICATIONS).
  logcat [options]        Collect logcat to <out-dir>/logcat-<flavor>.txt.
                          Options: --duration <sec> (wait N sec, then dump with -d; default: instant -d dump)
                                   --clear (clear logcat buffer before waiting/capturing)
  screenrecord [options]  Record device screen to <out-dir>/screenrecord-<timestamp>.mp4.
                          Options: --duration <sec> (default: 60, max: 180)
                                   --bit-rate <bps> (default: 4000000)
  battery [--reset]       Dump battery & batterystats to <out-dir>/battery-<flavor>.txt
                          (or pass --reset to clear stats before a soak run).
  cold-start [--runs N]   Force-stop and measure N cold launches via `am start -W -S` (default: 3).
  meminfo                 Capture `dumpsys meminfo <pkg>` to <out-dir>/meminfo-<flavor>.txt.
  device-info             Capture SUNMI model, Android/API version, display, RAM, storage.
  reverse                 Set up `adb reverse` for local Firebase Emulators (9099, 8080, 5001).
  help                    Show this help message.

Examples:
  ./tool/sunmi/adb_helper.sh install
  ./tool/sunmi/adb_helper.sh grant-permissions
  ./tool/sunmi/adb_helper.sh cold-start --runs 3
  ./tool/sunmi/adb_helper.sh meminfo
  ./tool/sunmi/adb_helper.sh logcat --duration 15
  ./tool/sunmi/adb_helper.sh screenrecord --duration 45
  ./tool/sunmi/adb_helper.sh battery
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

resolve_package() {
  if [ -n "${PACKAGE_OVERRIDE}" ]; then
    printf '%s' "${PACKAGE_OVERRIDE}"
    return
  fi
  case "${FLAVOR}" in
    dev) printf 'com.tashil.erp.dev' ;;
    prod) printf 'com.tashil.erp' ;;
    *) die "Unknown --flavor '${FLAVOR}'. Expected 'dev' or 'prod'." ;;
  esac
}

default_apk_path() {
  case "${FLAVOR}" in
    dev) printf '%s/build/app/outputs/flutter-apk/app-dev-debug.apk' "${REPO_ROOT}" ;;
    prod) printf '%s/build/app/outputs/flutter-apk/app-prod-release.apk' "${REPO_ROOT}" ;;
    *) die "Unknown --flavor '${FLAVOR}'. Expected 'dev' or 'prod'." ;;
  esac
}

ensure_out_dir() {
  if [ -z "${OUT_DIR}" ]; then
    OUT_DIR="${REPO_ROOT}/build/sunmi-qa/$(date +%Y%m%d-%H%M%S)"
  fi
  if [ "${DRY_RUN}" -eq 0 ]; then
    mkdir -p "${OUT_DIR}"
  fi
}

require_adb() {
  if [ "${DRY_RUN}" -eq 1 ]; then
    return
  fi
  if ! command -v adb >/dev/null 2>&1; then
    die "'adb' not found on PATH. Install Android platform-tools first."
  fi
  if [ -z "${SERIAL}" ]; then
    local devices_output
    local count
    devices_output="$(adb devices | awk 'NR>1 && $2=="device" {print $1}')"
    count="$(printf '%s\n' "${devices_output}" | awk 'NF {c++} END {print c+0}')"
    if [ "${count}" -eq 0 ]; then
      die "No authorized ADB devices connected. Plug in SUNMI V3, enable USB debugging, and verify with 'adb devices'."
    elif [ "${count}" -gt 1 ]; then
      printf 'Connected devices:\n%s\n' "${devices_output}" >&2
      die "Multiple ADB devices connected. Re-run with --serial <id>."
    fi
    SERIAL="${devices_output}"
  fi
}

run_adb() {
  if [ -n "${SERIAL}" ]; then
    if [ "${DRY_RUN}" -eq 1 ]; then
      printf '[dry-run] adb -s %s' "${SERIAL}"
      printf ' %q' "$@"
      printf '\n'
      return 0
    fi
    adb -s "${SERIAL}" "$@"
  else
    if [ "${DRY_RUN}" -eq 1 ]; then
      printf '[dry-run] adb'
      printf ' %q' "$@"
      printf '\n'
      return 0
    fi
    adb "$@"
  fi
}

cmd_install() {
  local apk_path="${1:-}"
  if [ -z "${apk_path}" ]; then
    apk_path="$(default_apk_path)"
  fi
  if [ "${DRY_RUN}" -eq 0 ] && [ ! -f "${apk_path}" ]; then
    printf 'ERROR: APK not found at %s.\n' "${apk_path}" >&2
    if [ "${FLAVOR}" = "dev" ]; then
      printf 'Build it first on the Mac:\n  flutter build apk --debug --flavor dev -t lib/main_dev.dart\n' >&2
    else
      printf 'Build it first on the Mac:\n  flutter build apk --release --flavor prod -t lib/main_prod.dart\n' >&2
    fi
    exit 1
  fi
  require_adb
  printf 'Installing %s onto %s...\n' "${apk_path}" "${SERIAL:-<device>}"
  run_adb install -r -d "${apk_path}"
}

cmd_grant_permissions() {
  local pkg
  pkg="$(resolve_package)"
  require_adb

  local permissions=(
    "android.permission.CAMERA"
    "android.permission.BLUETOOTH_CONNECT"
    "android.permission.BLUETOOTH_SCAN"
    "android.permission.POST_NOTIFICATIONS"
  )

  printf 'Granting runtime permissions for %s...\n' "${pkg}"
  local perm
  for perm in "${permissions[@]}"; do
    if [ "${DRY_RUN}" -eq 1 ]; then
      run_adb shell pm grant "${pkg}" "${perm}"
    else
      local err_out
      if err_out="$(run_adb shell pm grant "${pkg}" "${perm}" 2>&1)"; then
        printf '  [granted] %s\n' "${perm}"
      else
        printf '  [skipped] %s (%s)\n' "${perm}" "$(printf '%s' "${err_out}" | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
      fi
    fi
  done
}

cmd_logcat() {
  local duration=""
  local clear_first=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --duration)
        [ "$#" -ge 2 ] || die "--duration requires a number of seconds"
        duration="$2"
        shift 2
        ;;
      --clear)
        clear_first=1
        shift
        ;;
      *)
        die "Unknown option for logcat: $1"
        ;;
    esac
  done

  if [ -n "${duration}" ]; then
    case "${duration}" in
      *[!0-9]*|"") die "--duration must be a positive integer (seconds)" ;;
    esac
  fi

  require_adb
  ensure_out_dir
  local out_file="${OUT_DIR}/logcat-${FLAVOR}.txt"

  if [ "${clear_first}" -eq 1 ]; then
    run_adb logcat -c
  fi

  if [ -n "${duration}" ]; then
    printf 'Waiting %s seconds before dumping logcat -> %s\n' "${duration}" "${out_file}"
    if [ "${DRY_RUN}" -eq 1 ]; then
      printf '[dry-run] sleep %s\n' "${duration}"
      run_adb logcat -d -v threadtime
      printf '[dry-run] (would write to %s)\n' "${out_file}"
      return 0
    fi
    sleep "${duration}"
    run_adb logcat -d -v threadtime > "${out_file}"
  else
    printf 'Dumping logcat snapshot -> %s\n' "${out_file}"
    if [ "${DRY_RUN}" -eq 1 ]; then
      run_adb logcat -d -v threadtime
      printf '[dry-run] (would write to %s)\n' "${out_file}"
      return 0
    fi
    run_adb logcat -d -v threadtime > "${out_file}"
  fi

  printf 'Saved logcat (%s lines): %s\n' "$(wc -l < "${out_file}" | tr -d ' ')" "${out_file}"
}

cmd_screenrecord() {
  local duration=60
  local bit_rate=4000000
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --duration)
        [ "$#" -ge 2 ] || die "--duration requires seconds (1..180)"
        duration="$2"
        shift 2
        ;;
      --bit-rate)
        [ "$#" -ge 2 ] || die "--bit-rate requires bits per second"
        bit_rate="$2"
        shift 2
        ;;
      *)
        die "Unknown option for screenrecord: $1"
        ;;
    esac
  done

  case "${duration}" in
    *[!0-9]*|"") die "--duration must be an integer between 1 and 180" ;;
  esac
  if [ "${duration}" -lt 1 ] || [ "${duration}" -gt 180 ]; then
    die "Android screenrecord supports --duration between 1 and 180 seconds"
  fi

  require_adb
  ensure_out_dir
  local remote_path="/sdcard/tashil_screenrecord.mp4"
  local local_file="${OUT_DIR}/screenrecord-${FLAVOR}-$(date +%H%M%S).mp4"

  printf 'Recording screen for up to %ss (press Ctrl+C to stop early)...\n' "${duration}"
  if [ "${DRY_RUN}" -eq 1 ]; then
    run_adb shell screenrecord --time-limit "${duration}" --bit-rate "${bit_rate}" "${remote_path}"
    run_adb pull "${remote_path}" "${local_file}"
    run_adb shell rm -f "${remote_path}"
    return 0
  fi

  # Allow Ctrl+C to end recording cleanly, then wait for MP4 moov flush on Android 13 Go.
  set +e
  trap ':' INT
  run_adb shell screenrecord --time-limit "${duration}" --bit-rate "${bit_rate}" "${remote_path}"
  trap - INT
  set -e

  sleep 2
  local prev_size=""
  local cur_size=""
  local attempt=0
  while [ "${attempt}" -lt 5 ]; do
    cur_size="$(run_adb shell ls -l "${remote_path}" 2>/dev/null | awk '{print $5}' | tr -d '\r')"
    if [ -n "${cur_size}" ] && [ "${cur_size}" = "${prev_size}" ] && [ "${cur_size}" != "0" ]; then
      break
    fi
    prev_size="${cur_size}"
    sleep 1
    attempt=$((attempt + 1))
  done

  run_adb pull "${remote_path}" "${local_file}"
  run_adb shell rm -f "${remote_path}"
  printf 'Saved screen recording: %s\n' "${local_file}"
}

cmd_battery() {
  local reset_stats=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --reset)
        reset_stats=1
        shift
        ;;
      *)
        die "Unknown option for battery: $1"
        ;;
    esac
  done

  local pkg
  pkg="$(resolve_package)"
  require_adb

  if [ "${reset_stats}" -eq 1 ]; then
    printf 'Resetting Android batterystats before soak run...\n'
    run_adb shell dumpsys batterystats --reset
    return 0
  fi

  ensure_out_dir
  local out_file="${OUT_DIR}/battery-${FLAVOR}.txt"
  printf 'Dumping battery status & batterystats for %s -> %s\n' "${pkg}" "${out_file}"

  if [ "${DRY_RUN}" -eq 1 ]; then
    run_adb shell dumpsys battery
    run_adb shell dumpsys batterystats --charged "${pkg}"
    printf '[dry-run] (would write to %s)\n' "${out_file}"
    return 0
  fi

  {
    printf '=== dumpsys battery (%s) ===\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    run_adb shell dumpsys battery
    printf '\n=== dumpsys batterystats --charged %s ===\n' "${pkg}"
    run_adb shell dumpsys batterystats --charged "${pkg}"
  } > "${out_file}"
  printf 'Saved battery dump: %s\n' "${out_file}"
}

cmd_cold_start() {
  local runs=3
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --runs)
        [ "$#" -ge 2 ] || die "--runs requires a positive integer"
        runs="$2"
        shift 2
        ;;
      *)
        die "Unknown option for cold-start: $1"
        ;;
    esac
  done

  case "${runs}" in
    *[!0-9]*|"") die "--runs must be a positive integer" ;;
  esac
  if [ "${runs}" -lt 1 ]; then
    die "--runs must be >= 1"
  fi

  local pkg
  pkg="$(resolve_package)"
  local component="${pkg}/com.tashil.erp.MainActivity"
  require_adb

  printf 'Measuring %s cold start(s) for %s...\n' "${runs}" "${component}"
  local i=1
  while [ "${i}" -le "${runs}" ]; do
    if [ "${DRY_RUN}" -eq 1 ]; then
      run_adb shell am force-stop "${pkg}"
      run_adb shell am start -W -S "${component}"
    else
      run_adb shell am force-stop "${pkg}"
      sleep 1
      local start_out
      start_out="$(run_adb shell am start -W -S "${component}")"
      local total_ms
      total_ms="$(printf '%s\n' "${start_out}" | awk -F': ' '/TotalTime/ {print $2; exit}' | tr -d '\r')"
      printf '  Run %d: TotalTime=%s ms\n' "${i}" "${total_ms:-unknown}"
    fi
    i=$((i + 1))
  done
}

cmd_meminfo() {
  local pkg
  pkg="$(resolve_package)"
  require_adb
  ensure_out_dir
  local out_file="${OUT_DIR}/meminfo-${FLAVOR}.txt"

  printf 'Capturing dumpsys meminfo for %s -> %s\n' "${pkg}" "${out_file}"
  if [ "${DRY_RUN}" -eq 1 ]; then
    run_adb shell dumpsys meminfo "${pkg}"
    printf '[dry-run] (would write to %s)\n' "${out_file}"
    return 0
  fi

  run_adb shell dumpsys meminfo "${pkg}" > "${out_file}"
  grep -E 'TOTAL PSS|Native Heap|Dalvik Heap' "${out_file}" | head -n 5 || true
  printf 'Saved meminfo: %s\n' "${out_file}"
}

cmd_device_info() {
  require_adb
  ensure_out_dir
  local out_file="${OUT_DIR}/device-info.txt"

  printf 'Collecting SUNMI V3 device info -> %s\n' "${out_file}"
  if [ "${DRY_RUN}" -eq 1 ]; then
    run_adb shell getprop ro.product.manufacturer
    run_adb shell getprop ro.product.model
    run_adb shell getprop ro.build.version.release
    run_adb shell getprop ro.build.version.sdk
    run_adb shell wm size
    run_adb shell wm density
    printf '[dry-run] (would write to %s)\n' "${out_file}"
    return 0
  fi

  {
    printf 'Captured: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'Serial: %s\n' "${SERIAL}"
    printf 'Manufacturer: %s\n' "$(run_adb shell getprop ro.product.manufacturer | tr -d '\r')"
    printf 'Model: %s\n' "$(run_adb shell getprop ro.product.model | tr -d '\r')"
    printf 'Android Release: %s (API %s)\n' \
      "$(run_adb shell getprop ro.build.version.release | tr -d '\r')" \
      "$(run_adb shell getprop ro.build.version.sdk | tr -d '\r')"
    printf 'Build Fingerprint: %s\n' "$(run_adb shell getprop ro.build.fingerprint | tr -d '\r')"
    run_adb shell wm size | tr -d '\r'
    run_adb shell wm density | tr -d '\r'
    printf '\n=== Memory ===\n'
    run_adb shell head -n 5 /proc/meminfo | tr -d '\r'
    printf '\n=== Storage (/data) ===\n'
    run_adb shell df -h /data | tr -d '\r'
  } > "${out_file}"
  cat "${out_file}"
}

cmd_reverse() {
  require_adb
  printf 'Forwarding local Firebase Emulator ports (9099 Auth, 8080 Firestore, 5001 Functions)...\n'
  run_adb reverse tcp:9099 tcp:9099
  run_adb reverse tcp:8080 tcp:8080
  run_adb reverse tcp:5001 tcp:5001
}

main() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -s|--serial)
        [ "$#" -ge 2 ] || die "$1 requires a device serial"
        SERIAL="$2"
        shift 2
        ;;
      --flavor)
        [ "$#" -ge 2 ] || die "--flavor requires 'dev' or 'prod'"
        FLAVOR="$2"
        shift 2
        ;;
      --package)
        [ "$#" -ge 2 ] || die "--package requires an applicationId"
        PACKAGE_OVERRIDE="$2"
        shift 2
        ;;
      --out-dir)
        [ "$#" -ge 2 ] || die "--out-dir requires a directory path"
        OUT_DIR="$2"
        shift 2
        ;;
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      --)
        shift
        break
        ;;
      -*)
        die "Unknown global option: $1 (run '$0 help' for usage)"
        ;;
      *)
        break
        ;;
    esac
  done

  local cmd="${1:-help}"
  if [ "$#" -gt 0 ]; then
    shift
  fi

  case "${cmd}" in
    install) cmd_install "$@" ;;
    grant-permissions) cmd_grant_permissions "$@" ;;
    logcat) cmd_logcat "$@" ;;
    screenrecord) cmd_screenrecord "$@" ;;
    battery) cmd_battery "$@" ;;
    cold-start) cmd_cold_start "$@" ;;
    meminfo) cmd_meminfo "$@" ;;
    device-info) cmd_device_info "$@" ;;
    reverse) cmd_reverse "$@" ;;
    help) usage ;;
    *) die "Unknown command '${cmd}'. Run '$0 help' for usage." ;;
  esac
}

main "$@"
