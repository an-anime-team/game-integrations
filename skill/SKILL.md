---
name: agl-game-integration
description: >-
  Author, review, test, and upstream game integrations and reusable Luau
  packages for Anime Games Launcher in game-integrations. Use for
  manifest.json, package.json, integration.luau, agl-games callbacks,
  agl-runtime APIs, scopes.json/SCOPES.md permissions, i18n, package v0/v1
  versioning, anirun testing, and official repository submissions.
license: GPL-3.0-or-later
compatibility: >-
  Requires Python 3.11+ for bundled check scripts. Luau analyzer, anirun,
  and the anime-games-launcher checkout are needed for full testing.
metadata:
  integrations-repo: https://github.com/an-anime-team/game-integrations
  launcher-repo: https://github.com/an-anime-team/anime-games-launcher
---

# Anime Games Launcher game integrations

Use this skill when creating or changing game support in `game-integrations`.
An integration is a game manifest, a root package, and Luau code implementing
the `agl-games` table contract inside the sandboxed `agl-runtime` runtime.
Reusable helpers live under `packages/`.

## Locate the repositories and authoritative sources

- `<integrations-root>` is the `game-integrations` repository containing
  `games/`, `packages/`, and `scopes.json`.
- `<launcher-root>` is the sibling `anime-games-launcher` checkout containing
  `crates/agl-games`, `crates/agl-runtime`, and `crates/anirun`.
- If the sibling checkout is absent, search nearby directories or use the
  upstream GitHub repository. Record which branch and commit you inspected.

When sources disagree, trust current Rust implementation first, current crate
documentation second, and maintained integrations third. Use the Developer
Handbook for concepts only. Never invent an API or copy an old schema without
checking it. See [references/source-map.md](references/source-map.md) for exact
source paths, upstream links, fixtures, and maintained exemplars.

## Read the references for the task

- Creating a game: [contribution-policy](references/contribution-policy.md),
  [manifest format](references/manifest-format.md),
  [package format](references/package-format.md), and
  [game API](references/game-api.md).
- Adding settings, components, or tools:
  [game UI](references/game-ui.md) and
  [localization](references/localization.md).
- Changing a reusable package:
  [package format](references/package-format.md),
  [runtime API](references/runtime-api.md),
  [compatibility](references/compatibility.md), and
  [testing](references/testing.md).
- Writing asynchronous pipelines:
  [async and progress](references/async-and-progress.md).
- Requesting privileges or editing `scopes.json`:
  [security](references/security.md).
- Testing or reviewing changes: [testing](references/testing.md).
- Submitting or promoting an integration:
  [publishing](references/publishing.md) and
  [contribution policy](references/contribution-policy.md).
- Editing comments or README files:
  [writing style](references/writing-style.md).

Read only the relevant detailed files, but always apply the core rules below.

## Core rules

1. **Use real maintainers and obtain human commitments.** Every manifest needs
   a non-empty `maintainers` array with a real name and direct contact. Never
   invent contact details or list the AI as maintainer. For official
   submission, the human developer must explicitly commit to long-term
   maintenance and contact `KRypt0n_` before the PR.
2. **Keep contributions FOSS and lawful.** Prefer `GPL-3.0-or-later` or `MIT`,
   add license headers to new Luau files, credit borrowed code and artwork,
   and disclose generative AI use in the README. Never pirate game files,
   bypass ownership requirements, or ship cheats and unfair online
   modifications.
3. **Follow maintained patterns.** Reuse existing packages and current
   integrations instead of inventing structure. Do not copy legacy `hi3` or
   `wuwa`. Fix `games/blank`'s license header and invalid settings example
   before using it as a template.
4. **Preserve package compatibility.** Extract generic reusable logic into
   packages. Keep major API versions in `v0`, `v1`, and similar folders;
   prefer additive changes, find all consumers before edits, and test those
   consumers. Folder majors and source header release versions are separate.
5. **Minimize privileges.** Avoid direct `process` use when an existing
   package can do the job. Isolate unavoidable privileged behavior in a small
   defensive package. Update the module content hash in `scopes.json` and its
   justification in `SCOPES.md` after every privileged file change.
6. **Localize user-facing strings.** Use `LocalizableString` and the standard
   `i18n` package. AI-authored translations are limited to English and
   Russian; other languages need human translation or explicit human quality
   approval. Preserve existing community translations.
7. **Keep exported callbacks synchronous.** `agl-games` callbacks must return
   their normal tables, booleans, or `nil`, not Promises. Use Promise-based
   runtime APIs and await them inside callbacks where useful. Report progress
   and check cancellation during long operations.
8. **Support older launchers.** Provide an existence guard, version guard, or
   fallback for any runtime capability introduced within the last three
   months, and whenever its age cannot be verified. Execute the fallback path
   in tests.
9. **Cache expensive results selectively.** Cache successful remote metadata
   and computed results per launcher session, keyed by inputs that change the
   answer. Retry transient failures, recheck volatile disk and settings state,
   and do not add caching around `import` or `load` module singletons.
10. **Pin non-text package inputs.** Archives, executables, images, and packed
    data need extended resource syntax with `uri`, `format`, and a canonical
    BLAKE3-128 Nix-base32 `hash`. Verify hashes with the bundled scripts and
    anirun rather than relying on lenient Rust parsing.
11. **Use the correct branch.** New integrations go to `local-testing`, never
    directly to `master`. Keep localhost URLs and `[local]` titles out of
    published branches. Only commit, push, or open a PR when the user asks.
12. **Validate before claiming completion.** Run `check_game.py`,
    `luau-analyze`, and the anirun smoke harness as applicable. Test package
    dependents, modern and fallback paths, and real launcher behavior without
    casually running destructive install or delete pipelines.

## Working sequence

1. Inspect `git status --short` and the current branch. Preserve user changes.
2. Read the task-specific references above and verify APIs against the current
   launcher source.
3. Gather maintainer contact, support, licensing, localization, and long-term
   maintenance information before writing an official submission.
4. Implement from a maintained exemplar. Keep privileges isolated, package
   changes compatible, non-text inputs pinned, and callbacks fast.
5. Run the static, anirun, fallback, and launcher checks described in
   [references/testing.md](references/testing.md).
6. For official submission, complete the review and branch procedure in
   [references/publishing.md](references/publishing.md).

## Documentation style

Write plain technical prose and hard-wrap Markdown to 80 columns. Explain
non-obvious constraints rather than narrating code. Keep READMEs factual and
include requirements, limitations, attribution, license, support contact, and
an accurate generative AI disclosure.

Every manifest, package, settings, scopes, anirun, or runtime API sample must
carry a notice telling readers to verify it against current upstream docs and
source. Use the concise standard notice and follow
[references/writing-style.md](references/writing-style.md).
