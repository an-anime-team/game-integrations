# Game integration API and lifecycle

Source of truth: `<launcher-root>/crates/agl-games/README.md` and
`<launcher-root>/crates/agl-games/src/api/`. Also read
`crates/anime-games-launcher/src/games.rs` and
`crates/anime-games-launcher/src/ui/windows/main_window/mod.rs`.

Settings, components, and tools are covered in
[game-ui.md](game-ui.md). Promise and progress mechanics are in
[async-and-progress.md](async-and-progress.md).

## Module export forms and factory arguments

The root package output selected by `manifest.package.output` must evaluate to
either an integration table or a function that returns one.

`GameIntegration::load` in `agl-games/src/api/mod.rs`:

- If the module returned a table, uses that table directly.
- If the module returned a function, calls it once with a single table
  argument:
  `{ version = <agl-games crate version>, platform = <host platform string> }`.
- Otherwise raises `invalid game integration format`.

Currently `agl-games` version is `0.4.1` and `platform` is a canonical string
such as `"x86_64-linux"`. Do not confuse this `version` with
`versions.runtime` in the global Luau environment.

Returning a factory is the modern pattern and lets you branch on the games API
version. Make the parameter nil-safe because `anirun`'s output logger calls
top-level returned functions with zero arguments:

> Verify this sample against current upstream documentation and source.

```luau
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Example game integration v0.1.0

return function(runtime: { version: string?, platform: string? }?)
    local games_version = (runtime and runtime.version) or "0.1.0"

    return {
        game = {
            get_launch_info = function(variant)
                return nil
            end,

            get_actions_pipeline = function(variant)
                return nil
            end
        }
    }
end
```

`games_version` is shown for branching (for example Factorio checks whether
the API is `"0.1.0"` and substitutes `"text"` for `"secret_text"` settings).
If you do not branch on it, do not leave an unused variable; omit it or
underscore-prefix it.

## Required and optional members

The Rust loader checks these when `GameIntegration` is constructed:

- `game`
  - Required functions if table is present: `get_launch_info`,
    `get_actions_pipeline`
  - Optional functions: `get_editions`, `set_sandbox_info`

- `components` (if present)
  - Required functions if table is present: `get_layout`, `get_enabled`,
    `set_enabled`
  - Optional functions: `install`, `uninstall`

- `settings` (if present)
  - Required functions if table is present: `get_layout`, `get_property`,
    `set_property`

- `tools` (if present)
  - Required functions if table is present: `get_buttons`

Do not include an empty `components`, `settings`, or `tools` stub unless all
required callbacks are implemented. Omit the section entirely if unused.

Legacy fields ignored by the current loader: `standard = 1`, top-level
`editions`, `game.editions`, `game.get_status`. Use `game.get_editions` and
`game.get_launch_info` (`nil` when not launchable).

## Game variants, platforms, and editions

`GameVariant` passed to callbacks is:

> Verify this sample against current upstream documentation and source.

```luau
return {
    platform = "x86_64-linux",
    edition = "global" -- omitted from the Lua table when no edition selected
}
```

Canonical platform strings:

- `x86_64-linux`, `aarch64-linux`
- `x86_64-windows`, `aarch64-windows`
- `x86_64-darwin`, `aarch64-darwin`

`game.get_editions(platform)` receives a platform string and returns an array
of `{ name = string, title = LocalizableString }`. First entry is the default
selection. Omit `get_editions` (or return `{}`) for games with one edition.
Handle missing `variant.edition` in callbacks (`variant.edition or "global"`).

`game.set_sandbox_info(sandbox)` receives `{ data_dir = string }` right after
integration load and again when the user edits game sandbox settings. Store
mutable path variables in upvalues and update them there; use safe placeholder
paths before it runs. Do not cache `data_dir` only once at module top level if
you implement `set_sandbox_info`.

## `game.get_launch_info(variant)`

Return `nil` when the game is not installed or cannot currently launch. The
launch button will show no runnable game state. Otherwise return:

| Field | Type and notes |
| --- | --- |
| `binary` | Required string, absolute path or binary found via `PATH` |
| `args` | Optional array of strings, each a separate argv item |
| `env` | Optional string-to-string table of environment overrides |
| `status` | Optional `"normal"`, `"warning"`, `"danger"` |
| `hint` | Optional `LocalizableString` displayed near launch button |
| `stdout` | Optional `function(chunk: Bytes)` callback |
| `stderr` | Optional `function(chunk: Bytes)` callback |

Status aliases accepted by Rust: `default` -> normal, `warn` -> warning,
`dangerous` or `error` -> danger. Any other string (including `"disabled"`)
causes `GameLaunchInfo::from_lua` to return an invalid status error.

The launcher spawns `binary` with inherited host environment plus your `env`
overrides, and sets process CWD to the binary's parent directory if it exists.
`stdout`/`stderr` chunks are byte buffers (launcher reads in 1024-byte
chunks), not guaranteed whole lines or UTF-8 strings. Convert with
`str.from_bytes` if text.

For Windows games, prefer building launch info through `lua-proton` and then
`nixos-command-wrapper` (as in `arknights` and `votv`) rather than invoking
raw Wine or spawning `umu` yourself with `process`.

## `game.get_actions_pipeline(variant)`

Return `nil` when no install/update/repair step is needed. Otherwise:

> Verify this sample against current upstream documentation and source.

```luau
type PipelineAction = {
    title: string,
    description: string?,
    before: ((any) -> boolean)?,
    perform: (any) -> ()
}

local actions: { PipelineAction } = {
    {
        title = "Download archive",
        before = function(_updater)
            -- Return false to skip perform when already done.
            return true
        end,
        perform = function(updater)
            updater({ current = 0, total = 1 })
            -- Download, verify, and extract files here.
        end
    },
    {
        title = "Configure game",
        perform = function(_updater)
            -- Write config files here.
        end
    }
}

return {
    title = "Install game",
    description = "Download and configure the game",
    pipeline = actions
}
```

Strict Luau typing note: an unannotated array mixing one action with `before`
and one without can infer `before` as a required field from the first element
and fail `luau-analyze`. Annotate the action list with an explicit type making
`before` optional (or give every action a `before` callback) as shown above.

Exact callback mechanics (`pipeline_action.rs`, `game_actions_pipeline.rs`):

- Actions run sequentially on a Rust blocking worker (`spawn_blocking`).
- `before(updater)` is optional. Missing or `true` runs `perform`; `false`
  skips `perform`. `before` is converted to a boolean by Rust, so return
  explicit `true`/`false`.
- `perform(updater)` return value is discarded. Raise a Lua error with
  `error("...")` to fail and stop the pipeline.
- The parameter named `updater` in docs is actually a **function** passed by
  Rust. Call it with a table: `updater({ current = done, total = total })`.
  Values convert to `u64` in Rust, so pass non-negative counts. The optional
  `format` field is a zero-argument function returning a `LocalizableString`
  label. Omit `format` for default percentage display.
- Calling `updater` also checks the cancellation flag. Long CPU or synchronous
  loops should call `updater` periodically. The launcher also installs a Luau
  interrupt hook for cooperative pipeline interruption.
- Pressing Stop does not kill external processes started via `process`. Avoid
  spawning detached helper installers that outlive cancellation.
- Game info callbacks are refreshed by the launcher after pipeline execution.
- Do not put install work in `get_actions_pipeline` itself. That callback only
  inspects state and returns the plan. It is called often to refresh UI state,
  so avoid slow network queries in it if a cached/fast check works.

## Two sandboxes and filesystem locations

Keep these distinct:

1. Module (Lua runtime) sandbox:
   - `fs` access is restricted by module scopes and path checks.
   - Allowed roots include `path.temp_dir()`, private `path.module_dir()`,
     and the shared `persistent_dir` root containing `path.persist_dir(key)`.
     `path.persist_dir` derives a path (seahash + sanitized key) and does NOT
     create the directory (use awaited `fs.create_dir`). The persistent root
     is shared across modules, so do not treat `persist_dir` as a secret
     boundary.
   - `path.module_dir()` is keyed by module content hash; a code update uses
     a new directory. Use `path.persist_dir(key)` for durable non-secret
     caches or databases. Shared `path.temp_dir()` is cleaned eventually.
   - File/archive inputs directly in the output module's own package are
     added read-only to that output module's `sandbox_read_paths` (not to
     input modules or nested package file outputs).
   - Launcher's private paths are denied to module `fs` APIs. `process`
     ignores this path sandbox.
2. Game process sandbox (bwrap on Linux when `bwrap` binary is installed):
   - Built in `crates/agl-games/src/sandbox.rs` and launcher `main_window`.
   - Host root mounted read-only; `/tmp` writable; package persistent and
     temp dirs mounted read-write; module dirs mounted read-only;
     `sandbox.data_dir` mounted read-write. `runtime_private_paths` get tmpfs
     masks only when `path.is_dir()` (directories like `.ssh` and `.gnupg`
     are hidden; regular files like `/etc/shadow` stay on read-only `/` under
     Unix permissions, though Lua `fs` denies them). Missing host paths are
     skipped by launcher sandbox code.
   - If `bwrap` is missing, launcher warns and runs unsandboxed. Do not treat
     the game sandbox as a guaranteed security boundary.

Download game files into the current `sandbox.data_dir` (or pass paths through
`lua-proton` as existing integrations do). Create `data_dir` before launching.
Put your `binary` path as an absolute path.

## Caching results for fast launcher refreshes

`game_library_details` re-queries `get_launch_info`, `get_actions_pipeline`,
component/settings layouts, and tool buttons whenever game info refreshes or
after pipelines/settings changes. Do not perform uncached game API/CDN HTTP
requests every time those callbacks run.

- Cache API responses (release metadata, build lists, version manifests) in
  module upvalue tables keyed by edition and any setting that changes the
  response. Module state lives for the launcher process, so cache once per
  session without TTL timers: game APIs do not change every five minutes,
  and restarting the launcher gets a fresh fetch. An explicit install/update
  action may fetch its own fresh data directly.
- Cache successful responses only. Do not store transient failures forever;
  letting `nil` through uncached allows a later UI refresh to retry. Keep
  short-lived auth tokens/headers outside long-lived metadata caches (or
  refetch them on auth failure).
- Do not cache `import` results for speed of module loading: modules are
  content-hash singletons already loaded once by the runtime. Import modules
  normally or bind them once for readability.
- Do not cache disk installation truth without rechecking (`fs.exists`, local
  version marker files, component enabled state) and do not let a cache survive
  `set_sandbox_info` changing `data_dir` when cached paths depended on it.
- Keep memory use bounded (`runtime.memory_limit` default is 1 GiB).

## Error handling and logging

- Use `error("descriptive message")` for failed pipeline/component operations;
  launcher shows an error dialog.
- Wrap recoverable optional steps in `pcall`/`xpcall` and inspect status,
  never silently swallow a failed main install and report success.
- `dbg(...)` logs formatted debug values through tracing. `print(...)` is
  available. Do not log credentials, auth tokens, cookies, or secret `Bytes`.
- Store secrets with `settings` `secret_text` fields plus protected storage,
  or `secrets` API only when container scopes are configured and truly needed.

## Launch status and pipeline return-value drift

- `game_launch_info.status` accepts only `normal` (alias `default`),
    `warning` (`warn`), `danger` (`dangerous`, `error`). Returning
    `"disabled"` causes `GameLaunchInfo::from_lua` to fail.

- `PipelineAction` comments in Rust still mention `perform` returning
    `true`/`false`, but the signature calls it as `()` and ignores its return
    value. Return nothing meaningful from `perform`; raise an error
    (`error(...)`) to fail the pipeline.
