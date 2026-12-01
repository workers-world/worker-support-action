#!/usr/bin/env bash
# Staggered fan-out when opening many Cloudflare npm-deps PRs across the org.
# Sourced from bump-cloudflare-npm-deps.sh (not executed standalone).
set -euo pipefail

# Defaults: ~6 PRs per wave, then wait for downstream gate/verify capacity.
FANOUT_BATCH_SIZE="${FANOUT_BATCH_SIZE:-6}"
FANOUT_BATCH_MIN_WAIT_SECONDS="${FANOUT_BATCH_MIN_WAIT_SECONDS:-180}"
FANOUT_BATCH_MAX_WAIT_SECONDS="${FANOUT_BATCH_MAX_WAIT_SECONDS:-1200}"
FANOUT_BATCH_CHECK_POLL_SECONDS="${FANOUT_BATCH_CHECK_POLL_SECONDS:-30}"
# Fraction of batch PRs whose checks must reach a terminal state (0.0–1.0).
FANOUT_BATCH_CHECK_DONE_RATIO="${FANOUT_BATCH_CHECK_DONE_RATIO:-0.8}"
FANOUT_WAIT_FOR_CHECKS="${FANOUT_WAIT_FOR_CHECKS:-1}"

_FANOUT_PR_COUNT_IN_BATCH=0
_FANOUT_BATCH_INDEX=0
_FANOUT_CURRENT_BATCH_REPOS=()
_FANOUT_CURRENT_BATCH_URLS=()

fanout_batching_active() {
  [[ "${FANOUT_BATCHING:-1}" -eq 1 ]]
}

fanout_reset_state() {
  _FANOUT_PR_COUNT_IN_BATCH=0
  _FANOUT_BATCH_INDEX=0
  _FANOUT_CURRENT_BATCH_REPOS=()
  _FANOUT_CURRENT_BATCH_URLS=()
}

fanout_log_config() {
  if fanout_batching_active; then
    echo "FANOUT config: batch_size=${FANOUT_BATCH_SIZE} min_wait_s=${FANOUT_BATCH_MIN_WAIT_SECONDS} max_wait_s=${FANOUT_BATCH_MAX_WAIT_SECONDS} wait_for_checks=${FANOUT_WAIT_FOR_CHECKS} done_ratio=${FANOUT_BATCH_CHECK_DONE_RATIO} dry_run=${DRY_RUN:-0}" >&2
  else
    echo "FANOUT config: batching disabled" >&2
  fi
}

_pr_url_to_repo_num() {
  local url="$1"
  local path repo pr_num
  path="${url#https://github.com/}"
  path="${path#http://github.com/}"
  repo="${path%%/pull/*}"
  pr_num="${path##*/pull/}"
  pr_num="${pr_num%%/*}"
  if [[ -z "$repo" || -z "$pr_num" || ! "$pr_num" =~ ^[0-9]+$ ]]; then
    return 1
  fi
  printf '%s %s\n' "$repo" "$pr_num"
}

_check_rollup_terminal() {
  local status="$1"
  case "$status" in
    SUCCESS|FAILURE|NEUTRAL|CANCELLED|TIMED_OUT|ACTION_REQUIRED|SKIPPED|STALE)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

# Return 0 when enough batch PRs have terminal check rollup (or gh unavailable → skip poll).
fanout_batch_checks_mostly_done() {
  local url repo pr_num line json pending done=0 total=0
  if ! command -v gh >/dev/null 2>&1 || [[ -z "${GH_TOKEN:-}" ]]; then
    echo "FANOUT_WAIT checks: gh/GH_TOKEN unavailable, skip poll" >&2
    return 0
  fi
  for url in "$@"; do
    line="$(_pr_url_to_repo_num "$url")" || continue
    repo="${line%% *}"
    pr_num="${line##* }"
    json="$(gh pr view "$pr_num" --repo "$repo" --json statusCheckRollup 2>/dev/null || echo '{}')"
    pending="$(jq -r '[.statusCheckRollup[]? | select((.state // "PENDING") == "PENDING" or (.state // "") == "IN_PROGRESS" or (.state // "") == "QUEUED" or (.state // "") == "WAITING")] | length' <<<"$json" 2>/dev/null || echo 1)"
    total=$((total + 1))
    if [[ "${pending:-1}" -eq 0 ]]; then
      done=$((done + 1))
    fi
  done
  if [[ "$total" -eq 0 ]]; then
    echo "FANOUT_WAIT checks: no pollable PRs (total=0)" >&2
    return 0
  fi
  echo "FANOUT_WAIT checks: done=${done}/${total} (need ratio>=${FANOUT_BATCH_CHECK_DONE_RATIO})" >&2
  awk -v d="$done" -v t="$total" -v r="$FANOUT_BATCH_CHECK_DONE_RATIO" 'BEGIN { exit (t>0 && d/t >= r) ? 0 : 1 }'
}

