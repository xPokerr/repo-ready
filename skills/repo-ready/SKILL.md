---
name: repo-ready
description: Set up a code repository so AI agents can work in it safely - AGENTS.md rules, branch and PR workflow, local CI, independent review and a merge gate that needs no paid GitHub plan or Actions minutes. Use when creating a new project, when starting work in one of the user's repositories whose AGENTS.md has no "repo-ready" marker, or when the user asks to adopt or update these rules.
---

# repo-ready

Puts the working rules inside the repository, so every agent follows them without this skill. Works with any agent that can read files and run `git`, `gh`, `jq` and Bash.

Talk to the user in their language. Paths under `assets/` are relative to this file.

## 1. Check whether it applies

- The user asked to update the rules: compare `scripts/merge-pr.sh`, the hook and the general sections of `AGENTS.md` with `assets/`, keep what is specific to the project, and open one PR.
- Otherwise, `AGENTS.md` contains `<!-- repo-ready:v1 -->`: already set up. Follow `AGENTS.md`, and only check that its git hooks are active in this clone.
- The repository belongs to someone else: stop. Follow that project's own rules.
- Existing repository of the user: say in two lines what you will add, that it means pushing a branch and opening a PR, and ask once. If the user declines, drop it for the session.
- New project, or the user asked for this: go ahead.

## 2. Look before writing

Read the existing instruction files, README, manifests, workflows, default branch and remote. Look for existing git hooks in all three places: `git config core.hooksPath`, `.husky/`, and files without `.sample` in `$(git rev-parse --git-common-dir)/hooks`.

Find the real install, run, test, lint and build commands and run them. Never write a command you have not seen work; if one fails, say so.

No GitHub remote: ask before creating one, and propose private.

## 3. Add the files

Existing repository: work on a branch named `chore/repo-ready`. New repository: these files are part of the first commit on `main`.

| File | What to do |
|---|---|
| `AGENTS.md` | From `assets/AGENTS.md`. Fill every `{{...}}`. If one exists, merge: keep its project facts, and ask when a rule contradicts. |
| `CLAUDE.md` | One line: `@AGENTS.md`. If one exists, add that line at the top and keep the rest. |
| `GEMINI.md` | One line: `@./AGENTS.md`. Same handling. |
| `scripts/merge-pr.sh` | Copy `assets/merge-pr.sh` unchanged, executable. |
| `.github/sensitive-paths` | Copy `assets/sensitive-paths`, then adjust it to this project's real folders. |
| `.githooks/pre-push` | Copy `assets/pre-push`, executable. If the default branch is not `main` or `master`, add its name to the pattern. If the repository already has hooks, see below. |
| `scripts/ci.sh` | Local CI, executable: `#!/usr/bin/env bash`, `set -euo pipefail`, then the install, lint, type, test and build commands of `AGENTS.md`. It must work in a fresh checkout with no `.env`, and must never deploy or touch real data. |
| `.gitignore` | Make sure `.env*` files with secrets are ignored (`!.env.example`). |

No tests yet: add one small test of the main flow, so CI checks something real.

Do not add GitHub Actions workflows: checks run on the user's machine. If the repository already has some, leave them alone and tell the user which ones use Actions minutes. The merge gate does not read their results.

Existing hooks: if the active hooks folder is outside this repository (for example a global `core.hooksPath`), stop and ask the user: editing it would affect other projects, and overriding it would switch it off here. Otherwise never change `core.hooksPath`, that would switch the current hooks off. Add the check to the current `pre-push` instead. Git sends the pushed refs on stdin only once, so if another hook reads them too, save stdin first and pass it to both. `{{HOOK_COMMAND}}` in `AGENTS.md` is the command that activates the hooks this project really uses (`git config core.hooksPath .githooks` if it had none).

Do not add changelogs, release automation, issue templates or other tooling unless asked.

## 4. Activate

```sh
git config core.hooksPath .githooks   # only if the repository had no hooks
gh repo edit --enable-squash-merge
```

- New repository: push `main` once (the hook allows creating it), then use PRs for everything.
- Existing repository: open the PR and follow the new `AGENTS.md` for it too: passing `scripts/ci.sh`, independent review, fixes, new review. Then the user merges it on GitHub, because it changes the rules and the gate only works once it is on the default branch.

## 5. Verify and report

Check that no `{{` is left in `AGENTS.md`, that `scripts/ci.sh` passes in a fresh clone, and that the active hook (`git rev-parse --git-path hooks/pre-push`) refuses the real default branch: `echo "x 1 refs/heads/<default-branch> 1" | <hook>` must exit 1.

Tell the user what was added, what you ran, and the limits: checks run only on this machine's operating system, and without paid branch protection, the hook and the gate stop mistakes, not someone who deliberately bypasses them.
