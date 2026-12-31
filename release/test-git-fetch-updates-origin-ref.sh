#!/usr/bin/env bash
# Mirrors vuln-scan remote apply: full clone (no --depth), then
#   git fetch origin "$branch"
# must move refs/remotes/origin/$branch to the remote tip before checkout.
set -euo pipefail

tmpdir=""
cleanup() {
  [[ -n "$tmpdir" ]] && rm -rf "$tmpdir"
}
trap cleanup EXIT

tmpdir="$(mktemp -d)"
bare="$tmpdir/origin.git"
clone="$tmpdir/wc"
branch="dev_00_01_00"

git init -b "$branch" --bare "$bare" >/dev/null
git clone "$bare" "$clone" -q
git -C "$clone" config user.email "test@test"
git -C "$clone" config user.name "test"
printf 'v1\n' >"$clone/README"
git -C "$clone" add README
git -C "$clone" commit -m "c1" -q
git -C "$clone" push -u origin "$branch" -q

# Full second clone (like clone_org_repo without shallow).
git clone "$bare" "$tmpdir/wc2" -q
wc2="$tmpdir/wc2"
before="$(git -C "$wc2" rev-parse "origin/$branch")"

printf 'v2\n' >"$clone/README"
git -C "$clone" commit -am "c2" -q
expected="$(git -C "$clone" rev-parse HEAD)"
git -C "$clone" push -q

git -C "$wc2" fetch origin "$branch" --quiet
after="$(git -C "$wc2" rev-parse "origin/$branch")"

if [[ "$before" == "$expected" ]]; then
  echo "FAIL: setup: clone should start behind remote tip" >&2
  exit 1
fi
if [[ "$after" != "$expected" ]]; then
  echo "FAIL: after git fetch origin $branch, origin/$branch=$after want $expected" >&2
  exit 1
fi

git -C "$wc2" checkout -B bump "origin/$branch" -q
if [[ "$(git -C "$wc2" rev-parse HEAD)" != "$expected" ]]; then
  echo "FAIL: checkout -B bump origin/$branch did not pick up fetched tip" >&2
  exit 1
fi

echo "test-git-fetch-updates-origin-ref: ok"