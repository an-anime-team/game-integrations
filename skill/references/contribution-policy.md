# Contribution policy and maintainer commitments

These rules apply to new integrations and reusable packages. For the
submission procedure, branch targets, and maintainer contact details, see
[publishing.md](publishing.md).

## Manifest maintainer name and real contact

Every `manifest.json` must have a non-empty top-level `maintainers` array.
Each entry names a real maintainer and gives a direct contact: an email
address, Discord handle, GitHub username/profile, Telegram handle, or
similar. An issue tracker URL alone is not a valid maintainer contact;
keep it only as an extra README support link.

- Ask the developer for their name and preferred contact early. Never invent a
  person's name, email, or Discord handle, and never claim the AI itself
  maintains the package.
- Format is a `LocalizableString`: `"Jane Doe <jane@example.org>"` or
  `{ "en": "...", "ru": "..." }`. Include `en` if using a language map so
  English fallback works.
- Do not list `KRypt0n_` as maintainer merely to satisfy the field. Add him
  only if he actually co-maintains the game.

## Long-term maintenance and official submission

Before submitting an integration or privileged package to the official
`an-anime-team/game-integrations` repository:

- The person submitting or maintaining the work must list themselves in
  `manifest.maintainers` with their contact details.
- Ask the human developer explicitly whether they will maintain the
  integration for a long time. They must confirm this themselves. An AI
  cannot make that commitment on their behalf. If they only want a
  one-time drop, explain that official submission will not meet policy
  and suggest a separate/community repository.
- Contact `KRypt0n_` before submission as described in
  [publishing.md](publishing.md), and be ready to cooperate with team and
  community review and respond when the game updates or breaks.

## Follow existing patterns, FOSS only, license headers and attribution

Only free and open source contributions are accepted. Prefer
`GPL-3.0-or-later` (repository default) or `MIT` and keep the license
text/SPDX comment at the top of new `.luau` source files. State the license in
package/game `README.md` too. Credit borrowed code snippets and upstream
projects with source URLs, and credit artwork/screenshots.

Use maintained integrations as patterns rather than inventing structure. Copy
the shape, then add a license header and current API details. Avoid copying
legacy `hi3` and `wuwa` wholesale; they use obsolete fields and missing
dependencies. `games/blank` is a learning skeleton, but its settings example
returns `nil` or a non-array group and its `integration.luau` currently lacks
a license header. Fix those if using it as a starting point.

Policy limits from `README.md`:

- Never pirate game files. Download from official sources/APIs and respect
  paid licenses/account requirements. Use `game.agreement` for required
  purchase warnings or terms.
- Never ship cheats or unfair online-game modifications. Online-affecting
  patches carry anti-cheat, ToS, and review risk; raise them with the
  maintainer before building them.

## Related technical policies

- Extract reusable logic into packages and preserve package API
  compatibility: [package-format.md](package-format.md).
- Isolate and justify privileged code: [security.md](security.md).
- Localize UI strings and follow translation limits:
  [localization.md](localization.md).
- Disclose generative AI use and include attribution in the game or
  package README: [writing-style.md](writing-style.md).
