---
covers: []
---
# scan-secrets.py

- eprint · function · L27-L28 — def eprint(*args: object) -> None
- run_cmd · function · L31-L42 — def run_cmd(args: list[str], *, env: dict[str, str] | None = None, check: bool = True) -> subprocess.CompletedProcess[str]
- run_gh · function · L45-L60 — def run_gh(args: list[str]) -> str
- load_excludes · function · L63-L76 — def load_excludes(exclude_file: str, exclude_csv: str) -> set[str]
- resolve_repo_entries · function · L79-L131 — def resolve_repo_entries(org: str, repo: str, visibility: str) -> tuple[str, list[str]]
- repo_owner_name · function · L134-L138 — def repo_owner_name(org: str, repo_entry: str) -> tuple[str, str]
- sanitize_finding · function · L141-L147 — def sanitize_finding(raw: dict[str, object]) -> dict[str, object]
- run_gitleaks · function · L150-L183 — def run_gitleaks( gitleaks_bin: str, repo_dir: Path, report_path: Path, config_path: Path | None, ) -> list[dict[str, object]]
- build_markdown · function · L186-L214 — def build_markdown(scope: str, scanned: int, findings: list[dict[str, object]]) -> str
- maybe_create_issue · function · L217-L237 — def maybe_create_issue(issue_repo: str, finding_count: int, md_path: Path) -> None
- write_meta · function · L240-L241 — def write_meta(path: Path, payload: dict[str, object]) -> None
- main · function · L244-L334 — def main() -> int
