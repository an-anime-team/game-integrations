# Localization, i18n, and translation policy

All user-facing integration strings must be localizable. Use the standard
`i18n` package and shared strings where appropriate. Package input and
resource syntax is covered in [package-format.md](package-format.md).

## `LocalizableString` rules

- Lua values accepted by `LocalizableString::from_lua` are a string or a table
  of `{ [lang_code] = string }`. Invalid language keys throw a Lua error.
- Selection order: exact language+region -> base language -> another region of
  same language -> English (`en` / `en-*`) -> literal string
  `"<no translation available>"`.
- Always include English fallback and never return `{ ru = "..." }` alone.

## String representations

Two string representations reach launcher UI:

1. `LocalizableString` in `manifest.json` and Luau callback tables: either a
   plain string or `{ en = "...", ru = "..." }`.
2. TOML locale files for the `i18n` package: one `[key]` table per message,
   with language keys mapping to strings and `{name}` placeholders.

### Current `i18n` package usage

Package input in game `package.json` (URL base shown for `local-testing`):

> Verify this sample against current upstream documentation and source.

```json
{
    "format": 1,
    "inputs": {
        "i18n": "http://127.0.0.1:8080/packages/i18n/v0/package.json",
        "locales-src": "locales.toml"
    },
    "outputs": {
        "integration": "integration.luau"
    }
}
```

`packages/i18n/v0/i18n.luau` has header `i18n v2.0.0`. Its package output is
named `i18n`, and that module returns a factory. Lazy-load it once, then call
the returned function with a key and optional interpolation table. Pass
decoded locale tables to the factory, not caller-owned file paths (see note
below):

> Verify this sample against current upstream documentation and source.

```luau
local __i18n = nil

local function i18n(key: string, options: { [string]: string }?):
    { [string]: string } | string
    if not __i18n then
        local locale_path = import("locales-src")
        local raw = fs.read_file(locale_path):await()
        local locales = str.decode("toml", str.from_bytes(raw))
        __i18n = import("i18n").i18n(locales)
    end

    return (__i18n)(key, options)
end
```

`import("i18n").i18n()` also works without custom locales: it loads its
built-in groups (`interface`, `progress`, `game`, `components`) from its own
package inputs. Reuse those generic keys where suitable. Look in
`packages/i18n/v0/locales/*.toml` before creating a key. Pass decoded TOML
tables as custom locales (as the example does), not caller file path strings:
`i18n.luau` calls `fs.read_file(input)` from its own module environment, which
only has read permission for `i18n`'s own package file inputs and shared
module dirs, so reading a game's `locales.toml` path from inside `i18n` fails
with `no path read permissions`.

TOML locale format:

> Verify this sample against current upstream documentation and source.

```toml
[download_game]
en = "Download game"
ru = "Скачать игру"

[download_progress]
en = "Downloaded {current} of {total} MB"
ru = "Скачано {current} из {total} МБ"
```

Calling `i18n("download_progress", { current = "10", total = "50" })` returns
a table of language -> interpolated string. Call it with `options` values
converted to strings if passing numbers. If key is missing it returns the key
string itself.

Progress callback closure:

> Verify this sample against current upstream documentation and source.

```luau
updater({
    current = downloaded_mb,
    total = total_mb,
    format = function()
        return i18n("download_progress", {
            current = tostring(downloaded_mb),
            total = tostring(total_mb)
        })
    end
})
```

## Translation rules for AI agents

Policy combines repository `README.md` (use localizable strings, accept
community translations, standard `i18n` package) and maintainer rules for AI:

- You may write AI translations ("vibe translations") only in English (`en`)
  and Russian (`ru`), because these are the two languages the maintainer can
  verify.
- Do not generate translations for any other language on your own, even if you
  are confident or existing files already have `ja`, `zh`, `es`, or `it`.
- For other languages, stop and ask the human developer to arrange or approve
  them manually. The human developer who approves them is responsible for
  their quality. Do not mark them as verified yourself.
- Never remove existing community translations from other languages just
  because you edited the file. Leave them intact and mention missing/reviewed
  languages in your summary.
- Put `en` alongside `ru` so language fallback to English never produces
  `<no translation available>`.
- `packages/i18n/README.md` explicitly asks not to use machine translations in
  that shared package. Put AI en/ru strings in your own integration/package
  `locales.toml` unless the maintainer approves otherwise. Never silently PR
  AI strings into the shared catalog.

## Current i18n documentation drift

- `packages/i18n` module header says `i18n v2.0.0` (inside `v0/` major
    folder). Preferred usage is `import("i18n").i18n(locales_table)` passing
    an already decoded TOML table, which returns lookup `i18n(key, options?)`.
    Do not pass a caller-owned locale file path string to `i18n(...)`:
    `i18n.luau` calls `fs.read_file` in its own module scope, which has no
    read permission for the caller package's files
    (`no path read permissions`). Upstream `packages/i18n/README.md`
    custom-locale path examples hit that scope issue, and built-in examples
    using `load("i18n").value.i18n.value()` are valid but verbose.
