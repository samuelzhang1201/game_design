# CI/CD Procedure 项目 CI/CD 流程说明

Work is planned in an issue, delivered as one PR per complete feature from a branch under its author's name, and recorded commit by commit. A PR merges only after every required check on its current HEAD has passed.

工作在 issue 里规划，每个完整功能一个 PR、来自作者名下的分支，过程逐个 commit 记录；PR 在当前 HEAD 的全部必需检查通过后才合并。

## Issues, pull requests and commits 议题、PR 与 commit

These rules hold for everyone who changes this repository, people and agents alike (2026-12-08). Three records describe work, at three heights:

| Record | Height | What it is for |
|---|---|---|
| Issue | the whole plan | the most complete record: why, the plan, what will change, how to migrate. Another agent stuck on something looks here first, and most of the time this answers it |
| PR | one feature | what one feature built and why, as it merges into `main` |
| Commit | one change | frequent, close to real time: tells the other agents working now what just changed and why |

### Issues

- **Open an issue before the work starts**, for: a change that breaks other work in progress (an interface, a folder, a rule, CI); a structural change; a feature that will take more than one PR or more than one person; a decision other people's work will depend on. A feature that breaks nothing and fits in one PR still gets an issue, but a short one is enough.
- **An issue holds the whole plan**: `## Goal` (why), `## Plan` (the design and the steps, with the PRs they will become), `## Changes` (what will change for whom), `## Migration` (how work in progress moves over; "None" when nothing breaks) and `## Status` (done, in progress, left, with links to the PRs).
- **Keep it current.** When the plan changes, the issue changes first, then the code. An issue that describes the old plan misleads every agent that reads it.
- **Close it when its last PR has merged**, not before.

### Pull requests

- **Your own branches.** Everyone works on branches under their own name: `<name>/<topic>`, such as `tommyz/kernel-queue`. An agent works under the name of the person it works for, never under a tool's name (`claude/`, `codex/`). How you organise work inside your own branches — feature branches, rebases, scratch commits — is up to you.
- **One PR, one complete feature.** A PR to `main` delivers a whole feature: when it merges, the feature works, is tested, and the documents that state its rules are updated. It is not one step of a feature. A rename, a test, a doc fix or a follow-up belongs in the PR of the feature it serves. The one exception: the fix for a red `main` (a failed daily run) lands as its own PR at once.
- **The PR body is the feature's record**: an `issue: #N` line naming the issue it belongs to, then `## Design` (what was built, how it fits the architecture, and why this way and not another), `## Changes` (what changed, by area) and `## Breaking changes` (what breaks for other work in progress, and how to migrate; "None" when nothing breaks). The product lines follow. The PR points to its issue for the wider plan instead of copying it.
- **Architecture review, in the issue.** Before a PR opens, its author reads the whole diff against `CLAUDE.md` and the documents it points to, and posts the comment below in the PR's issue: one per PR, named by the PR's branch. It is a judgement with evidence, not a form: name the rule, the file or the test that shows each answer, and say plainly what falls short. A review that finds a broken rule or a missed root cause means the code changes before the PR opens, not that the comment explains it away. When the PR's approach changes later, post a new review; the newest counts.

  ```markdown
  ## Architecture review: `<name>/<topic>`

  ### Architecture
  Which layers and modules this touches, and whether it respects their boundaries (layers, the kernel's queue, one way per job). Name the rules that apply.

  ### Root cause
  quick_fix: no
  What caused the problem, how that was established, and whether this change removes it or only its symptom. Where else the same cause could show. For a feature: the need behind it, and whether this meets it or works around a gap.

  ### Design principles
  The design invariants and game rules this comes near, and whether each still holds.

  ### Why this way
  The decision, the alternatives considered, and why they lost.

  ### Impact
  What this does to the whole structure: new dependencies, interfaces, state, data or rules; what it makes easier or harder; debt added or removed.
  ```

  A quick fix is declared, never hidden: `quick_fix: yes, root fix in #N`, where #N is the open issue that holds the root fix. It is for a fix that cannot wait, and it still breaks no architecture rule.
- **Scope.** In a clean architecture most features touch one or two subsystems. A PR that changes more folders under `scripts/` than `MAX_SUBSYSTEMS` says why in a `scope_reason:` line: a large feature, or a structural change across layers.
- PRs merge with a merge commit, which keeps the feature's commits on `main`.

### Commits

- **Commit and push often**: at every change another agent could need to know about, and always before you stop. Other agents read the recent commits to learn what changed while they worked.
- **Each commit says what it changed and why.** The subject line says what; the body says why, and what was considered and rejected. Name the issue when the commit moves its plan on.
- A commit message is not a work diary: it describes the change in the repository, not the session that made it.
- **A mechanical change is made by a script, not by hand**: a rename, a prefix, a call form across many files. The commit names the pattern (or carries the script) and says how many places it changed, so another branch can run the same rewrite and a reviewer can check it. Read the diff anyway, and edit by hand where the pattern is not truly mechanical. A change that breaks work in progress puts that script in its issue's `## Migration`.

