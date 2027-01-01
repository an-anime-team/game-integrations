# Publishing, branches, and official upstreaming

Read [contribution-policy.md](contribution-policy.md) before preparing an
official submission. Execute the checks in [testing.md](testing.md) before
requesting review. Only commit, push, or open a PR when the user asks.

## Branch and URL workflow

Branch rules for integrations:

- `local-testing` is for development and new integration submissions. Put new
  integrations there, never directly on `master`.
- On `local-testing`, repository URLs point at `http://127.0.0.1:8080/...` and
  store titles commonly end in ` [local]`.
- `master` is the published branch. Published URLs point at the raw GitHub
  host (`raw.githubusercontent.com`), path
  `an-anime-team/game-integrations/refs/heads/master/...`.
- `local-testing` is not updated on every `master` commit. For local testing,
  merge current `master` into your local branch without pushing unwanted
  changes, or cherry-pick only your integration onto a fresh branch from
  `origin/local-testing`.
- Promotion from `local-testing` to `master` is coordinated with maintainers
  after review. Do not merge a branch full of `127.0.0.1` URLs into `master`.

Only push to `local-testing` when the user explicitly asks for it. Never push
new integration work directly to `master` or directly to official branches
without maintainer approval.

## Official upstreaming workflow

### 1. Pre-check policy before writing much code

Confirm all of these with the human developer:

- FOSS license (MIT or GPL-3.0-or-later preferred) and no proprietary
  integration code. No game piracy, no cracks/DRM bypass of ownership, no
  cheats or unfair online modifications.
- They will be listed in `maintainers` with a real name and reachable contact
  (email or handle). Ask explicitly; never invent contact info.
- They explicitly commit to maintaining the integration for a long time and
  responding to breakage and review. One-time contributions without ongoing
  maintenance belong in a separate repository or community integration repo.
- They will provide a support/contact channel for users and reviewers (Discord
  handle preferred, GitHub username or personal handle also useful). An issue
  tracker URL alone does not count as a maintainer contact.

Official repo `README.md` criteria also require attribution for borrowed code,
active cooperation with team/community review, localizable UI strings, and
splitting extended-privilege code into minimal sub-packages.

### 2. Contact `KRypt0n_` before upstream submission

- Preferred: contact `KRypt0n_` on Discord inside official server
  <https://discord.gg/ck37X6UWBp>.
- Fallback: GitHub <https://github.com/krypt0nn> (`@krypt0nn`), for example an
  issue on `an-anime-team/game-integrations` referencing the planned support.

The human developer should send the contact message (agent can draft it for
them). Do not impersonate the maintainer or send messages on user's behalf
unless user explicitly asks and the tool is authorized.

Have the developer cover these points in their own words when contacting him:
game name and slug, branch or test link, license, platforms/editions and
official download source, their direct maintainer contact, their own explicit
long-term maintenance commitment, support channel, any scope/permission
requests with justification, and accurate generative AI usage (plus
confirmation it is disclosed in README). Do not send a generic boilerplate
dump.

### 3. Branch and PR target

- Work on a branch based on `local-testing`. New integrations belong to the
  `local-testing` branch line, never `master`: push a feature branch based on
  `local-testing` to your fork and open a PR targeting `local-testing` (push
  directly to official `local-testing` only if maintainer explicitly allows
  it). Never push or open new-integration PRs to `master`.
- Never open a new-integration PR targeting `master` without explicit
  instruction from `KRypt0n_`.
- Only commit/push/open PR when user asks for it. Keep commits focused
  (repository history uses Conventional Commits like `feat(games/slug): ...`,
  `feat(packages/name): ...`, `chore: update scopes`).
- If you add a new package dependency, point local-testing package inputs to
  local `http://127.0.0.1:8080/packages/...` URLs consistent with branch
  state, or absolute master URLs if intentionally testing a published
  dependency.
- Add the manifest URL to `games/registry.json` on your `local-testing` branch
  so it appears in the local store. Mention in PR how you tested it (anirun,
  luau-analyze, real launcher flows tested, platforms/editions tested).

### 4. Promotion to `master` later

Promotion to published `master` happens only after review and maintainer
coordination. Because `local-testing` rewrites URLs to `127.0.0.1:8080` and
adds `[local]` to titles, never blindly merge `local-testing` into `master`.

Remove `[local]` title suffixes, re-run
`check_game.py --branch master --strict`, and grep the game and touched
package folders for leftover `127.0.0.1` or `localhost` strings before
maintainer promotion to master.

### Upstream readiness checklist

- [ ] Manifest `maintainers` non-empty, real name + email/contact, contributor
  listed themselves, and long-term maintenance explicitly confirmed.
- [ ] `KRypt0n_` contacted before official submission (Discord preferred,
  GitHub fallback) and feedback addressed.
- [ ] New integration is on `local-testing` work/PR target, not directly
  `master`; no commits/pushes made without user request.
- [ ] License header on every new `.luau` file; license stated in README;
  source code samples and artwork credited with URLs.
- [ ] `README.md` states generative AI use explicitly (see
  [writing-style.md](writing-style.md)), support contact, requirements, and
  scope reason if any.
- [ ] No game piracy, no cheats/unfair online modifications; paid-game or ToS
  requirements shown in `game.agreement` where needed.
- [ ] UI strings are localizable, use `i18n` and shared strings where
  sensible, and AI translations are only `en` and `ru`; other languages have
  manual developer approval.
- [ ] Generic reusable logic is in a package; privileged logic is isolated in
  a minimal package with strict input/path/binary verification.
- [ ] Any needed `scopes.json` hashes match current file bytes and have
  accurate explanations and valid links in `SCOPES.md`.
- [ ] Package changes respect `v0`/`v1` major folders, try backward-compatible
  design, and tested existing consumers of changed packages.
- [ ] Fallbacks exist for runtime APIs newer than 3 months and were tested.
- [ ] Long operations prefer Promise APIs with `:await()` where appropriate,
  while exported Games API callbacks still return concrete tables/nil.
- [ ] `check_game.py` (strict for new submissions), `luau-analyze`, and anirun
  tests pass; real launcher smoke test done on localhost.
