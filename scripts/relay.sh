#!/usr/bin/env bash
# relay.sh - helper for building one GitHub project together, each person on their own Claude.
# Needs: git, gh (logged in). Run inside the project repo.
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LABEL="relay"

die() { echo "relay: $*" >&2; exit 1; }
need_repo() { git rev-parse --show-toplevel >/dev/null 2>&1 || die "not inside a git repo"; }
repo() { gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || die "no GitHub repo for this folder (gh repo create?)"; }
me() { gh api user -q .login; }
default_branch() { gh repo view --json defaultBranchRef -q .defaultBranchRef.name; }
slugify() { echo "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+|-+$//g' | cut -c1-40 | sed -E 's/-+$//'; }

need_admin() {
  local perm; perm=$(gh repo view --json viewerPermission -q .viewerPermission)
  [ "$perm" = ADMIN ] || die "only the project admin can do this (you have $perm)"
}
# handoff/ship only from this task's own branch, so unfinished work never lands on main
need_task_branch() {
  local cur; cur=$(git branch --show-current)
  case "$cur" in "relay/$1-"*) ;; *) die "you are on '$cur', not the branch for #$1 - run: relay.sh claim $1" ;; esac
}
# stop before committing files that look like secrets, or are very large
check_files() {
  local f bad=""
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in
      .env.example) ;;
      .env|.env.*|*.pem|*.key|*.p12|id_rsa*|id_ed25519*|credentials*.json|service-account*.json) bad+="  $f (looks like a secret)"$'\n'; continue ;;
    esac
    [ "$(wc -c < "$f")" -le 5000000 ] || bad+="  $f (over 5 MB)"$'\n'
  done < <(git -c core.quotePath=false diff --name-only HEAD; git -c core.quotePath=false ls-files --others --exclude-standard)
  [ -z "$bad" ] || die "not committing these - remove or git-ignore them first:"$'\n'"$bad"
}

cmd_help() {
  cat <<'EOF'
relay.sh <command>
  whoami                    your login, the repo, your role (owner/mate/outside)
  setup                     owner: labels, copy skill into repo, docs/RELAY.md, CLAUDE.md starter
  invite <github-user>      owner: add a collaborator (write) and print a message to send them
  remove <github-user>      admin: remove someone (or cancel their invite) and free their tasks
  dashboard [--port N]      live page of who is working and what is changing (private, runs locally)
  add "<title>" ["<body>"]  file a relay task as a GitHub issue
  board                     open tasks, handoffs, PRs
  claim <issue#>            assign yourself, label in-progress, create/checkout relay/<n>-<slug>
  handoff <issue#> <file>   push WIP, post the note in <file>, label handoff, unassign yourself
  ship <issue#>             push branch and open a PR that closes the issue
  review <pr#>              check out a PR and show its diff summary + checks
EOF
}

cmd_whoami() {
  need_repo
  local r perm role; r=$(repo)
  perm=$(gh repo view "$r" --json viewerPermission -q .viewerPermission)
  case "$perm" in ADMIN) role=owner ;; WRITE|MAINTAIN) role=mate ;; *) role=outside ;; esac
  echo "login: $(me)"; echo "repo:  $r"; echo "role:  $role ($perm)"
}

ensure_label() { gh label create "$1" --color "$2" --description "$3" --force >/dev/null; }

