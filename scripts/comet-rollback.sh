#!/bin/bash
# Comet Rollback — safely roll back .comet.yaml phase (backward only)
# Usage: comet-rollback.sh <change-name> <target-phase> [--dry-run]
#
# Target phases: open, design, build, verify
# Does NOT support forward jumps. archive is a source phase, not a rollback target.
#
# Requires comet-env.sh (sources COMET_STATE).

set -euo pipefail

red() { echo -e "\033[31m$1\033[0m" >&2; }
green() { echo -e "\033[32m$1\033[0m" >&2; }
yellow() { echo -e "\033[33m$1\033[0m" >&2; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
COMET_ENV="${COMET_ENV:-$(find "$SCRIPT_DIR/../../comet/scripts" "$SCRIPT_DIR/../../../comet/scripts" . "$HOME"/.*/skills "$HOME/.config" "$HOME/.gemini" -path '*/comet/scripts/comet-env.sh' -type f -print -quit 2>/dev/null)}"
if [ -z "$COMET_ENV" ] || [ ! -f "$COMET_ENV" ]; then
  red "ERROR: comet-env.sh not found. Ensure the comet skill is installed."
  exit 1
fi
# shellcheck source=/dev/null
. "$COMET_ENV"

DRY_RUN=0
if [[ "${3:-}" == "--dry-run" ]] || [[ "${2:-}" == "--dry-run" ]]; then
  DRY_RUN=1
fi

validate_change_name() {
  local name="$1"
  if [ -z "$name" ]; then
    red "ERROR: Change name cannot be empty"
    exit 1
  fi
  if [[ ! "$name" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    red "ERROR: Invalid change name: '$name'"
    exit 1
  fi
  if [[ "$name" =~ \.\. ]]; then
    red "ERROR: Change name cannot contain '..'"
    exit 1
  fi
}

phase_rank() {
  case "$1" in
    open) echo 1 ;;
    design) echo 2 ;;
    build) echo 3 ;;
    verify) echo 4 ;;
    archive) echo 5 ;;
    *)
      red "ERROR: Unknown phase: '$1'"
      exit 1
      ;;
  esac
}

find_yaml_file() {
  local change_name="$1"
  local active="openspec/changes/$change_name/.comet.yaml"
  local archive_glob="openspec/changes/archive/*-${change_name}/.comet.yaml"

  if [ -f "$active" ]; then
    echo "$active"
    return 0
  fi

  local match
  match=$(find openspec/changes/archive -maxdepth 2 -path "openspec/changes/archive/*-${change_name}/.comet.yaml" -type f 2>/dev/null | head -1 || true)
  if [ -n "$match" ]; then
    echo "$match"
    return 0
  fi

  red "ERROR: .comet.yaml not found for change '$change_name'"
  exit 1
}

find_change_dir() {
  local yaml_file="$1"
  dirname "$yaml_file"
}

