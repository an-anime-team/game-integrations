# Package manifests, module graph, and compatibility versions

Paths below are relative to `<integrations-root>` (`game-integrations`) unless
they start with `crates/`, which are relative to `<launcher-root>`.

## Package manifest (`package.json`)

Docs: `crates/agl-packages/README.md`. Exact parser:
`crates/agl-packages/src/package.rs` and `storage.rs`.

> Verify this sample against current upstream documentation and source.

```json
{
  "format": 1,
  "inputs": {
    "i18n": "http://127.0.0.1:8080/packages/i18n/v0/package.json",
    "lua-proton": "http://127.0.0.1:8080/packages/lua-proton/v0/package.json",
    "iterable": "http://127.0.0.1:8080/packages/iterable/v0/iterable.luau",
    "locales-src": "locales.toml",
    "helper": "helper.luau",
    "binary-src": {
      "uri": "shmlaunch.exe",
      "format": "file",
      "hash": "42qa35lgvy6vq56v7qsm4rfds6"
    }
  },
  "outputs": {
    "integration": "integration.luau"
  }
}
```

Resource value forms accepted by `ResourceInfoManifest::from_json`:

- String URI: `"locales.toml"` or a URL.
- Array of string URIs: sequential mirrors tried until one downloads (and
  matches expected file hash if supplied).
- Object: `{ "uri": string | string[], "format"?: ..., "hash"?: string }`.
  Format values are `"package"`, `"file"`, or `"archive"`. Rust parses `format`
  and `hash` leniently with `.and_then(...ok())`: unknown `format` strings
  silently become `None` (falling back to URL extension inference), and
  hash strings failing BOTH decoders silently become `None` (skipping hash
  checks). `Hash::from_base32` tries Nix base32 then RFC4648 hex base32
  (`0`-`9`, `a`-`v`) and also accepts non-canonical shorter forms.
  Use canonical 26-char Nix base32 (`0`-`7` first char) and let `check_game.py`
  reject typos, because Rust will not warn you.

Non-text input pinning rule:

- Plain text inputs such as `.lua`/`.luau` modules, `.json`, `.toml`, and `.txt`
  can use plain string paths/URLs. Non-text inputs (binaries, archives,
  executables, packed data, images) should use extended object syntax with a
  `"hash"`, for example the `"binary-src"` object in the sample above.
- For a `file` binary, `"hash"` is BLAKE3-128 of raw file bytes (compute with
  `skill/scripts/module_hash.py <binary>`). For an `archive` resource, `"hash"`
  is BLAKE3-128 over the extracted directory tree, not archive bytes; get
  the exact hash from `packages[...].inputs.<name>.hash` (or the `resources`
  key whose URL value matches) in an `anirun package download` lock made for
  a draft package, and copy it into the resource `"hash"`.
- Pinning `"hash"` prevents corrupted or silently replaced CDN/mirror files
  from being executed or installed, and ensures consumers on old pinned
  manifests do not silently receive changed bytes. Remember content updates
  only flow to unpinned string URLs unless consumers refresh locks and bump
  pins.

Resolution and format rules:

- If a URI does not start with `http`, it is joined to the parent folder of
  the package manifest's fetched URL. Relative paths therefore work over HTTP
  once hosted (`"locales.toml"` next to `package.json`).
- Format inference uses filename/URL suffix: names ending in `package.json`
  become `package`; recognized archive extensions become `archive`; everything
  else is `file`. Matching is case-sensitive `ends_with`, so uppercase
  extensions or query strings (`.zip?token=1`) can fail inference. Prefer
  explicit `"format"` plus a clean primary archive extension in URL.
- Archive extraction infers the container type from the primary URI's filename
  extension (`resource_urls[0]`), even when `format` is set to `"archive"`.
  Extensionless URLs like `.../download?id=1` fail with
  `ArchiveFormatUnsupported` (explicit `format: "archive"` does not override
  container extension detection). Ensure the first `uri` ends with a
  recognized lowercase archive extension (see
  `agl-core/src/archives/format.rs`).
- Lua modules are detected by URL suffix `.lua` or `.luau` on the full
  resource URL. Query strings or fragments (`integration.luau?raw=1`) stop a
  resource from being loaded as a module; the launcher then cannot find its
  module output.
- When a valid `hash` is present, `file` resources verify BLAKE3-128 of raw
  file bytes during download/storage, and `archive` resources verify the
  extracted directory tree hash after extraction (`ResourceHashMismatch` on
  mismatch). Only `package` expected hashes are unchecked (`storage.rs` TODO).
  Decoder behavior: Nix base32 is tried first, then RFC4648 hex base32
  (`0`-`9a-v`) as fallback; only strings failing BOTH become `None` and
  silently skip verification. Silver Palace's `8orp...` hash is hex-base32 and
  decodes to Nix `42qa35...` (valid, but non-canonical encoding). Prefer
  canonical Nix base32 from `module_hash.py`.
