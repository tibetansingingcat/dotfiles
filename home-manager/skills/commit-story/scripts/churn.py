#!/usr/bin/env python3
"""Find churn on a branch: lines that one branch commit adds and a later branch commit removes.

Usage: python3 churn.py BASE [HEAD] [--worktree]

BASE is the branch the work will merge into (for example origin/develop). For each commit
between merge-base(BASE, HEAD) and HEAD, it blames the lines that the commit removes, at the
commit's parent, and counts those that an earlier commit on the same branch added. Lines that
existed before the branch are not churn: changing them is the branch's job.

--worktree also checks the uncommitted changes to tracked files, as if they were one more
commit on top of HEAD. It uses `git stash create`, which changes nothing in the repository.

Each finding is one commit removing lines that one earlier branch commit added. Up to
TOUCH_UP lines is labelled "touch-up" (a rename, a one-line fix); more is labelled "REWRITE",
which means the later change belongs in the earlier commit.

Exit status: 0 when there are only touch-ups or nothing, 1 when there is a REWRITE, 2 on error.
"""
import re
import subprocess
import sys

TOUCH_UP = 3


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout


def main():
    args = [a for a in sys.argv[1:] if a != "--worktree"]
    worktree = "--worktree" in sys.argv[1:]
    if len(args) not in (1, 2):
        print(__doc__.strip().splitlines()[2], file=sys.stderr)
        return 2
    base = args[0]
    head = args[1] if len(args) == 2 else "HEAD"
    merge_base = git("merge-base", base, head).strip()
    commits = git("rev-list", "--reverse", f"{merge_base}..{head}").split()
    on_branch = set(commits)
    short = {c: git("log", "-1", "--format=%h %s", c).strip() for c in commits}
    steps = []  # (label, parent, target)
    for commit in commits:
        parents = git("rev-list", "--parents", "-n1", commit).split()[1:]
        if len(parents) == 1:  # merges are not part of a story
            steps.append((short[commit], parents[0], commit))
    if worktree:
        subprocess.run(["git", "update-index", "-q", "--refresh"], capture_output=True)
        snap = subprocess.run(["git", "stash", "create"], capture_output=True, text=True)
        if snap.returncode != 0:
            print(f"Could not snapshot the uncommitted changes (git stash create): {snap.stderr.strip()}", file=sys.stderr)
            return 2
        stash = snap.stdout.strip()
        if stash:
            steps.append(("(uncommitted changes)", git("rev-parse", head).strip(), stash))

    found = rewrite = False
    for label, parent, commit in steps:
        removed = {}  # branch commit that added the line -> {file: count}
        path = None
        for line in git("diff", "-U0", "--no-renames", parent, commit).splitlines():
            if line.startswith("--- "):
                path = None if line == "--- /dev/null" else line[6:]
            elif line.startswith("@@") and path:
                m = re.match(r"@@ -(\d+)(?:,(\d+))? \+", line)
                start, count = int(m[1]), int(m[2]) if m[2] is not None else 1
                if count == 0:
                    continue
                blame = git("blame", "--porcelain", "-L", f"{start},+{count}", parent, "--", path)
                for b in blame.splitlines():
                    h = re.match(r"^([0-9a-f]{40}) \d+ \d+", b)
                    if h and h[1] in on_branch:
                        files = removed.setdefault(h[1], {})
                        files[path] = files.get(path, 0) + 1
        for origin, files in removed.items():
            found = True
            total = sum(files.values())
            kind = "touch-up" if total <= TOUCH_UP else "REWRITE"
            rewrite = rewrite or kind == "REWRITE"
            detail = ", ".join(f"{p} ({n})" for p, n in sorted(files.items()))
            print(f"{kind}: {label}\n    removes {total} lines added by {short[origin]}\n    in {detail}")
    if not found:
        print(f"No churn: no commit in {merge_base[:11]}..{head} removes lines that an earlier branch commit added.")
    return 1 if rewrite else 0


if __name__ == "__main__":
    sys.exit(main())
