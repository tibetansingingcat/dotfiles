---
name: commit-story
description: Use when committing work to a feature branch that already has commits, or when asked to reorganise, clean up, reorder, split or squash a branch's commits so they "tell a story" or are easier to review. Especially when new changes refactor, rename, simplify, rewrite or replace code that earlier commits on the same branch added, or when the branch carries a change unrelated to its purpose.
---

# Commit story

A reviewer reads a branch one commit at a time. Code that one branch commit adds and a later
branch commit rewrites is reviewed twice and thrown away once. The branch must read as a
sequence where each commit builds toward the final change.

## The rule

Each commit adds its code in its final shape. A later commit may build on an earlier one and
may make a minor touch-up to it: a renamed variable, a one-line fix, a changed constant. A later
commit never refactors, rewrites, simplifies or replaces a block that an earlier commit on the
same branch added. That change belongs in the earlier commit.

Code that existed before the branch is different. Changing it is the branch's purpose.

The story covers the whole branch: every commit from `merge-base(BASE, HEAD)` to `HEAD`, plus
the uncommitted changes. "Commit my changes" on a branch where those changes rewrite branch
code is a request to reorganise the branch, not to add commits on top.

BASE is the branch the work merges into: `gh pr view --json baseRefName` if a PR exists,
otherwise the project's main development branch.

## Measure churn first

```bash
python3 scripts/churn.py BASE HEAD --worktree
```

(`scripts/churn.py` is in this skill's directory.) For each commit, and for the uncommitted
changes, it lists the lines removed that an earlier commit on the same branch added, and labels
each finding: `touch-up` (3 lines or fewer) or `REWRITE`. It exits 0 when there are only
touch-ups, 1 when there is a REWRITE.

Fold every REWRITE into the commit that added the code. The label counts lines and cannot see
intent: a short change that swaps one approach for another (`print` for logging, one API for
another, a loop for a class) is a rewrite too, so fold it as well. Run the script again on the
result: it must exit 0, and every remaining touch-up must really be a rename, a one-line fix or
a changed constant.

## Plan the story

Write the plan as a table in the transcript (commit, what it adds, files) before rebuilding.
Order:

1. Schema, index and config changes that must deploy before the code.
2. The structure later commits build on, in its final shape, with no behaviour change where
   possible.
3. Each shared helper, together with its first user.
4. One concern per commit. A change and its reverse path go together (migrate and unmigrate,
   add and remove, write and read).
5. Fixes to code that predates the branch last, each with its reason in the message. A fix to
   code the branch adds is not a separate step: it folds into the commit that adds that code.

A change unrelated to the branch's purpose (a style tweak in another feature, an unrelated
page) does not belong in the story. Name it and propose its own branch from BASE. Split it only
after the user says yes. Until then, keep it as its own commit at the end of the branch, and put
the proposal in the report.

## Rebuild

1. If there are uncommitted changes to tracked files, commit them as one temporary commit
   first. The branch tip then holds the final tree. Leave untracked files that are not part of
   the work (build output, `__pycache__/`) untracked.
2. `git branch <branch>-before-story` at that tip. This is the backup and the target tree.
3. `git reset --hard` to the last commit the plan keeps unchanged (often the merge-base), as a
   command of its own, after the backup exists. If a permission check blocks it, stop and ask
   the user; the backup branch already holds everything.
4. For each planned commit, write its files, then build and run the tests that cover them,
   then `git commit -F <message-file>`. Take a file whole from the backup with
   `git checkout <branch>-before-story -- <path>` when this commit owns its final form.
   Write the intermediate content yourself only when a later commit still has to add to it.
   Stop at the first failure.
5. Verify: `git diff --quiet <branch>-before-story HEAD` (the tree must be byte-identical),
   `churn.py` again, and `git status` clean. Run the project's full checks (its lint and static
   analysis, if it has them, and the whole test suite) on the last commit.

Commit messages follow the repository's convention (`git log`); the body says why. The user's
own rules about attribution trailers apply.

Mechanics that work in a sandboxed shell: write scratch files in a directory of their own,
`S="$TMPDIR/commit-story-$(basename "$PWD")"; mkdir -p "$S"`, because other tasks share
`$TMPDIR`; pass messages with `git commit -F`; build commits without `git rebase -i` (not available) and without
`git worktree add`; avoid process substitution `<(...)`; for a long multi-commit rebuild, run
one script that stops on the first failed build.

In zsh, `$B:calc.py` applies the `:c` history modifier to `$B`. Write revisions as
`"${B}:path"`, and start scripts with `set -euo pipefail`: a failed `git show` inside a pipeline
otherwise writes an empty file that the next commit picks up. Before each commit, check that no
file it adds is empty by accident (`git diff --cached --stat`).

### Split an unrelated commit onto its own branch (after the user agrees)

This builds the commit on BASE without a checkout, so the working tree and IDE stay as they are:

```bash
C=<unrelated commit>; NEW=<new branch name>; export GIT_INDEX_FILE="$S/split.index"
git read-tree BASE && git diff "$C^" "$C" | git apply --cached && T=$(git write-tree)
unset GIT_INDEX_FILE
N=$(GIT_AUTHOR_NAME="$(git log -1 --format=%an $C)" GIT_AUTHOR_EMAIL="$(git log -1 --format=%ae $C)" \
    GIT_AUTHOR_DATE="$(git log -1 --format=%aI $C)" git commit-tree "$T" -p BASE -m "$(git log -1 --format=%B $C)")
git branch "$NEW" "$N"
```

Check `git diff "$C^" "$C"` against `git diff BASE "$NEW"`; they must be identical. Then leave
`$C` out of the rebuild.

## Pushed commits

Commits that origin already has are rewritten locally like any others. Keep the backup branch,
never push, and give the user the command: `git push --force-with-lease origin <branch>`. If
`gh pr view` shows an open PR with reviews, say so: a force-push moves the reviewers' place.

## Report

1. A table of the new commits: hash and the story step each one adds.
2. Checks: build and test result per commit; `git diff` against the backup (empty); the final
   `churn.py` output.
3. The backup branch name and the force-push command.
4. Unrelated changes: what they are, the proposed branch, and whether it exists yet.

## Excuses that mean "fold it in"

| Thought | Reality |
|---|---|
| "Those commits are already pushed, so I'll add a commit on top." | Rewrite locally with a backup. The force-push is the user's step. |
| "A reviewer reads it as 'fix the previous commit'." | That is the churn. Fold the fix into the commit that added the code. |
| "Keep the refactor separate so the reviewer sees pure restructuring." | That holds for code that predates the branch. Code the branch adds arrives in its final shape. |
| "Only the new changes need committing; the earlier commits are fine." | The story is the whole branch. Run `churn.py --worktree` and act on it. |
| "The unrelated change is harmless at the end of the branch." | Propose its own branch. |

Red flags: a commit subject that starts with "refactor", "simplify", "clean up", "use X instead
of Y" or "fix" and touches code this branch added; any `REWRITE` in the `churn.py` report.
