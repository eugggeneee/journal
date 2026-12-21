"""Prevent an old Pages rerun from replacing a newer source revision."""
import argparse
from pathlib import Path
import re
import subprocess

GRAPH_SNAPSHOTS = ("graphify/graph.json.gz", "graphify/manifest.json", "graphify/REPORT.md")
REVISION = re.compile(r"[0-9a-f]{40}")


def current_for_pages(root: Path, source: str, main: str) -> bool:
    if not REVISION.fullmatch(source) or not REVISION.fullmatch(main):
        raise ValueError("Expected complete Git commit IDs")

    def git(*args):
        return subprocess.run(["git", "-C", str(root), *args], capture_output=True, check=False)

    if git("merge-base", "--is-ancestor", source, main).returncode != 0:
        return False
    # The graph bot may have committed the already-published generated snapshot.
    # All other changes belong to a newer deployment, not this historical run.
    excluded = [f":(exclude,literal){path}" for path in GRAPH_SNAPSHOTS]
    result = git("diff", "--quiet", "--no-renames", source, main, "--", ".", *excluded)
    if result.returncode not in (0, 1):
        raise RuntimeError(result.stderr.decode(errors="replace").strip())
    return result.returncode == 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-dir", required=True, type=Path)
    parser.add_argument("--source", required=True)
    parser.add_argument("--main", required=True)
    args = parser.parse_args()
    print("true" if current_for_pages(args.repo_dir, args.source, args.main) else "false")


if __name__ == "__main__":
    main()
