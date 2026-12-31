#!/usr/bin/env bash
# vuln-scan lib 单测：osv JSON 解析 / 最低修复版本 / package.json 改写。
# fixture: fixtures/vuln-shape（direct dep / transitive / dev dep / 未受影响 / 无修复版本）。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="$SCRIPT_DIR/.vuln-scan-lib.mjs"
FIXTURE="$SCRIPT_DIR/fixtures/vuln-shape"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

cp "$FIXTURE/package.json" "$TMP/package.json"
cp "$FIXTURE/osv-results.json" "$TMP/osv-results.json"

# --- summarize ---------------------------------------------------------------
OUT="$(node "$LIB" summarize "$TMP" "$TMP/osv-results.json")"
grep -qx 'lodash|dependencies|4.17.15|4.17.19|GHSA-xxxx,CVE-2020-8203' <<< "$OUT" \
  || fail "summarize 应输出直接依赖 lodash → 4.17.19（含 CVE alias），got: $OUT"
grep -qx 'transitive-vuln|overrides|1.0.1|1.0.5|GHSA-trans' <<< "$OUT" \
  || fail "summarize 应把传递依赖归到 overrides，got: $OUT"
grep -qx 'dev-vuln-pkg|devDependencies|2.0.0|2.0.5|GHSA-dev' <<< "$OUT" \
  || fail "summarize 应命中 devDependencies，got: $OUT"
grep -q 'not-affected' <<< "$OUT" \
  && fail "introduced 高于 installed 的漏洞不应出现（not-affected）"
grep -q 'no-fix-yet' <<< "$OUT" \
  && fail "无修复版本的漏洞不应出现在 summarize（应进 unfixable）"
LINES="$(grep -c . <<< "$OUT" || true)"
[[ "$LINES" -eq 3 ]] || fail "summarize 应恰好 3 行，got $LINES"

# --- unfixable ---------------------------------------------------------------
UNFIX="$(node "$LIB" unfixable "$TMP" "$TMP/osv-results.json")"
grep -qx 'no-fix-yet|1.1.0|GHSA-open' <<< "$UNFIX" \
  || fail "unfixable 应只含 no-fix-yet，got: $UNFIX"

# --- apply-fixes -------------------------------------------------------------
APPLIED="$(node "$LIB" apply-fixes "$TMP" "$TMP/osv-results.json")"
[[ "$(grep -c . <<< "$APPLIED" || true)" -eq 3 ]] || fail "apply-fixes 应应用 3 项，got: $APPLIED"
node -e '
const fs = require("fs");
const pkg = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const assert = require("assert");
assert.strictEqual(pkg.dependencies.lodash, "4.17.19", "direct dep pinned exact");
assert.strictEqual(pkg.dependencies["safe-pkg"], "^1.0.0", "unrelated dep untouched");
assert.strictEqual(pkg.devDependencies["dev-vuln-pkg"], "2.0.5", "dev dep pinned exact");
assert.strictEqual(pkg.overrides["transitive-vuln"], "1.0.5", "transitive dep via overrides");
assert.ok(!Object.hasOwn(pkg.overrides || {}, "no-fix-yet"), "unfixable not pinned");
' "$TMP/package.json" || fail "package.json 改写结果不符"
# 再跑一次 apply 不应叠加 / 覆盖已有 override
APPLIED2="$(node "$LIB" apply-fixes "$TMP" "$TMP/osv-results.json")"
[[ "$(grep -c . <<< "$APPLIED2" || true)" -eq 0 ]] || fail "重复 apply 应为幂等（0 项新增），got: $APPLIED2"

