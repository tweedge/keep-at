# Configuration reference

Every setting below has both a YAML key (for a config file) and a CLI flag. Flags always take a `--` prefix (e.g. `--port`); YAML keys are lowercase with underscores, nested where noted.

If you're just getting started, you probably only need `--storage-location` and `--storage-limit` - see the README's Quick start. This page documents everything else for when you want more control.

Precedence, when more than one source could set a value:

1. An explicit CLI flag always wins.
2. Otherwise, a config file (`--config PATH`, or the one `service install` wrote to `/etc/keep-at/config.yaml`) is used if present.
3. Otherwise, keep-at's built-in defaults apply.

## Storage

### `storage` (config file)

A list of `{path, limit}` pairs. Each `limit` is either a byte size (`500G`, `2T` - binary units, `1G` is `1024^3` bytes), or the literal `max` (`all` still works as a deprecated alias) - see below. There's no default limit; keep-at always requires at least one explicit location with a positive limit before it will run.

```yaml
storage:
- path: /mnt/disk1/keep-at
  limit: 500G
- path: /mnt/disk2/keep-at
  limit: 2T
```

Limits are enforced against nominal torrent sizes plus a small per-torrent buffer (for the cached `.torrent` file and state overhead): a 100 GB torrent consumes ~100 GB of the limit regardless of how compressible its bytes are. Limits under 100M are rejected outright (certainly a units mistake - did you mean gigabytes?); limits under 1G warn but proceed. Free-space checks are also capped by what the device actually reports free, so filesystem block slack and metadata can't push real usage past capacity, and keep-at never exceeds a location's limit.

`limit: max` (or `--storage-limit max`) resolves at startup to 97.5% of the storage device's total formatted capacity, measured with statfs on the location path - the device is dedicated to keep-at and the last 2.5% (plus whatever the filesystem reserves) is left for the journal, metadata, and the OS's emergency operations. **Only use `max` on a dedicated data drive.** On an OS drive, keep-at will attempt to fill the device to that fraction and can choke the OS out of room for logs, swap, and the boot process. A fixed byte limit is the safe choice whenever the drive isn't exclusively keep-at's.

keep-at fills multiple locations proportionally to free space, not sequentially, so they fill up roughly evenly over time instead of one disk taking everything until it's full. See [DESIGN.md](DESIGN.md) for the weighting logic.

Multiple locations work from flags too: repeat `--storage-location PATH --storage-limit SIZE` pairs for as many drives as you have, and keep-at fills them proportionally to free space. Combining storage flags with `--config` is rejected outright (edit the file instead).

### `--storage-location` / `--storage-limit` (CLI only)

Repeatable pairs configuring any number of storage locations without a config file. The single-location `--storage` shorthand pairs with one `--storage-limit` the same way.

If no storage flag is passed, keep-at uses `~/.local/share/keep-at/storage` (`/var/lib/keep-at/storage` when `HOME` is unset), but still requires an explicit `--storage-limit` - it will not guess how much space to take.

## Data directory

### `data_dir` / `--data-dir`

Where keep-at keeps its own bookkeeping: persisted state (what it's currently holding), the PID/log files `start`/`stop`/`status` use (the log is `<data_dir>/keep-at.log` by default, overridable with `--log-file`; `keep-at logs` reads it - following by default, `--all` to print everything), cached `.torrent` files and catalog data, network-status snapshots, and the live query socket (`keep-at.sock`, created while the daemon runs). This is separate from `storage`, which is only for the torrent data itself.

Two of those files are size-capped by the daemon itself (nothing else rotates them, since the log is written directly rather than through journald): the log is rewritten in place to its newest ~5 MB whenever it passes 10 MB, and the holdings history `<data_dir>/history.jsonl` rotates to `history.jsonl.1` when it passes 5 MB. The history records every addition (fill or swap, with the seed-scarcity roll that admitted the torrent), every swap's displaced set, and every drop (stalled zero-seeder eviction, vanished-from-catalog removal); `keep-at history` renders it with the same follow/`--all`/`--lines` semantics as `logs`.

Defaults to `~/.local/share/keep-at` (`/var/lib/keep-at` when `HOME` is unset).

Read-only operations are readable by every local user: `status` and `hosted-torrents` query the running daemon over the query socket when it's up (falling back to the persisted files when it isn't), and the log file works for any user against a daemon owned by anyone (including a root-run service), because snapshots, caches, state files, the PID file, the socket, the log, and the config file itself are written world-readable (0o644 files / 0o666 socket, umask-independent) and the daemon repairs directory traversal (0o755 masked in) on startup. Writes stay owner-only - a non-owner second `run` against the same data dir fails on permissions, as it should. The one exception is the API key: it lives in `<data_dir>/api_key`, owner-only (0o600), since it is passkey-equivalent. Older installs (pre-0.8.11) kept the whole config at 0o600 for the same reason; the daemon migrates that shape on its first start after upgrading (key extracted to the file, config opened up), or `service install` re-run does it immediately.

