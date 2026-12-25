#!/usr/bin/env bash
# Runs the gate and the hook against a local git remote and a fake `gh`. No network.
set -euo pipefail
assets=$(cd "$(dirname "$0")/../skills/repo-ready/assets" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "${tmp:?}"' EXIT
fails=0

mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") if [[ ${6:-} == --jq ]]; then jq -r "$7" "$FAKE/info.json"; else cat "$FAKE/info.json"; fi ;;
  "repo view") echo main ;;
  "api --paginate") cat "$FAKE/files" ;;
  "pr merge") echo "$*" >"$FAKE/merged" ;;
  *) echo "unexpected gh $*" >&2; exit 99 ;;
esac
EOF
chmod +x "$tmp/bin/gh"
export FAKE=$tmp PATH="$tmp/bin:$PATH"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

git init -q --bare "$tmp/remote"
git init -q -b main "$tmp/repo"; cd "$tmp/repo"
mkdir .github .githooks scripts
echo '[[ ! -e broken ]] && [[ $CI == true ]] && [[ ! -e untracked ]]' >scripts/ci.sh
cp "$assets/sensitive-paths" .github/; cp "$assets/pre-push" .githooks/; chmod +x .githooks/pre-push
git config core.hooksPath .githooks; git remote add origin "$tmp/remote"
git add .; git commit -qm init

expect() { # name, wanted exit code, actual exit code
  if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1 (exit $3)"; fails=$((fails + 1)); fi
}
run() { local rc=0; "$@" >"$tmp/out" 2>&1 || rc=$?; echo "$rc"; }

expect "hook allows creating main" 0 "$(run git push origin main)"
git commit -q --allow-empty -m direct
expect "hook blocks pushing to main" 1 "$(run git push origin main)"
expect "hook allows a feature branch" 0 "$(run git push origin HEAD:refs/heads/feat/x)"

B=$(printf 'b%.0s' {1..40})
# The fake key is split so that this file does not look like a secret.
key="ghp""_$(printf 'x%.0s' {1..36})"
git checkout -q -b leak; echo "k=$key" >k.txt; git add k.txt; git commit -qm leak
git rm -q k.txt; git commit -qm "remove it"
expect "hook finds a secret in history" 1 "$(run git push origin leak)"
expect "hook does not print the secret" 1 "$(run grep -q "$key" "$tmp/out")"
git reset -q --hard origin/main; echo "k=sk""-$(printf '0%.0s' {1..32})" >k.txt; git add k.txt; git commit -qm deepseek
expect "hook finds a DeepSeek key" 1 "$(run git push origin leak)"
git reset -q --hard origin/main; echo a >k.txt; git add k.txt; git commit -qm a
git checkout -q -b other origin/main; echo b >k.txt; git add k.txt; git commit -qm b
git checkout -q leak; git merge -q other >/dev/null 2>&1 || true; echo "k=$key" >k.txt; git add k.txt; git commit -qm merge
expect "hook finds a secret added in a merge" 1 "$(run git push origin leak)"
git reset -q --hard origin/main; echo "k=$key # not-a-secret" >k.txt; git add k.txt; git commit -qm fake
expect "hook accepts a marked fake" 0 "$(run git push origin leak)"
expect "hook allows deleting a branch" 0 "$(run git push origin :leak)"
git reset -q --hard origin/main; echo A=1 >.env.local; git add -f .env.local; git commit -qm env
expect "hook blocks an env file" 1 "$(run git push origin leak)"
git reset -q --hard origin/main; echo A= >.env.example; git add -f .env.example; git commit -qm example
expect "hook allows .env.example" 0 "$(run git push origin leak)"
git checkout -q main

