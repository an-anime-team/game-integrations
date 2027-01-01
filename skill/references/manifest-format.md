# Game manifests, registry, and repository layout

Paths below are relative to `<integrations-root>` (`game-integrations`) unless
they start with `crates/`, which are relative to `<launcher-root>`.

## Repository layout

```text
game-integrations/
├── games/
│   ├── registry.json
│   └── <kebab-slug>/
│       ├── manifest.json
│       ├── package.json
│       ├── integration.luau
│       ├── locales.toml
│       ├── README.md
│       └── icon/poster/background/slide images
├── packages/
│   └── <kebab-name>/
│       ├── README.md
│       └── v0/                  # major compatibility folder
│           ├── package.json     # optional for single-module packages
│           ├── <module>.luau
│           └── locales.toml
├── scopes.json
├── SCOPES.md
└── .luaurc
```

## Game manifest (`manifest.json`)

Schema verified by `crates/agl-games/src/manifest/game.rs`, `game_info.rs`,
and `package_info.rs`:

> Verify this sample against current upstream documentation and source.

```json
{
    "format": 1,
    "game": {
        "name": "example_game",
        "title": {
            "en": "Example Game",
            "ru": "Пример игры"
        },
        "description": {
            "en": "Short factual description of the game.",
            "ru": "Краткое описание игры."
        },
        "developer": "Game Developer",
        "publisher": "Game Publisher",
        "images": {
            "icon": "https://example.org/icon.png",
            "poster": "https://example.org/poster.jpg",
            "background": "https://example.org/background.jpg",
            "slides": [
                "https://example.org/slide1.jpg"
            ]
        },
        "tags": [
            "free-to-play"
        ],
        "agreement": {
            "en": "Optional terms, warnings, or requirements.",
            "ru": "Необязательные условия и предупреждения."
        }
    },
    "package": {
        "url": "https://example.org/package.json",
        "output": "integration"
    },
    "maintainers": [
        {
            "en": "Jane Doe <jane@example.org>",
            "ru": "Джейн Доу <jane@example.org>"
        }
    ]
}
```

Field notes:

- `format` is conventionally `1`; always write it even though the current Rust
  parser does not validate it.
- `game.name` is optional. When present it deduplicates mirror manifests and
  affects the launcher's local lock/sandbox directory name. `get_name` uses a
  seahash hex prefix plus a sanitized ASCII name (non-alphanumeric chars
  become `_`); omitting it derives the name from the manifest URL hash. Do not
  rename `game.name` casually for an already published game.
- Required `game` fields: `title`, `description`, `developer`, `publisher`,
  and `images`. `images` requires `icon`, `poster`, `background`, and `slides`
  (`slides` may be `[]`).
- Artwork files must match the `game.images` URLs. Verify that URL and file
  extensions match the actual files on disk.
- Metadata strings are `LocalizableString`: string or `{ lang: string }`.
  Language keys must parse as `unic_langid::LanguageIdentifier` (`en`, `ru`,
  `zh-cn`, `pt-br` work). Always include `en` in a language map.
- Standard tags: `free-to-play`, `cooperative`, `social-features`,
  `controller-support`, `gambling`, `in-game-purchases`, `graphic-violence`,
  `adult-content`. Use canonical names; aliases are accepted but custom tags
  show up verbatim in the UI.
- `agreement` is shown in a modal before adding the game. It is inserted into
  GTK/Pango markup (`set_use_markup(true)`), so raw `<` and `&` must be
  escaped as `&lt;` and `&amp;` or valid markup. Mention paid-game purchase
  rules or preconditions here when needed.
- `package.output` must name an output in the root `package.json` (not an
  output of a nested dependency package). The output URL must end in `.lua` or
  `.luau` or the runtime will treat it as a plain file rather than a module.
- `maintainers` is optional to the Rust parser (defaults to `[]`), which is
  why policy must enforce it. Keep a non-empty array with real name + direct
  contact (email, Discord handle, or personal handle). An issue tracker URL
  alone is not a valid maintainer contact; put issue links in README support
  info alongside the maintainer's direct contact. Entries that fail
  `LocalizableString` parsing are silently dropped by the current parser, so
  malformed maps can vanish. Keep `maintainers` simple.

For local-testing manifests, use `http://127.0.0.1:8080/games/<slug>/...` URLs
for manifest-linked images and `package.url`, and title
`Example Game [local]`. For third-party hosting, use stable HTTPS URLs on your
host instead.

## Games registry (`games/registry.json`)

> Verify this sample against current upstream documentation and source.

```json
{
    "format": 1,
    "games": [
        {
            "url": "http://127.0.0.1:8080/games/example-game/manifest.json",
            "featured": false
        }
    ]
}
```

`games` and each entry's `url` are required; `featured` defaults to `false`.
Add new games under test on `local-testing` with `featured: false` unless the
maintainer asks to feature them. `games/blank` is intentionally omitted from
the current registry.

For branch-specific URLs and submission rules, see
[publishing.md](publishing.md). Package schemas and resource resolution
are in [package-format.md](package-format.md).