- Duplicate keys inside one JSON object are silently overwritten (last key
  wins) by both `serde_json` and standard Python `json.loads` before
  `PackageManifest` sees them, and `PackageNameAlreadyUsed` does not catch
  them. `check_game.py` rejects duplicate keys for this reason. Using the same
  name in both `inputs` and `outputs` is allowed, but avoid mixing a module as
  input and output of the same package unless you understand self-referencing
  module graph behavior.
- `inputs` and `outputs` default to `{}` if omitted. Include `"format": 1`
  anyway for consistency.

## `load`, `import`, and module visibility

Only output modules receive the package's named input references. Input `.lua`
or `.luau` files are loaded as modules so outputs can import their return
values, but they are self-contained and `import("sibling-input")` inside them
returns `nil`.

Resource keys are content hashes, and modules with identical content share one
loaded instance and one `module_dir`.

Use `import` for normal dependencies:

- Single `.luau` file input `"foo": ".../foo.luau"`: Whatever `foo.luau`
  returns (function, table, etc.)

- Data file input `"locales-src": "locales.toml"`: Filesystem path string;
  read with `fs.read_file(...)`

- Package input `"i18n": ".../package.json"`: Table of package outputs:
  `{ i18n = <module return value> }`

- Nested path into package input: native `import("pkg-input/output-name")`
  returns that one output. A simple legacy `import` polyfill on pre-`import`
  runtimes may not support slash subpaths at module top level; use the more
  complete fallback in [compatibility.md](compatibility.md) and call package
  imports lazily on old runtimes.

Current `i18n` package has one output named `i18n`. Its module returns a
factory function, so `import("i18n").i18n(locales)` calls the factory to get
the translation lookup function.

`load(name)` returns `{ format, hash, value }` metadata instead. For a file
input `value` is its path; for a package `value` is its outputs map; for a
module `format` is `"module"` and `value` is its return value.

Imports are registered and dependency-ordered before modules execute, but
upstream commit notes still recommend lazy imports inside callbacks when
cyclic or complex graphs are possible. Keep top-level side effects small and
put expensive work inside pipeline functions.

## Package versioning and compatibility

Major API versions use folders `v0`, `v1`, etc., and dependency URLs include
the major folder (`packages/foo/v0/package.json`).

Create `v1` only when `v0`'s exposed function contract changes incompatibly:
removed or renamed exported functions/fields, changed required parameter
meaning, or changed return shape. Keep `v0` files available so existing
packages keep resolving their declared inputs.

Before making a breaking change, try to redesign it compatibly:

- Add a new function name instead of changing an existing one.
- Accept an options table with optional keys and defaults instead of adding
  positional arguments.
- Preserve old return fields while adding new optional fields.
- Keep defaults equivalent to the old behavior.

Folder major `v0` and source header release version are independent. For
example `packages/i18n/v0/i18n.luau` has header `-- i18n v2.0.0` inside
folder `v0/`; do not "normalize" its header major to `v0`. When editing a
package in place with a compatible change, follow these steps:

1. Update its source header version comment (for example `-- foo v0.2.7` ->
   `-- foo v0.2.8`) and `README.md` if behavior changes.
2. Search for all dependents by package folder, file path, and input names:

> Verify this sample against current upstream documentation and source.

```sh
rg -n 'packages/<name>|import\("<input-name>"\)' \
    games packages --glob '*.json' --glob '*.luau'
```

3. Test representative consumers with `anirun package run` through local HTTP
   URLs. Remember plain string URLs without a `hash` pick up changed content
   after cache/lock refresh, while inputs pinned with `hash` stay on old
   content until consumers update their hash. Never silently break pinned
   consumers' assumptions.

## Root package entrypoint rule

The launcher loads `manifest.package.url` into a package lock and looks only
at `lock.packages[root_hash].outputs[manifest.package.output]`. It does not
search nested packages for the named output. The integration value is then
passed to `agl_games::api::GameIntegration::load` by
`crates/anime-games-launcher/src/ui/windows/main_window/mod.rs`.

For the runtime import fallback and compatibility checks, see
[compatibility.md](compatibility.md).

## Hash and legacy allow-list drift

- Hash algorithm changed. Handbook pages 6-8 and old docs talk about seahash
   and 13-character hashes. `crates/agl-packages/src/hash.rs` uses BLAKE3
   truncated to 16 bytes encoded with Nix base32 (26 lowercase characters).
   `packages/allow_list.json` still holds old hashes and is legacy only.