cmd_setup() {
  need_repo; need_admin
  local root; root=$(git rev-parse --show-toplevel)
  ensure_label relay         0E8A16 "Task for the relay"
  ensure_label in-progress  FBCA04 "Someone is working on it"
  ensure_label handoff      D93F0B "Half done, ready for someone to continue"
  ensure_label needs-review 1D76DB "PR waiting for review"
  ensure_label blocked      B60205 "Waiting on something"
  echo "labels ready"
  if [ "$SKILL_DIR" != "$root/.claude/skills/relay" ]; then
    mkdir -p "$root/.claude/skills"
    rm -rf "$root/.claude/skills/relay"
    mkdir -p "$root/.claude/skills/relay/scripts" "$root/.claude/skills/relay/references"
    cp "$SKILL_DIR/SKILL.md" "$SKILL_DIR/LICENSE" "$root/.claude/skills/relay/"
    cp "$SKILL_DIR"/scripts/*.sh "$SKILL_DIR"/scripts/*.py "$root/.claude/skills/relay/scripts/"
    cp "$SKILL_DIR"/references/*.md "$root/.claude/skills/relay/references/"
    echo "skill copied to .claude/skills/relay (teammates get it when they clone)"
  fi
  mkdir -p "$root/docs"
  [ -f "$root/docs/RELAY.md" ] || { cp "$SKILL_DIR/references/RELAY.md" "$root/docs/RELAY.md"; echo "created docs/RELAY.md"; }
  [ -f "$root/CLAUDE.md" ] || { cp "$SKILL_DIR/references/CLAUDE.template.md" "$root/CLAUDE.md"; echo "created CLAUDE.md starter - fill it in"; }
  grep -qs '^\.env' "$root/.gitignore" || { printf '.env\n.env.*\n' >> "$root/.gitignore"; echo "added .env to .gitignore"; }
  echo "done. Review with: git status && git diff"
}

cmd_invite() {
  need_repo; [ $# -ge 1 ] || die "usage: invite <github-user>"; need_admin
  local r; r=$(repo)
  gh api -X PUT "repos/$r/collaborators/$1" -f permission=push >/dev/null
  echo "invited $1 to $r with write access."
  echo; echo "----- message to send $1 -----"
  sed -e "s|{{REPO}}|$r|g" -e "s|{{FRIEND}}|$1|g" -e "s|{{OWNER}}|$(me)|g" "$SKILL_DIR/references/invite-message.md"
}

cmd_remove() {
  need_repo; [ $# -ge 1 ] || die "usage: remove <github-user>"; need_admin
  local r u="$1" id n found=""; r=$(repo)
  [ "$(echo "$u" | tr '[:upper:]' '[:lower:]')" != "$(me | tr '[:upper:]' '[:lower:]')" ] || die "you can't remove yourself"
  # an invite that was never accepted has to be cancelled separately
  for id in $(gh api "repos/$r/invitations" -q ".[] | select((.invitee.login|ascii_downcase)==(\"$u\"|ascii_downcase)) | .id"); do
    gh api -X DELETE "repos/$r/invitations/$id" >/dev/null; echo "cancelled pending invite for $u"; found=1
  done
  if gh api "repos/$r/collaborators/$u" >/dev/null 2>&1; then
    gh api -X DELETE "repos/$r/collaborators/$u" >/dev/null; echo "removed $u from $r"; found=1
  fi
  [ -n "$found" ] || die "$u is not a collaborator or invitee of $r"
  git push --quiet origin ":refs/relay/live/$u" 2>/dev/null || true  # drop them from the dashboard
  for n in $(gh issue list --assignee "$u" --state open --json number -q '.[].number'); do
    gh issue edit "$n" --remove-assignee "$u" --remove-label in-progress --add-label handoff >/dev/null && echo "freed task #$n"
  done
  echo "note: $u keeps any copy already downloaded. Change any password or key they have seen."
}

cmd_dashboard() { need_repo; exec python3 "$SKILL_DIR/scripts/dashboard.py" "$@"; }

cmd_add() {
  need_repo; [ $# -ge 1 ] || die 'usage: add "<title>" ["<body>"]'
  gh issue create --title "$1" --body "${2:-Done when: (fill in)}" --label "$LABEL"
}

cmd_board() {
  need_repo
  local r; r=$(repo)
  echo "== $r =="
  echo; echo "-- Handoffs waiting to be picked up --"
  gh issue list --label handoff --state open --json number,title -q '.[] | "#\(.number)  \(.title)"' | sed 's/^/  /' || true
  echo; echo "-- In progress --"
  gh issue list --label in-progress --state open --json number,title,assignees \
    -q '.[] | "#\(.number)  \(.title)  [\([.assignees[].login] | join(", "))]"' | sed 's/^/  /' || true
  echo; echo "-- Open tasks (unassigned) --"
  gh issue list --label "$LABEL" --state open --json number,title,assignees,labels \
    -q '.[] | select((.assignees|length)==0) | select([.labels[].name] | index("handoff") | not) | "#\(.number)  \(.title)"' | sed 's/^/  /' || true
  echo; echo "-- Pull requests --"
  gh pr list --state open --json number,title,author,reviewDecision \
    -q '.[] | "PR #\(.number)  \(.title)  by @\(.author.login)  \(.reviewDecision // "NO REVIEW")"' | sed 's/^/  /' || true
}

issue_branch() {
  local n="$1" title; title=$(gh issue view "$n" --json title -q .title)
  echo "relay/$n-$(slugify "$title")"
}

cmd_claim() {
  need_repo; [ $# -ge 1 ] || die "usage: claim <issue#>"
  local n="$1" b base others; b=$(issue_branch "$n"); base=$(default_branch)
  others=$(gh issue view "$n" --json assignees -q '.assignees[].login' | grep -vix "$(me)" || true)
  [ -z "$others" ] || die "#$n is already taken by: $(echo $others). Ask them to hand it off."
  gh issue edit "$n" --add-assignee @me --add-label in-progress --remove-label handoff >/dev/null 2>&1 \
    || gh issue edit "$n" --add-assignee @me --add-label in-progress >/dev/null
  git fetch origin --quiet
  if git show-ref --verify --quiet "refs/remotes/origin/$b"; then
    git checkout "$b" 2>/dev/null || git checkout -b "$b" --track "origin/$b"
    git pull --ff-only --quiet || true
    echo "continuing existing branch $b - read the handoff comments first:"
  else
    git checkout "$base" --quiet && git pull --ff-only --quiet
    git checkout -b "$b"
    echo "new branch $b from $base"
  fi
  echo; gh issue view "$n" --comments
}

cmd_handoff() {
  need_repo; [ $# -ge 2 ] || die "usage: handoff <issue#> <note-file>"
  [ -s "$2" ] || die "note file $2 is empty"
  local n="$1"
  need_task_branch "$n"
  cd "$(git rev-parse --show-toplevel)"
  if [ -n "$(git status --porcelain)" ]; then
    check_files
    git add -A && git commit -m "wip: handoff for #$n" --quiet && echo "committed WIP"
  fi
  git push -u origin HEAD --quiet && echo "pushed $(git branch --show-current) @ $(git rev-parse --short HEAD)"
  gh issue comment "$n" --body-file "$2" >/dev/null
  gh issue edit "$n" --add-label handoff --remove-label in-progress --remove-assignee @me >/dev/null
  echo "handoff posted on #$n - anyone can now: relay.sh claim $n"
}

cmd_ship() {
  need_repo; [ $# -ge 1 ] || die "usage: ship <issue#>"
  local n="$1" title; title=$(gh issue view "$n" --json title -q .title)
  [ -z "$(git status --porcelain)" ] || die "uncommitted changes - commit them first"
  need_task_branch "$n"
  git push -u origin HEAD --quiet
  if gh pr view --json number >/dev/null 2>&1; then echo "PR already open:"; gh pr view --json url -q .url; return; fi
  gh pr create --title "$title" --label needs-review \
    --body "Closes #$n

## What changed

## How to test
"
  gh issue edit "$n" --remove-label in-progress >/dev/null 2>&1 || true
}

cmd_review() {
  need_repo; [ $# -ge 1 ] || die "usage: review <pr#>"
  gh pr checkout "$1"
  gh pr view "$1"
  echo; echo "-- files --"; gh pr diff "$1" --name-only
  echo; echo "-- checks --"; gh pr checks "$1" || true
}

c="${1:-help}"; shift || true
case "$c" in
  help|-h|--help) cmd_help ;;
  whoami|setup|invite|remove|dashboard|add|board|claim|handoff|ship|review) "cmd_$c" "$@" ;;
  *) die "unknown command '$c' (try: help)" ;;
esac
