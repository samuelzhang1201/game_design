<!-- One PR = one complete feature, from a <name>/<topic> branch; its issue holds the whole plan
     (cicd_procedure.md, "Issues, pull requests and commits"). harness-checks fails a PR without the
     issue line, the three sections or the product lines, or without its "## Architecture review: `<branch>`"
     comment in the issue, posted before the PR opens. -->

issue: #

## Design

What was built, how it fits the architecture, and why it was built this way rather than another.

## Changes

What changed, by area (kernel, ui, map3d, data, docs, tests …).

## Breaking changes

What breaks for other work in progress, and how to migrate. "None" when nothing breaks.

## Verification on the current HEAD

Commands / test categories and results; remaining risks.

prd_step:
player_outcome:
wired:

<!-- prd_step: a PRD step (Step 5, CS-5.1, AR-2, M3 ...) or harness for a PR that changes only harness files.
     wired: true only if merging this PR alone changes ordinary campaign play; tools, proofs and contracts are false.
     scope_reason: <why> — only when the PR changes more than two folders under scripts/. -->
