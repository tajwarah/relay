---
name: relay
description: Build one project together with friends, where every friend uses their own Claude subscription and credits. The shared GitHub repo is the common sandbox, GitHub Issues is the shared task board and memory, and merging to main deploys. Use this whenever the user wants to share a project with friends or teammates, invite someone to help build or deploy it, join a friend's project, asks "what should I work on", wants to hand off work because their Claude credits or limits are running out, wants to pick up where a teammate stopped, open or review a teammate's pull request, or mentions working together, collaborating, splitting work, or "relay" on any of their projects, even if they don't say GitHub.
---

# Relay: build together, each on your own Claude credits

## The idea (explain it to the user if they're new to it)

Claude subscriptions can't be pooled or shared, and one login must never be shared between people (that breaks Anthropic's terms and gets accounts banned). What *can* be shared is everything Claude works on:

| Shared thing | Where it lives | Why it works |
|---|---|---|
| The code ("sandbox") | One GitHub repo, friends added as collaborators | Every friend's Claude clones it and works on its own branch |
| The task board | GitHub Issues with the `relay` label | Claim a task = assign yourself, nobody does the same work twice |
| The memory between people | Handoff comments on the issue + `CLAUDE.md` + `docs/RELAY.md` | A friend's Claude picks up where yours ran out of credits, without re-exploring |
| Deploying | GitHub Actions on merge to `main` | Friends deploy by getting a PR merged; nobody needs your server keys |

So each person spends their own credits on their own branch, and the repo stitches the work together, the same way open-source teams have always worked on GitHub.

## First: who am I in this repo?

Run `bash <skill-dir>/scripts/relay.sh whoami` inside the project. It prints the GitHub login, the repo, and the role:

- **owner** (ADMIN on the repo): can set up relay mode, invite friends, merge, manage deploy secrets.
- **mate** (WRITE): claims tasks, pushes branches, opens PRs, reviews others.
- **outside** (no access): needs an invite, see "Joining" below.

`<skill-dir>` is the folder this SKILL.md is in. All commands below go through `scripts/relay.sh`; run `relay.sh help` for the list.

## Setting a project up for relay mode (owner, once per project)

1. Make sure the project is a git repo on GitHub (`gh repo create` if not; private is fine, collaborators are free).
2. Run `relay.sh setup`. It is safe to re-run, and it:
   - creates the labels `relay`, `in-progress`, `handoff`, `needs-review`, `blocked`;
   - copies this skill into the repo at `.claude/skills/relay/`, so **every friend who clones the repo gets the skill automatically** (project skills load from the repo);
   - creates `docs/RELAY.md` (team rules) and a `CLAUDE.md` starter if missing, from `references/`.
3. Fill in `CLAUDE.md` yourself from what you know about the project: how to run it, how to test it, folder map, what not to touch, how deploy works. Keep it under ~150 lines. This is the single biggest credit saver: every teammate's session reads it instead of spending tokens rediscovering the project.
4. Check that deploy happens from CI on merge to `main` and that secrets (SSH keys, Cloudflare tokens) live in GitHub Actions secrets, not in files. If deploy is still a script run from the owner's laptop, offer to move it into a workflow; friends should never need the owner's keys.
5. Turn the backlog into issues: `relay.sh add "Title" "body"`. Good relay tasks are small (one session, one PR), have a clear "done when", and name the files involved.
6. Show the user the diff and let them commit and push it (ask first; it is their repo).

Branch protection on private repos needs a paid GitHub plan. If it isn't available, the rule "never push to main, always PR" lives in `docs/RELAY.md` and this skill instead. Don't push to `main` directly in relay mode, even as owner, because a push to main deploys.

## Inviting a friend (owner)

Ask for their GitHub username, confirm with the user ("Invite `<name>` with write access to `<repo>`?"), then run `relay.sh invite <github-username>`. It prints a ready-to-send message for the friend (from `references/invite-message.md`). Give it to the user to send; don't send messages on their behalf.

Write access lets them push branches and open PRs. It doesn't show them secrets or give them server logins, but see the trust limit below.

## The admin, and removing someone (owner)

There is one admin: the GitHub account that owns the repo. Only the admin can run `setup`, `invite` and `remove`, decides what gets merged, and holds the deploy secrets.

To remove someone, confirm first ("Remove `<name>` from `<repo>`?"), then run `relay.sh remove <github-username>`. It removes their access or cancels an unaccepted invite, and frees their tasks as handoffs. Remind the admin that the person keeps any copy already downloaded, so change any shared passwords or keys.

Be honest about the limit when inviting: write access is real trust. Without branch protection a collaborator can push to `main`, and can edit GitHub Actions workflows in a way that reads the repo's deploy secrets. Invite only trusted people; for stronger protection the admin needs branch protection and protected environments (on private repos these need a paid GitHub plan).

