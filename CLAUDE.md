# CLAUDE.md

Flutter + Flame jigsaw puzzle for iOS, Android, web. Package name is
`jigsaw_puzzle` (differs from the folder name).

# Commands

- Install deps: `flutter pub get`
- Lint: `flutter analyze`
- All tests: `flutter test`
- One test file: `flutter test test/piece_shapes_test.dart`
- Run locally: `flutter run -d chrome` (quickest) or `flutter run` for a device
- E2E: Maestro flows in `.maestro/` — only before store submissions, not per change

Before finishing any code change: `flutter analyze` and `flutter test` must
both pass.

Before any commit: run the built-in `/code-review` skill at **high** effort
on the diff. Report confirmed findings and wait for the owner's decision —
do not auto-fix.

# Conventions

- Pure game logic (grid math, geometry, clamping) lives in Flame-free files
  like `puzzle_logic.dart` and `piece_shapes.dart`; Flame components call into
  it. New logic follows this split so it unit-tests directly.
- Platform plugins are never imported by gameplay code — wrap them in a small
  interface with a test fake (see `GameSounds`, `SaveStore`).
- New features ship with tests in the same change.
- Tests reach game-internal state via `@visibleForTesting` getters, not by
  making fields public.
- UI that e2e tests must find gets a constant tooltip or `Semantics` label.
- Comments explain *why*, not what. All code and comments in English.

# Gotchas

- Save/resume re-creates a puzzle from its key, so randomness must be seeded
  and stable across platforms and Dart versions. Use `Xorshift32` and
  `shapeSeedForKey` — never `dart:math` `Random` or `String.hashCode` for
  anything persisted.
- Sound and haptics swallow their own errors (decoration must never crash
  gameplay). Keep that guarantee when touching them.
- To game logic a piece is its base-cell rectangle; only rendering uses the
  shaped image and its bleed margin. Don't mix the two sides.
- `docs/` (MVP plan, notes) is local-only and excluded from Git.

# Project decisions

- No AI features — owner's explicit decision; don't propose them.
- Ask before adding a dependency.
- Features come from `docs/puzzle-game-mvp-plan.md`; if something isn't in the
  plan, ask first. When a feature is finished, mark it in the plan:
  `✅ ... _(done YYYY-MM-DD: one-line summary)_`.

# Parallel work with worktrees

A worktree is a second checkout of this repo in its own folder, on its own
branch, so two sessions can edit code without touching each other's files.

- One feature = one worktree = one terminal tab. Start each with
  `claude -w <feature>` (e.g. `claude -w images`, `claude -w maestro`).
  The owner's original session in the main folder is the **main agent**.
- Worktrees start from the last commit (HEAD), not from uncommitted work in
  the main folder. If the main folder has uncommitted changes a feature
  needs, say so before starting.
- `docs/` is Git-ignored, so it doesn't exist inside worktrees. Read and
  update the plan at the main folder's path:
  `~/Desktop/projects/jigsaw-puzzle-game/docs/`.
- Each new worktree needs `flutter pub get` before analyze/test.
- Only one worktree uses the iOS simulator or a device at a time (Maestro,
  device builds). Ask before taking it.
- The never-commit rule still holds everywhere. A worktree session finishes
  by leaving its changes uncommitted, with `flutter analyze` and
  `flutter test` passing, then reports "ready to merge".
- **Merging is the main agent's job, one feature at a time:** copy that
  worktree's changes into the main folder (e.g. `git -C <worktree> diff HEAD
  --binary | git apply --3way`, plus any new untracked files), run analyze +
  test, report, and wait for the owner to judge and commit. Only then start
  the next feature. If two features touch the same file, stop and ask.
- Remove a worktree only after its changes are merged and the owner says so.
