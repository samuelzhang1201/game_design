# CI

How CI chooses, deals and guards its tests. Read it before changing the workflow, the selector or the runner; to work on the game, `docs/architecture/CICD_PROCEDURE.md` is enough.

## The workflow

`.github/workflows/tests.yml` runs on PRs into `main`, on manual dispatch and twice a day on `main` (the `schedule` crons). It does not rerun on merge, and a branch need not be up to date before merging, so the scheduled full run is the only one that checks every category together on merged code.

- `harness-checks` runs the Python and shell self-checks: the PR gate, the selector, the runner, the hooks, the document links and the size of `CLAUDE.md`. Every PR waits for it, so it holds nothing else, installs no package, and runs its checks side by side (`tools/side_by_side.py`).
- `gut-selected` runs the chosen GUT scripts, the categories dealt to as few machines as they need, four Godots on each.
- `tool-tests` runs the Python tests of the tools, and `tools/map3d/bake_inputs.py`: whether each built 3D map still answers to the tables and scripts it was made from. It runs beside the GUT jobs, when the selector chooses it.
- `gut-tests` passes only when `harness-checks`, every GUT job and a chosen `tool-tests` passed. Skipped jobs count only when the selector said that they are not needed.

The PR gate, `tools/check_pr_gate.py`, checks the branch name. Editing a PR's body runs the workflow again.

`art-apart.yml`, a workflow of its own for the time of #1179, fails a PR that changes both the kernel (`scripts/kernel/`) and art: the pictures and models in `assets/`, shaders, the map's bake, the opening.

Branch protection on `main` requires `harness-checks` and `gut-tests` and a PR for every change, admins included, and blocks force pushes and deletion. In an emergency it is turned off in Settings → Branches, and back on afterwards.

## The full run

When a scheduled run has finished, `.github/workflows/daily-report.yml` runs `tools/daily_report.py`. What failed goes into one `bug` issue in Todo, "The full run on main fails": the tests, the run that first saw each, and the PRs merged since the run before that. The next run rewrites that list, and closes the issue when all of it passes.

A failure that another open issue already deals with is left out when that issue has a line `Covers: tests/kernel/test_siege.gd` (a whole file, or `file::test`; several with commas). Only a collaborator's issue counts, since anyone can open one here.

A job that fails without naming a test, such as a crash or a deadline, is listed by the job's name. To see what the tool would say about a run, start the workflow by hand with the run's id: it only prints.

## Which tests run

`tools/select_gut_tests.py` compares the base commit with the tree, deletions and both sides of a rename included. For a PR the base is the `main` that CI merged it into, so what others merged meanwhile does not count. `tests/categories.json` assigns each test file to one category, in order: the expensive patterns come first. It routes by category and does not follow dependencies.

| Changed | Runs |
|---|---|
| UI, map, ledger, war room or model code, the export | the categories its route names, and `source-scan` |
| Kernel, `data/`, assets, `game_story/`, anything unknown | every functional category |
| A test, deleted ones included | its category, and `source-scan` |
| `docs/`, `.github/` and other dot files, documents, the harness itself, a script or shader changed only in its comments, `tools/**/*.py` without a route | no GUT |

Several changes run the union. A test file that no pattern matches fails the selector.

A script or shader (`.gd`, `.gdshader`, `.gdshaderinc`, `.py`, `.sh`, YAML, TOML) counts as changed when its code differs from the base with comments and blank lines taken out, each file on its own. A Python docstring is a comment here; text in a GDScript string, such as a shader's source, is code. In an `.import` file the lines Godot generates do not count (where the imported copies lie, and in which formats), only its importer and settings.

Some tests read scripts and shaders as text: the guards of the layers, the kernel's state, the words and the like. A change to any code can fail one, so `source-scan` runs them all, as a category of its own, whenever code changes and the full set does not run already. Such a test reads a source file with `SourceCode.of(path)` (`tests/source_code.gd`), which takes the comments out; that is how the selector finds it, and why a change to comments alone runs none. A check on comments themselves is a Python check in `harness-checks`, which runs on every change (`tools/check_doc_links.py`, `tools/check_attribution_wording.py`).

