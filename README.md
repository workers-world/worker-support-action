# worker-support-action

公开仓自跑 **workers-world org 运维** workflow，省 meta 仓 `cloudflare_work` Actions 额度：

| Workflow | 频率 | 作用 |
|----------|------|------|
| [bump-compat-date.yml](.github/workflows/bump-compat-date.yml) | 每月 1 日 | 批量抬升各 Worker `compatibility_date` 并开 PR；是否 auto-merge 见 [fleet catalog](fleet/auto-merge.catalog.json) |
| [bump-cloudflare-deps.yml](.github/workflows/bump-cloudflare-deps.yml) | 每周一 | peer / lock / ci 兼容闸后升级 Cloudflare npm 依赖并开 PR；Gate N1 auto-merge + 关闭 superseded（WW-239, WW-49） |
| [config-drift.yml](.github/workflows/config-drift.yml) | 每周一 | biome/npmrc/.github 漂移：模板领先则开 config-sync PR（autoMerge 先关）；compat 过期仍开 issue |
| [secret-scan.yml](.github/workflows/secret-scan.yml) | 每周二 | gitleaks 全历史扫描 **public** 仓，有发现时脱敏发信 + artifact |
| [clean-stale-pr-branches.yml](.github/workflows/clean-stale-pr-branches.yml) | 每周一 | 删除 org 已合并 + closed≥30d 未合并 PR head（WW-147；定时真删，手动默认 dry-run） |
| [vuln-scan.yml](.github/workflows/vuln-scan.yml) | 每周三 | OSV-Scanner 扫描各仓根 npm lockfile 的 CVE 漏洞；可修复项开最小修复版本 PR（lock + smoke 闸；auto-merge 由 catalog 控制），scan_only 模式只开 issue |
| [enable-allow-auto-merge.yml](.github/workflows/enable-allow-auto-merge.yml) | 手动 | 幂等打开 org 仓 Allow auto-merge（保留 squash） |
| [fleet-merge-ready.yml](.github/workflows/fleet-merge-ready.yml) | 每天 + 手动 | catalog 允许的 bot PR 在 checks 绿后 squash 合入；补 `--auto` 漏网 |

