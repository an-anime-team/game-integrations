# Async tasks, pipeline I/O, and progress

Use this reference with the callback contracts in
[game-api.md](game-api.md) and the runtime API signatures in
[runtime-api.md](runtime-api.md).

## Async I/O inside pipeline actions

Use Promise-returning API methods with `:await()` inside `perform`. For
parallel HTTP requests or downloads, start them first and then await results:

> Verify this sample against current upstream documentation and source.

```luau
perform = function(updater)
    updater({ current = 0, total = 2 })

    local first_promise = http.fetch("https://example.org/api/a")
    local second_promise = http.fetch("https://example.org/api/b")

    local first = first_promise:await()
    local second = second_promise:await()

    if not first.is_ok or not second.is_ok then
        error("failed to fetch version manifests")
    end

    updater({ current = 2, total = 2 })
end
```

`archive.extract(handle, target, callback)` is synchronous and its callback
receives three positional numbers `(current, total, diff)`, not a
`ProgressReport` table. Wrap `updater` in a function and close the archive
handle even if the callback raises (for example on Stop cancellation, where
`updater` raises an interrupt error). For downloads set `on_update` in
`downloader.download` options or poll `downloader.progress(task)`;
`downloader.wait(task)` takes no progress callback.

> Verify this sample against current upstream documentation and source.

```luau
perform = function(updater)
    local handle = archive.open(archive_path)
    local ok, finished = pcall(function()
        return archive.extract(handle, target_dir,
            function(current, total, _diff)
            updater({ current = current, total = total })
        end)
    end)
    archive.close(handle)

    if not ok then
        error(finished) -- rethrow callback/interrupt/extraction error
    end
    if not finished then
        error("archive extraction did not finish")
    end
end
```

## Tasks and Promises: write async where it matters

Docs: `crates/agl-runtime/docs/03_task_api.md`. Implementation:
`crates/agl-runtime/src/api/task_api.rs`.

`Promise` methods use colon syntax so `self` is passed:

- `promise:poll()` -> `status, value` (`true` finished, `false` pending, `nil`
  aborted). Polling or awaiting an already consumed promise raises
  `"task already finished"`. Field `promise.finished` is only `true` after the
  result has been taken by a poll/await, not merely when a background thread
  finishes, so do not spin on `while not promise.finished` alone.
  `promise:await()` waits and returns the result; `promise:abort()` aborts it.
  Field `background` says whether it runs on Rust background threads.
- `promise:await()` -> final result (blocks until complete and raises if the
  underlying task errored, depending on API implementation).
- `promise:abort()`
- Fields `promise.finished` and `promise.background`.

Global `await(p)` handles Promise, function, coroutine, or plain values:
`await(http.fetch(url))` and `http.fetch(url):await()` both work. Caveat: when
passed a function, `await(fn)` merely calls `fn()` once and returns whatever
`fn()` returned without awaiting a Promise result. Pass the Promise value
directly, or use `:await()`. Prefer `:await()` for known Promises.

### Background vs foreground promises

Background Promises are returned by Rust API functions (`http.fetch`,
`fs.read_file`, `fs.write_file`, `hash.digitize_file`, `sqlite.query`,
`compression.compress`, `process.exec`, etc.). Their I/O runs on Rust worker
threads. Starting two calls before awaiting them overlaps their work:

> Verify this sample against current upstream documentation and source.

```luau
local a = hash.digitize_file("blake3", first_path)
local b = hash.digitize_file("blake3", second_path)

local hash_a = a:await()
local hash_b = b:await()
```

Foreground promises are created from Lua code with `task.create(...)`:

- Passing a plain non-function value creates an immediately finished promise.
- Passing a coroutine resumes it on each `poll` until completion.
- Passing a function to `task.create` calls it on each `poll` on the Lua
  engine. Return exactly two values `(false, value)` to stay pending,
  `(true, result)` to finish, or `(nil, reason)` to abort. Returning 0 or 1
  values, or a non-`false` first value, finishes the promise immediately
  (`task_api.rs` matches `values.len()` and first boolean).

A `task.create` function does not run by itself on a background thread and
must be polled or awaited (`promise:await()` polls it). Wrapping a long pure
Lua loop in one step with `sleep` inside still blocks the Lua engine. Use
`task.create` for incremental state machines or polling runtime tasks, not as
fake multithreading.

`task.sleep(ms[, callback])` returns a Promise (unlike global `sleep`). Use
`task.any(p1, p2, ...)` to race tasks or add timeouts; for example a timeout
that resolves to a default value. Do not forget that timed-out background
Promises may still be running unless aborted.

### When to be async and when plain Luau is better

Use Promise APIs with `:await()` for:

- Reading/writing/deleting/copying files and directories (`fs.*`)
- Fetching JSON/API metadata or streaming HTTP bodies (`http.fetch`,
  `http.open` + awaited `http.read`, `downloader` tasks)
- File hashing (`hash.digitize_file`) and compression (`compression.*`)
- SQLite queries (`sqlite.*`) and external helper commands in privileged
  sub-packages (`process.exec`)

Plain synchronous code is fine and clearer for:

- `get_editions` and pure `settings.get_layout` assembly
- Checking `fs.exists` and small `fs.metadata` calls
- Building launch info tables (`get_launch_info`) and wrapping launch env/args
- Pure string/table transformations

Pipeline callbacks run on a Rust blocking worker thread, so `:await()` inside
them does not freeze GTK UI. Synchronous `archive.extract` runs there too; use
its `(current, total, diff)` callback wrapped to call
`updater({ current = current, total = total })`, and pass `on_update` to
`downloader.download` (not `downloader.wait`) for download progress.
