# Testing with anirun, static analysis, and the launcher

Keep test state outside the repository whenever possible. Never commit
`.anirun` data, test lock files, or `127.0.0.1` changes onto `master`.

## Build `anirun` from current launcher source

`anirun` source lives at `<launcher-root>/crates/anirun` (`src/main.rs`,
`Cargo.toml`). Prebuilt binaries under `target/` can lag `runtime.rs` changes
by days; rebuild before debugging odd module import behavior.

> Verify this sample against current upstream documentation and source.

```sh
# Option A (recommended on NixOS): flake package wraps runtime helper tools.
cd /path/to/anime-games-launcher
nix build .#anirun
./result/bin/anirun --help

# Option B: inside launcher dev shell (provides pkg-config, wayland, GTK deps).
nix develop
cargo build -p anirun
# Binary is target/debug/anirun; ensure unzip/7z/tar/xz are on PATH when needed.
```

Plain `cargo build -p anirun` outside the dev shell can fail on `wayland-sys`
or `pkg-config` because default features include `portal-api`. Avoid stripping
default features arbitrarily: building without `secrets-api` fails in current
`anirun/src/main.rs` (`secrets_file` field mismatch), and without `sqlite-api`
settings packages fail at runtime.

## Local HTTP hosting on `local-testing`

1. Use a branch based on `local-testing` for new integration development. It
   uses `http://127.0.0.1:8080/...` links and `[local]` title suffixes.
   `local-testing` is not updated on every master commit; merge `master` into
   your local branch if you need newer base files, but never push new work to
   `master`.
2. From `<integrations-root>`, run dev shell or `miniserve` directly:

> Verify this sample against current upstream documentation and source.

```sh
nix develop          # provides luau and miniserve via flake.nix
miniserve -i 127.0.0.1 -p 8080 .
```

`python3 -m http.server 8080 --bind 127.0.0.1` from `<integrations-root>` also
works for plain file serving.

## `anirun` commands and exact gotchas

Source-verified behavior from `crates/anirun/src/main.rs`:

- `anirun package run --source <SOURCE>` checks
  `PathBuf::from(&SOURCE).exists()` first. If an existing local file path is
  passed, it is parsed as a **lock file**, not a `package.json` manifest.
  Always pass an HTTP URL for a package manifest (or pass an actual lock JSON
  file). Relative resource URIs inside `package.json` are joined to the
  manifest's fetched HTTP URL.
- `anirun module run -s <path-or-url>` loads one file with no package input
  references. Top-level `import("some-input")` in that file returns `nil`. Use
  it for pure modules or modules with no package inputs.
- `anirun package run` loads every package in the lock and logs every Lua
  output of every package in `lock.packages`, including dependency packages.
  Output ordering can vary (`HashMap` iteration).
- `resolve_lua_value` in anirun recursively calls any returned function with
  **zero arguments**, awaits threads and Promises, and converts `Bytes` with
  `:as_string()`. Consequences:
  - An integration `return function(runtime)` that reads `runtime.version`
    without nil guard crashes when its package output is logged (Factorio does
    this today). Write `runtime = runtime or {}` or
    `(runtime and runtime.version)` so anirun can probe it safely.
  - Library modules returning a factory with zero args (like `i18n`) can be
    called repeatedly and log `nil`. Seeing `i18n` output `nil` is not itself
    a failure.
  - A table return value is printed with Rust `{:#?}` formatting and its
    nested functions are not called.
- Anirun ignores `scopes.json` and constructs CLI scopes per module in
  `package run`. Those scopes are merged through
  `ScopesList::add_module_scope` onto `ModuleScope::default` using OR, so in
  `package run` `--http-api false` (or other default-true APIs) does NOT
  disable the API and `--torrent-api false` still leaves `allow_torrent_api`
  true in the scope (though `torrent` global stays absent unless the torrent
  server is enabled with `--torrent-api true`). `module run` passes
  `ModuleScope` directly, so its CLI booleans are honored for the single
  module. `--process-api` defaults to `false` in both; `--process-api true` in
  `package run` grants process to every module in the lock.
- Default storage dirs are
  `.anirun/{resources,temporary,modules,persistent,locks}` under CWD plus
  `.anirun/secrets.db`. Use explicit `--*-dir` flags under a temp dir to keep
  your repo clean.
- In CLI scope flags a value is required (`--process-api false`,
  `--http-api false`), but remember the `package run` OR-merge caveat above.
  `--sandbox-read-path` and `--sandbox-write-path` can be repeated and paths
  are applied to every module scope in `package run`.

> Verify this sample against current upstream documentation and source.