`harness-checks` checks out the tree without its large art files (the `sparse-checkout` list in `tests.yml`). A check that opens one adds it to that list; `tool-tests` checks out only what the tools and the bake read.

`tool-tests` runs when a file under `tool_tests` in `tests/categories.json` changes, or one that a bake of the map reads, which `bake_inputs.py` names itself; the runs on `main` always include it. A `test_*.py` in a folder under `tools/` or `assets/` is found by its place, needs its folder in that list, and may use the packages of `tools/requirements-tests.txt`. A test of a script directly in `tools/` is named in the workflow. `tools/test_select_gut_tests.py` fails for a Python test that no job runs.

`simulation` runs in the full run and on request (`GUT_INCLUDE`). It holds whole campaigns; a new long sweep goes there. `gameplay` holds the scenarios played day by day (the invasion, the raid, the siege) and runs like any other category. Short tests with hand-computed values stay in the category of what they test, even when they use a campaign fixture. An unknown name in `GUT_INCLUDE` fails the selector. A manual run takes extra categories in its `include` input.

## The import cache

A job restores the imported art instead of importing it, which would take it two to four minutes. The cache's key is Godot's version and a hash of the `.import` files and `project.godot`. Only `main` saves one: `.github/workflows/import-cache.yml` runs when a push to `main` changes those files, and then deletes the copies before the newest, except those that a test run not yet finished may still read. A PR that changes art starts from `main`'s copy and imports the difference, twice, because the first pass prints errors that are gone on the second. PRs save none: at 0.9 GB each, their copies would push `main`'s out of the 10 GB a repository has.

Every cache's key names the version of what is in it: Godot's for the binary and the imported art, Python's and the packages' for the tools. While that stays the same the copy stays and is read again; a new version gets a new key, never an old copy.

A cache is not thrown away with the run that saved it, and the repository has 10 GB for all of them. So whoever saves one deletes it, but only when nobody can need it any more: `main` when a newer copy has taken its place, a PR when it is closed (`pr-caches.yml`). A new workflow that saves a cache does the same.

## Machines and Godots

One Godot uses one processor, and a CI machine has four. So the tests are dealt twice, both times by measured time (`tests/suite_times.json`), longest first, each to the place with the least so far; a file not measured yet counts as `default_seconds`:

1. The selector deals the chosen categories, each as a whole, to machines. A job is called by its categories (`GUT gameplay, kernel-core`), so a red one says where to look. It takes as many machines as give each about `MACHINE_SECONDS` of tests: four for a full run, one for a small change.
2. `run_tests.sh` deals a machine's files to `TEST_PROCESSES` Godots: 4 in CI, 1 locally unless you set it.

A Godot runs its files in sorted order, which the map's hover and picker tests rely on.

- A run is never shorter than its longest file, however many machines it has. Split a file that takes minutes by topic.
- Every machine more costs about a minute to set up, and all open PRs share the account's 20 concurrent jobs: what goes beyond waits.
- A file must pass whatever runs before it in the same Godot: which files share one changes with the times.
- The times keep themselves: after every green run of the tests, a PR's as well, `suite-times.yml` adds what it measured to the last five times of each file they ran. The mean of the five counts. It leaves them as its run's artifact, and `tests.yml` lays the newest over `tests/suite_times.json`; the repository's own counts where there is none, a local run included, and `python3 tools/suite_times.py --record` refreshes it from a log. `harness-checks` prints each job's expected time.

## The runner

`run_tests.sh` is the same locally and in CI. It forces offline mode, imports, then runs exactly the chosen files. It fails on a GUT failure, an ignored script, a wrong number of scripts, or an engine error outside its short allow-list. With nothing chosen it ends before starting Godot. With several processes it imports once, then runs itself once for each part, so each Godot passes the same checks; each part's log is printed whole when it ends, and one red part makes the run red.

Each phase has a deadline, `TEST_TIMEOUT_SECONDS` (2700 locally, 2100 in CI); past it the runner exits 124 and keeps the log. A job may take 75 minutes. In CI the first job of a run checks that every script compiles (`tools/parse_all.gd`), the others leave it out (`PARSE_ALL=0`).

