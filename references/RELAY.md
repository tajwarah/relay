# How we build together

Each of us uses **our own** Claude subscription and our own GitHub account. Never share logins, API keys or tokens.

## The loop
1. `board` – see what's open (`bash .claude/skills/relay/scripts/relay.sh board`, or just ask Claude "what should I work on?")
2. `claim <issue#>` – assigns you and makes your branch `relay/<n>-<name>`
3. Work, commit small, push often
4. Out of credits or done for the day? Ask Claude to **hand off**: it pushes your work and leaves a note on the issue so the next person continues
5. Finished? `ship <issue#>` opens a pull request
6. Someone else reviews; the owner merges; merging to `main` deploys automatically

## Live dashboard
Keep it running while you work, so others can see you: `bash .claude/skills/relay/scripts/relay.sh dashboard`
It shares your task, branch and changed file names (not contents) with people who can access this repo.

## Rules
- Never push to `main`. Everything goes through a PR, because `main` deploys.
- One issue = one branch = one PR. Found other work? File a new issue.
- Read the issue's comments before starting, especially the last handoff.
- Run the tests before shipping (see `CLAUDE.md`).
- No secrets in code, issues or comments. Local secrets go in `.env` (git-ignored).
- Learned something the next person would need? Add it to `CLAUDE.md` in your PR.
