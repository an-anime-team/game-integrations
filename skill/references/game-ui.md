# Settings, components, and tools

These tables are optional members of the integration described in
[game-api.md](game-api.md). Localizable values and translation rules are
covered in [localization.md](localization.md).

## Settings

Manual `settings` layout returned by `get_layout(variant)` is an array of
groups. Every group has `entries` (array). Entry shape:

> Verify this sample against current upstream documentation and source.

```luau
return {
    name = "graphics.dx12",         -- omit name if not persisted
    title = i18n("use_dx12"),
    description = i18n("use_dx12_hint"), -- optional
    reactivity = "relaxed",         -- "none", "relaxed", "release"
    entry = {
        format = "switch",
        value = get_property("graphics.dx12") == true
    }
}
```

Entry variants for raw launcher layouts (`game_settings.rs`):

- `switch`: `{ format = "switch", value = boolean }`
- `text`: `{ format = "text", value = string }`
- `secret_text`: `{ format = "secret_text", value = string }` (`secret` and
  `password` are accepted aliases; use `secret_text` on current APIs and
  `"text"` fallback for `agl-games` `0.1.0`)
- `number`:
  `{ format = "number", min = ..., max = ..., step = ..., value = n }` (`min`,
  `max`, `step` optional)
- `enum` and `selector`:
  `{ format = "selector", values = [...], selected = "a" }` where entries look
  like `{ name = "a", title = ... }`. Use array `values` of `{ name, title }`;
  old map syntax logs warnings and loses ordering.
- `expandable`: `{ format = "expandable", entries = { ... } }` (field is
  `entries`, never `values`).

Persistence and UI behavior:

- The launcher never stores settings values itself and never calls
  `settings.get_property` in its UI code. It calls `set_property(name, value)`
  when an entry with `name` changes, then calls `get_layout` again.
- Return dense arrays of groups (`get_layout` -> `Vec<LuaTable>` in Rust):
  `nil` errors, but a single group map or sparse array silently produces an
  empty or truncated list. Put current stored values into `entry.value` or
  `entry.selected` inside `get_layout`, falling back to defaults when unset.
- Reactivity handlers run immediately on change and are wired only when entry
  `name` is set. `none` refreshes cached settings layout; `relaxed` refreshes
  launch info, actions pipeline, components, tools, and cached settings
  layout; `release` also rebuilds the open settings window immediately
  (`UpdateCurrentGameLayout`).
- Entries without `name` get no change handler connected in current UI code:
  clicking them neither persists a value nor triggers reactivity reload (the
  widget only changes local visual state until rebuilt from elsewhere). Always
  give persistent or reactive entries a `name`; omit `name` only for purely
  static controls that should never update state.

### Use `settings` package instead of hand-rolling SQLite

Two versions exist and are not drop-in identical:

- `packages/settings/v0/settings.luau` (direct `.luau` input): builder takes
  `{ game = "my_game", layout = ... }` and returns
  `{ get_layout, get_property, set_property }` ready to assign to
  `integration.settings`. Its builder DSL uses `default` inside `entry` and
  `options = { get, set }` as a sibling of `entry` on the entry table. Groups
  must be flat tables with a string `name` (or string map key in `layout`)
  plus `title`, `description`, and `entries`; entries are flat
  with `name` and `title`, `entry = { format = ..., default = ... }`,
  and optional `options`.
  Stored keys are `<group_name>.<entry_name>`. Upstream
  `packages/settings/README.md` is stale for v0: its `group = { ... }` wrapper
  and deeply nested entry example cause `pairs(group.entries)` nil errors and
  invalid group names. Use working shapes in
  `games/arknights/integration.luau` and `games/factorio/integration.luau`
  instead.
- `packages/settings/v1/settings.luau` (direct `.luau` input): factory
  `import("settings")("my_game")` returns
  `{ get_property, set_property, list_properties }` stored in shared SQLite at
  `path.persist_dir("settings")/settings.db`. You build raw `get_layout`
  yourself and fill `value`/`selected` from `get_property` (see `games/votv`).
  Never pass `nil` to v1 `set_property(key, nil)`: current code deletes the
  row, falls through without returning, and then raises an error serializing
  `nil`.

Because v1 opens SQLite at module load, testing settings layouts with anirun
needs an `anirun` build with `sqlite-api` enabled (the default build has it).

## Components

`components.get_layout(variant)` returns an array of groups (or `{}`), each
`{ title?, description?, entries = { ... } }`. Entry fields:

- `name` (required stable identifier string)
- `title` (required `LocalizableString`)
- `description` (optional `LocalizableString`)
- `locked` (optional boolean; UI hides toggle, but Rust still calls
  `get_enabled(variant, name)` for every entry)
- `values` (optional array of `{ title, value, description?, status? }` where
  `status` is `normal`, `warning`, `danger`, or `success`)

Callbacks and launcher behavior:

- `get_enabled(variant, component_name)` returns boolean.
- `set_enabled(variant, component_name, enabled)` updates desired state.
- `install?(variant, component_name, updater)` and
  `uninstall?(variant, component_name, updater)` are optional hooks. `updater`
  is the progress callback function.
- Apply runs uninstalls before installs and calls `set_enabled` after each
  successful hook. Users can also toggle state without hooks firing in some
  flows. Always make `game.get_actions_pipeline` verify actual files on disk.
- "Uninstall all" iterates component names in non-deterministic `HashMap`
  order. On the first failed uninstall it shows an error and stops remaining
  hooks, but then still runs its unconditional `DeleteGamePackage` step: the
  game lock is deleted and the game removed from the library even though files
  may remain partially uninstalled. Make uninstall hooks order-independent and
  safe on partial state.
- A locked base-game entry with an `uninstall` hook is a common way to provide
  a game-data removal button (see `votv`), but deleting `data_dir` must not
  leave the integration returning launch info for missing files.

## Tools

If `tools` is present, implement `get_buttons(variant)` returning an array of
`{ title, description?, callback = function() ... end }` (return `{}` if
none). After a button callback runs, launcher refreshes game info. Keep
callbacks short and surface errors with Lua `error` or `portal` notifications
when available.

## Settings and layout drift

- Handbook `expandable` example uses `values`; current parser requires
   `entries`. Handbook enum examples use old map syntax; use
   `values = { { name = ..., title = ... } }` with `selected`.

- `games/blank/integration.luau` lacks a license header and its
   `settings.get_layout` returns `nil` (its commented example returns one
   group map, not an array). Rust calls `get_layout` as `Vec<LuaTable>`: `nil`
   or non-table values error with `expected table`, but `mlua` `Vec` iterates
   integer indices `1..` and stops at the first `nil`. Therefore a map-shaped
   group table (`{ title = ..., entries = ... }`), map of groups, or sparse
   array silently yields an empty or truncated list without error. Always
   return a dense sequence `{ { title = ..., entries = { ... } } }`.

- `crates/agl-games/README.md` says `relaxed` refreshes after closing
    the settings window. Current `game_settings.rs` connects change handlers
    only for entries with `name` and runs reload immediately on change:
    nameless entries never call `set_property` and never trigger reactivity
    reloads on click. `none` reloads cached settings layout only; `relaxed`
    reloads launch info, actions pipeline, components, tools, and cached
    settings layout; `release` also rebuilds the open settings window
    immediately.
