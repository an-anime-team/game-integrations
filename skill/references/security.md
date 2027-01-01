# Permissions, scopes, and privileged packages

Paths relative to `<integrations-root>` unless prefixed with `crates/` (which
are in `<launcher-root>`).

## Scope model

Source: `crates/agl-runtime/src/module.rs` and `scopes_list.rs`, plus launcher
`ui/windows/main_window/mod.rs` and `config.rs`.

Scopes are attached to individual Luau modules by **module file content
hash**, not by package hash or game slug. Each module has its own
`ModuleScope`:

- API allow booleans under `"api"`: `string`, `path`, `task`, `system`,
  `filesystem`, `http`, `downloader`, `archive`, `hash`, `crypto`,
  `compression`, `sqlite`, `protobuf`, `torrent`, `portal`, `secrets`,
  `process`. Keys do not have an `_api` suffix in JSON (CLI flags do use
  `-api`).
- Filesystem paths under `"sandbox"`: `"read_paths"` and `"write_paths"`.
  Write paths also allow reading.
- Secret containers under `"secrets"`: `"read_containers"` and
  `"write_containers"`. Allowing the `secrets` API alone does not grant access
  to any container.

Runtime defaults (`ModuleScope::default`):

- All API booleans default to `true` except `process`, which defaults to
  `false`. Some feature-gated APIs can be missing from custom builds
  regardless.
- Sandbox read/write path lists and secret container lists are empty. The
  module can still use `temp_dir`, `module_dir`, and `persist_dir` paths.
- Launcher adds the game's `sandbox.data_dir` to read and write paths for all
  modules in that game's package lock.
- Launcher config has `runtime.torrent.enable = false` by default, so the
  `torrent` global is absent even when scope permits it.

Merge implementation caveat: `ScopesList::add_module_scope` ORs boolean flags
onto `ModuleScope::default` and appends path/container lists with
adjacent-only `dedup()`. In this code path, `"false"` values in downloaded
scopes lists generally do not revoke default-true APIs, and
`crypto`/`protobuf` are omitted from the OR block. Treat `scopes.json` as an
additive grant list; never rely on it to sandbox away a default-enabled API.

## `scopes.json`, `SCOPES.md`, and module hashes

Root `scopes.json` maps 26-character module hashes to scope objects. Every
entry currently in the repo grants only `{"api": {"process": true}}`.

> Verify this sample against current upstream documentation and source.

```json
{
    "00000000000000000000000000": {
        "api": {
            "process": true
        }
    }
}
```

`000...` is a placeholder key shape (26 characters). Always compute real keys
with the script; an example real key is `5kg1zbbmf8m6x2sg7mpp0qkrfn`.

What the hash covers:

- Hash input is the exact bytes of the `.luau` file.
- Algorithm is BLAKE3 truncated to 16 bytes, encoded in Nix base32 lowercase
  (26 characters, alphabet without `e`, `o`, `t`, `u`). Source:
  `crates/agl-packages/src/hash.rs`.
- Comments, line endings, and license header edits all change the hash.

`SCOPES.md` is the human audit table and justification document. It lists
games and packages with hash, name/version, and a link to the source, followed
by numbered explanations of what privileged operation is run and why it is
necessary. Existing `SCOPES.md` links for some packages omit `/v0/`; fix links
when you touch an entry rather than copying broken relative links.

`packages/allow_list.json` is an obsolete artifact (old short hashes and
legacy format). Do not add new entries there.

## Minimizing permissions

1. Do not reference `process` at all from `integration.luau` if you can use an
   existing library. `lua-proton` -> `umu-launcher` already encapsulates
   process execution, and `umu-launcher`'s module hash is already in
   `scopes.json`. Your `integration.luau` hash then needs no `process` entry.
2. Check `fs` and `archive` and `downloader` before reaching for external CLI
   tools. `fs.symlink` exists; the historical `process` symlink fallback in
   Silver Palace is a legacy workaround, not a reason to copy it into new
   code.
3. If a new capability needs extended permissions (usually `process` or broad
   path access), extract a small generic package under `packages/<name>/v0/`
   that does only that capability and gets its own scope entry.