## Joining a friend's project (mate)

1. Accept the GitHub invite (github.com/notifications or the email).
2. `gh auth login` with **their own** GitHub account, then `gh repo clone <owner>/<repo>` and open Claude Code in that folder.
3. Read `CLAUDE.md` and `docs/RELAY.md`, then run `relay.sh board` to see what's open.

## Live dashboard: who is working, what is changing

When the user wants to see who's working, track changes, or watch progress, start `relay.sh dashboard` in the background (it opens http://127.0.0.1:4747; use `--port` for a second project). It shows each person's state, task, branch and changed files with line counts, warns when two people change the same file, and lists tasks and PRs. It refreshes about every 20 seconds and uses no Claude credits.

Tell the user how it stays private, and what it shares:
- Nothing is hosted. The page is served only on their own computer.
- Status travels through the project's own GitHub repo (`refs/relay/live/<login>`), so only people with repo access can read it. GitHub itself stores it, like the code.
- It shares file names and line counts, never file contents.
- A person shows as online only while **their own** dashboard is running, from the project folder. Anyone with write access could fake a status, so treat it as a convenience, not an audit log.

## Starting a session: "what should I work on?"

Run `relay.sh board`. It shows open relay issues (who has each one), handoffs waiting to be picked up, and open PRs. Recommend in this order:
1. Your own `in-progress` task, if you have one, so you finish before starting something else.
2. A `handoff` issue, since someone already paid for the first half.
3. A PR waiting for review (reviewing is cheap and unblocks a teammate).
4. An unassigned `relay` issue.

Then `relay.sh claim <issue#>`. That assigns you, labels it `in-progress`, pulls `main` and creates the branch `relay/<issue#>-<slug>` (or checks out the existing branch when continuing a handoff). Read the issue *and all its comments* before touching code; the last handoff comment is your starting point.

## While working

- Stay inside the issue's scope. If you find other work, file it with `relay.sh add` instead of doing it; scope creep burns your credits and makes PRs hard to review.
- Commit small and push often (`git push -u origin HEAD`). Pushed work survives if your credits run out mid-task; unpushed work doesn't.
- Run the project's tests before shipping (the command is in `CLAUDE.md`).

## Out of credits or stopping for the day: hand off

This is the heart of relay mode. When the user says they're running low, hitting a limit, stopping, or wants a friend to continue, do this *before* the session ends:

The script refuses to run off the task branch, or if a changed file looks like a secret or is over 5 MB. Fix the cause; don't work around it.

1. Commit and push whatever is there, even if it's broken (say so in the commit message: `wip: ...`).
2. Write the handoff note to a temp file and run `relay.sh handoff <issue#> <note-file>`. It posts the note as an issue comment, labels the issue `handoff`, and unassigns you so anyone can take it.

The note is what a friend's Claude will read with zero context, so make it complete and short:

```
## Handoff from @<login>
**Branch:** relay/<n>-<slug> (pushed, last commit <sha>)
**Done:** what works now, with file paths
**Not done:** what's left, as a checklist
**Next step:** the very first thing to do, concretely
**Gotchas:** anything that wasted time, failing tests, decisions made and why
**How to check it:** the command or click path that shows it working
```

## Shipping: open a PR

`relay.sh ship <issue#>` pushes the branch and opens a PR titled from the issue with `Closes #<n>` in the body and the `needs-review` label. Add a short "what changed / how to test" to the PR body. Merging is what deploys, so a PR is never merged by the person who wrote it unless the owner has said that's fine for that kind of change.

## Reviewing a teammate's PR

`relay.sh review <pr#>` checks out the PR locally and shows its diff summary and CI status. Read the diff, run the tests, try it, and leave the review with `gh pr review <pr#> --approve` or `--request-changes -b "..."`. Ask the user before approving or merging. The owner (or whoever the owner trusts) merges with `gh pr merge <pr#> --squash --delete-branch`, and CI deploys `main`.

## Saving credits as a relay

Tell the user these when relevant, briefly:
- Keep `CLAUDE.md` accurate; update it in the PR whenever you learn something a teammate would otherwise rediscover.
- Small issues, one PR each. Long sessions get expensive as context grows; start a fresh session per task.
- Use a cheaper/faster model for small tasks (docs, copy, simple fixes) and save the big model for hard ones.
- Hand off early rather than letting a session die at the limit with nothing pushed.
- Split by area (e.g. one friend on the server, one on the 3D client) so PRs don't conflict.

## Things to keep safe

- Never put secrets in the repo, in issue comments or in handoff notes. If a teammate needs a secret for local dev, it goes in an untracked `.env` they get from the owner directly, and production secrets stay only in GitHub Actions.
- Never share a Claude login, API key, or GitHub token between people.
- Inviting, merging, approving and pushing to `main` are the user's calls; ask before doing them.
