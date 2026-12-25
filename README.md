<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/images/flow-dark.svg">
  <img alt="repo-ready: a branch passes a pull request, checks, a review and a gate before it reaches main" src=".github/images/flow-light.svg">
</picture>

An agent skill that sets up your repository so coding agents work in branches, get reviewed by a different agent, and can't merge broken code by accident. It runs on your machine: **no GitHub Pro, no Actions minutes.**

```sh
npx skills add xPokerr/repo-ready -g
```

Then open a project and tell your agent:

> Set up this repo with repo-ready

## What your agents will run into

| When an agent tries to… | it gets |
|---|---|
| push straight to `main` | 🛑 `open a pull request instead of pushing to main` |
| push an API key or a `.env` file | 🛑 `possible secrets in these commits` |
| merge without a review | 🛑 `no review for the current commit` |
| sneak in a commit after the review | 🛑 `no review for the current commit` |
| merge code that breaks with the latest `main` | 🛑 `scripts/ci.sh failed in a clean copy` |
| merge a change to login, payments or migrations | ✋ `the user must merge on GitHub` |
| merge something reviewed and passing | ✅ squash merge |

## What lands in your repo

```text
AGENTS.md                 the rules, read by every agent
CLAUDE.md, GEMINI.md      one line each, pointing to AGENTS.md
scripts/ci.sh             your install, lint, test and build commands
scripts/merge-pr.sh       the gate
.githooks/pre-push        blocks main and leaked keys
.github/sensitive-paths   what only you can merge
```

Everything is plain Markdown and Bash. Edit it, or delete it and it's gone.

## How the review works

The agent that wrote the code never approves it. It hands the pull request to a second agent with a clean context, on a stronger model when one is available. The verdict is tied to one exact commit, so a new commit needs a new look. After three rounds without agreement, the agents stop and ask you. Markdown edits of up to 20 lines skip the review.

<details>
<summary><b>Which agents does it work with?</b></summary>
<br>

Any agent that reads `AGENTS.md`, `CLAUDE.md` or `GEMINI.md` and can run a shell. The full cycle has been run with Claude Code and DeepSeek Harness. Codex picks up the skill, but has not been through a full cycle yet. Reports from other agents are welcome.

You need `git`, [`gh`](https://cli.github.com) (logged in), `jq` and Bash.
</details>

<details>
<summary><b>Why not branch protection and GitHub Actions?</b></summary>
<br>

On private repositories, branch protection needs a paid plan and Actions minutes are limited. The gate tests the pull request merged with the current `main`, in a temporary clean copy on your computer. If you already have workflows, they stay untouched, but the gate doesn't read their results.
</details>

<details>
<summary><b>What it doesn't do</b></summary>
<br>

- It stops mistakes, not sabotage. An agent determined to bypass a local hook can.
- Checks run on your operating system only.
- The key scanner knows common formats, not every secret.
- Pull requests from forks are left to you, because the gate never runs a stranger's code.
</details>

<details>
<summary><b>Updating</b></summary>
<br>

Run `npx skills update -g`, then tell your agent "update the repo-ready rules in this repo". It opens a pull request and keeps your project's own notes.
</details>

## License

[MIT](LICENSE)
