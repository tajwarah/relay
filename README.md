# relay

Build one project together with friends, where **everyone uses their own Claude subscription**. When your Claude stops, your friend's Claude carries on.

`relay` is a skill for [Claude Code](https://claude.com/claude-code). Your GitHub repo is the shared workspace, GitHub Issues is the task board, and handoff notes carry the context from one person to the next. Claude accounts and logins are never shared.

## What you need
- Claude Code, with your own subscription
- [git](https://git-scm.com), the [GitHub CLI](https://cli.github.com) (`gh auth login` with your own account) and Python 3
- macOS or Linux. Windows is untested (try WSL).

## Install

```bash
git clone https://github.com/tajwarah/relay ~/.claude/skills/relay
```

Then start a new Claude Code session. To update later:

```bash
git -C ~/.claude/skills/relay pull
```

Friends joining a project that is already set up don't need this step: the skill comes with the project.

## How to use

Open Claude Code inside your project and talk to it normally.

### Project admin (the repo owner)
| Say | What happens |
|---|---|
| "set up relay for this project" | Adds labels, team rules, a `CLAUDE.md` starter and a copy of the skill. Review, commit and push these. |
| "turn the to-do list into relay tasks" | Creates GitHub issues |
| "invite `<github-username>`" | Gives write access and writes a message to send them |
| "remove `<github-username>`" | Removes access or cancels the invite, and frees their tasks |

### Everyone
| Say | What happens |
|---|---|
| "what should I work on?" | Shows open tasks, handoffs and pull requests |
| "claim task 12" | Assigns it to you and creates your branch |
| "show the relay dashboard" | Opens the live page |
| "hand off, I'm running out of credits" | Pushes your work and leaves a note for the next person |
| "ship this" | Opens a pull request |
| "review PR 5" | Checks it out and reviews it with you |

### Joining a friend's project
1. Accept the GitHub invite.
2. `gh repo clone <owner>/<project>`
3. Open Claude Code in that folder and ask "what should I work on?"

### Without Claude
The same commands work in a terminal, from inside the project:

```bash
bash ~/.claude/skills/relay/scripts/relay.sh help
```

## Live dashboard
Shows who is editing, which files they changed (with line counts), overlaps and task progress. It refreshes about every 20 seconds.

- Runs only on your computer (`127.0.0.1:4747`). Nothing is hosted.
- Status is stored in your project's GitHub repo, so only people with repo access can read it.
- Shares file names and line counts, never file contents.
- You appear online only while your own dashboard is running.

## Know the limits
- **Invite only people you trust.** Without branch protection, a collaborator can push to `main`, and can change GitHub Actions workflows to read deploy secrets. On private repos, protection needs a paid GitHub plan.
- Removing someone doesn't delete their downloaded copy. Change any password or key they have seen.
- The secret check in handoff looks at file names only, not at what's inside your code.
- The dashboard is not an audit log: a collaborator could fake a status.
- **Early version:** tested with a simulated GitHub, not yet with a real team.

## License
[MIT](LICENSE)