`tools/check_pr_gate.py` checks a PR's branch name, its `issue:` line, its three sections, the product lines and the scope line (below), and that the issue holds the PR's architecture review with every section answered. It cannot check that a review is true, that an issue is current, that a feature is complete or that a commit explains itself; those are for the reviewer.

中文摘要：

- **三层记录。** issue 最完整、最宏观：为什么做、完整计划、会改什么、怎么迁移；别的 agent 遇到问题先查对应 issue，大多数时候查 issue 就能解决。PR 记录一个功能。commit 高频、接近实时，是 agent 之间同步"刚改了什么、为什么"的工具。
- **什么时候开 issue：** 动手之前。会影响别人在做的工作的改动（接口、目录、规则、CI）、结构性改动、要分多个 PR 或多人完成的功能、别人要依赖的决定，都必须先开 issue。不影响别人、一个 PR 能完成的功能也要有 issue，写短一些即可。issue 包含 `## Goal`、`## Plan`、`## Changes`、`## Migration`、`## Status`；计划变了先改 issue 再改代码；最后一个 PR 合并后才关闭。
- **PR：** 在自己名下的分支 `<名字>/<主题>` 上做（agent 用它所服务的人的名字，不用 `claude/`、`codex/`；分支内部怎么组织由各人决定）。一个 PR 是一个完整功能，不是其中一步；小修补并入它所服务的功能，唯一例外是修复红掉的 `main`。正文有 `issue: #N` 一行和 `## Design`、`## Changes`、`## Breaking changes` 三节，再跟产品字段。改动 `scripts/` 下超过两个子系统目录要写 `scope_reason:`。
- **架构自查（写在 issue 里）：** 开 PR 之前，作者对照 `CLAUDE.md` 及其指向的文档通读整个 diff，在对应 issue 发一条评论，标题为 `## Architecture review: <分支名>`，每个 PR 一条，分五节回答：是否遵守整体架构；是否解决了 root cause、是不是 quick fix；是否违反游戏设计原则；为什么这样决定；对整体架构的影响。要写依据（规则、文件、测试），不足之处直说。自查发现违反规则或没解决 root cause，先改代码再开 PR。确实要先上 quick fix 时写 `quick_fix: yes, root fix in #N`，N 是记录根本修复的 issue。方案变了就再发一条，以最新一条为准。
- **commit：** 经常提交并推送，停下之前一定推送。每个 commit 的标题写改了什么，正文写为什么、考虑过但没用的方案；推进了 issue 的计划时写上 issue 号。
- **机械改动用脚本做，不手改**（跨很多文件的改名、前缀、调用形式）：commit 写明替换规则（或附上脚本）和改了多少处，让别的分支能跑同一个替换、审阅者能核对。仍要读 diff，规则不完全机械的地方手改。会影响别人在做的工作的，把脚本写进 issue 的 `## Migration`。

## What runs 自动选择

`.github/workflows/tests.yml` runs on PRs against `main`, on manual dispatch and daily on `main` (the `schedule` cron), without rerunning on merge. A PR's green only covers its selected categories on its own base, and a branch need not be up to date before merging, so the daily run is what checks every category together on merged code: the functional ones, and `simulation` and `gameplay`, which no other run selects unasked. GitHub emails a failed scheduled run to the account that last changed the cron; a red daily run means the merges since the last green one need investigating, and its fix lands as its own PR. `harness-checks` always validates hook behavior, selector behavior, runner failure gates, shell/config syntax and guide caps. `tools/check_pr_gate.py` (tests: `tools/test_check_pr_gate.py`) is the PR gate. On every PR numbered at or above `FIRST_POLICY_PR` it checks the branch name, the `issue:` line and the three sections ("Issues, pull requests and commits" above), from `FIRST_REVIEWED_PR` on looks for the PR's architecture review among its issue's comments, and requires the product fields as standalone PR body lines: `prd_step:` (a PRD step such as `Step 5`, `CS-5.1`, `AR-2`, `M3`, or `harness` for a PR changing only harness files), `player_outcome:` (what the player gets from this feature) and `wired:` (`true` only if merging this PR alone changes ordinary campaign play; candidate APIs, tools, proofs, measurements and contracts are `false`). Editing the body reruns the check; posting the review does not, so a job that failed for want of one is rerun by hand (`gh run rerun <run> --failed`). The fields are a declaration for the reader, not a quota: no count of unwired PRs gates a merge (2026-12-07: a backlog limit pushes agents toward visible work at the cost of long-range work). A PR whose diff changes more than `MAX_SUBSYSTEMS` folders under `scripts/` (`kernel`, `ui`, `map3d` …; files directly in `scripts/` and other top-level folders do not count) fails until its body adds a standalone `scope_reason: <why>` line. Older `codex/` and `claude/` PRs keep the rules they were opened under (`FIRST_CHECKED_PR`, `FIRST_SCOPE_CHECKED_PR`). Pure guidance/harness changes start no Godot process.