pr_head() { A=$(git rev-parse HEAD); ok="VERDICT: APPROVE sha=$A sensitive=no"; git push -qf origin HEAD:refs/pull/7/head; }
touch untracked # must not reach the clean copy
git checkout -q -b pr; echo 1 >app.ts; git add app.ts; git commit -qm pr; pr_head
# gate <name> <merge|block|ready> <files> <verdict body> [author] [fork] [lines] [base]
gate() {
  rm -f "$tmp/merged"; printf '%b\n' "$3" >"$tmp/files"; 
  jq -n --arg sha "$A" --arg body "$4" --arg who "${5:-OWNER}" --argjson n "${7:-50}" --arg base "${8:-main}" --argjson fork "${6:-false}" \
    '{state:"OPEN",isDraft:false,isCrossRepository:$fork,baseRefName:$base,headRefOid:$sha,changedFiles:1,additions:$n,deletions:0,
      comments:(if $body == "" then [] else [{authorAssociation:$who,body:$body}] end)}' >"$tmp/info.json"
  local rc; rc=$(run bash "$assets/merge-pr.sh" 7)
  if [[ $2 == merge ]]; then
    expect "$1" 0 "$rc"
    grep -q -- "--match-head-commit $A" "$tmp/merged" || { echo "FAIL $1: not merged"; fails=$((fails + 1)); }
  else
    expect "$1" "$([[ $2 == ready ]] && echo 3 || echo 1)" "$rc"
    [[ ! -e $tmp/merged ]] || { echo "FAIL $1: merged"; fails=$((fails + 1)); }
  fi
}
gate "approved"                      merge src/app.ts "$ok"
gate "approved, CRLF comment"        merge src/app.ts $'Fine.\r\n'"$ok"$'\r\n'
gate "author.ts is not auth"         merge src/author.ts "$ok"
gate "no review"                     block src/app.ts ""
gate "review of an older commit"     block src/app.ts "VERDICT: APPROVE sha=$B sensitive=no"
gate "changes requested"             block src/app.ts "VERDICT: CHANGES_REQUESTED sha=$A sensitive=no"
gate "later rejection wins"          block src/app.ts "$ok"$'\n'"VERDICT: CHANGES_REQUESTED sha=$A sensitive=no"
gate "verdict from a stranger"       block src/app.ts "$ok" NONE
gate "verdict quoted mid-comment"    block src/app.ts "$ok"$'\n'"This was only an example."
gate "reviewer says sensitive"       ready src/app.ts "VERDICT: APPROVE sha=$A sensitive=yes"
gate "PR from a fork"                block src/app.ts "$ok" OWNER true
gate "wrong base branch"             block src/app.ts "$ok" OWNER false 50 develop
gate "sensitive: auth folder"        ready "src/app.ts\nsrc/auth/token.ts" "$ok"
gate "sensitive: workflow"           ready .github/workflows/ci.yml "$ok"
gate "sensitive: migration"          ready db/migrations/001.py "$ok"
gate "sensitive: local CI script"    ready scripts/ci.sh "$ok"
gate "sensitive without review"      block src/auth/token.ts ""
gate "small SKILL.md change"         block tools/SKILL.md "" OWNER false 1
gate "small docs change"             merge docs/guide.md "" OWNER false 4
gate "small docs change, rejected"   block docs/guide.md "VERDICT: CHANGES_REQUESTED sha=$A sensitive=no" OWNER false 4
gate "large docs change"             block docs/guide.md "" OWNER false 21
gate "small code change"             block src/app.ts "" OWNER false 1
gate "small change to the rules"     block AGENTS.md "" OWNER false 1

# The PR's own CI pushes to main, as another agent merging meanwhile would.
main=$(git rev-parse origin/main)
echo 'git push -q --no-verify origin "$(git commit-tree -p origin/main -m race "origin/main^{tree}")":main' >scripts/ci.sh
git commit -qam race; pr_head
gate "main moves during CI"          block src/app.ts "$ok"
git push -qf --no-verify origin "$main:main"; git reset -q --hard HEAD~1
echo 'sed -i.bak "s/headRefOid\": \"./headRefOid\": \"x/" "$FAKE/info.json"' >scripts/ci.sh
git commit -qam moved; pr_head
gate "sensitive PR changes during CI" block src/auth/token.ts "$ok"
git reset -q --hard HEAD~1

touch broken; git add broken; git commit -qm broken; pr_head
gate "local CI fails"                block src/app.ts "$ok"
gate "sensitive, local CI fails"     block src/auth/token.ts "$ok"
gate "small docs change, CI fails"   block docs/guide.md "" OWNER false 4
git reset -q --hard HEAD~1; pr_head
other=$(git commit-tree -p origin/main -m other "$(git hash-object -w -t blob /dev/null | xargs -I{} printf '100644 blob {}\tbroken\n' | cat - <(git ls-tree origin/main) | git mktree)")
git push -q --no-verify origin "$other:main"
gate "breaks only with latest main"  block src/app.ts "$ok"
git checkout -q --detach "$other"; git rm -q broken; echo 2 >app.ts; git add app.ts; git commit -qm conflict
git push -q --no-verify origin HEAD:main; git checkout -q pr
gate "conflicts with main"           block src/app.ts "$ok"
expect "temporary copies removed" 1 "$(git worktree list | wc -l | tr -d ' ')"
git checkout -q --detach origin/main
echo '(' >.github/sensitive-paths; git commit -qam bad; git push -q --no-verify origin HEAD:main
gate "broken pattern fails closed"   block src/app.ts "$ok"
git rm -q .github/sensitive-paths; git commit -qm none; git push -q --no-verify origin HEAD:main
gate "missing list fails closed"     block src/app.ts "$ok"

[[ $fails == 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
