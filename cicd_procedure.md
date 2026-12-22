# CI/CD Procedure

Work is planned in an issue, delivered as one PR per complete feature from a branch under its author's name, and recorded commit by commit. A PR merges only after every required check on its current HEAD has passed.

## Issues, pull requests and commits

These rules hold for everyone who changes this repository, people and agents alike (2026-12-08). They are about what enters `main`: how you work on your own branches and in a PR before it merges is up to you. Three records describe work, at three heights:

| Record | Height | What it is for |
|---|---|---|
| Issue | the whole picture | why, the design, how it is built where that matters, what changes, how to migrate, where it stands, who is working on it now. Read it instead of trawling PRs and commits; another agent stuck on something looks here first, and most of the time this answers it |
| PR | one feature | what one feature built and why, as it merges into `main` |
| Commit | one change | frequent, close to real time: tells the other agents working now what just changed and why |

### How work moves

`main` stays clean, and the issues show what everyone is doing. Each piece of work is at one of these stages, and its issue and its PR say which:

| Stage | Issue status | PR | What moves it on |
|---|---|---|---|
| Written down | Backlog | none | someone makes it clear enough to start |
| Waits for a decision | Backlog, with `question`, assigned to who decides | none | the answer |
| Ready | Todo | none | anyone claims it |
| Being worked on | In progress, with a claim comment | none, or a draft | its author finishes it |
| Being checked | In review | ready for review | CI is green. With an assignee, that person reads it first; without one, its author merges it |
| On `main` | Done | merged | `Closes #N` in the PR closes the issue as it merges |
| Dropped | Not planned, or Duplicate | closed, saying why | |

- A PR that finishes its issue says `Closes #N`; one that is a step of it says `issue: #N`, and the issue goes back to In progress. GitHub closes the issue only when the PR merges into `main`, so work that merged elsewhere stays visible as open.
- A parent issue stays in Backlog while its sub-issues are the work.
- Set a status with `gh api -X PATCH repos/{owner}/{repo}/issues/<N> -f status="In progress"`; find work with `gh issue list --search 'status:Todo'`.

### Issues

- **Open an issue before the work starts**, for: a change that breaks other work in progress (an interface, a folder, a rule, CI); a structural change; a feature that will take more than one PR or more than one person; a decision other people's work will depend on. A feature that breaks nothing and fits in one PR still gets an issue, but a short one is enough.
- **An issue is where a person or an agent learns the work without reading its PRs or commits.** It states the whole picture: why the work is done, the design, how it is built where that is not obvious from the design, what changes for whom and how work in progress moves over, and where it stands, with links to its PRs. `## Goal`, `## Plan`, `## Changes`, `## Migration` and `## Status` are the usual order; a short issue may say less, but no less than a newcomer needs. An issue is not a log: details of one PR stay in that PR, and the issue keeps the overall shape.
- **Keep it current.** When the plan changes, the issue changes first, then the code. An issue that describes the old plan misleads every agent that reads it. A decision taken in a comment, or a PR that departs from the agreed design, goes back into the body: the plan rewritten, or the comment linked from it as the agreed version.
- **Issues are how agents working at the same time see each other.** Nothing notifies you, so read and write them at these points:
  - **Before you start**, investigation included: search the open issues and PRs for the same work. If there is none, open an issue before writing code; two lines are enough, and the rest can follow.
  - **Claim it** when the work itself begins: set the status to In progress and comment with the part you are taking and your branch. Then read the comments again: if someone claimed the same part first, theirs stands. On a large issue, claim a step or a sub-issue, not the whole.
  - **Before you open the PR**: read the issue again, and look for new ones on the same work. Then set In review.
  - **When you stop** without finishing: comment where it stands, and set the status back to Todo or Backlog unless someone else still holds a part. A claim with no push or comment for a day is free to take; say so when you take it.
- **Split a large topic into sub-issues**: one parent issue for the whole, one attached sub-issue for each piece (`gh api -X POST repos/{owner}/{repo}/issues/<parent>/sub_issues -F sub_issue_id=<the child's id, not its number>`).
- **Labels** say what an issue is at a glance, and let a search find the same work (`gh issue list --label area:map`). Set them when you open the issue, and change them when it changes. Use these names for these meanings; a new label is added here first.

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