wait_for_fanout_batch_capacity() {
  local -a urls=("$@")
  local waited=0 min_w max_w poll

  min_w="$FANOUT_BATCH_MIN_WAIT_SECONDS"
  max_w="$FANOUT_BATCH_MAX_WAIT_SECONDS"
  poll="$FANOUT_BATCH_CHECK_POLL_SECONDS"
  if [[ "${DRY_RUN:-0}" -eq 1 ]]; then
    min_w=0
    max_w=0
  fi

  echo "FANOUT_WAIT start prs=${#urls[@]} min_wait_s=${min_w} max_wait_s=${max_w} wait_for_checks=${FANOUT_WAIT_FOR_CHECKS}" >&2
  if [[ ${#urls[@]} -eq 0 ]]; then
    echo "FANOUT_WAIT end (empty batch)" >&2
    return 0
  fi
  if [[ "$min_w" -gt 0 ]]; then
    echo "FANOUT_WAIT sleeping min_wait_s=${min_w}" >&2
    sleep "$min_w"
    waited=$((waited + min_w))
  fi

  if [[ "${FANOUT_WAIT_FOR_CHECKS:-0}" -eq 0 || "${DRY_RUN:-0}" -eq 1 ]]; then
    echo "FANOUT_WAIT end mode=fixed_interval waited_s=${waited}" >&2
    return 0
  fi

  while [[ "$waited" -lt "$max_w" ]]; do
    if fanout_batch_checks_mostly_done "${urls[@]}"; then
      echo "FANOUT_WAIT end mode=checks_satisfied waited_s=${waited}" >&2
      return 0
    fi
    if [[ $((waited + poll)) -ge "$max_w" ]]; then
      break
    fi
    echo "FANOUT_WAIT polling sleep_s=${poll} waited_s=${waited}" >&2
    sleep "$poll"
    waited=$((waited + poll))
  done
  echo "FANOUT_WAIT end mode=max_wait_reached waited_s=${waited}" >&2
  return 0
}

_emit_fanout_batch_boundary() {
  local action="$1"
  _FANOUT_BATCH_INDEX=$((_FANOUT_BATCH_INDEX + 1))
  local repos_csv urls_csv
  repos_csv="$(IFS=,; echo "${_FANOUT_CURRENT_BATCH_REPOS[*]}")"
  urls_csv="$(IFS=,; echo "${_FANOUT_CURRENT_BATCH_URLS[*]}")"
  echo "FANOUT_BATCH batch=${_FANOUT_BATCH_INDEX} action=${action} pr_count=${_FANOUT_PR_COUNT_IN_BATCH} repos=${repos_csv} pr_urls=${urls_csv}" >&2
  if [[ "$action" == "wait_before_next" ]]; then
    wait_for_fanout_batch_capacity "${_FANOUT_CURRENT_BATCH_URLS[@]}"
  fi
  _FANOUT_PR_COUNT_IN_BATCH=0
  _FANOUT_CURRENT_BATCH_REPOS=()
  _FANOUT_CURRENT_BATCH_URLS=()
}

# Call after each successful PR open (or dry-run PR line).
fanout_note_pr_opened() {
  local repo_name="$1"
  local pr_url="$2"
  if ! fanout_batching_active; then
    return 0
  fi
  _FANOUT_CURRENT_BATCH_REPOS+=("$repo_name")
  _FANOUT_CURRENT_BATCH_URLS+=("$pr_url")
  _FANOUT_PR_COUNT_IN_BATCH=$((_FANOUT_PR_COUNT_IN_BATCH + 1))
  if [[ "$_FANOUT_PR_COUNT_IN_BATCH" -ge "$FANOUT_BATCH_SIZE" ]]; then
    _emit_fanout_batch_boundary "wait_before_next"
  fi
}

fanout_flush_remaining_batch() {
  if ! fanout_batching_active; then
    return 0
  fi
  if [[ "$_FANOUT_PR_COUNT_IN_BATCH" -gt 0 ]]; then
    _emit_fanout_batch_boundary "final_partial"
  fi
}