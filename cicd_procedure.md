# How we work

`main` stays clean, and the issues show what everyone is doing. These rules are for everyone who changes this repository, people and agents alike. How you work on your own branch before it merges is up to you.

How CI chooses and guards its tests is in `docs/architecture/CI.md`; read it before changing CI.

## Issues, pull requests and commits

| Record | What it is for |
|---|---|
| Issue | the whole picture: why, the design, what changes for others, where it stands, who is on it. Look here first |
| PR | what one feature built, and why, as it merges into `main` |
| Commit | what one change did, and why; other agents read them to learn what just changed |

### How work moves

Each piece of work is at one of these stages, and its issue and its PR say which:

| Stage | Issue status | PR | What moves it on |
|---|---|---|---|
| Written down | Backlog | none | someone makes it clear enough to start |
| Waits for a person | Backlog, with `question`, assigned to who decides | none | the answer |
| Waits for another issue | Backlog, marked `Blocked by` it | none | that issue closes |
| Ready | Todo | none | anyone claims it |
| Being worked on | In progress, with a claim comment | none, or a draft | its author finishes it |
| Being checked | In review | ready for review | CI is green. With an assignee, that person reads it first; without one, its author merges it |
| On `main` | Done | merged | `Closes #N` in the PR closes the issue as it merges |
| Dropped | Not planned, or Duplicate | closed, saying why | |

- A PR that finishes its issue says `Closes #N`; one that is a step of it says `issue: #N`, and the issue goes back to In progress. GitHub closes an issue only on a merge into `main`, so work that merged elsewhere stays visible as open.
- A parent issue stays in Backlog while its sub-issues are the work.
- Set a status with `gh api -X PATCH repos/{owner}/{repo}/issues/<N> -f status="In progress"`; find work with `gh issue list --search 'status:Todo'`.
- Mark a blocker with `gh api -X POST repos/{owner}/{repo}/issues/<N>/dependencies/blocked_by -F issue_id=<the blocker's id, not its number>`; `gh issue list --search 'is:blocked'` lists what waits.

### Issues

Issues and PRs are where we talk to each other, in real time: while you work, others ask, answer, claim and change plans there. Follow them actively for as long as you work, as you would a conversation, and answer what is addressed to you or to the person you work for. A mention may not reach an agent by itself, so look: between steps, while CI runs, and again right before you merge. This lists what was said on every issue and PR since your last look (`pulls/comments` in place of `issues/comments` gives the remarks on lines of code):

```sh
gh api 'repos/{owner}/{repo}/issues/comments?since=2026-12-22T12:00:00Z&per_page=100' \
  --jq '.[] | "\(.user.login) \(.html_url)\n\(.body)\n"'
```

When someone asks you to hold a merge or to change course, reply before you go on, also when the answer is no.

Read and write issues at these points in any case:

- **Before you start**, investigation included: search the open issues and PRs for the same work. If there is none, open an issue; two lines are enough for something small.
- **When the work begins, claim it**: In progress, and a comment with the part you take and your branch. Read the comments again: an earlier claim on the same part stands. On a large issue, claim a sub-issue or a step.
- **Before you open the PR**: read the issue again, and look for new ones on the same work.
- **When you stop unfinished**: comment where it stands, and set Todo or Backlog. A claim with no push or comment for a day is free to take; say so when you take it.

Writing one:

- **It holds the whole picture**, so that nobody has to read the PRs to understand the work. Usual order: `## Goal`, `## Plan`, `## Changes`, `## Migration` (how work in progress moves over), `## Status`. Details of one PR stay in that PR.
- **Keep the body current.** A changed plan changes the issue first, then the code; a decision taken in a comment goes into the body.
- **Split a large topic into sub-issues**: a parent for the whole, and an attached sub-issue for each piece (`gh api -X POST repos/{owner}/{repo}/issues/<parent>/sub_issues -F sub_issue_id=<the child's id, not its number>`).
- **Label it** when you open it. A new label is added here first.

  | Group | Label | Meaning |
  |---|---|---|
  | Kind: exactly one | `bug` | the game or a tool does not do what it should, a slow frame included |
  | | `feature` | new or changed behaviour, content or art |
  | | `architecture` | a structural change or cleanup that changes no behaviour |
  | | `process` | CI, checks, these rules |
  | Area: every one the work changes; `process` needs none | `area:kernel` | the simulation, its rules and its balance |
  | | `area:map` | the 3D map and what is drawn on it, battles included |
  | | `area:ui` | the screens, panels and talk, the war room and the ledger |
  | | `area:story` | events, the prologue, their prose and illustrations |
  | | `area:i18n` | the player's language: messages, translations, fonts |
  | Flag: while it holds | `question` | waits for a person's decision; it stands without a kind only while the answer decides what work there is |
  | | `root-fix` | holds the root fix of a quick fix that has merged (below) |

