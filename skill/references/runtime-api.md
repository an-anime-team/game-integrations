# Luau runtime environment and API inventory

Primary references inside `<launcher-root>`:

- `crates/agl-runtime/docs/README.md` (runtime standard and `load`/`import`)
- `crates/agl-runtime/docs/01_string_api.md` ... `17_process_api.md`
- `crates/agl-runtime/docs/bytes.md`
- `crates/agl-runtime/src/api/mod.rs` (`create_env` global exports)
- `crates/agl-runtime/src/api/<api>_api.rs` (actual function names and args)
- `crates/agl-runtime/src/runtime.rs` (module loading, `load`, `import`)
- `crates/agl-runtime/src/module.rs` (`ModuleScope` defaults and JSON)

Task and Promise semantics are in
[async-and-progress.md](async-and-progress.md). Compatibility guards are
in [compatibility.md](compatibility.md).

## Module environment and missing Lua globals

Runtime enables Luau JIT and `lua.sandbox(true)`. Each module executes in its
own environment table, not shared raw `_G`.

Always-present custom globals:

- `versions` ->
  `{ core = "<agl-core version>", runtime = "<agl-runtime version>" }`
- `load(name)`, `import(name)`
- `clone(value)` (deep copy of tables), `stringify(...)` (one pretty-Debug
  string per argument, not JSON), and `dbg(...)` (debug logging via tracing)
- `sleep(ms[, callback])` (no callback blocks thread; with callback schedules
  async callback after delay)
- `await(value_or_promise_or_thread_or_function)`

Standard globals explicitly copied into the environment:

`print`, `pairs`, `ipairs`, `next`, `assert`, `error`, `pcall`, `xpcall`,
`tonumber`, `tostring`, `type`, `typeof`, `getmetatable`, `setmetatable`,
`rawget`, `rawset`, `table`, `string`, `number`, `math`, `coroutine`.

Common globals that are not present:

- `os`, `io`, `debug`, `utf8`, `bit32`, `buffer`
- `require`, `package`, `dofile`, `loadfile`, `loadstring`
- `collectgarbage`, `select`, `unpack`, `_G`, `getfenv`, `setfenv`

Use `system.local_time()` / `system.utc_time()` instead of `os.time`,
`system.env()` instead of `os.getenv`, `fs.*` instead of `io.*`, and
`import`/`load` instead of `require`. Do not assume stock Lua library modules
that are not listed above exist.

## Scope-gated API tables

If a module scope disallows an API, its global table is absent (calling it
gives `attempt to index nil`), not a polite permission error. If the launcher
binary was built without a feature, that table is also absent. `torrent`
additionally requires user config `runtime.torrent.enable = true`, which
defaults to false.

- `str`
  - Functions exported (verify docs/source before calling): `to_bytes`,
    `from_bytes`, `encode`, `decode`, `lowercase`, `uppercase`, `trim`
  - Doc: `01_string_api.md`

- `path`
  - Functions exported (verify docs/source before calling): `temp_dir`,
    `module_dir`, `persist_dir`, `normalize`, `join`, `parts`, `parent`,
    `file_name`, `exists`, `permissions`
  - Doc: `02_path_api.md`

- `task`
  - Functions exported (verify docs/source before calling): `create`, `sleep`,
    `any`
  - Doc: `03_task_api.md`

- `system`
  - Functions exported (verify docs/source before calling): `local_time`,
    `utc_time`, `env`, `find`
  - Doc: `04_system_api.md`

- `fs`
  - Functions exported (verify docs/source before calling): `exists`,
    `metadata`, `copy`, `move`, `remove`, `symlink`, `open`, `seek`,
    `seek_rel`, `truncate`, `read`, `write`, `flush`, `close`, `create_file`,
    `read_file`, `write_file`, `remove_file`, `create_dir`, `read_dir`,
    `remove_dir`
  - Doc: `05_filesystem_api.md`

- `http`
  - Functions exported (verify docs/source before calling): `fetch`, `open`,
    `read`, `close`
  - Doc: `06_http_api.md`

- `downloader`
  - Functions exported (verify docs/source before calling): `create`,
    `download`, `progress`, `wait`, `abort`, `close`
  - Doc: `07_downloader_api.md`

