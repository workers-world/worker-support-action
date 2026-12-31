#!/usr/bin/env bash
# Regression: process_one must not abort under set -e when captured stdout has no PR_URL line.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=vuln-scan-remote-lib.sh
source "$SCRIPT_DIR/vuln-scan-remote-lib.sh"

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

# Mirrors run_remote_apply process_one classification (rc + captured stdout).
classify_remote_apply_capture() {
  local rc="$1"
  local out="$2"
  local pr_line
  pr_line="$(extract_pr_url_line_from_capture "$out")"
  if [[ "$rc" -eq 0 && "$pr_line" == PR_URL:http* ]]; then
    echo pr
  elif [[ "$rc" -eq 4 ]]; then
    echo block
  elif [[ "$rc" -eq 2 ]]; then
    echo fail
  else
    echo skip
  fi
}

[[ -z "$(extract_pr_url_line_from_capture "")" ]] \
  || fail "empty capture should yield empty PR_URL line"

# set -e: no match must not exit (this script would have died on the next lines).
[[ -z "$(extract_pr_url_line_from_capture $'branch set up to track origin/foo\nEverything up-to-date')" ]] \
  || fail "push noise without PR_URL should yield empty line"

mixed=$'To https://github.com/workers-world/foo.git\n * [new branch]      chore/fix-vulnerable-deps-2099 -> chore/fix-vulnerable-deps-2099\nPR_URL:https://github.com/workers-world/foo/pull/99'
line="$(extract_pr_url_line_from_capture "$mixed")"
[[ "$line" == "PR_URL:https://github.com/workers-world/foo/pull/99" ]] \
  || fail "expected PR_URL line from mixed stdout, got: $line"

[[ "$(classify_remote_apply_capture 1 '')" == skip ]] \
  || fail "rc=1 skip path should classify as skip without PR_URL"
[[ "$(classify_remote_apply_capture 1 'stderr-only noise')" == skip ]] \
  || fail "rc=1 with non-PR stdout should stay skip"

[[ "$(classify_remote_apply_capture 2 '')" == fail ]] \
  || fail "rc=2 fail path should classify as fail without PR_URL"
[[ "$(classify_remote_apply_capture 4 '')" == block ]] \
  || fail "rc=4 block path should classify as block without PR_URL"

[[ "$(classify_remote_apply_capture 0 "$mixed")" == pr ]] \
  || fail "rc=0 with PR_URL line should classify as pr"

readonly VULN_DEPS_PR_TITLE='fix: bump vulnerable npm deps to patched versions'

plan="$(classify_vuln_branch_pr_plan 'chore/fix-vulnerable-deps-2099' "$VULN_DEPS_PR_TITLE" '[]')"
[[ "$plan" == create ]] || fail "no open PR should plan create, got: $plan"

reuse_json='[{"number":1,"title":"fix: bump vulnerable npm deps to patched versions","headRefName":"chore/fix-vulnerable-deps-2099","url":"https://github.com/workers-world/foo/pull/42"}]'
plan="$(classify_vuln_branch_pr_plan 'chore/fix-vulnerable-deps-2099' "$VULN_DEPS_PR_TITLE" "$reuse_json")"
[[ "$plan" == "reuse:https://github.com/workers-world/foo/pull/42" ]] \
  || fail "open vuln PR should plan reuse, got: $plan"

bad_json='[{"number":2,"title":"feat: something else","headRefName":"chore/fix-vulnerable-deps-2099","url":"https://github.com/workers-world/foo/pull/77"}]'
plan="$(classify_vuln_branch_pr_plan 'chore/fix-vulnerable-deps-2099' "$VULN_DEPS_PR_TITLE" "$bad_json")"
[[ "$plan" == fail:unrelated_open_pr ]] \
  || fail "unrelated open PR on bump head should plan fail, got: $plan"

closed_day_json='[]'
plan="$(classify_vuln_branch_pr_plan 'chore/fix-vulnerable-deps-2026-12-31' "$VULN_DEPS_PR_TITLE" "$closed_day_json")"
[[ "$plan" == create ]] \
  || fail "merged/closed PR (not open) should still plan create for new push, got: $plan"

# --- push: same-day branch replaced after non-fast-forward -------------------
GIT_TMP="$(mktemp -d)"
bare="$GIT_TMP/upstream.git"
clone1="$GIT_TMP/clone1"
clone2="$GIT_TMP/clone2"
git init --bare "$bare" -q
git -C "$bare" symbolic-ref HEAD refs/heads/dev_00_01_00 || true
git clone "$bare" "$clone1" -q
git -C "$clone1" checkout -b dev_00_01_00 2>/dev/null || git -C "$clone1" switch -c dev_00_01_00
echo base >"$clone1/README.md"
git -C "$clone1" add README.md
git -C "$clone1" -c user.email=a@test -c user.name=a commit -m base -q
bump_branch='chore/fix-vulnerable-deps-2026-12-31'
git -C "$clone1" checkout -b "$bump_branch" -q
echo vuln1 >"$clone1/README.md"
git -C "$clone1" add README.md
git -C "$clone1" -c user.email=a@test -c user.name=a commit -m vuln1 -q
git -C "$clone1" push -u origin "$bump_branch" -q
git -C "$clone1" push -u origin dev_00_01_00 -q

git clone "$bare" "$clone2" -q
git -C "$clone2" fetch origin dev_00_01_00 -q
git -C "$clone2" checkout -B "$bump_branch" "origin/dev_00_01_00" -q
echo vuln2 >"$clone2/README.md"
git -C "$clone2" add README.md
git -C "$clone2" -c user.email=b@test -c user.name=b commit -m vuln2 -q
if git -C "$clone2" push -u origin "$bump_branch" 2>/dev/null; then
  fail "fresh divergent bump branch should not fast-forward push"
fi
push_vuln_fix_branch "$clone2" "$bump_branch" || fail "force-with-lease should update existing same-day branch"
tip="$(git -C "$bare" show "refs/heads/$bump_branch" --format=%s -s)"
[[ "$tip" == vuln2 ]] || fail "remote bump branch tip should be vuln2 after force-with-lease, got: $tip"
rm -rf "$GIT_TMP"

echo "test-vuln-scan-remote-lib: ok"