```sh
WORK="$(mktemp -d)"
ANIRUN=/path/to/anime-games-launcher/result/bin/anirun

"$ANIRUN" \
    --resources-dir "$WORK/resources" \
    --temp-dir "$WORK/temp" \
    --modules-dir "$WORK/modules" \
    --persistent-dir "$WORK/persistent" \
    --secret-file "$WORK/secrets.db" \
    --lock-files-dir "$WORK/locks" \
    package run \
    --source http://127.0.0.1:8080/games/<slug>/package.json \
    --process-api false
```

To download once into a lock and run offline/cached later:

> Verify this sample against current upstream documentation and source.

```sh
anirun --lock-files-dir /tmp/agl-locks package download \
    --source http://127.0.0.1:8080/games/<slug>/package.json \
    --lock-name my-test.json

anirun --lock-files-dir /tmp/agl-locks package run \
    --source /tmp/agl-locks/my-test.json --process-api false
```

### Bundled smoke harness script

This skill includes `scripts/anirun_smoke.py` (Python 3 standard library
only). It creates a temporary wrapper package, isolates anirun storage
directories, writes test files only in a temp directory, and closes its HTTP
servers and sockets on exit (including timeouts).

HTTP server handling:

- If port `8080` is free it starts its own server for `<integrations-root>`.
- If a server is already listening on `127.0.0.1:8080` and it serves this
  checkout's exact `scopes.json` and target `package.json` bytes, it reuses
  that server without shutting it down. A running
  `miniserve -i 127.0.0.1 -p 8080 .` therefore does not conflict with it. A
  port-8080 server serving different files causes a clean refusal rather than
  testing mixed trees.
- With a custom `--port N` it starts its own server and rewrites
  `http://127.0.0.1:8080/` URLs inside served `.json` manifests to that port
  so `local-testing` hardcoded URLs resolve to the test server instead of an
  unrelated server on 8080.

The generated `smoke.luau` checks (all inside top-level module execution):

- Entrypoint returns table or factory table with `game.get_launch_info` and
  `game.get_actions_pipeline` functions.
- `get_editions` (if present) returns a dense 1-based array with `name` and
  `title` entries.
- `set_sandbox_info` runs against a temporary `data_dir` explicitly granted
  via `--sandbox-read-path` and `--sandbox-write-path`.
- `settings` (if present) has all three required callbacks and returns a dense
  array of groups whose `entries` are also dense arrays. This catches both
  `blank`'s `nil` return and map-shaped group tables that Rust's
  `Vec<LuaTable>` conversion would silently turn into `[]`.
- Optional flags `--call-launch-info` and `--call-pipeline-info` also call
  those callbacks for the chosen platform/edition. They may hit real game HTTP
  APIs or read host paths, so opt into them deliberately. Never run `before`
  or `perform` or component install/uninstall hooks via the smoke script.

> Verify this sample against current upstream documentation and source.

```sh
# From integrations repo root (skill folder is skill/ in this repo):
python3 skill/scripts/anirun_smoke.py arknights
python3 skill/scripts/anirun_smoke.py <slug> --edition global

# Opt into network-touching game info callbacks if you want to test them:
python3 skill/scripts/anirun_smoke.py <slug> \
    --call-launch-info --call-pipeline-info

# Use a freshly built anirun binary explicitly:
python3 skill/scripts/anirun_smoke.py <slug> \
    --anirun /path/to/anime-games-launcher/target/debug/anirun
```

It never runs `before` or `perform` functions, never clicks tool buttons, and
never runs component install/uninstall hooks. Testing actual pipelines
requires network, disk, and game-specific side effects; do that manually in a
disposable environment.

Smoke success is recorded by writing a sentinel file inside the temporary
`data_dir` only after every smoke assertion has passed. Because anirun runs
all top-level module code inside `load_packages` before its `HashMap`-ordered
output logging loop, the sentinel is immune to log ordering and
`RUST_BACKTRACE` settings. If anirun later fails in its logger on another
module output, default mode prints a warning and exits `0`; pass
`--strict-logger` to require anirun exit code `0` too. If the sentinel is
missing (package install failure, module load error, or failed assertion), the
script always exits nonzero.

### Testing package imports and fallback paths

For a reusable package, run its `package.json` with `anirun package run`. If
package outputs are functions expecting arguments, add a temporary wrapper
test output whose top-level calls the package factory with test options,
asserts return fields, and returns a plain table report.

For young runtime API fallbacks:

- Run once normally with current runtime APIs present.
- Run fallback helpers with dependencies injected (`import_fn` parameter or
  mock loader/runtime table) so the fallback branch executes without relying
  on global mutation. Do not rely on `package run --http-api false` to
  simulate missing APIs: `package run` OR-merges CLI scope onto defaults so it
  cannot disable `http`. If testing a standalone module with no package
  inputs, `module run --http-api false` does pass `http = nil` to that module.
