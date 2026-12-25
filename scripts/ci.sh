#!/usr/bin/env bash
set -euo pipefail
assets=skills/repo-ready/assets
# This repository uses its own rules: the copies in use must match what it ships.
cmp scripts/merge-pr.sh "$assets/merge-pr.sh"
cmp .githooks/pre-push "$assets/pre-push"
bash tests/test.sh
