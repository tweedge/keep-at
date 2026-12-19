# keep-at

[![License](https://img.shields.io/github/license/tweedge/keep-at)](https://github.com/tweedge/keep-at)
[![CI](https://github.com/tweedge/keep-at/actions/workflows/ci.yml/badge.svg)](https://github.com/tweedge/keep-at/actions/workflows/ci.yml)
[![Written By](https://img.shields.io/badge/written%20by-some%20nerd-red.svg)](https://chris.partridge.tech)
[![Follow author on Bluesky](https://img.shields.io/bluesky/followers/tweedge.net)](https://bsky.app/profile/tweedge.net)
[![Follow author on Mastodon](https://img.shields.io/mastodon/follow/108210086817505115?domain=https%3A%2F%2Fcybersecurity.theater)](https://cybersecurity.theater/@tweedge)

keep-at is a standalone daemon that seeds [Academic Torrents](https://academictorrents.com) automatically. Point it at some disk space, and it fills that space with whatever's most in need of seeding right now, favoring torrents with few seeds over torrents that are already healthy. The goal is to spread seeding load across the AT catalog instead of everyone piling onto the same popular torrents while obscure datasets rot with one seed (or fall to zero seeds and are lost).

It's built on [rqbit](https://github.com/ikatson/rqbit) and runs on whatever Linux you've got: a Raspberry Pi, a whole server, a VM, or a container.

## Quick start

On Linux, install the latest release and start seeding with the space you're willing to give it (the default storage location is `~/.local/share/keep-at/storage`):

```sh
curl -fsSL https://raw.githubusercontent.com/tweedge/keep-at/main/scripts/install.sh | sh
keep-at run --storage-limit 500G
```

The install script fetches the latest [release](https://github.com/tweedge/keep-at/releases), picks the right binary for your architecture, verifies the archive against the release's published checksum (`SHA256SUMS`, or GitHub's recorded digest for older releases), and installs to `/usr/local/bin` (or `~/.local/bin` if you're not root and can't write there). Prebuilt binaries cover Linux (amd64/arm64/arm/386). To install a specific version, pass `VERSION=v1.2.3` to `sh` (`curl -fsSL https://raw.githubusercontent.com/tweedge/keep-at/main/scripts/install.sh | VERSION=v1.2.3 sh`). `keep-at run --help` lists every other flag (port, aggressiveness, scan interval, rate limit, and so on), all with reasonable defaults.

To use a specific disk, pass it explicitly. Multiple drives never need a config file either: repeat the pair.

```sh
keep-at run --storage-location /mnt/disk1/keep-at --storage-limit 500G --storage-location /mnt/disk2/keep-at --storage-limit 2T
```

Or run the prebuilt image in Docker:

```sh
docker run -v ./data:/data -v ./storage:/storage ghcr.io/tweedge/keep-at:latest --storage-limit 500G
```

The image runs as an unprivileged user (uid 1000), so host-mounted directories must be writable by that uid: `mkdir -p data storage && sudo chown 1000:1000 data storage` before the first run. Named volumes don't need this - Docker seeds their ownership from the image.

## Running as a service

keep-at is designed to be used as a long-running service on an always-on server, VM, or similar. Where `keep-at run` starts it in the foreground (good for seeing what's going on), `service install` sets it up under systemd (elevates automatically when needed, so no sudo prefix is required):

```sh
keep-at service install --storage-location /mnt/data/keep-at --storage-limit 500G
keep-at service uninstall
```

`service install` takes the same flags as `run`, resolves them the same way, and writes the result to `/etc/keep-at/config.yaml` - installing the config alongside the service, rather than baking flags into the unit or requiring you to remember them. That's also what makes every other command below work with no arguments at all: once that file exists, `stop`, `status`, `network-status`, `hosted-torrents`, and even a bare `run`/`start` all check it automatically to find out where the running instance lives.

```sh
keep-at start
keep-at stop
keep-at status
keep-at network-status
keep-at hosted-torrents
keep-at logs
keep-at history
```

`hosted-torrents` lists everything this host currently holds and seeds: title, verified bytes present, seeding/downloading status, last-scrape seeder counts, and a link to each torrent's Academic Torrents page. When the daemon is running both it and `status` read live numbers straight from it (never stale); when it isn't, they fall back to the persisted files.

`logs` prints the daemon's log. It follows by default (like `tail -f`, starting from the last 20 lines) so you can watch a scan or boot live; `--all` prints the whole log and exits, and `--lines N` changes how many lines precede the follow.

`history` prints what keep-at has done to your holdings: additions (fill or swap, with the seed-scarcity roll that admitted each torrent), swaps (what was displaced and by what), and drops (stalled zero-seeder torrents, torrents that vanished from the Academic Torrents catalog). Same follow-by-default semantics as `logs` with `--all` and `--lines N`, plus `--no-follow` to print the last N events and exit; additions render green, swaps yellow, drops red when stdout is a terminal. It reads `<data_dir>/history.jsonl` (rotated at 5 MB, one previous generation kept) and works whether the daemon is running or not.

`start` and `run` take the exact same flags as `service install` - `start` just forks `run` into the background for you (or runs it in the foreground directly, inside a container). None of these commands need `--config` once keep-at is installed as a service; pass it explicitly only if you're managing a non-service instance, or one installed somewhere unusual.

To change settings later, edit `/etc/keep-at/config.yaml` directly and run `systemctl restart keep-at` (with sudo if your shell isn't root), or just run `service install` again with new flags. `service install` and `self-update` re-execute keep-at elevated on their own when the target needs root (system files, or a root-owned binary in /usr/local/bin or /usr/bin); you never prefix them with sudo yourself, which also sidesteps the classic failure where keep-at is on your PATH but not root's.

### Updating

```sh
keep-at self-update
```

By default this only considers stable releases (`x.y.z`, e.g. `v1.0.0`, and legacy tags like `v0.7.2`). To track development builds (`x.y.z-beta`, e.g. `v1.0.1-beta`), add `--beta`:

```sh
keep-at self-update --beta
```

## Configuration

A config file is optional. Every setting has a flag, and there's a sensible default storage location for Linux already (`~/.local/share/keep-at/storage`, or `/var/lib/keep-at/storage` when there's no home directory) - the only thing keep-at won't guess is how much space you're willing to give it. A config file is worth reaching for once you want more than one storage location, or don't want to repeat flags every time (`service install` writes one for you automatically - see above). Point `--config` at a path that doesn't exist yet and keep-at will write a starter one there and tell you to edit it:

```sh
keep-at run --config ~/.config/keep-at/config.yaml
```

At minimum, set a real limit below (the starter ships with the field blank):

```yaml
port: 37550
data_dir: /home/you/.local/share/keep-at
storage:
- path: /mnt/disk1/keep-at
  limit: 500G
```

Every field here, plus its CLI flag equivalent and what it actually does, is documented in [docs/CONFIG.md](docs/CONFIG.md). You never have to touch a config file if you don't want to: repeatable `--storage-location PATH --storage-limit SIZE` pairs configure any number of drives entirely from flags.

### Filling a dedicated drive: `limit: max`

A storage location's `limit` can be the literal `max` (or `--storage-limit max`) instead of a byte count. keep-at then resolves it at startup to **97.5% of the device's total formatted capacity** - it measures the filesystem and leaves the last 2.5% (plus whatever the filesystem itself reserves) for the journal, metadata, and the OS's emergency operations.

```sh
keep-at run --storage-location /mnt/dedicated-drive/keep-at --storage-limit max
```

```yaml
storage:
- path: /mnt/dedicated-drive/keep-at
  limit: max
```

> **DANGER: dedicated drives only. Never use `max` on an OS drive.** With `limit: max`, keep-at will attempt to fill the device to the resolved fraction - on a system disk that can choke the OS out of space for logs, swap, package managers, and the boot process itself. Use it only on a drive whose entire purpose is storing torrent data. A fixed byte limit is always safer if you're unsure.

### Academic Torrents API Keys

*Optional.* keep-at works exactly the same with or without an API key - if you don't set one, you seed anonymously and nothing about what keep-at holds or how it behaves changes. The only difference is attribution.

Academic Torrents shows a "Hosted by" box on every torrent's details page listing the users who are hosting that data, and it associates a hoster with their account via a passkey embedded in the announce URL. If you'd like the torrents you seed to be credited to your account rather than shown anonymously, pass your API key (from https://academictorrents.com/my.php, formatted like `uid=12345;pass=abcdef...`):

```sh
keep-at run --api-key 'uid=12345;pass=abcdef...' --storage-limit 500G
```

keep-at announces to AT's tracker with that passkey so the attribution happens automatically. The key is only ever sent to Academic Torrents' own trackers (`academictorrents.com` and `ipv6.academictorrents.com`); third-party trackers never see it, and keep-at never logs it or writes it into cached torrent files. It's stored owner-only in `<data_dir>/api_key` - never in the config file, so the config stays world-readable for `status` and `hosted-torrents` run as any user (see [docs/CONFIG.md](docs/CONFIG.md)).

### Bandwidth limits

*Optional.* By default keep-at transfers as fast as the swarms allow in both directions. On a connection you share with other things - or a seedbox with a monthly transfer quota - cap it globally:

```sh
keep-at run --upload-rate-limit 50M --download-rate-limit 20M --storage-limit 500G
```

Each limit applies **across all torrents at once** (one shared limiter on the torrent client, not a per-torrent budget), in bytes per second with the usual size suffixes (`50M` = 50 MiB/s); `0` means unlimited. The same settings live in a config file as `upload_rate_limit` / `download_rate_limit`. Note the scan traffic to Academic Torrents itself (catalog fetches, scrapes) has its own separate limiter (`--rate-limit`, default 0.5 requests/second) and is unaffected by these caps. Full details in [docs/CONFIG.md](docs/CONFIG.md).

### VPN Compatibility

*Optional.* Running behind a VPN comes with real tradeoffs (mainly around port forwarding and speed) that are worth understanding before turning one on - see [docs/VPN.md](docs/VPN.md) for a general guide covering both Docker (via [gluetun](https://github.com/passteque/gluetun)) and service-level (WireGuard) setups.

## How It Works

Every scan, keep-at pulls Academic Torrents' `database.xml`, skips held / blocked / oversized / too-young torrents, scrapes seeder counts, and ranks by fewest seeders first. The seed-scarcity gate (`n = aggressiveness ^ max(0, seeders - floor)`, floor = p10 seeder count from the last completed scan) keeps every node from piling onto the same torrent. Full space fills with the best candidates; a full disk swaps held torrents for better ones only when the candidate beats them by `--min-seed-margin` (default 4) seeds.

Seeder count is always the primary key: the adaptive size bias only ever orders *within* an equal-seeder band, so a 1-seeder torrent outranks a 2-seeder one at any bias. An incomplete torrent that makes no progress for three months, or any torrent that stays missing from the catalog for three months, is dropped to free the slot (both timeouts are configurable in [docs/CONFIG.md](docs/CONFIG.md)).

Provision about **512 MiB of RAM plus ~128 MiB per TB of storage** - roughly 1 GiB for a 4 TB node. The full memory model, the measured numbers behind that line, and the scan flow diagram are in [docs/DESIGN.md](docs/DESIGN.md).

## More docs

- [Configuration reference](docs/CONFIG.md) - every flag and YAML key, with defaults and behavior.
- [Design notes](docs/DESIGN.md) - selection math, RAM model, scan flow, storage, and failure handling.
- [VPN setups](docs/VPN.md) - gluetun (Docker) and WireGuard (service-level).
- [Development](docs/DEVELOPMENT.md) - building from source, local Docker image, and test commands.
- [Debugging](docs/DEBUGGING.md) - death marks, heartbeat, and triage.
- [Recovery](docs/RECOVERY.md) - catalog collapse guard and manual recovery after a wipe.
- [Testing](docs/TESTING.md) - the three test tiers and how to run them.
- [Vendoring rqbit](docs/VENDORING.md) - the vendored fork and upgrade process.
- [Releasing](docs/RELEASING.md) - versioning, release notes, and tag workflow.
- [Decision records](docs/adr/) - architecture decisions.

## License

MIT - see [LICENSE](LICENSE).