- **Your own branches.** Everyone works on branches under their own name: `<name>/<topic>`, such as `tommyz/kernel-queue`. An agent works under the name of the person it works for, never under a tool's name (`claude/`, `codex/`). How you organise work inside your own branches — feature branches, rebases, scratch commits — is up to you. Before a PR is ready for review, its commits become the record `main` keeps (a merge commit keeps them all): one commit per logical change, each in an order that builds, scratch commits squashed. A mechanical change and the changes that need judgement go in separate commits, so a reviewer can skim the one and read the others.
- **One PR, one complete feature.** A PR to `main` delivers a whole feature: when it merges, the feature works, is tested, and the documents that state its rules are updated. A large change may land as steps, each listed in its issue's `## Plan`, when each step's PR leaves `main` working, tested and documented on its own; a PR that only makes sense once the next one lands (data left half converted, a caller pointing at what is not there yet) is not a step. A rename, a test, a doc fix or a follow-up belongs in the PR of the feature it serves. The one exception: the fix for a red `main` (a failed daily run) lands as its own PR at once.
- **The PR body is the feature's record**: a line naming its issue, `Closes #N` or `issue: #N` ("How work moves"; recommended, CI does not require it), then `## Design` (what was built, how it fits the architecture, and why this way and not another), `## Changes` (what changed, by area) `## Breaking changes` (what breaks for other work in progress, and how to migrate; "None" when nothing breaks) and `## Verification on the current HEAD` (what ran on the commit that merges and with what result, what was not checked, and the risk that remains). The PR points to its issue for the wider plan instead of copying it.
- **A quick fix keeps its root fix in sight.** A fix that cannot wait for the root fix may land first, as long as it breaks no architecture rule. Before its PR opens, an open issue holds the root fix: what the root cause is, what the real fix is, and what the quick fix leaves behind. That issue carries the `root-fix` label and stays open until the root fix merges; the quick fix's `## Design` says it is a quick fix and names it. Then `label:root-fix` lists every shortcut still standing.
- **Scope.** In a clean architecture most features touch one or two subsystems under `scripts/`. A PR that spreads wider says why in its `## Design`: a large feature, or a structural change across layers.
- PRs merge with a merge commit, which keeps the feature's commits on `main`. The branch is deleted once its PR merges (the repository does this by itself); a branch that is no longer needed without merging is deleted by its author.

### Human review

People steer the direction; they do not review every change. Most work is done and merged by its author, person or agent, once the checks pass. A change goes to a person when it sets or changes the direction that person looks after:

- **Game design: Samuel** (`@samuelzhang1201`): a game rule, a balance value's intent, story or content, what the player sees and decides. Not the code that carries out a design already agreed.
- **Architecture and tech stack: Tommy** (`@Tommy-Zhang3759`): a change to the architecture's overall design logic, such as how the layers divide the work, how the kernel is reached and changes state, how the save and the data are shaped, or what the project builds on. Not code that works within that logic, such as a new value in the save or a new table.
- **CI and process: Tommy**: a change to how work is checked or merged, such as the workflows, the checks CI runs or the rules in this document. Above all a new check that can fail a PR: its PR says what problem the check solves that a written rule does not. `.github/CODEOWNERS` lists these files, and the ruleset on `main` holds a PR that changes them until he approves it. Tests and test lists are not on it.

Within the design and the architecture as they stand, an agent makes the decisions its work needs, and writes in the issue those that others may want to revise or will build on. When a decision would set or change direction, or the agent is unsure whether it does, it asks in the issue or the PR with its proposed answer, and assigns it to the reviewer. Only the part that depends on the answer waits; other work goes on.

### Commits

- **Commit and push often**: at every change another agent could need to know about, and always before you stop. Other agents read the recent commits to learn what changed while they worked.
- **Each commit says what it changed and why.** The subject line says what; the body says why, and what was considered and rejected. Name the issue when the commit moves its plan on.
- A commit message is not a work diary: it describes the change in the repository, not the session that made it.
- **A mechanical change is made by a script, not by hand**: a rename, a prefix, a call form across many files. The commit names the pattern (or carries the script) and says how many places it changed, so another branch can run the same rewrite and a reviewer can check it. Read the diff anyway, and edit by hand where the pattern is not truly mechanical. A change that breaks work in progress puts that script in its issue's `## Migration`.

  A rewrite script should fail safely. Match each pattern as narrowly as the change allows, count where it matches against the number you expect, and write nothing when they differ. The usual cause of a wrong rewrite is a pattern that also matches text it must not touch: the same word in code and in a comment or a string, a name inside a longer name, an argument that looks like the text being replaced. Narrow such a pattern or edit those places by hand; where code could be hit, compare the code before and after with comments and strings stripped.

