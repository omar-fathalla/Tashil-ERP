#!/usr/bin/env bash
# Deploy versioned Tashil ERP BigQuery reporting views (`infra/bigquery/views/*.sql`).
#
# Usage:
#   ./infra/bigquery/deploy-views.sh <PROJECT_ID> [--dry-run]
#
# Optional environment overrides:
#   RAW_DATASET=tashil_erp_raw
#   REPORTS_DATASET=tashil_erp_reports
#   BQ_LOCATION=europe-west1
#   MAX_BYTES_BILLED=100000000

set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <PROJECT_ID> [--dry-run]" >&2
  exit 2
fi

PROJECT_ID="$1"
shift

DRY_RUN=false
for arg in "$@"; do
  case "$arg" in
    --dry-run)
      DRY_RUN=true
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

if [[ ! "$PROJECT_ID" =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]$ ]]; then
  echo "Invalid GCP project id: $PROJECT_ID" >&2
  exit 2
fi

RAW_DATASET="${RAW_DATASET:-tashil_erp_raw}"
REPORTS_DATASET="${REPORTS_DATASET:-tashil_erp_reports}"
BQ_LOCATION="${BQ_LOCATION:-europe-west1}"
MAX_BYTES_BILLED="${MAX_BYTES_BILLED:-100000000}"

for ds in "$RAW_DATASET" "$REPORTS_DATASET"; do
  if [[ ! "$ds" =~ ^[A-Za-z0-9_]+$ ]] || (( ${#ds} < 1 || ${#ds} > 1024 )); then
    echo "Invalid BigQuery dataset name: $ds" >&2
    exit 2
  fi
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VIEWS_DIR="${SCRIPT_DIR}/views"

if [[ "$DRY_RUN" != "true" ]]; then
  if ! command -v bq >/dev/null 2>&1; then
    echo "Missing 'bq' CLI (install Google Cloud SDK first)." >&2
    exit 1
  fi
  echo "Ensuring dataset ${PROJECT_ID}:${REPORTS_DATASET} exists in ${BQ_LOCATION}..."
  if ! bq --project_id="${PROJECT_ID}" show --dataset "${PROJECT_ID}:${REPORTS_DATASET}" >/dev/null 2>&1; then
    bq --project_id="${PROJECT_ID}" --location="${BQ_LOCATION}" mk \
      --dataset \
      --description="Tashil ERP curated BigQuery reporting views (TAS2-80)" \
      "${PROJECT_ID}:${REPORTS_DATASET}"
  fi
fi

shopt -s nullglob
VIEW_FILES=("${VIEWS_DIR}"/*.sql)
if [[ ${#VIEW_FILES[@]} -eq 0 ]]; then
  echo "No SQL views found in ${VIEWS_DIR}" >&2
  exit 1
fi

for view_file in "${VIEW_FILES[@]}"; do
  view_name="$(basename "$view_file")"
  rendered_sql="$(
    sed \
      -e "s/\${PROJECT_ID}/${PROJECT_ID}/g" \
      -e "s/\${RAW_DATASET}/${RAW_DATASET}/g" \
      -e "s/\${REPORTS_DATASET}/${REPORTS_DATASET}/g" \
      "$view_file"
  )"

  if [[ "$DRY_RUN" == "true" ]]; then
    echo "-- [DRY RUN] ${view_name}"
    printf '%s\n\n' "$rendered_sql"
  else
    echo "Deploying ${view_name} -> ${PROJECT_ID}.${REPORTS_DATASET} (${BQ_LOCATION})..."
    printf '%s\n' "$rendered_sql" | bq query \
      --project_id="${PROJECT_ID}" \
      --location="${BQ_LOCATION}" \
      --use_legacy_sql=false \
      --maximum_bytes_billed="${MAX_BYTES_BILLED}" \
      --nouse_cache
  fi
done

if [[ "$DRY_RUN" == "true" ]]; then
  echo "Completed ${#VIEW_FILES[@]} BigQuery reporting views (dry-run)."
else
  echo "Completed ${#VIEW_FILES[@]} BigQuery reporting views."
fi
