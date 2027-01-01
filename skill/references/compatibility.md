# Runtime compatibility and fallbacks

Use these checks for new runtime and Games API capabilities. Runtime globals
are listed in [runtime-api.md](runtime-api.md); fallback execution tests are
covered in [testing.md](testing.md).

## Launcher update window

Integration packages sync immediately from remote repositories, while users
may keep an older launcher binary for weeks or months. Never assume every user
already runs the latest runtime.

### Checking when a feature landed

Run inside `<launcher-root>` and use committer date (`%cI` / `%ci`), not just
author date on cherry-picked commits:

> Verify this sample against current upstream documentation and source.

```sh
date -I
# Find commits adding a specific global, method, or token.
git log -S '"import"' --format='%cI %h %s' -- crates/agl-runtime/src
git log -S 'secret_text' --format='%cI %h %s' -- crates/agl-games/src

# Whole API module introduction date (last line is first commit adding file).
git log --diff-filter=A --format='%cI %h %s' -- \
    crates/agl-runtime/src/api/crypto_api.rs

# When a function appeared inside an existing module's create_env table.
git log -S '"open_directory"' --format='%cI %h %s' -- \
    crates/agl-runtime/src/api/portal_api.rs
```

Compute the cutoff as 3 calendar months before today (`date -d '3 months ago'`
on GNU date, or Python `dateutil.relativedelta` if installed). If the commit
is within that window, first appeared on a release branch later than its
author date, or you cannot prove users all have it, ship a fallback. Even for
APIs slightly older than 3 months, feature-detect optional calls if failure
would break installs.

### Fallback patterns

Global function polyfill (local binding avoids global-write lint warnings):

> Verify this sample against current upstream documentation and source.

```luau
local import: (string) -> any = import or function(name: string): any
    local function unpack_value(value: any): any
        if type(value) ~= "table" then
            return value
        end
        if value.format == "package" and type(value.value) == "table" then
            local outputs = {}
            for key, child in pairs(value.value) do
                outputs[key] = unpack_value(child)
            end
            return outputs
        end
        if type(value.format) == "string" then
            return value.value
        end
        return value
    end

    local root_name, subpath = string.match(name, "^([^/]+)/?(.*)$")
    local resource = load(root_name)
    if not resource then
        return nil
    end

    local value = unpack_value(resource)
    for part in string.gmatch(subpath or "", "[^/]+") do
        if type(value) ~= "table" then
            return nil
        end
        value = unpack_value(value[part])
    end
    return value
end
```

This fallback improves on the old one-level snippet: missing top-level input
names return `nil` instead of indexing nil, it unpacks nested package tables
recursively, and it walks `pkg/output` subpaths when the target values are
already unpacked tables. It still has one pre-`import` limitation: while
`load_packages` is executing module top-level code, nested package output
tables can hold engine string resource keys that `load(name)` cannot fetch by
key. Therefore call package imports lazily inside functions/callbacks when on
a pre-`import` runtime (and keep top-level code free of package-subpath
assumptions). See `runtime.rs` (`package_value` post-load patching) for why.

API table or method guard:

> Verify this sample against current upstream documentation and source.

```luau
local function open_user_folder(default_path: string): string?
    if portal and portal.open_directory then
        return portal.open_directory({}):await()
    end

    return nil -- caller falls back to default_path or instructions
end
```

Settings/API version guard using factory `runtime.version` (which is
`agl-games` version). Default to the older compatible format when nil:

> Verify this sample against current upstream documentation and source.

```luau
return function(runtime)
    local api_version = (runtime and runtime.version) or "0.1.0"
    local secret_format = "text"
    if api_version ~= "0.1.0" then
        secret_format = "secret_text"
    end

    return {
        game = {
            get_launch_info = function() return nil end,
            get_actions_pipeline = function() return nil end
        },
        settings = {
            get_layout = function()
                return {
                    {
                        entries = {
                            {
                                name = "token",
                                title = { en = "Token", ru = "Токен" },
                                entry = {
                                    format = secret_format,
                                    value = ""
                                }
                            }
                        }
                    }
                }
            end,
            get_property = function() return nil end,
            set_property = function() end
        }
    }
end
```

Runtime version guard (`versions.runtime` is `agl-runtime` version): use when
behavior of a runtime module changed without changing API table shape. Prefer
feature detection (`if api.fn then`) over parsing version strings unless
semantics differ under the same name.

Testing fallbacks:

- Put fallback branches in pure local helpers so tests can call both branches.
- Test fallbacks with dependency injection: pass a loader/import function
  parameter (`import_fn`) or module handle into helpers and supply a
  mock/fallback implementation in tests. That avoids mutating globals and
  works cleanly with `anirun module run` and `luau-analyze`.