`tools/check_pr_gate.py` checks a PR's branch name, the one thing a script can verify. It cannot check that the issue line and the sections say what they should, that an issue is current, that a feature is complete or that a commit explains itself; those are for the reviewer.

## What runs

`.github/workflows/tests.yml` runs on PRs against `main`, on manual dispatch and daily on `main` (the `schedule` cron), without rerunning on merge. A PR's green only covers its selected categories on its own base, and a branch need not be up to date before merging, so the daily run is what checks every category together on merged code: the functional ones, and `simulation` and `gameplay`, which no other run selects unasked. GitHub emails a failed scheduled run to the account that last changed the cron; a red daily run means the merges since the last green one need investigating, and its fix lands as its own PR. `harness-checks` always validates hook behavior, selector behavior, runner failure gates, shell/config syntax and guide caps. `tools/check_pr_gate.py` (tests: `tools/test_check_pr_gate.py`) is the PR gate: it checks the branch name and the `issue:` line ("Issues, pull requests and commits" above), and editing the body reruns it. Pure guidance/harness changes start no Godot process.

`tools/select_gut_tests.py` compares the base commit with the checked-out tree, including deletions and both sides of renames. `tests/categories.json` is the ordered content manifest: expensive content overrides functional subsystem patterns. Functional suites retain single-formula, hand-computed, local save and short deterministic contracts even when they use balance tables or a campaign fixture. Mixed clearance/raid/siege scenario suites opt in as whole files because they also play extended campaign loops; their assertions remain intact. New long campaign/outcome sweeps belong in an opt-in category; new unclassified test directories fail closed.

Known UI/map/ledger/war-room source paths select their functional consumers and bridges. Other tool Python (`tools/**/*.py`) selects no GUT: `harness-checks` runs the `tools/imagegen` and `tools/units3d` Python tests instead. Kernel, runtime prose (`RANDOM_EVENTS.md`, `game_story/`), CSV/data, assets and unknown runtime paths conservatively select all functional categories. Changed or deleted tests select their affected category; mixed changes select the union. Harness/selector/runner/workflow changes and comment-only source changes use dedicated harness self-checks without GUT. Ordinary documentation also needs no GUT. Categories run sorted scripts together, preserving the map hover/picker setup order. A category may declare `ci_batches: N` in the manifest (kernel-military 4, kernel-core 2, map3d 3, ui 6, war_room 2, simulation 3): CI runs N disjoint batches of its scripts on separate runners, packed by measured time. `tests/suite_times.json` holds each suite's GUT seconds on a CI runner; the selector deals the scripts longest first, each to the batch with the least time so far (then the fewest scripts, then the lower index), and a suite not yet measured counts as `default_seconds`. Each batch keeps sorted order, their union is the complete category, each script runs once, and the aggregate requires every batch. Other categories remain one batch. `run_tests.sh` prints one `suite_time <seconds> <suite>` line per suite (from GUT's JUnit report), so every CI log carries the times: `gh run view <run> --log | python3 tools/suite_times.py --update -` refreshes the JSON. N is chosen so the slowest batch's GUT time stays under about four minutes (a job adds about two for setup, the import cache and `parse_all`), and a PR's whole matrix stays under the account's 20 concurrent jobs (the daily run's two extra jobs may queue). A suite cannot be split by a batch: one that alone exceeds a batch's share is split by topic into several files. This is category routing, not a transitive dependency graph.

A test that times code asserts it in units of a fixed reference workload timed in the same run (`tests/time_budget.gd`) rather than in milliseconds: a shared or slow runner moves both sides alike, and the specs' millisecond budgets stay measured on a quiet machine.