工作流在面向 `main` 的 PR、手动触发和每天定时（`main` 上全部类别，包括长模拟和玩法情景）时运行。定时运行失败时，先排查上次绿灯以来的合并，修复走独立 PR。专用检查始终运行，并检查 PR 的分支名、`issue:` 行、三节正文、issue 里的架构自查评论（补发评论后要手动重跑失败的任务）和产品字段（`prd_step`、`player_outcome`、`wired`，用独立行声明）；这些字段只是声明，不限制未接入 PR 的数量；改动 `scripts/` 下超过两个子系统目录的 PR，须在正文加 `scope_reason:` 一行说明原因；仅文档或 harness 改动不启动 Godot。

`tools/select_gut_tests.py` compares the base commit with the checked-out tree, including deletions and both sides of renames. `tests/categories.json` is the ordered content manifest: expensive content overrides functional subsystem patterns. Functional suites retain single-formula, hand-computed, local save and short deterministic contracts even when they use balance tables or a campaign fixture. Mixed clearance/raid/siege scenario suites opt in as whole files because they also play extended campaign loops; their assertions remain intact. New long campaign/outcome sweeps belong in an opt-in category; new unclassified test directories fail closed.

选择器比较基准提交与当前工作树，包含删除及重命名前后的路径。分类按测试内容和子系统；公式、局部存档和短确定性测试保留在功能类别，新增长战役或调参扫描必须显式归入可选类别。

Known UI/map/ledger/war-room source paths select their functional consumers and bridges. Other tool Python (`tools/**/*.py`) selects no GUT: `harness-checks` runs the `tools/imagegen` and `tools/units3d` Python tests instead. Kernel, runtime prose (`RANDOM_EVENTS.md`, `game_story/`), CSV/data, assets and unknown runtime paths conservatively select all functional categories. Changed or deleted tests select their affected category; mixed changes select the union. Harness/selector/runner/workflow changes and comment-only source changes use dedicated harness self-checks without GUT. Ordinary documentation also needs no GUT. Categories run sorted scripts together, preserving the map hover/picker setup order. A category may declare `ci_batches: N` in the manifest (kernel-military 4, kernel-core 2, map3d 3, ui 6, war_room 2): CI runs N disjoint batches of its scripts on separate runners, packed by measured time. `tests/suite_times.json` holds each suite's GUT seconds on a CI runner; the selector deals the scripts longest first, each to the batch with the least time so far (then the fewest scripts, then the lower index), and a suite not yet measured counts as `default_seconds`. Each batch keeps sorted order, their union is the complete category, each script runs once, and the aggregate requires every batch. Other categories remain one batch. `run_tests.sh` prints one `suite_time <seconds> <suite>` line per suite (from GUT's JUnit report), so every CI log carries the times: `gh run view <run> --log | python3 tools/suite_times.py --update -` refreshes the JSON. N is chosen so the slowest batch's GUT time stays under about four minutes (a job adds about two for setup, the import cache and `parse_all`), and a PR's whole matrix stays under the account's 20 concurrent jobs (the daily run's two extra jobs may queue). A suite cannot be split by a batch: one that alone exceeds a batch's share is split by topic into several files. This is category routing, not a transitive dependency graph.

已知展示子系统只选相关消费者；其余工具 Python 不启动 GUT，由 `harness-checks` 运行 `tools/imagegen` 和 `tools/units3d` 的 Python 测试；内核、共享夹具、运行时叙事、CSV、资源和未知运行时路径保守选择全部功能类别。测试文件的修改或删除选择它所属的类别。普通文档改动只跑专用检查。分批按 `tests/suite_times.json` 里实测的每个测试文件耗时装箱（最长的先放进当前最轻的一批），CI 日志里的 `suite_time` 行可用 `tools/suite_times.py --update` 刷新；单个文件超过一批的份额时按主题拆文件。

A test that times code asserts it in units of a fixed reference workload timed in the same run (`tests/time_budget.gd`), never in milliseconds: a shared or slow runner moves both sides alike, and the specs' millisecond budgets stay measured on a quiet machine.

PR and manual runs exclude `simulation` and `gameplay` unless they are requested (below); the daily run includes them. The 24-month conduct replay is in `tests/simulation/test_conduct_replay.gd`; the original file retains all ten unit tests. The year-long supply-garrison campaign and the 36-month run of the houses' purses (`tests/simulation/test_house_contract_run.gd`) also require simulation opt-in.

