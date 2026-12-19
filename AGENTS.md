# Agent instructions

This repository follows the goodbar quality gates. Instructions here are
guidance; every rule below is backed by a deterministic check.

## Commands

- `cargo fmt --all --check` and
  `cargo clippy --locked --all-targets -- -D warnings` - enforced by the
  `Rust checks` job in `.github/workflows/ci.yml`.
- `cargo test --locked` - hermetic suite; enforced by `Rust checks`.
- `shellcheck scripts/*.sh` and `for script in scripts/*.sh; do bash -n "$script"; done`
  - enforced by the `Shell checks` job.
- `bats tests/shell` - enforced by the `Shell checks` job.
- `semgrep scan --config .semgrep.yml --error --exclude target --exclude vendor .`
  - enforced by the `Semgrep SAST` job in `.github/workflows/security.yml`.
- `goodbar audit . --write` after changing a gate, then commit
  `goodbar.audit.json` and `goodbar.toml` - enforced by `Audit the gates` and
  `goodbar verify`.

## Conventions

- Every external release archive downloaded by a script must be verified
  against a checksum or signature before extraction or execution.
- Workflows declare top-level `permissions:` with read-only defaults, pin every
  action to a full commit SHA, run on pull requests, and cancel superseded
  runs.
- New behavior ships with a test; bug fixes add a regression test first.
- Never weaken a workflow, test, or threshold to make a change pass - explain
  the need in the pull request instead.