PR and manual runs exclude `simulation` and `gameplay` unless they are requested (below); the daily run includes them. The 24-month conduct replay is in `tests/simulation/test_conduct_replay.gd`; the original file retains all ten unit tests. The year-long supply-garrison campaign and the 36-month run of the houses' purses (`tests/simulation/test_house_contract_run.gd`) also require simulation opt-in.

A test that passes and fails on the same code is a bug, in the test or in the code it tests. Find the cause and fix it, in its own PR when it is not the current change's. A rerun can show that a failure is intermittent; it does not settle it. Do not loosen an assertion, raise a limit or skip a test just to make it pass; when the cause shows the test itself was wrong, fix the test and say why.

## Explicit expensive checks

When the plan/acceptance requires expensive coverage, add this exact standalone line to the PR body before CI runs:

```text
GUT_INCLUDE: simulation,gameplay
```

Available opt-in categories are `simulation` and `gameplay`. Request only what the feature needs. Merely mentioning a category in prose does not opt in. Unknown names fail the selector. Editing the PR body triggers a fresh selection run, so adding or removing a request updates the required matrix. The manual Actions workflow runs all functional categories and accepts comma-separated extra names in its `include` input. An empty category creates no job.

## Local commands

Run affected checks on final inputs before committing; no routine full suite:

```sh
./run_tests.sh                         # diff against origin/main
./run_tests.sh --base HEAD             # uncommitted tracked changes
./run_tests.sh --category kernel-military
./run_tests.sh --test tests/kernel/test_army_conduct_day.gd
./run_tests.sh --base origin/main --include simulation
./run_tests.sh --category simulation   # explicit campaign replay request
./run_tests.sh --fast                  # functional kernel + ledger3d
python3 tools/select_gut_tests.py --base origin/main  # inspect JSON selection
```

Diff selection includes tracked working-tree edits; Git does not include untracked files. Add new files to the index or request them with `--test`. Explicit `--category`/`--test` requests select exactly those scripts and also serve as local opt-in for expensive content. Unknown options and missing scripts fail before import. The old global `--shard=I/N` interface is replaced by categories. `--category kernel-military --batch 1` reproduces one manifest-defined CI batch; omit `--batch` to run the complete category locally. Batch indices outside the manifest or combined with other scope fail before import.

Harness-only checks use Python and shell, without Godot:

```sh
python3 tools/test_check_pr_gate.py
python3 tools/test_select_gut_tests.py
python3 tools/test_run_tests.py
python3 tools/test_run_with_timeout.py
sh -n run_tests.sh
```

## Gates and deadlines

Every selected category batch uses the same `run_tests.sh`: forced offline, bounded import/test phases, nonzero GUT exit propagation, ignored-script rejection, exact selected-script count, expected error count (zero without the local GDAI extension, two with it), and the existing narrow runtime-error allow-list. Empty selection succeeds before importing Godot. A timeout exits 124 and preserves the printed test log. `$GODOT` selects the binary; `TEST_TIMEOUT_SECONDS` overrides the per-phase deadline (local default 2700 seconds, CI 2100). CI keeps two import passes and a 75-minute job limit for two phases plus setup.

`gut-tests` aggregates `harness-checks` and the selected matrix. It accepts skipped game jobs only when selection explicitly says no GUT is needed. Failed, pending, cancelled, missing or timed-out required checks never permit merge. A green aggregate proves the selected coverage, not an unrequested full/balance/campaign run. Cache misses can still spend time importing the art tree; these jobs do not replace visual review.

GitHub enforces this on `main` through branch protection: `harness-checks` and `gut-tests` are required status checks, every change needs a PR (zero approvals, since every session merges under the same account), admins are included, and force pushes and deletion are blocked. The branch need not be up to date with `main` before merging. A direct push to `main` is rejected; in an emergency protection is turned off in Settings → Branches and back on afterwards.

## Worktree pruning

The SessionStart hook runs `.claude/hooks/prune_merged_worktrees.py` in the background (tests: `.claude/hooks/test_prune_merged_worktrees.py`, in `harness-checks`). It removes a git worktree only when its HEAD is a merged PR's head commit, it is clean, it holds no git-ignored files but caches (`model_wip/` art and handovers keep it), it is unlocked, not the current checkout and idle an hour; branches stay, and offline it removes nothing. `--dry-run` prints every keep reason; removals go to `<git-common-dir>/prune-merged-worktrees.log`.