## Scanning behavior

### `scan.interval` / `--scan-interval`

*Default: `336h` (two weeks).* How often keep-at rescans the full Academic Torrents catalog. A scan can take a while on a large catalog - see DESIGN.md - so shortening this a lot mostly just means overlapping or back-to-back scans, not more frequent decisions.

### `scan.rate_limit_per_second` / `--rate-limit`

*Default: `0.5`.* Caps requests specifically to Academic Torrents' own infrastructure: the catalog file, `.torrent` downloads, and their tracker's scrape endpoint. Third-party trackers listed inside a `.torrent` file aren't rate-limited by keep-at, since they aren't Academic Torrents' infrastructure to protect.

### `scan.min_seed_margin` / `--min-seed-margin`

*Default: `4`.* How many fewer seeds a candidate torrent needs, relative to each held torrent it would displace (or the least-seeded of a displaced set), before keep-at will displace it to make room. Higher values make keep-at more conservative about swapping; `0` means any strictly-lower seed count qualifies. This is the swap-specific guard on top of the global seed-scarcity gate - see DESIGN.md's "Seeding minimally-seeded torrents" section for how the two interact.

### `scan.moderation_delay` / `--moderation-delay`

*Default: `168h` (one week).* Minimum age (from the `.torrent` file's creation date - see DESIGN.md for why not an upload date) before keep-at will consider downloading a torrent. Gives Academic Torrents' moderators time to catch anything that shouldn't be there. Set to `0` to disable the age gate entirely, which also lets torrents with no posted creation date through.

### `scan.stall_eviction_timeout` / `--stall-eviction-timeout`

*Default: `2160h` (three months).* How long a held torrent can sit with **no download progress** before keep-at removes it to free the slot and disk for a torrent that can actually finish. The rule covers two shapes of dead weight: **zero seeders** (no one can serve its missing pieces) and - since the relaxation - **incomplete with live seeders** (e.g. a swarm whose data mismatches the registered hashes, the territory of the broken-piece quarantine below; this is the long-tail backstop if a quarantine entry is ever released). A torrent that is fully present is always exempt: its progress clock legitimately freezes at completion, since there is nothing left to verify, and a completed torrent with a live swarm is exactly what keep-at exists to hold. The clock starts at a torrent's first observation and resets whenever it gains verified bytes, so slow-but-alive downloads are never evicted; torrents running an integrity check are exempt too (a boot-time check walks thousands of torrents at once and reads as "no progress" while it does). Set to `0` to disable stalled-torrent eviction entirely.

### `aggressiveness` / `--aggressiveness`

*Default: `0.6`.* Must be strictly between 0 and 1. Base of the seed-scarcity probability `aggressiveness ^ max(0, seeders - x)` - keep-at's purpose is to seed minimally-seeded torrents, so this is the chance it proceeds with a candidate given how many seeders it already has relative to the catalog's p10 seeder floor x (measured by the last completed scan; effectively 1 before any scan has run). A torrent at or below the floor passes with probability 1; a torrent with many seeds above it is effectively never selected. Lower values make keep-at even more selective. See DESIGN.md for the full explanation and the math.

## Filtering

### `keyword_blocklist` / `--keyword-blocklist`

*Default: none.* Case-insensitive substring match against a torrent's title and description (the only text fields Academic Torrents' bulk catalog file provides). Anything matching is skipped before any network calls are made for it. As a YAML list:

```yaml
keyword_blocklist:
  - confidential
  - draft
```

From the CLI, pass a comma-separated list: `--keyword-blocklist confidential,draft`.

### `scan.vanished_eviction_timeout` / `--vanished-eviction-timeout`

*Default: `2160h` (three months).* Grace period before a held torrent that **disappeared from the Academic Torrents catalog** is removed. Every scan stamps which held torrents the catalog still lists; when one stops appearing, the clock starts, and the torrent is removed only once it has stayed unlisted for this whole window - so a real removal is cleaned up eventually, while catalog hiccups (partial fetches, schema changes, AT-side outages) that list the torrent again within the window reset the clock and cost nothing. This works together with the collapse guard below, which covers the opposite failure (the whole catalog listing far too little at once). `0` disables the grace and restores removal on the first scan after delisting; `preserve_deleted_torrents` (below) disables the removal pass entirely.

### `preserve_deleted_torrents` / `--preserve-deleted-torrents`

*Default: `false`.* If Academic Torrents removes a torrent keep-at is seeding, keep-at removes its local copy too - after `scan.vanished_eviction_timeout` (above) - on the theory that a takedown probably happened for a reason. Set this to `true` to keep seeding removed torrents regardless of how long they have been gone.

### `catalog_collapse_percent` / `--catalog-collapse-percent`

*Default: `30`.* Safety guard for the removal pass above: if a freshly fetched catalog parses cleanly but lists fewer than this percent of the torrents you hold, keep-at refuses to run removals that scan (a mass deletion is far more likely a parse/schema accident on the catalog side than real). The scan logs a `catalog collapse guard` warning when this happens and keeps everything seeded. `0` disables the guard, `100` demands the catalog list every held torrent before any removal. If the collapse is real and you have verified it on academictorrents.com, raise the percent (or use `--preserve-deleted-torrents`). See [RECOVERY.md](RECOVERY.md) for recovery after a wipe.

## Broken-piece quarantine

Some swarms are quietly poisoned: the seeders hold data that contradicts the torrent's registered piece hashes (e.g. an uploader re-generated a README after creating the torrent). Every client - not just keep-at - downloads a piece, fails its hash check, and retries from another peer, forever: megabytes per second of download with zero progress. A real incident ran like that for a week at ~2.3 GiB/h before anyone noticed. The quarantine detects the signature, removes the torrent, and cools the hash down so future scans don't re-add it, re-probing periodically in case the upstream data gets fixed. The registry lives in `<data_dir>/state.json` and survives restarts; `keep-at status` shows a `quarantined:` line while any hash is under cooldown, and drops are recorded in the history with the `quarantined` cause. Entries whose hash is no longer held, catalog-listed, or in the session - and whose cooldown has lapsed - are garbage-collected automatically at the next watchdog pass (catalog membership is judged against the last completed catalog fetch, so a still-listed hash keeps its entry and its attempts count until its probe runs; a delisted-then-relisted torrent re-enters selection as a fresh candidate). All Duration knobs in this section accept 0 (disabled) up to 366 days.

### `scan.quarantine_check_interval` / `--quarantine-check-interval`

*Default: `30m`.* How often the watchdog inspects per-torrent receive counters between scans (it also runs during the initial post-boot wait). `0` disables the watchdog entirely.

### `scan.broken_piece_discard_bytes` / `--broken-piece-discard-bytes`

*Default: `256M` (268435456).* How many **received-but-never-validated** bytes a torrent may accumulate before its swarm is declared broken. rqbit counts every received wire byte pre-validation (`fetched_bytes`) separately from bytes in pieces that passed the hash check (`downloaded_and_checked_bytes`); the gap is discarded download. The counter resets whenever any validated byte lands, so healthy-but-slow torrents never accumulate. The config-file form is a plain byte count (`268435456`); the `--broken-piece-discard-bytes` CLI flag also accepts suffix forms like `256M`.

### `scan.broken_piece_min_windows` / `--broken-piece-min-windows`