Canonical 模板仍来自 [`workers-world/cloudflare_work`](https://github.com/workers-world/cloudflare_work) 的 `templates/`（drift/bump workflow 内 sparse checkout）。

## 该改哪个文件

名单文件统一为 **`<对象>.<角色>`**（`#` 注释、空行忽略）：

| 角色 | 含义 |
|------|------|
| `.allowlist` | 要处理 / 要保留 |
| `.exclude` | 跳过 |
| `.catalog.json` | 结构化配置（不是一行一名） |

| 想改什么 | 编辑 |
|----------|------|
| 每周 bump 哪些 **npm 包** | [bump-cloudflare-dependencies/packages.allowlist](bump-cloudflare-dependencies/packages.allowlist) |
| 哪些 **仓** 一律不扫 | [repos.exclude](repos.exclude)（bump / vuln / secret-scan / 分支清理共用） |
| 哪些 **分支** 永不删 | [pr-branch-cleanup/branches.allowlist](pr-branch-cleanup/branches.allowlist) |
| 哪类 bot PR **自动合入** | [fleet/auto-merge.catalog.json](fleet/auto-merge.catalog.json) 里该类型的 `autoMerge` |

不要在脚本里再硬编码仓名或包名。SDK pin 不走这份名单，走 `ww wt bump-sdk`。

## 目录（按能力）

| 目录 | 内容 |
|------|------|
| [bump-compat-date/](bump-compat-date/) | `compatibility_date` 批量升级 |
| [bump-cloudflare-dependencies/](bump-cloudflare-dependencies/) | Cloudflare npm 依赖升级（peer-aware vitest / pool-workers，开 PR 前 lock + smoke） |
| [config-drift-check/](config-drift-check/) | 远程 org 配置漂移检查 + canonical 同步开 PR（模板领先才覆盖） |
| [secret-scan/](secret-scan/) | gitleaks org/单仓扫描 |
| [pr-branch-cleanup/](pr-branch-cleanup/) | 已合并/陈旧 PR 分支清理 |
| [vuln-scan/](vuln-scan/) | npm 依赖 CVE 漏洞扫描（OSV）+ 最低修复版本自动升级 |
| [release/](release/) | 发布轨分支解析（bump 脚本共用） |
| [fleet/](fleet/) | bot PR 类型目录 + auto-merge / 收口脚本 |

## 环境

| 名称 | 说明 |
|------|------|
| `GHA_TOKEN` / `GITHUB_TOKEN` | `gh` CLI；org 扫描、clone、开 issue |
| `GHA_TOKEN`（**bump-cloudflare-deps 必填**） | 私有仓 clone、GitHub Packages（`NODE_AUTH_TOKEN`）、开 PR；不可用 `GITHUB_TOKEN` 替代 |
| `GHA_TOKEN`（**vuln-scan 必填**） | 同上（私有仓 clone、开 PR）；`OSV_SCANNER_BIN` 可覆盖 scanner 路径 |
| `GHA_TOKEN`（**clean-stale-pr-branches 删分支**） | 读 PR/分支元数据并 `DELETE` ref；需 **Contents: Read and write**（classic `repo` 或等价 fine-grained） |
| `NOTIFY_WORKER_URL` | Org Variable |
| `NOTIFY_GHA_TOKEN` | 发信（notify-worker 默认收件人） |

## 脚本

| 脚本 | 说明 |
|------|------|
| [bump-worker-compat-date.sh](bump-compat-date/bump-worker-compat-date.sh) | `--check` / `--apply` / `--remote --apply` |
| [bump-cloudflare-npm-deps.sh](bump-cloudflare-dependencies/bump-cloudflare-npm-deps.sh) | `--check --remote` / `--remote --apply`；包名单 [packages.allowlist](bump-cloudflare-dependencies/packages.allowlist)（vitest 等跟 `@cloudflare/vitest-pool-workers` peer） |
| [check-config-drift-remote.sh](config-drift-check/check-config-drift-remote.sh) | 远程 org 漂移检查（缺 worker-actions bundle 记 INCOMPLETE，不误报 .github 漂移） |
| [sync-worker-configs-remote.sh](config-drift-check/sync-worker-configs-remote.sh) | `--remote --apply`：闸 1/2 通过后写 biome/npmrc/.github 并开 PR |
| [scan-secrets.py](secret-scan/scan-secrets.py) | gitleaks org/单仓扫描（默认 public、全历史） |
| [clean-stale-pr-branches.py](pr-branch-cleanup/clean-stale-pr-branches.py) | 扫描 org 已合并 PR 残留 head；保留分支 [branches.allowlist](pr-branch-cleanup/branches.allowlist) |
| [bump-vulnerable-npm-deps.sh](vuln-scan/bump-vulnerable-npm-deps.sh) | OSV 扫描 + 漏洞驱动升级：`--remote --check [--create-issue]` / `--remote --apply [--repo] [--dry-run] [--auto-merge]`；lib 单测 [test-vuln-scan-lib.sh](vuln-scan/test-vuln-scan-lib.sh) |

**Fleet bot PR 类型目录**

权威文件：[fleet/auto-merge.catalog.json](fleet/auto-merge.catalog.json)。关某类自动合入只改该类型的 `autoMerge`。开 PR 后打 `fleet:<id>`；`autoMerge=true` 时再打 `fleet:ready` 并启用 squash auto-merge。`--auto` 失败打 `::error::`，不再只 WARN。现网漏网由 [fleet-merge-ready.yml](.github/workflows/fleet-merge-ready.yml) squash 收口。sch1 / 人手 feature PR 不打这些标签，不会被合。

| id | 识别 | 默认 autoMerge |
|----|------|----------------|
| `npm-deps` | 标题 `chore: bump Cloudflare npm deps (peer-aware)` | true |
| `actions-pin` | 标题前缀 `chore: bump worker-actions pins to ` | true |
| `compat-date` | 标题前缀 `chore: bump compatibility_date 至 ` | true |
| `sdk-pin` | 标题前缀 `chore(deps): bump ` | true |
| `vuln` | 标题 `fix: bump vulnerable npm deps to patched versions` | true |
| `ww-sdk-pin` | 标题前缀 `chore(deps): pin framework_sdk_cli to ` | true |
| `ww-docs-regen` | 标题 `docs: regenerate wt reference (bot)` | true |
| `bundle-backfill` | 标题前缀 `chore: actions bundle ` + head `chore/actions-bundle-` | true |
| `dev-pin-align` | 标题前缀 `chore: align dev nested pins to ` + head `chore/dev-align-nested-pins` | true |
| `config-sync` | 标题 `chore: sync worker canonical configs` + head `chore/sync-worker-configs-` | false（先人审几轮） |

**Gate N1（npm-deps fleet）**

- 开 PR 成功后：走 [fleet/enable-fleet-automerge.sh](fleet/enable-fleet-automerge.sh)（catalog `npm-deps`）；destin 上 checks 全绿后无人值守合并。
- 每周 bump 同轮关闭 DIRTY / behind / 较旧 `chore/bump-cloudflare-npm-deps-*` head（`disposition: superseded`）。WW-239 peer/lock/smoke 闸仍在开 PR 前执行，未改动。

**bump-cloudflare-npm-deps 兼容闸（WW-239）**

- `vitest` / `@vitest/coverage-v8` / `vite`：读目标仓 `@cloudflare/vitest-pool-workers` 的 `peerDependencies`，选满足 peer 的最高版本（非 npm `latest` 跨 major）。
- `packages.allowlist` 中其它包：默认 `npm latest`，但**无 peer 信息时不跨 major**，除非行内带 `allowMajor`（如 `wrangler`）。
- 开 PR 前：`update_lockfile` 必须成功（默认禁止 package.json-only；仅 `--allow-package-json-only` 可恢复旧行为）；随后 `npm ci`（或 pnpm/yarn 等价）及存在的 `check` / `test` / `lint` 脚本。
- fixture / 单测：`bump-cloudflare-dependencies/test-bump-cloudflare-npm-deps-lib.sh`（counter / lib-newbook / invest-rss 等历史形态）。
- 全 org 开 PR 时默认**分批扇出**（`fanout-batch-lib.sh`）：每批最多 6 个 PR（`FANOUT_BATCH_SIZE`），批间至少等待 180s（`FANOUT_BATCH_MIN_WAIT_SECONDS`），并可选轮询上一批 PR 的 checks（`FANOUT_WAIT_FOR_CHECKS=1`）。`--repo` 单仓不受影响。单测：`test-fanout-batch.sh`。

**vuln-scan（CVE 漏洞扫描 + 自动修复）**

- 检测：[osv-scanner](https://github.com/google/osv-scanner)（pinned `v2.7.1`，workflow 安装；本地可 `OSV_SCANNER_BIN` 覆盖）对根 npm lockfile（`package-lock.json` / `npm-shrinkwrap.json`）全量传递依赖扫描；pnpm/yarn lockfile 与嵌套子包不在 v1 范围（v1 仅根 npm lock）。
- 修复（`--remote --apply`）：直接依赖精确 pin 到**最低修复版本**；传递依赖写 `package.json` `overrides`；随后同 WW-239 闸：`update_lockfile` 必须成功 + `npm ci` + check/test/lint smoke，不通过则不建 PR（BLOCK + 汇总 issue）。
- PR head `chore/fix-vulnerable-deps-<date>`、标题 `fix: bump vulnerable npm deps to patched versions`；同轮关闭 DIRTY / behind / 被较新 head 取代的同族 PR（`disposition: superseded`）。
- Gate N1 auto-merge 由 catalog `vuln.autoMerge` 控制（默认 true）；`--auto-merge` 旗标保留兼容、不再作为开关。
- `--check --remote --create-issue`：只扫描并在本仓开 issue（无修复版本的漏洞单独列出）。
- 若把 catalog `vuln.autoMerge` 改为 false，该类 PR 只打类型标签、等人审。误报可用 `OSV_SCANNER_EXTRA_ARGS='--config=...'` 接 [osv-scanner config](https://google.github.io/osv-scanner/configuration/) 豁免。
- fixture / 单测：`vuln-scan/test-vuln-scan-lib.sh`（direct / transitive overrides / dev dep / 未受影响 / 无修复版本）。

环境变量（drift/bump）：

- `TEMPLATES_ROOT` — 默认 `$REPO_ROOT/templates`；CI 指向 checkout 的 `cloudflare_work/templates`
- `WORKER_ACTIONS_ROOT` — worker-actions 检出根（CI 为 `templates-src/worker-actions`）；缺则 `.github` 检查 INCOMPLETE
- `CLOUDFLARE_WORK_ROOT` — 含 `templates/` 的仓根（CI 为 `templates-src`）
- `WORKSPACE_ROOT` — 本地 `--apply`/`--check` 扫描根（默认仓库根；meta 仓可设为 `$PWD`）
- `ISSUE_REPO` — 默认 `workers-world/worker-support-action`
- `CONFIG_DRIFT_CREATE_ISSUE` — 检查脚本是否开漂移 issue（每周 apply 路径设 `0`）

环境变量（secret scan）：

- `INPUT_ORG` / `INPUT_REPO` — org 全扫或单仓
- `INPUT_VISIBILITY` — 默认 `public`
- `INPUT_EXCLUDE_FILE` — 默认仓根 [repos.exclude](repos.exclude)
- `GITLEAKS_BIN` — 默认 `gitleaks`（workflow 安装到 `/usr/local/bin/gitleaks`）
- `INPUT_CREATE_ISSUE` — 有发现时在本仓开 issue（body 已脱敏）

产物：`secrets-scan.json`、`secrets-scan.md`（**不含** secret 原文）、`.scan-meta.json`。

## Secret scan 选型

| 工具 | v1 | 说明 |
|------|----|------|
| **Gitleaks CLI** | 已接入 | 离线、MIT；weekly org 巡检 |
| **TruffleHog verified** | v2 预留 | 仅对 gitleaks 命中仓复扫，降低误报 |
| **GitHub Secret Scanning** | org 侧建议开启 | push 实时拦，不替代历史扫 |

邮件/issue 正文**仅**含 repo、RuleID、文件、行号；完整 JSON 仅进 artifact。

## 本地调试

```bash
# 需已安装 gitleaks + gh auth
export GH_TOKEN=...
export INPUT_ORG=workers-world
export INPUT_REPO=orchestrator-worker   # 或留空扫 org
./secret-scan/scan-secrets.sh
cat secrets-scan.md .scan-meta.json
```

## meta 仓本地用法（drift/bump）

在 `cloudflare_work/` 根目录：

```bash
export TEMPLATES_ROOT="$PWD/templates"
export WORKSPACE_ROOT="$PWD"
bash path/to/worker-support-action/bump-compat-date/bump-worker-compat-date.sh --apply
bash path/to/worker-support-action/bump-compat-date/bump-worker-compat-date.sh --check --remote
```

## 发版

版本权威 = [package.json](package.json) `version`（对齐 `framework_sdk_worker` / `worker-actions` / `ww` 语义）：

1. **人工开 Release PR**（`dev_*` → `master`），在 PR 里**本地 bump** `package.json` `version`；Validate 在 PR 上把关——含**发版闸**：触及产品文件但未 bump 会 fail
2. 合入 `master` 后，[`tag-release.yml`](.github/workflows/tag-release.yml) 读 version 打 annotated `v*` tag；**未 bump**（该版本 tag 已存在）则跳过
3. tag push → [`gh-release-on-tag.yml`](.github/workflows/gh-release-on-tag.yml) → GitHub Release 页

应急通道：Actions → **Promote to master** → `workflow_dispatch` 指明 `release_branch`（旧的 push dev 自动 promote 已收掉，防未 bump 合入积压 master 搭车发版）。

本仓 cron workflow 自跑（无外部 caller pin tag）；版本与 Release 页用于变更追溯，业务仓将来挂 reusable workflow 时 pin `v*` tag。

文档权威副本：[workers-world-dot-github/docs/worker-compat-date.md](../workers-world-dot-github/docs/worker-compat-date.md)（meta 仓内路径）。