- `archive`
  - Functions exported (verify docs/source before calling): `open`, `entries`,
    `extract`, `close`
  - Doc: `08_archive_api.md`

- `hash`
  - Functions exported (verify docs/source before calling): `digitize`,
    `digitize_file`, `hasher`, `write`, `finalize`, `hmac`, `hkdf`
  - Doc: `09_hash_api.md`

- `crypto`
  - Functions exported (verify docs/source before calling): `encrypt`,
    `decrypt`, `private_key`, `public_key`, `shared_secret`, `sign`, `verify`
  - Doc: `10_crypto_api.md`

- `compression`
  - Functions exported (verify docs/source before calling): `compress`,
    `decompress`, `compressor`, `decompressor`, `read`, `write`, `finish`,
    `close`
  - Doc: `11_compression_api.md`

- `sqlite`
  - Functions exported (verify docs/source before calling): `open`, `exec`,
    `batch`, `query`, `query_row`, `close`
  - Doc: `12_sqlite_api.md`

- `protobuf`
  - Functions exported (verify docs/source before calling): `create`,
    `messages`, `encode`, `decode`
  - Doc: `13_protobuf_api.md`

- `torrent`
  - Functions exported (verify docs/source before calling): `create`, `add`,
    `list`, `info`, `pause`, `resume`
  - Doc: `14_torrent_api.md`

- `portal`
  - Functions exported (verify docs/source before calling): `toast`, `notify`,
    `dialog`, `open_file`, `open_directory`, `save_file` (+ deprecated
    `open_folder`)
  - Doc: `15_portal_api.md`

- `secrets`
  - Functions exported (verify docs/source before calling): `permissions`,
    `list`, `read`, `write`, `remove`
  - Doc: `16_secrets_api.md`

- `process`
  - Functions exported (verify docs/source before calling): `exec`, `open`,
    `stdin`, `stdout`, `stderr`, `wait`, `kill`, `finished`
  - Doc: `17_process_api.md`

Doc columns are relative to `crates/agl-runtime/docs/`.

### Frequently used signatures and formats

- Encoding first: `str.encode("hex", bytes)`, `str.decode("json", text)`,
  `str.decode("toml", str.from_bytes(data))`, `str.from_bytes(bytes)`,
  `str.to_bytes(text)`. `str.encode("base32/nix", bytes)` produces the Nix
  base32 alphabet used by AGL hashes.
- `path.exists(path)` checks host disk without scope permission checks;
  `path.permissions(path)` returns `{ read = bool, write = bool }` for the
  module.
- Relative paths passed to `fs`, `archive`, `sqlite.open`, or
  `hash.digitize_file` resolve against `path.module_dir()`, not the repo
  folder or `sandbox.data_dir`. Build explicit paths with `path.join`.
- `fs.read_file`, `write_file`, `remove_file`, `create_dir`, `read_dir`,
  `remove_dir`, `copy`, `move`, `remove`, `symlink` return Promises. The
  file-handle APIs (`open`, `read`, `write`, `flush`, `close`) are
  synchronous. `fs.copy` and `fs.move` error if target exists.
  `fs.create_file` truncates an existing file. Writes via handles are buffered
  until `flush`/`close`.
- `http.fetch(url, opts?)` -> Promise of `{ status, is_ok, headers, body }`
  where `body` is `Bytes`. `http.open` and `http.read` also return
  Promises (`http.read(handle)` resolves to `Bytes` chunk or `nil` at EOF).
  `http.close(handle)` is synchronous and removes the handle.
- `downloader.download(handle, opts)` returns a task handle (not a Promise).
  Use `downloader.progress(task)` and `downloader.wait(task)` (blocking,
  consumes handle, returns byte total). Always call `wait` or `abort` to clean
  up tasks.
- `archive.open(path[, format])` -> handle; `archive.entries(handle)` and
  `archive.extract(handle, target[, progress])` are synchronous. `extract`
  progress callback gets positional `(current, total, diff)` numbers and
  `extract` returns a boolean (`finished`). If the callback raises, `extract`
  stops calling it and raises that error after `worker.join()` finishes:
  it stops callback delivery but does NOT cancel in-flight extraction.