*Default: `2`.* Consecutive watchdog passes with zero validated bytes required on top of the discard volume above. The zero-progress streak must span two pass boundaries (about 30 minutes apart at the default cadence), which rules out transient stalls and mid-flight pieces (they get credited when their piece completes). Missed passes never burst-catch up: a pass delayed by a long scan reschedules one interval out. Must be at least 1.

### `scan.quarantine_cooldown` / `--quarantine-cooldown`

*Default: `3d` (259200s).* How long a quarantined hash stays un-selectable. When the cooldown lapses, the quarantine watchdog re-adds the torrent as a fresh probe (on `scan.quarantine_check_interval`, default 30m - not at the next scan: routing the re-probe through the scan meant a 3-day cooldown on a 7-day scan cadence really waited up to 10 days) while the registry entry (and its attempts count) stays; the probe bypasses the seed-scarcity roll, so even a well-seeded broken swarm genuinely re-enters the session. Probes fill FREE SPACE only - a speculative probe never displaces a healthy held torrent (a full node's probe waits for room instead of trading a good holding for a likely failure). If upstream fixed their seeders, the re-probe completes against the registered hashes and the quarantine is lifted; if the swarm is still broken, the watchdog re-quarantines it after `scan.broken_piece_min_windows` consecutive zero-progress passes (about an hour after the re-probe at the default 30m cadence). A mixed swarm - most pieces valid, one poisoned - never completes and therefore never lifts, so its attempts accumulate until `scan.quarantine_max_retries` (if set) stops the cycle. Re-probing never increments `attempts` (that counts quarantines), so this cooldown remains the clock pacing `scan.quarantine_max_retries` and probing sooner cannot lock out a recoverable torrent; each probe attempt re-arms the cooldown, floored at `scan.quarantine_check_interval`, so there is at most one probe per cooldown period however the knobs are set. `0` makes the hash re-eligible immediately, which is floored to the watchdog cadence (a bare `0` would otherwise re-probe a known-poisoned swarm every tick). Capped at 366 days by validation.

### `scan.quarantine_max_retries` / `--quarantine-max-retries`

*Default: `0` (unlimited).* How many quarantine cycles a hash may go through before the cooldown becomes indefinite (release by deleting the hash's entry from the `quarantined` map in state.json). Leave at 0 with the default cooldown; raise it only if a catalog entry stays broken for many months and the probe traffic bothers you.

## Memory

### `max_ram` / `--max-ram`

*Default: 80% of system RAM.* The most memory keep-at will plan its holding around. keep-at runs unattended and is meant to share a host (a Pi's OS, the arr stack, other services), so by default it spends up to 80% of the machine's physical RAM and figures out the rest itself. You can set a smaller explicit cap (e.g. `--max-ram 1G`), but never a larger one: keep-at refuses to use more than 80% of system RAM, and asks beyond that are rejected at startup.

keep-at's memory use scales with how many torrents it holds and how many *pieces* they have - the underlying BitTorrent library (rqbit) keeps per-torrent bookkeeping of ~256 KiB plus ~64 B per piece, plus per-live-peer buffers sized by the session's peer limit - not with their total byte size. So `max_ram` translates into a cap on the **number of torrents** keep-at will ever hold at once (logged at startup as `max_torrents`, priced at ~1k pieces each). This is what lets a tiny 1 GB Raspberry Pi on a big disk still seed usefully: it just holds fewer, and (when RAM is the binding constraint rather than disk) larger torrents, getting more bytes seeded per scarce RAM slot. Two mechanisms make the RAM/storage ratio work:

- **RAM-scaled peer limit** (logged at startup as `peer-limit`): 20 peers/torrent on comfortable hosts, stepping down to 12 / 8 / 4 as the budget shrinks. Peer buffers are the dominant per-torrent term, so a 512 MiB node holds ~600 torrents instead of ~100 - at the cost of slower per-torrent swarms, the right trade for a seeder whose torrents are mostly complete.
- **Bytes-per-RAM ranking and swap pricing**: when RAM-bound, candidates rank by bytes seeded per RAM byte (a 2 GiB 100-piece torrent outranks a 2 GiB 100k-piece one), free-space fills check remaining RAM headroom before adding, and swaps only displace a set whose combined footprint covers the candidate's. A many-piece giant can never push RSS past the budget, even with terabytes of free disk.

## Academic Torrents account attribution

### `api_key` / `--api-key`

*Default: unset (anonymous).* This setting is **completely optional** - if you don't set it, keep-at seeds anonymously and behaves exactly the same in every way. The only thing an API key changes is attribution. Set it to your Academic Torrents API key, from https://academictorrents.com/my.php (it looks like `uid=12345;pass=abcdef...`), and keep-at attributes the torrents it seeds to your account, so the details page of each torrent shows your name and image as one of the users currently hosting the data - that's the "Hosted by" box described in AT's [mirroring docs](https://academictorrents.com/docs/mirroring.html).

At startup, keep-at resolves the key through AT's own `userannounce` endpoint (the same mechanism AT's smartnode tooling uses) into the per-user announce URL carrying your account's passkey, then uses that URL for every announce to AT's trackers. Third-party trackers listed in `.torrent` files are never touched.

Security notes:

- The key is **only ever sent to the two Academic Torrents tracker hosts** (`academictorrents.com` and `ipv6.academictorrents.com`, https only). Any other tracker - or an `http://` or lookalike `*.academictorrents.com` host - never receives it.
- The key and the resolved passkey URL are **never logged, never written to cached `.torrent` files or state, and never surfaced anywhere** except the announce to AT's tracker.
- If the key is invalid or the endpoint is unreachable, keep-at logs a warning (with the secret portion redacted) and keeps running unattributed - it never crashes or refuses to start.

Setting it:

```
keep-at run --api-key 'uid=12345;pass=abcdef...' --storage-location ~/.local/share/keep-at/storage --storage-limit 500G
```

The key is stored in `<data_dir>/api_key` (owner-only, `0600`) - not in the config file, which stays world-readable so `status`/`hosted-torrents` work for any user. Setting `--api-key` on any start (or `service install`) writes the file; removing it (or emptying the file) reverts to anonymous seeding. A legacy `api_key:` field in a config file still parses for compatibility, but the key file wins when both exist, and the daemon migrates the inline key out on first start.

## Network

### `port` / `--port`

*Default: `37550`* (picked randomly during development, checked against common well-known ports). The BitTorrent listen port. If you're running keep-at behind a VPN or router with port forwarding, this is the port to forward - see [VPN.md](VPN.md).

## Throttling

### `upload_rate_limit` / `--upload-rate-limit` and `download_rate_limit` / `--download-rate-limit`

*Default: `0` (unlimited).* Caps how fast keep-at transfers data, in bytes per second, e.g. `50M` = 50 MiB/s. A limit applies **across all torrents at once** - one shared limiter on the torrent client, not a per-torrent budget - so `upload_rate_limit: 10M` means keep-at will never upload faster than 10 MiB/s total. Values use the same size syntax as storage limits (`M`/`G`/`T`/`P`), or a plain byte count; `0` means unlimited. Absurdly small caps are rejected (<100K, certainly a units mistake - did you mean megabytes?); caps under 1M warn but proceed. Set both in a config file, or one via flags:

```
keep-at run --upload-rate-limit 50M --download-rate-limit 20M
```

```yaml
upload_rate_limit: 50M
download_rate_limit: 20M
```

## Runtime statistics

### `stats_interval` / `--stats-interval`

*Default: `30m`.* How often keep-at logs a brief summary of what it's doing - torrents held/seeding/downloading, disk utilization, bandwidth since boot, active peers, process RSS, and uptime - and refreshes the persisted snapshot in `data_dir/runtime-stats.json` (the offline fallback `status` reads when no daemon is running). A summary is always written once at startup and once after every scan; `stats_interval: 0` disables the periodic ones. These ticks also advance the rolling bandwidth history behind `status`'s hour/day rates, so they stay exact even when nobody queries the daemon for hours. When the daemon is running, `keep-at status` reads live numbers straight from it over the query socket instead (instantaneous, never stale). The log line looks like:

```
runtime stats (kind=periodic held=12 seeding=10 downloading=2 disk=45.0 GiB/100.0 GiB committed=50.0 GiB up=5.0 GiB down=1.0 GiB peers=24 rss=300.0 MiB uptime=7200s)
```

and `keep-at status` prints the same picture (with a `live` marker when the numbers come straight from the running daemon, or the snapshot timestamp when read from disk while no daemon is running):

```
keep-at is running (pid 12345)
runtime stats (live, uptime 2h0m0s):
  state: seeding normally
  torrents: 12 held, 10 seeding, 2 downloading
  disk: 45.0 GiB used (45.0%), 50.0 GiB committed (50.0%), 100.0 GiB configured
  bandwidth since boot: sent 5.2 GiB, received 1.4 GiB
  upload rate: 500.0 KiB/s past hour, 730.0 KiB/s past day
  download rate: 100.0 KiB/s past hour, 150.0 KiB/s past day
  active peers: 24
  memory: 300.0 MiB RSS
```

The `state:` line explains what the daemon is doing right now: `seeding normally` between scans, `scanning the Academic Torrents catalog` while a scan runs, or `starting up: resuming N held torrents` while booting. When integrity checks are in flight it appends the count after the state (for example, 40 integrity checks running), because during boot the per-torrent list shows many "downloading" torrents that are actually being verified, not transferring. `hosted-torrents` labels those same torrents `verifying (integrity check)`. The query socket binds within milliseconds of process start (serving the booting view), so `status` never shows a "may need a restart" warning while the daemon is merely starting up - that warning now only appears against a genuinely old pre-socket daemon.

Bandwidth is reported once (the Rust port's counters are already payload-only, so the old useful-vs-total split carried no information) as bytes moved since this process started, plus **live per-second rates over the past hour and past day** - rolling windows computed by the daemon from an in-memory event log, exact however rarely the numbers are sampled, at negligible CPU and memory cost (the daemon records one small entry per stats interval; a day's history is a few kilobytes). Rates are live-only: they reset on restart along with the since-boot counters. The snapshot fallback shows since-boot totals without rate lines (the history lives in the running daemon's memory).

Disk utilization is measured against keep-at's **configured storage limits** (the `storage`/`--storage-limit` totals), not raw filesystem usage - 100% means keep-at has reached the limit it was given. Disk *used* is **allocated** on-disk bytes under each location (what the host's quota actually charges): keep-at writes sparse files (an in-progress torrent's file is full length with holes where pieces haven't landed), so used lags committed while downloads and integrity checks are running and converges on it as data materializes. **Committed** is the storage the node has reserved for its held torrents - the sum of their nominal sizes - shown whenever it is nonzero. The gap between them is exactly the data still to materialize: `committed (100.0%)` with low `used` means the node is full *by reservation* and will fill as checks and downloads complete. Committed is what the scanner's free-space decisions budget against (plus a small fixed per-torrent buffer). "Since boot" means since this keep-at process started.

## Flags that aren't config fields

A few flags control CLI behavior rather than keep-at's own settings, and don't have a YAML equivalent:

* `--config PATH` - use a config file (see precedence above).
* `--data-dir PATH` - override the data directory for this invocation (on `run`/`start`/`stop`/`status`/`hosted-torrents`/`logs`; wins over the config file).
* `--foreground` (`start` only) - run attached instead of daemonizing. Implied automatically inside a container.
* `--user` (`service install` only) - which user the systemd unit runs as (default `root`).
* `--probe-timeout` (`network-status` only) - how long to wait per torrent for peers while probing its swarm (default `10s`).

## Logging

### `log_file` / `--log-file`

*Default: unset (log to stdout).* Write logs to a file instead of standard output. `start` sets this automatically to `<data_dir>/keep-at.log` when you don't pass one (a detached daemon's stdio is discarded, so without a log file its output would go nowhere); `run` in a terminal leaves it on stdout. The systemd unit captures stdout via the journal instead, so it needs no log file. The log file is created world-readable (like the snapshots below) so any local user can tail it.

### `debug` / `--debug`

*Default: `false`.* Verbose diagnostics: debug-level logging (overridable per-process with `RUST_LOG`, e.g. `RUST_LOG=keep_at::engine=debug`). There is no debug-artifact directory - diagnostics are the log lines themselves plus the persisted files (`network-stats.json`, `runtime-stats.json` offline fallback, `scrape-cache.json`, `state.json`) under the data dir.