- Never claim fallback works without executing that branch in anirun.

## Static Luau analysis

`flake.nix` in `game-integrations` provides `luau` (including `luau-analyze`)
and `miniserve`.

> Verify this sample against current upstream documentation and source.

```sh
cd /path/to/game-integrations
nix develop
luau-analyze games/<slug>/integration.luau
luau-analyze packages/<name>/v0/<module>.luau
```

- `.luaurc` sets `languageMode: "strict"` and lists runtime globals (`import`,
  `load`, `str`, `fs`, etc.). It currently omits `stringify` even though
  runtime injects it; `luau-analyze` flags `stringify` as unknown unless
  config changes.
- The global `function import(...)` polyfill style in older integrations can
  emit `BuiltinGlobalWrite`. A top-level `local import = import or ...` avoids
  overwriting the global. Match surrounding style, prefer clean warnings.
- Existing files such as `wuwa`, `iterable`, `semver`, `settings` v0, and
  `components` use `--!nocheck` to suppress strict checks. Do not copy
  `--!nocheck` into new code merely to silence type errors.
- `luau-analyze` checks syntax and types, not sandbox permissions or launcher
  table schemas at runtime. Pair it with `check_game.py` and anirun smoke
  runs.

## Testing inside the real launcher locally

Hosting `local-testing` over HTTP is only half the setup. Launcher config
still defaults to fetching master registry and master scopes lists unless you
override them.

Default config path on Linux is
`$XDG_CONFIG_HOME/anime-games-launcher/config.toml`
(`~/.config/anime-games-launcher/config.toml` when XDG unset), or under
`LAUNCHER_CONFIG_DIR` if that env var is set. Merge these keys carefully with
existing config rather than overwriting unrelated settings:

> Verify this sample against current upstream documentation and source.

```toml
[packages]
scopes_lists = ["http://127.0.0.1:8080/scopes.json"]

[games]
registries = ["http://127.0.0.1:8080/games/registry.json"]

[cache.game_registries]
duration = 0

[cache.game_manifests]
duration = 0

[cache.game_packages]
duration = 0

[cache.modules_scopes_lists]
duration = 0
```

Notes:

- Setting `registries` or `scopes_lists` replaces that list, so add master
  URLs too if you still want official entries alongside local ones.
- `duration = 0` disables cache for those resources per `config.rs` comments.
  Even with caches disabled, package resources are content-addressed: keep
  module hashes straight and restart launcher after updating scopes lists.
- Already-added games keep their existing manifest URL and lock file on disk.
  Remove and re-add the game from the store when switching it from a master
  URL to local URL (or vice versa).
- Run launcher with `--agl-debug` for verbose logs. Log files and data dirs
  are described in launcher `config.rs`/`consts.rs` (`DATA_DIR/debug.log` and
  `trace.log`). Check UI behavior for editions, settings edits, component
  toggles, and launch without launching real installs in a precious data dir.
- Do not confuse `scopes.json` on local server with granting new scopes during
  anirun; real launcher fetches scopes list URL you configured, so local test
  also verifies that hash entries match current file bytes.

## Static preflight scripts

Bundled scripts live in `<skill-dir>/scripts/` (in this repo,
`skill/scripts/`):

- `module_hash.py`:
  - prints AGL content hashes for files;
  - `--self-test` verifies embedded BLAKE3 vectors;
  - `--replace-scope OLD_HASH --repo-root . FILE` updates `scopes.json` key in
    place while preserving the scope JSON object. Still edit `SCOPES.md`.
- `check_game.py`:
  - checks manifest fields, maintainer entries with non-placeholder contact,
    package output `.luau`, local and repo-URL resource targets, images,
    license headers, `process` usage vs module hash scope, README AI/support
    hints, non-en/ru translation review items, branch URL conventions, and
    registry presence.
  - Default mode exits `1` on errors only. `--strict` also fails on `REVIEW`
    items, intended for brand-new integrations. Modified legacy integrations
    may have pre-existing non-en/ru community strings; do not delete them just
    to make `--strict` pass.

> Verify this sample against current upstream documentation and source.

```sh
python3 skill/scripts/module_hash.py --self-test
python3 skill/scripts/check_game.py <slug> --branch local-testing
python3 skill/scripts/check_game.py <slug> --branch local-testing --strict
```

## Luau analyzer configuration drift

- Repo `.luaurc` global list omits `stringify` even though `api/mod.rs`
   injects it. `luau-analyze` reports `TypeError: Unknown global 'stringify'`
   and exits with code 1 (it fails analysis, not a mere warning). Prefer `dbg`
   or `str.encode("json", ...)` unless updating local `.luaurc`.

For branch setup, submission, and promotion, see
[publishing.md](publishing.md).