4. Prefer `portal.open_directory` / `portal.open_file` when a user explicitly
   choosing a folder is the right UX. The dialog grants the selected path to
   the module's scope at runtime without asking for broad host paths in
   `scopes.json`.

When editing an existing privileged module:

> Verify this sample against current upstream documentation and source.

```sh
# From integrations repo root, using this skill's script:
python3 skill/scripts/module_hash.py \
    packages/my-helper/v0/privileged.luau

# If replacing an old hash entry after editing the same privileged module:
python3 skill/scripts/module_hash.py \
    --replace-scope OLD_HASH \
    --repo-root . \
    packages/my-helper/v0/privileged.luau
```

After updating a hash in `scopes.json`, also update its hash in `SCOPES.md`
and review whether the privilege explanation still matches. Keep an old hash
entry while any still-referenced version of that module needs it; remove stale
hashes only after consumers have migrated.

Also note `anirun` does not read `scopes.json`. In `package run` it builds CLI
scopes per resource and merges them through `ScopesList::add_module_scope`
onto `ModuleScope::default`, so flags like `--http-api false` cannot revoke
default-enabled APIs (and `allow_torrent_api` ends up `true` in module scope,
though the `torrent` global is still absent unless the torrent server is
started with `--torrent-api true`). By contrast `module run` passes
`ModuleScope::from(scope)` directly to the single module, so its CLI flags are
honored there. `--process-api` defaults to `false` in both commands and
`--process-api true` in `package run` grants process to all modules in the
lock. Keep tests process-off unless testing a privileged package deliberately.

## Threat model for a privileged sub-package

`process_api` can run arbitrary host programs and is not restricted by the Lua
filesystem path allowlists. A sub-package with `process` scope is a capability
boundary: other untrusted modules can import its exported functions and call
them with attacker-chosen values. Design its public functions so even a
hostile caller cannot abuse them.

### Checklist

- Narrow contract: expose task-specific functions like
  `create_prefix(binary_path)` rather than `run(command)` or
  `exec_any(path, args)`. Do not export raw `process` handles or pass-through
  functions.
- Parameter validation: check `type`/`typeof` of every argument, string length
  bounds, numeric ranges, and table structure. Reject unexpected types with
  `error`.
- Path checks: build paths from trusted base directories plus validated names;
  reject `..`, path separators in names, NUL bytes, and control characters.
  Resolve symlinks/canonicalize where appropriate and verify the final path is
  still inside the intended directory. Remember a path can be swapped between
  check and execution if untrusted parties write to the parent directory.
- Binary provenance: pin the expected URL, exact byte size, and BLAKE3 hash
  of any downloaded executable or archive, and verify with `verifier`
  before executing. In `package.json` inputs, non-text files (binaries and
  archives) must use extended object syntax with `"uri"`, `"format"`, and
  `"hash"`: `hash` pins `file` raw bytes and `archive` extracted tree hashes.
  Rust silently turns undecodable `hash` strings into `None` and skips
  verification, so never paste unchecked strings; run `check_game.py`.
- No shell: use `process.exec(binary, args_array, env_table)` or
  `process.open`. Never concatenate strings into `sh -c` or `bash -c`. Pass
  each argument as its own array element.
- Environment and cwd: pass a minimal explicit env table if needed. Do not
  forward untrusted `LD_PRELOAD`, `LD_LIBRARY_PATH`, `DYLD_*`, `BASH_ENV`, or
  `PYTHONPATH` values. Set cwd deliberately (process CWD defaults to
  module_dir).
- Resource lifecycle: `process.wait` reaps a handle, and pipeline Stop does
  not kill processes spawned via `process`. Track spawned processes and clean
  them up on failure or abort paths where possible.

The bundled `check_game.py` computes hashes and warns if local game scripts
reference `process.` without a matching `scopes.json` entry. It cannot prove
that a sub-package is safe; reviewers will audit its input checks manually.

## Scope and package-link drift

- `SCOPES.md` links omit `/v0/` in several package links, such as
    `packages/components/wine.luau` and
    `packages/umu-launcher/umu-launcher.luau`; the real files are
    `packages/components/v0/wine.luau` and
    `packages/umu-launcher/v0/umu-launcher.luau`. Separately, launcher
    `README.md` links `packages/i18n/locales` without `v0` (actual path
    `packages/i18n/v0/locales`).