unarchive_if_needed() {
  local change_name="$1"
  local change_dir="$2"

  case "$change_dir" in
    openspec/changes/archive/*)
      local base_name
      base_name=$(basename "$change_dir")
      local target_dir="openspec/changes/$change_name"

      if [ -d "$target_dir" ]; then
        red "ERROR: Active change directory already exists: $target_dir"
        red "Resolve the conflict manually before rollback."
        exit 1
      fi

      if [ "$DRY_RUN" -eq 1 ]; then
        yellow "[DRY-RUN] Would move $change_dir -> $target_dir"
      else
        mkdir -p openspec/changes
        mv "$change_dir" "$target_dir"
        green "[UNARCHIVE] Moved $change_dir -> $target_dir"
      fi
      ;;
  esac
}

state_get() {
  bash "$COMET_STATE" get "$1" "$2"
}

state_set() {
  local change_name="$1"
  local field="$2"
  local value="$3"

  if [ "$DRY_RUN" -eq 1 ]; then
    yellow "[DRY-RUN] set $field=$value"
  else
    bash "$COMET_STATE" set "$change_name" "$field" "$value"
  fi
}

apply_resets() {
  local change_name="$1"
  local target_phase="$2"
  local workflow="$3"

  case "$target_phase" in
    open)
      state_set "$change_name" phase open
      state_set "$change_name" archived false
      state_set "$change_name" design_doc null
      state_set "$change_name" plan null
      state_set "$change_name" build_mode null
      state_set "$change_name" isolation null
      state_set "$change_name" verify_mode null
      state_set "$change_name" verify_result pending
      state_set "$change_name" verification_report null
      state_set "$change_name" branch_status pending
      state_set "$change_name" verified_at null
      state_set "$change_name" handoff_context null
      state_set "$change_name" handoff_hash null
      state_set "$change_name" direct_override false
      ;;
    design)
      if [ "$workflow" != "full" ]; then
        red "ERROR: workflow=$workflow has no design phase; rollback target must be open, not design"
        exit 1
      fi
      state_set "$change_name" phase design
      state_set "$change_name" archived false
      state_set "$change_name" plan null
      state_set "$change_name" build_mode null
      state_set "$change_name" isolation null
      state_set "$change_name" verify_mode null
      state_set "$change_name" verify_result pending
      state_set "$change_name" verification_report null
      state_set "$change_name" branch_status pending
      state_set "$change_name" verified_at null
      state_set "$change_name" direct_override false
      ;;
    build)
      state_set "$change_name" phase build
      state_set "$change_name" archived false
      state_set "$change_name" verify_result pending
      state_set "$change_name" verification_report null
      state_set "$change_name" branch_status pending
      state_set "$change_name" verified_at null
      ;;
    verify)
      state_set "$change_name" phase verify
      state_set "$change_name" archived false
      state_set "$change_name" verify_result pending
      state_set "$change_name" verification_report null
      state_set "$change_name" branch_status pending
      state_set "$change_name" verified_at null
      ;;
    *)
      red "ERROR: Invalid rollback target: '$target_phase'"
      red "Valid targets: open, design, build, verify"
      exit 1
      ;;
  esac
}

CHANGE_NAME="${1:-}"
TARGET_PHASE="${2:-}"

if [ -z "$CHANGE_NAME" ] || [ -z "$TARGET_PHASE" ] || [ "$TARGET_PHASE" = "--dry-run" ]; then
  red "Usage: comet-rollback.sh <change-name> <target-phase> [--dry-run]"
  red "Target phases: open, design, build, verify"
  exit 1
fi

validate_change_name "$CHANGE_NAME"
case "$TARGET_PHASE" in
  open|design|build|verify) ;;
  *)
    red "ERROR: Invalid target phase '$TARGET_PHASE'"
    red "Rollback targets: open, design, build, verify (not archive)"
    exit 1
    ;;
esac

YAML_FILE=$(find_yaml_file "$CHANGE_NAME")
CHANGE_DIR=$(find_change_dir "$YAML_FILE")

CURRENT_PHASE=$(grep '^phase:' "$YAML_FILE" | sed 's/^phase: *//')
WORKFLOW=$(grep '^workflow:' "$YAML_FILE" | sed 's/^workflow: *//')

CURRENT_RANK=$(phase_rank "$CURRENT_PHASE")
TARGET_RANK=$(phase_rank "$TARGET_PHASE")

if [ "$TARGET_RANK" -ge "$CURRENT_RANK" ]; then
  red "ERROR: Rollback blocked — target phase '$TARGET_PHASE' ($TARGET_RANK) must be earlier than current '$CURRENT_PHASE' ($CURRENT_RANK)"
  red "This skill only rolls BACK. Use normal Comet flow (/comet, transition) to advance."
  exit 1
fi

echo "=== Comet Rollback: $CHANGE_NAME ===" >&2
echo "  workflow:  $WORKFLOW" >&2
echo "  current:   $CURRENT_PHASE" >&2
echo "  target:    $TARGET_PHASE" >&2
echo "  yaml:      $YAML_FILE" >&2
if [ "$DRY_RUN" -eq 1 ]; then
  yellow "  mode:      dry-run" >&2
fi
echo "" >&2

unarchive_if_needed "$CHANGE_NAME" "$CHANGE_DIR"

if [ "$DRY_RUN" -eq 0 ] && [[ "$CHANGE_DIR" == openspec/changes/archive/* ]]; then
  YAML_FILE="openspec/changes/$CHANGE_NAME/.comet.yaml"
fi

apply_resets "$CHANGE_NAME" "$TARGET_PHASE" "$WORKFLOW"

if [ "$DRY_RUN" -eq 0 ]; then
  echo "" >&2
  green "=== Rollback complete ===" >&2
  green "  phase=$(state_get "$CHANGE_NAME" phase)" >&2
  green "  archived=$(state_get "$CHANGE_NAME" archived)" >&2
  yellow "Next: run 'bash \"$COMET_STATE\" check $CHANGE_NAME $TARGET_PHASE' to verify entry requirements." >&2
  yellow "Then invoke the matching Comet stage skill (e.g. /comet-design, /comet-build)." >&2
fi
