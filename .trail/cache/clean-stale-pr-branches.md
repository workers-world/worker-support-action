---
covers: []
---
# clean-stale-pr-branches.py

- eprint · function · L23-L24 — def eprint(*args: object) -> None
- env_bool · function · L27-L31 — def env_bool(name: str, default: bool) -> bool
- load_name_list · function · L34-L45 — def load_name_list(path: Path, csv: str) -> set[str]
- load_allowlist_patterns · function · L48-L61 — def load_allowlist_patterns(path: Path, extra_csv: str) -> list[str]
- branch_is_allowlisted · function · L64-L68 — def branch_is_allowlisted(ref: str, patterns: list[str]) -> bool
- GhClient · class · L71-L122 — class GhClient
- __init__ · method · L72-L80 — def __init__(self) -> None
- api · method · L82-L99 — def api(self, path: str, *, method: str = "GET", params: dict[str, str] | None = None) -> Any
- api_paginate · method · L101-L122 — def api_paginate(self, path: str) -> list[Any]
- RepoResult · class · L126-L132 — class RepoResult
- list_org_repos · function · L135-L153 — def list_org_repos( gh: GhClient, org: str, *, exclude_archived: bool, exclude_forks: bool, exclude_disabled: bool, ) -> list[dict[str, Any]]
- encode_branch_ref · function · L156-L159 — def encode_branch_ref(ref: str) -> str
- remote_branch_exists · function · L162-L167 — def remote_branch_exists(gh: GhClient, owner: str, name: str, ref: str) -> bool
- list_protected_branch_names · function · L170-L175 — def list_protected_branch_names(gh: GhClient, owner: str, name: str) -> set[str]
- fetch_closed_prs · function · L178-L179 — def fetch_closed_prs(gh: GhClient, owner: str, name: str) -> list[dict[str, Any]]
- stale_closed_cutoff_days · function · L182-L187 — def stale_closed_cutoff_days() -> int
- pr_is_stale_closed · function · L190-L201 — def pr_is_stale_closed(pr: dict[str, Any], cutoff_days: int) -> bool
- head_on_same_repo · function · L204-L207 — def head_on_same_repo(pr: dict[str, Any], owner: str, name: str) -> bool
- process_repo · function · L210-L278 — def process_repo( gh: GhClient, repo: dict[str, Any], *, dry_run: bool, include_stale_closed: bool, allowlist: list[str], ) -> RepoResult
- write_report · function · L281-L315 — def write_report(results: list[RepoResult], *, dry_run: bool, org: str) -> None
- main · function · L318-L398 — def main() -> int
