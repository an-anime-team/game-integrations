# Upstream source map and integration exemplars

Use this file to find authoritative specifications, source fixtures, and
maintained integration patterns. Version-specific documentation drift is
documented beside the affected contract in the other reference files.

## Repositories, branches, and URLs

- Game integrations
  - URL: <https://github.com/an-anime-team/game-integrations>
  - Branches that matter: `local-testing` for development/new integration
    submissions; `master` for published manifests. Default branch is `master`.

- Launcher and runtime
  - URL: <https://github.com/an-anime-team/anime-games-launcher>
  - Branches that matter: `next` is the mainline development branch and target
    for launcher PRs (CI in `.github/workflows/check_target_branch.yml`
    auto-retargets `master` PRs to `next`). `master` exists but is not the PR
    target.

Default files fetched by launcher from branch `master` of the repo on raw
GitHub host (`raw.githubusercontent.com`): base host plus path
`an-anime-team/game-integrations/refs/heads/master/`, followed by:

- `scopes.json` (scopes list, cached for 8 hours by default).
- `games/registry.json` (games registry, cached for 16 hours by default).

The long GitHub repository URL is linked above so its lines stay short.

Community and support links:

- Official Discord: <https://discord.gg/ck37X6UWBp> (preferred place to reach
  `KRypt0n_`)
- GitHub profile of `KRypt0n_` / Nikita Podvirnyi:
  <https://github.com/krypt0nn> (`krypt0nn@dawn.wine` also appears in crate
  metadata)
- Zulip community (also listed in launcher README): <https://zulip.dawn.wine>
- Integration repository issues:
  <https://github.com/an-anime-team/game-integrations/issues>
- Current shared i18n locale files: on branch `master` in
  <https://github.com/an-anime-team/game-integrations>, directory
  `packages/i18n/v0/locales`. The launcher README links an older path that
  omits `v0`.

For launcher source browsing on GitHub, use the `next` branch or a pinned
commit SHA. For published integration `manifest.json` and `package.json` URLs
on `master`, use raw content on host `raw.githubusercontent.com` with path
`an-anime-team/game-integrations/refs/heads/master/...` rather than a GitHub
`blob/` page (which returns HTML).

## Locating sibling files locally

If the current working directory is inside `game-integrations`, the launcher
is often at `../anime-games-launcher`. In a checkout with both side by side,
resolve:

- `<launcher-root>/crates/agl-games/...`
- `<launcher-root>/crates/agl-runtime/...`
- `<launcher-root>/crates/agl-packages/...`
- `<launcher-root>/crates/anirun/...`

If they are not side by side, search shallowly
(`find .. -maxdepth 4 -type f -path '*agl-games/README.md'`) before falling
back to GitHub.

## What to read for each task

- Orientation and agent rules
  - Primary docs: launcher `README.md` and
    `.github/workflows/check_target_branch.yml`; implementation truth is in
    `crates/` READMEs and Rust sources

- Game manifest, registry, tags, agreement, platforms, `GameIntegration`
  overview
  - Primary docs: `crates/agl-games/README.md`
  - Exact implementation to verify: `crates/agl-games/src/manifest/` files
    `game.rs`, `game_info.rs`, `package_info.rs`, `registry.rs`,
    `game_tag.rs`, and `crates/agl-games/src/platform.rs`

- Integration return table, factory, callbacks
  - Primary docs: `crates/agl-games/README.md`
  - Exact implementation to verify: `crates/agl-games/src/api/mod.rs` and
    sibling `game_*.rs`, `actions_pipeline.rs`, `pipeline_action.rs`,
    `progress_report.rs`, `tools_buttons.rs`

- Launcher lifecycle, locks, module lookup, bwrap sandbox
  - Primary docs: `crates/anime-games-launcher/src/games.rs`
  - Exact implementation to verify: `ui/windows/main_window/mod.rs`,
    `ui/windows/game_*.rs`, `ui/components/game_*.rs`,
    `crates/agl-games/src/sandbox.rs`

- Game sandbox struct
  - Primary docs: `crates/agl-games/src/api/game_sandbox_info.rs`
  - Exact implementation to verify: `crates/agl-games/src/sandbox.rs`,
    launcher `main_window/mod.rs` around game launch

- Package manifests, mirrors, hashes, locks
  - Primary docs: `crates/agl-packages/README.md`
  - Exact implementation to verify: `src/package.rs`, `format.rs`,
    `storage.rs`, `hash.rs`, `lock.rs` in `agl-packages`

- Luau environment and module graph
  - Primary docs: `crates/agl-runtime/docs/README.md`
  - Exact implementation to verify: `crates/agl-runtime/src/api/mod.rs`,
    `runtime.rs` (`load`, `import`, `load_packages`)

- Runtime APIs
  - Primary docs: `crates/agl-runtime/docs/01_string_api.md` through
    `17_process_api.md`, `bytes.md`
  - Exact implementation to verify: `crates/agl-runtime/src/api/<api>_api.rs`
    and `bytes.rs` (`create_env` shows exported names)

- Promises and tasks
  - Primary docs: `docs/03_task_api.md` and `docs/README.md`
  - Exact implementation to verify: `crates/agl-runtime/src/api/task_api.rs`

- Scope JSON and merge rules
  - Primary docs: `docs/README.md` sandbox section
  - Exact implementation to verify: `crates/agl-runtime/src/module.rs`
    (`ModuleScope::to_json/from_json`), `scopes_list.rs`,
    `crates/anime-games-launcher/src/config.rs`

