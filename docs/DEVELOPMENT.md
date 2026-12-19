# Developing keep-at

This page covers building keep-at from source and running the checks. For detailed test tiers and rules, see [TESTING.md](TESTING.md).

## Building from source

Building from source needs a Rust toolchain. There are no OpenSSL dev headers required; TLS and hashing use rustls/ring. The vendored rqbit crates live in the `vendor/` git submodule, so initialize submodules first:

```sh
git submodule update --init --recursive
cargo build --release
```

To build the Docker image locally instead of pulling the published one:

```sh
docker build -t keep-at .
docker run -v ./data:/data -v ./storage:/storage keep-at --storage-limit 500G
```

## Testing

`cargo test --locked` runs the hermetic unit and integration suite. Two tests talk to real Academic Torrents infrastructure and are skipped by default:

```sh
KEEPAT_SMOKE_TEST=1 cargo test --test smoke   # full scan against a couple of real, small, already-seeded torrents
KEEPAT_SMOKE_SUBSET=1 cargo test --test smoke # real-catalog subset scan (~100 smallest entries, ~10 min)
```

The smoke test downloads two real files from Academic Torrents (a few KB each) into a temp directory and confirms a full engine scan selects, holds, and completes them. The full test strategy and contributor expectations are in [TESTING.md](TESTING.md).

## Checks before pushing

- `cargo fmt --all --check`
- `cargo clippy --locked --all-targets -- -D warnings`
- `cargo test --locked`
- `shellcheck scripts/*.sh` and `for script in scripts/*.sh; do bash -n "$script"; done`
- `bats tests/shell`

The repository's agent instructions and quality gates are in [../AGENTS.md](../AGENTS.md). For releases, vendoring, debugging, and recovery, see [RELEASING.md](RELEASING.md), [VENDORING.md](VENDORING.md), [DEBUGGING.md](DEBUGGING.md), and [RECOVERY.md](RECOVERY.md).