After a change to the harness:

```sh
python3 tools/test_check_pr_gate.py
python3 tools/test_select_gut_tests.py
python3 tools/test_run_tests.py
python3 tools/test_run_with_timeout.py
python3 tools/test_daily_report.py
python3 tools/test_side_by_side.py
sh -n run_tests.sh
```

## A build of the game

`.github/workflows/build.yml` makes one from `main` once a day, when something changed since the last, and by hand from any branch (Actions → build → Run workflow). The macOS and the Windows build lie at the foot of the run's page under Artifacts, for seven days. The same run plays the pack, starts the release build on Linux, macOS and Windows without a window, starts the Windows one in its window too, takes the Intel half out of the macOS app, signs it on a Mac and opens it as the Finder does, and searches all three for a key. It is not run for PRs and saves no cache.

The presets are in `export_presets.cfg`: macOS, Windows, and Linux for the check. Make one yourself from Project → Export, with Godot's export templates installed, or:

```sh
godot --headless --path . --export-release Windows /tmp/build/bkw.exe
```

- **Files read by their path.** `data/`, `game_story/` and the bakes of the 3D maps lie in folders with a `.gdignore`, and Godot leaves such a folder out of every export, whatever a preset's filter says. The plugin `addons/bkw_export` adds them. A new table or map needs nothing; a new kind of file there needs its ending in `export_files.gd`.
- **Secrets.** `.env` never goes into a build: every preset leaves `*.env` out, and `tests/kernel/test_export_files.gd` holds them to it.
- **The check.** `tools/export_check.gd` plays a finished pack away from the project: a reign, both languages, days, the 3D map, the war room. How to run it is at its top. A run from the project proves nothing about a build, because there every file is at hand.
- **In a window on Windows.** GitHub's Windows machine has no graphics card, and Windows then draws Direct3D 12 with the processor, about one frame a second. The run fails when the game ends by itself, does not close, logs an error, or draws with anything but Direct3D 12, and when its title stands before the wall of planks without its map after six minutes. The picture of the title lies under Artifacts as `title-windows`. A graphics card's driver, how smoothly it runs, and the screens behind the title are not looked at there: that takes a person at a Windows machine.
- **Textures for macOS.** Windows and Linux export with the textures any machine imports. macOS wants ETC2 textures too, on a Mac as well, and fails with "configuration errors" without them. That is why `project.godot` sets `import_etc2_astc`; the second set takes about 300 MB of a checkout's `.godot/`.
- **Apple chips only.** The game is made for Macs with an Apple chip. The preset still says `universal`: Godot's export templates hold no other program, and with `arm64` the export fails. The workflow then keeps only the `arm64` half; a build made by hand carries both.
- **Signing for macOS.** The preset signs with the Mac's own `codesign` (`codesign/codesign=3`), which needs Xcode's command line tools (`xcode-select --install`). An app from Godot's built-in signer could not be opened on one Mac ("The application can't be opened") until `codesign --force --deep -s - <app>` signed it again; on another it opened, and why is not known. Off a Mac there is only that signer: set 1 for the export, then sign the app on a Mac with that command.
- **First start on a Mac.** The app has no Developer ID and is not notarized, so macOS refuses a downloaded one at first: System Settings → Privacy & Security → Open Anyway. A public release needs both.
- **The name on a Mac.** The Finder may show "King&apos;s": Godot escapes the apostrophe in `Contents/Resources/en.lproj/InfoPlist.strings`, where it is not undone. `config/name_localized` does not help, and `config/name` stays, because the folder of the saves is named after it.

A game whose tables did not load says why in a window and ends, in a release build too, where an assert does nothing.

## Worktree pruning

At the start of a session `.claude/hooks/prune_merged_worktrees.py` removes worktrees whose HEAD is a merged PR's head, when they are clean, unlocked, idle for an hour and hold no ignored files but caches. Branches stay. `--dry-run` prints why each worktree is kept; removals are logged in `<git-common-dir>/prune-merged-worktrees.log`.