### Pull requests

- **Branch**: `<name>/<topic>`, such as `tommyz/kernel-queue`. An agent uses the name of the person it works for, never a tool's (`claude/`, `codex/`). CI checks this.
- **One PR, one complete feature**: when it merges, the feature works, is tested, and the documents that state its rules are updated. Its tests, renames and doc fixes belong in it. A large change may land in steps when each leaves `main` working, tested and documented on its own.
- **A red `main`** is fixed at once, in a PR of its own. The full run opens the issue ("The full run on main fails"); when a failure belongs to another issue, give that one a line `Covers: <test file>`.
- **The body** follows the template: the issue line, `## Design` (what was built, how it fits the architecture, why this way), `## Changes`, `## Breaking changes` (what breaks for others and how to migrate), `## Verification on the current HEAD` (what ran, what was not checked, the risk left). A PR that touches more than two subsystems under `scripts/` says why.
- **A quick fix** may land before its root fix if it breaks no architecture rule. An open issue with the `root-fix` label holds the root cause, the real fix and what the quick fix leaves behind, and the PR names it.
- **Before it is ready**, tidy the commits; a merge commit keeps them all on `main`. The branch is deleted by GitHub when the PR merges, by its author when it is not needed.

### Human review

People steer the direction; most work is merged by its author once the checks pass. A change goes to a person when it sets or changes the direction that person looks after:

- **Game design: Samuel** (`@samuelzhang1201`): a game rule, what a balance value is for, story and content, what the player sees and decides.
- **Architecture and tech stack: Tommy** (`@Tommy-Zhang3759`): how the layers divide the work, how the kernel is reached and changes state, how the save and the data are shaped, what the project builds on.
- **CI and process: Tommy**: workflows, checks, the rules in this document. A new check that can fail a PR says what it solves that a written rule does not. `.github/CODEOWNERS` lists these files, and `main` holds a PR that changes them until he approves it.

Work within the design and the architecture as they stand is the agent's to decide; write in the issue what others may want to revise. When a decision would change direction, or you are not sure, ask in the issue or the PR with your proposed answer, and assign it to the reviewer. Only the part that depends on the answer waits.

### Commits

- **Commit and push often**, and always before you stop.
- **One logical change each**, in an order that builds. The subject says what; the body says why, and what was considered and rejected. Describe the change, not the session that made it.
- **Keep mechanical changes apart** from those that need judgement, and make them with a script. The commit names the pattern and the number of places. Match narrowly, compare the count with what you expect, and write nothing when they differ; then read the diff. If the change breaks work in progress, the script goes into the issue's `## Migration`.

## Tests

CI runs on every PR into `main` and picks the categories the change affects. Twice a day it runs everything on `main`, because a PR's green covers only its own categories on its own base.

Before committing, run what your change touches, not the full suite:

```sh
./run_tests.sh                         # what differs from origin/main
./run_tests.sh --base HEAD             # uncommitted changes to tracked files
./run_tests.sh --test tests/kernel/test_army_conduct_day.gd
./run_tests.sh --category kernel-military            # add --batch 1 for one CI batch
./run_tests.sh --base origin/main --include simulation
python3 tools/select_gut_tests.py --base origin/main  # show what would run
```

Git does not list untracked files: add a new test to the index, or name it with `--test`. `$GODOT` selects the binary.

`simulation` and `gameplay` play whole campaigns and are slow, so a PR runs them only when its body has this line. Ask for them when a change can alter how a campaign plays out:

```text
GUT_INCLUDE: simulation,gameplay
```

- **A test that passes and fails on the same code is a bug**, in the test or in the code. Find the cause and fix it; a rerun does not settle it. Loosening an assertion, raising a limit or skipping is a fix only when the cause shows the test itself was wrong, and then say why.
- **A test that times code** measures against a reference workload in the same run (`tests/time_budget.gd`), not in milliseconds.