- `hash.digitize_file("blake3", path)` returns a Promise of raw `Bytes`.
  Encode with `str.encode("hex", digest)` or `"base32"` as needed. For
  incremental hashing use `hash.hasher` + `hash.write(h, data)` +
  `hash.finalize(h)`.
- `compression.compress` / `decompress` return Promises. Algorithm string
  supports level suffix like `"zstd:7"` or `"gzip:best"`; names include `lz4`,
  `bzip2`/`bz2`, `deflate`, `gzip`/`gz`, `zlib`, `zstd`.
- `sqlite.open(path)` and `sqlite.close(handle)` are synchronous (`close` runs
  `PRAGMA optimize` and cache flush inline and returns `nil`, so never call
  `sqlite.close(h):await()`). `exec`, `batch`, `query`, and `query_row` return
  Promises. Pass parameters as an array (`{ value1, value2 }`) with SQL
  placeholders `?1`, `?2`; `batch` takes no params.
- `process.exec(binary[, args[, env]])` returns a Promise of
  `{ status, is_ok, stdout: Bytes, stderr: Bytes }`. `process.open` returns a
  handle; `process.wait(handle)` is blocking and consumes the handle. Process
  CWD is `path.module_dir()`.

### `Bytes` userdata

The byte buffer inside `Bytes` is immutable and produced by runtime APIs
(cannot construct directly; Lua strings and byte arrays convert implicitly),
but its read cursor `pos` is mutable through read/seek methods. Fields: `len`,
`pos`, `is_empty`, plus 1-based `bytes[i]` indexing and `#bytes`.

Methods `:as_table()` and `:as_string()` convert the whole buffer. `:read`
and `:read_exact` mutate cursor `pos` and return Lua sequence tables of byte
numbers (not `Bytes` or string). Signature is `:read([position[, length]])`:
`:read()` returns a chunk (`nil` at EOF); `:read(pos)` seeks (0-based, or
negative from end) and returns a chunk; exact length needs `:read(nil, len)`
or `:read(pos, len)`, which raises `UnexpectedEof` if fewer than `len` bytes
remain, just like `:read_exact(len)`. `:seek` / `:seek_rel` return new cursor
position using 0-based byte offsets, unlike 1-based `bytes[i]` indexing.

## Sandboxed module directory summary

- `path.module_dir()` is per module content hash and writable by that module.
- `path.persist_dir(key)` is persistent across module updates and does not
  create the directory automatically (`fs.create_dir` uses recursive directory
  creation when awaited). The shared `persistent_dir` root is
  readable/writable by modules generally, so namespace keys with your
  game/package name to avoid collisions and do not store high-value secrets
  there without protection.
- `path.temp_dir()` is shared and may be cleaned. Do not keep unique game
  files only there.
- Relative `fs` paths resolve to `module_dir`. Always pass absolute paths for
  game downloads, archives, and external binaries so you know which sandbox
  check applies.

## Runtime documentation drift

- Hash docs (`docs/09_hash_api.md`) mention `hash.builder` (real:
   `hash.hasher`) and call `hash.close` (no such export). Its example also
   uses nonexistent `net.open`/`net.read`/`net.close` globals (use `http` or
   `downloader`), and its table lists `sha2-512` and `sha3-512` with 256 bits
   instead of 512. `xxh32` and `xxh64` still work as accepted aliases
   alongside `xxh-32` and `xxh-64`; see
   `agl-core/src/hashes/algorithm.rs::from_str`.

- Compression algorithm name is `bzip2` (alias `bz2`), not `bzip` as written
   in one table.

- Torrent docs list `torrent.delete`, which is not exported. Exports are
   `create`, `add`, `list`, `info`, `pause`, `resume`. Launcher config also
   defaults `runtime.torrent.enable` to `false`, so `torrent` global is absent
   unless enabled by the user.

- `portal.open_folder` is a deprecated alias of `portal.open_directory`.

- Runtime `crates/agl-runtime/docs/README.md` API table omits
   `compression`, and some older summaries omit `crypto`. Check
   `crates/agl-runtime/src/api/mod.rs:create_env` for the complete list of
   injected globals, which includes both `crypto` and `compression`.