PR 和手动运行默认不包含长模拟和玩法情景类别（可显式请求，见下），每天的定时运行包含。24 个月军纪重放单独存放，原文件的十个单元测试全部保留；全年驻军补给模拟和 36 个月的家族钱袋模拟（`tests/simulation/test_house_contract_run.gd`）同样需显式选择。

## Explicit expensive checks 显式请求

When the plan/acceptance requires expensive coverage, add this exact standalone line to the PR body before CI runs:

计划或验收要求昂贵测试时，在 PR 正文添加独立一行：

```text
GUT_INCLUDE: simulation,gameplay
```

Available opt-in categories are `simulation` and `gameplay`. Request only what the feature needs. Merely mentioning a category in prose does not opt in. Unknown names fail the selector. Editing the PR body triggers a fresh selection run, so adding or removing a request updates the required matrix. The manual Actions workflow runs all functional categories and accepts comma-separated extra names in its `include` input. An empty category creates no job.

只请求当前步骤需要的类别。修改 PR 正文会重新选择测试，添加或删除请求会更新必需矩阵。手动触发运行全部功能类别，并可在 `include` 输入框填额外类别；空类别不创建任务。

## Local commands 本地命令

Run affected checks on final inputs before committing; no routine full suite:

提交前针对最终代码运行相关检查，不例行跑全量：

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

差异选择包含已跟踪文件的工作树修改，不含未跟踪文件；新文件需暂存或用 `--test` 显式请求。类别或文件请求只运行指定内容，拼错参数或缺少脚本会在导入前失败。

Harness-only checks use Python and shell, without Godot:

```sh
python3 tools/test_check_pr_gate.py
python3 tools/test_select_gut_tests.py
python3 tools/test_run_tests.py
python3 tools/test_run_with_timeout.py
sh -n run_tests.sh
```

## Gates and deadlines 检查和超时

Every selected category batch uses the same `run_tests.sh`: forced offline, bounded import/test phases, nonzero GUT exit propagation, ignored-script rejection, exact selected-script count, expected error count (zero without the local GDAI extension, two with it), and the existing narrow runtime-error allow-list. Empty selection succeeds before importing Godot. A timeout exits 124 and preserves the printed test log. `$GODOT` selects the binary; `TEST_TIMEOUT_SECONDS` overrides the per-phase deadline (local default 2700 seconds, CI 2100). CI keeps two import passes and a 75-minute job limit for two phases plus setup.

每个选中类别共用同一 runner，保留离线、导入和测试超时、退出码、解析、脚本数量、预期错误数和运行时错误门禁。空选择在导入前结束；超时返回 124 并保留日志。

`gut-tests` aggregates `harness-checks` and the selected matrix. It accepts skipped game jobs only when selection explicitly says no GUT is needed. Failed, pending, cancelled, missing or timed-out required checks never permit merge. A green aggregate proves the selected coverage, not an unrequested full/balance/campaign run. Cache misses can still spend time importing the art tree; these jobs do not replace visual review.

汇总只在专用检查及所选类别通过时成功；只有选择器明确无需 GUT 才允许跳过。绿色代表选中覆盖通过，不代表未请求的长模拟或全量通过，也不能代替视觉审查。

GitHub enforces this on `main` through branch protection: `harness-checks` and `gut-tests` are required status checks, every change needs a PR (zero approvals, since every session merges under the same account), admins are included, and force pushes and deletion are blocked. The branch need not be up to date with `main` before merging. A direct push to `main` is rejected; in an emergency protection is turned off in Settings → Branches and back on afterwards.

GitHub 分支保护强制执行：`harness-checks` 和 `gut-tests` 为必需检查，所有改动必须走 PR（无需批准，因为所有 session 都用同一个账号），管理员同样受约束，禁止强推和删除 main；合并前不要求与 main 同步。直接 push main 会被拒绝，紧急情况下在 Settings → Branches 临时关闭保护后再恢复。

## Worktree pruning

The SessionStart hook runs `.claude/hooks/prune_merged_worktrees.py` in the background (tests: `.claude/hooks/test_prune_merged_worktrees.py`, in `harness-checks`). It removes a git worktree only when its HEAD is a merged PR's head commit, it is clean, it holds no git-ignored files but caches (`model_wip/` art and handovers keep it), it is unlocked, not the current checkout and idle an hour; branches stay, and offline it removes nothing. `--dry-run` prints every keep reason; removals go to `<git-common-dir>/prune-merged-worktrees.log`.

SessionStart hook 在后台删除已合并 PR 的 worktree：HEAD 等于已合并 PR 的头提交、工作区干净、除缓存外没有被忽略的文件、未锁定、非当前 checkout 且闲置一小时；分支保留，离线时不删。`--dry-run` 列出每个保留原因。
