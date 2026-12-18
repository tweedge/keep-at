# 0001: Adopt goodbar quality gates

## Status

Accepted.

## Context

Agent-authored and human changes need deterministic gates that cannot be
weakened silently: tests, lints, type/syntax checks, static security analysis,
dependency scanning, verified downloads, protected branch rules, and a
committed record of the gates themselves.

## Decision

Keep the repository at goodbar grade A and enforce it in CI:

- `.github/workflows/goodbar.yml` runs the audit on pull requests and main and
  verifies `.goodbar/audit.json` so gate erosion becomes a visible failure.
- `ci.yml` runs Rust formatting, Clippy, tests, ShellCheck, shell syntax checks,
  and Bats tests on every pull request.
- `security.yml` runs Semgrep, dependency review on pull requests, secret
  scanning, and workflow security auditing.
- `scripts/install.sh` verifies release archives against the published
  `SHA256SUMS` before extraction or execution.
- The default branch ruleset requires status checks and pull requests, blocks
  force pushes and deletion, and grants no bypass.

## Consequences

Changes to workflows, scripts, tests, and dependency manifests are owned by
CODEOWNERS so they are visible and reviewable. Under the solo profile, GitHub
requests CODEOWNERS review but does not require an approving review before
merge (`required_approving_review_count` stays 0); switch to the `team`
profile when a second maintainer joins. A new gate regression fails the
goodbar audit or `goodbar verify` before merge. The shared standard is
documented at https://github.com/tweedge/goodbar.