- `LocalizableString` and fallback
  - Primary docs: Handbook ch. 6 for concept
  - Exact implementation to verify: `crates/agl-locale/src/string.rs`,
    `src/lib.rs` (`SYSTEM_LANG` env precedence)

- Package algorithms/formats
  - Primary docs: per-API docs
  - Exact implementation to verify: `crates/agl-core/src/hashes/algorithm.rs`,
    `compression/algorithm.rs`, `compression/level.rs`, `archives/format.rs`,
    `crypto/...`

- CLI testing
  - Primary docs: `crates/anirun/README.md`
  - Exact implementation to verify: `crates/anirun/src/main.rs` (CLI struct,
    scope defaults, `resolve_lua_value`, package/module run loops)

- Submission rules
  - Primary docs: `game-integrations/README.md`
  - Exact implementation to verify: `SCOPES.md`, `scopes.json`, `.luaurc`,
    `flake.nix`

Worked runtime fixtures in the launcher checkout are better than old PDF
images for module graph behavior:

- `crates/agl-runtime/tests/simple_module/`
- `crates/agl-runtime/tests/simple_package/`
- `crates/agl-runtime/tests/dependency_module/`
- `crates/agl-runtime/tests/nested_package/`
- `crates/agl-runtime/tests/import_package_output/`
- `crates/agl-runtime/tests/input_module_no_refs/` (demonstrates input modules
  having no sibling input references)

Package manager fixtures are in `crates/agl-packages/tests/`
(`nested_packages`, `cycle`, `duplicate_input_output`, `self_reference`,
etc.), with tests in `crates/agl-packages/src/tests.rs` and
`crates/agl-runtime/src/tests.rs`.

## The Developer Handbook PDF

Path:
`<launcher-root>/repository/The Anime Games Launcher Developer Handbook.pdf`.

- 27 pages, cover date December 23, 2025, author Nikita Podvirnyi, added in
  commit `5a8074a` on December 25, 2025.
- Code examples and several tables are embedded images. Plain text extraction
  misses much of the code. If `pdftoppm` or `mutool` is available, render
  pages to PNG (`pdftoppm -png -f 10 -l 13 file.pdf /tmp/handbook`) and
  inspect the images. Do not spend time reconstructing old API calls from
  blurry screenshots when current `src/` files exist.
- Use it to understand the three-layer model (manifest -> package -> Luau
  module), package resource graph, variant/edition flow, settings layout
  concept, reactivity concepts, and `LocalizableString`.

Page map:

- 1: Cover

- 2-5: Introduction, manifest, registry, startup flow

- 5-9: Packages manager, hashing/storage as of Dec 2025, `load`, sandbox intro

- 9-13: Basic game integration table, `get_launch_info`, actions pipeline, UI
  flow

- 14-16: Platform strings, `variant`, editions

- 17-24: Settings key-value callbacks, layout formats, reactivity (including
  the `release` without `name` trap)

- 24-27: `Localizable` / `LocalizableString`, system language fallback, TOML
  locale files and i18n idea

The PDF has no chapters on publishing, official repository policy, licensing,
generative AI disclosure, components, tool buttons, anirun, modern privilege
scopes, or `import`.

## Existing exemplars to study

- Bare bones structure: `games/blank/integration.luau` (fix its settings
  layout and add a license header before using it)

- Full Proton game without direct `process` in game code:
  `games/arknights/integration.luau`, `games/arknights/package.json` (study
  the Lua structure; its manifest currently points icon to `icon.jpg` while
  the repo file is `icon.png`, a bug to avoid)

- Proton flow with `settings` v1 and direct game archives:
  `games/votv/integration.luau`, `packages/settings/v1/settings.luau`

- Native game with versions data and components:
  `games/mindustry/integration.luau`

- Paid native game with credentials and `agreement`:
  `games/factorio/integration.luau`, `games/factorio/manifest.json`

- Direct `umu-launcher` usage: `games/neverness-to-everness/integration.luau`
  (study only its `umu-launcher` download/wrap setup; its `integration.luau`
  calls `process.open`/`process.wait` without a `scopes.json` entry, so do not
  copy those privileged calls into a new game module)

- Multi-edition Hoyo/Sophon downloads:
  `games/zenless-zone-zero/integration.luau`,
  `games/petit-planet/integration.luau`

- Privileged code, pinned inputs, credits and AI disclosure:
  `games/silver-palace/`, `packages/umu-launcher/v0/`, `packages/verifier/v0/`

- Packages with a `package.json` manifest combining modules and data/locale
  inputs: `packages/lua-proton/v0/package.json`,
  `packages/i18n/v0/package.json` (both currently have one module output)

Do not copy `hi3` or `wuwa` as templates. Their layouts use legacy fields and
stale package paths.

## Legacy integration drift

- Legacy integrations `hi3` and `wuwa` use `standard = 1` and top-level
    `editions` (ignored now), missing inputs (`packages/hyvlib`,
    `packages/dpatchz`), and unsupported `status = "disabled"`. `wuwa` also
    has `packages/jadeite/jadeite.luau` missing `/v0/` and uses `--!nocheck`.
    On both `master` and `local-testing`, `games/arknights` and `games/hi3`
    manifests reference `icon.jpg` while only `icon.png` exists on disk.