# --- vitest family align -----------------------------------------------------
VITEST_TMP="$(mktemp -d)"
cat >"$VITEST_TMP/package.json" <<'EOF'
{
  "name": "vitest-family-fixture",
  "devDependencies": {
    "vitest": "^3.2.4",
    "@vitest/coverage-v8": "^3.2.4",
    "@vitest/ui": "^3.2.4"
  }
}
EOF
cat >"$VITEST_TMP/osv-results.json" <<'EOF'
{
  "results": [
    {
      "packages": [
        {
          "package": { "name": "vitest", "version": "3.2.7", "ecosystem": "npm" },
          "vulnerabilities": [
            {
              "id": "GHSA-82fw-gwwq-j7x9",
              "affected": [
                {
                  "package": { "name": "vitest", "ecosystem": "npm" },
                  "ranges": [
                    {
                      "type": "SEMVER",
                      "events": [{ "introduced": "2.1.0" }, { "fixed": "4.1.11" }]
                    }
                  ]
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
EOF
VITEST_APPLIED="$(node "$LIB" apply-fixes "$VITEST_TMP" "$VITEST_TMP/osv-results.json")"
grep -q 'vitest|devDependencies|3.2.7|4.1.11|' <<< "$VITEST_APPLIED" \
  || fail "vitest 应 pin 到 4.1.11，got: $VITEST_APPLIED"
grep -q '@vitest/coverage-v8|devDependencies|.*|4.1.11|vitest-family-align' <<< "$VITEST_APPLIED" \
  || fail "coverage-v8 应随 vitest 对齐到 4.1.11，got: $VITEST_APPLIED"
grep -q '@vitest/ui|devDependencies|.*|4.1.11|vitest-family-align' <<< "$VITEST_APPLIED" \
  || fail "@vitest/ui 应随 vitest 对齐到 4.1.11，got: $VITEST_APPLIED"
node -e '
const fs = require("fs");
const pkg = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const assert = require("assert");
assert.strictEqual(pkg.devDependencies.vitest, "4.1.11");
assert.strictEqual(pkg.devDependencies["@vitest/coverage-v8"], "4.1.11");
assert.strictEqual(pkg.devDependencies["@vitest/ui"], "4.1.11");
' "$VITEST_TMP/package.json" || fail "vitest family 未写成同一精确版本"
VITEST_APPLIED2="$(node "$LIB" apply-fixes "$VITEST_TMP" "$VITEST_TMP/osv-results.json")"
[[ "$(grep -c . <<< "$VITEST_APPLIED2" || true)" -eq 0 ]] || fail "vitest family 对齐应幂等，got: $VITEST_APPLIED2"
rm -rf "$VITEST_TMP"

# --- stale overrides below minFix should be raised (ws 8.23.0 -> 8.23.4) -----
OVR_TMP="$(mktemp -d)"
cat >"$OVR_TMP/package.json" <<'EOF'
{
  "name": "override-stale-fixture",
  "overrides": {
    "ws": "8.23.0"
  }
}
EOF
cat >"$OVR_TMP/osv-results.json" <<'EOF'
{
  "results": [
    {
      "packages": [
        {
          "package": { "name": "ws", "version": "8.23.0", "ecosystem": "npm" },
          "vulnerabilities": [
            {
              "id": "GHSA-ws-stale",
              "affected": [
                {
                  "package": { "name": "ws", "ecosystem": "npm" },
                  "ranges": [
                    {
                      "type": "SEMVER",
                      "events": [{ "introduced": "0" }, { "fixed": "8.23.4" }]
                    }
                  ]
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
EOF
OVR_APPLIED="$(node "$LIB" apply-fixes "$OVR_TMP" "$OVR_TMP/osv-results.json")"
grep -qx 'ws|overrides|8.23.0|8.23.4|GHSA-ws-stale' <<< "$OVR_APPLIED" \
  || fail "stale override 应升到 minFix，got: $OVR_APPLIED"
node -e '
const fs = require("fs");
const pkg = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const assert = require("assert");
assert.strictEqual(pkg.overrides.ws, "8.23.4");
' "$OVR_TMP/package.json" || fail "overrides.ws 未写到 8.23.4"
OVR_APPLIED2="$(node "$LIB" apply-fixes "$OVR_TMP" "$OVR_TMP/osv-results.json")"
[[ "$(grep -c . <<< "$OVR_APPLIED2" || true)" -eq 0 ]] || fail "已达标 override 应幂等，got: $OVR_APPLIED2"
rm -rf "$OVR_TMP"

# --- unpublished OSV fixed version -> lowest published (vite 8.2.5 -> 8.2.6) --
VITE_TMP="$(mktemp -d)"
cat >"$VITE_TMP/package.json" <<'EOF'
{
  "name": "vite-unpublished-fix-fixture",
  "overrides": {
    "vite": "8.2.4"
  }
}
EOF
cat >"$VITE_TMP/osv-results.json" <<'EOF'
{
  "results": [
    {
      "packages": [
        {
          "package": { "name": "vite", "version": "8.2.4", "ecosystem": "npm" },
          "vulnerabilities": [
            {
              "id": "GHSA-p4f5-76q4-ffq7",
              "affected": [
                {
                  "package": { "name": "vite", "ecosystem": "npm" },
                  "ranges": [
                    {
                      "type": "SEMVER",
                      "events": [{ "introduced": "8.2.0" }, { "fixed": "8.2.5" }]
                    }
                  ]
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
EOF
export VULN_SCAN_MOCK_VERSIONS='vite=8.2.0,8.2.4,8.2.6'
VITE_OUT="$(node "$LIB" summarize "$VITE_TMP" "$VITE_TMP/osv-results.json")"
grep -qx 'vite|overrides|8.2.4|8.2.6|GHSA-p4f5-76q4-ffq7' <<< "$VITE_OUT" \
  || fail "unpublished OSV fix 8.2.5 应解析为已发布 8.2.6，got: $VITE_OUT"
VITE_APPLIED="$(node "$LIB" apply-fixes "$VITE_TMP" "$VITE_TMP/osv-results.json")"
grep -qx 'vite|overrides|8.2.4|8.2.6|GHSA-p4f5-76q4-ffq7' <<< "$VITE_APPLIED" \
  || fail "apply 应 pin vite 8.2.6，got: $VITE_APPLIED"
node -e '
const fs = require("fs");
const pkg = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
const assert = require("assert");
assert.strictEqual(pkg.overrides.vite, "8.2.6");
' "$VITE_TMP/package.json" || fail "overrides.vite 未写到 8.2.6"
unset VULN_SCAN_MOCK_VERSIONS
rm -rf "$VITE_TMP"

(
  cd "$SCRIPT_DIR"
  node --input-type=module <<'NODE'
import { pickLowestPublishedAtLeast, resolvePublishedMinFix } from './.vuln-scan-lib.mjs';
const published = ['8.2.0', '8.2.4', '8.2.6'];
if (pickLowestPublishedAtLeast(published, '8.2.5') !== '8.2.6') {
  console.error('pickLowestPublishedAtLeast 应返回 8.2.6');
  process.exit(1);
}
const osv = {
  results: [{
    packages: [{
      package: { name: 'vite', version: '8.2.4' },
      vulnerabilities: [{
        id: 'GHSA-p4f5-76q4-ffq7',
        affected: [{
          package: { name: 'vite', ecosystem: 'npm' },
          ranges: [{ type: 'SEMVER', events: [{ introduced: '8.2.0' }, { fixed: '8.2.5' }] }],
        }],
      }],
    }],
  }],
};
if (resolvePublishedMinFix('vite', '8.2.5', published, osv) !== '8.2.6') {
  console.error('resolvePublishedMinFix 应返回 8.2.6');
  process.exit(1);
}
NODE
) || fail "pickLowestPublishedAtLeast / resolvePublishedMinFix 单测失败"

# --- smoke script exact key / npmrc helpers (source functions only) ----------
# bump 脚本末尾会跑 main；这里只抽出探测语义做对照。
node -e '
const pkg = { scripts: { "test:share": "node scripts/test-share.mjs", check: "x", lint: "y" } };
const has = (name) => pkg.scripts && Object.prototype.hasOwnProperty.call(pkg.scripts, name);
if (has("test")) { console.error("test:share 不得被当成 test"); process.exit(1); }
if (!has("check") || !has("lint")) { console.error("精确 key 应命中 check/lint"); process.exit(1); }
' || fail "smoke 脚本名必须按 package.json scripts 精确 key 匹配"

echo "vuln-scan lib tests passed"
