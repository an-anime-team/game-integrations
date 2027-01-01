#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Static preflight checks for a game integration in game-integrations.

Checks manifests, package inputs (including hash pins on non-text inputs),
maintainer direct contacts, license comment headers, privileged module scope
hashes, translations, branch URLs, and registry listings. Use alongside
`luau-analyze`, `anirun`, and a real launcher test.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import tomllib
from pathlib import Path
from urllib.parse import unquote

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

from module_hash import CANONICAL_HASH_RE, NIX_ALPHABET, module_hash, nix_base32

LOCAL_BASE = "http://127.0.0.1:8080/"
MASTER_BASE = "https://raw.githubusercontent.com/an-anime-team/game-integrations/refs/heads/master/"
LANG_TAG_RE = re.compile(r"^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$")
PLACEHOLDER_RE = re.compile(
    r"(\btodo\b|example\.(?:com|org|net)|\byour name\b|\bplaceholder\b)",
    re.IGNORECASE,
)
COMMENT_LICENSE_RE = re.compile(
    r"^\s*--.*(?:SPDX-License-Identifier:\s*\S+|GNU General Public License"
    r"|MIT License|Permission is hereby granted)",
    re.IGNORECASE,
)

EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
HANDLE_RE = re.compile(r"(?<![A-Za-z0-9_.])@[A-Za-z0-9_][A-Za-z0-9_.-]{1,63}")
MATRIX_ID_RE = re.compile(r"@[A-Za-z0-9._=/-]+:[A-Za-z0-9.-]+")
GITHUB_PROFILE_RE = re.compile(
    r"(?:https?://)?(?:www\.)?github\.com/[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})"
    r"(?:/(?![A-Za-z0-9._-]))?(?![A-Za-z0-9_/-])",
    re.IGNORECASE,
)
GITHUB_LABEL_RE = re.compile(r"github\s*[:=]\s*@?[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})", re.I)
TELEGRAM_LINK_RE = re.compile(r"(?:https?://)?(?:www\.)?t\.me/[A-Za-z0-9_]{3,32}(?![A-Za-z0-9_])", re.I)
TELEGRAM_LABEL_RE = re.compile(r"(?:telegram|tg)\s*[:=]\s*@?[A-Za-z0-9_]{3,32}", re.I)
DISCORD_LABEL_RE = re.compile(r"discord\s*[:=]\s*@?[A-Za-z0-9_.#-]{2,32}", re.I)
DISCORD_PAREN_RE = re.compile(r"[A-Za-z0-9_.#-]{2,32}\s*\(discord\)", re.I)
DISCORD_PROFILE_RE = re.compile(
    r"(?:https?://)?(?:www\.)?discord(?:app)?\.com/users/\d{15,22}", re.I
)

ISO_639_1 = set(
    """
    aa ab ae af ak am an ar as av ay az ba be bg bh bi bm bn bo br bs ca ce ch co cr cs cu cv cy
    da de dv dz ee el en eo es et eu fa ff fi fj fo fr fy ga gd gl gn gu gv ha he hi ho hr ht hu
    hy hz ia id ie ig ii ik io is it iu ja jv ka kg ki kj kk kl km kn ko kr ks ku kv kw ky la lb
    lg li ln lo lt lu lv mg mh mi mk ml mn mr ms mt my na nb nd ne ng nl nn no nr nv ny oc oj om
    or os pa pi pl ps pt qu rm rn ro ru rw sa sc sd se sg si sk sl sm sn so sq sr ss st su sv sw
    ta te tg th ti tk tl tn to tr ts tt tw ty ug uk ur uz ve vi vo wa wo xh yi yo za zh zu
    """.split()
)

HEX32_ALPHABET = "0123456789abcdefghijklmnopqrstuv"

ARCHIVE_EXTENSIONS = (
    ".tar", ".tar.xz", ".tar.gz", ".tar.bz", ".tar.bz2", ".tar.zst", ".tar.zstd",
    ".tar.lz", ".tar.lzma", ".tar.lzmo", ".tar.lz4", ".tar.deflate", ".tar.zlib",
    ".txz", ".tgz", ".tbz", ".tbz2", ".tzst", ".tzstd", ".tlz", ".tzma", ".tlzma",
    ".tlzo", ".tzo", ".tlz4", ".tdeflate", ".tzlib",
    ".zip", ".7z", ".7z.001", ".zip.001",
)

NON_TEXT_EXTENSIONS = (
    ".exe", ".dll", ".so", ".dylib", ".bin", ".pak", ".dat",
    ".zip", ".7z", ".rar", ".tar", ".gz", ".tgz", ".zst", ".xz", ".bz2", ".bz", ".lz4",
    ".png", ".jpg", ".jpeg", ".webp", ".gif", ".ico",
)


class DuplicateKeyError(ValueError):
    pass


def _no_duplicate_pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise DuplicateKeyError(f"duplicate JSON key {key!r}")
        result[key] = value
    return result


def _decode_b32(value: str, alphabet: str) -> bytes | None:
    lookup = {c: i for i, c in enumerate(alphabet)}
    bits = 0
    nbits = 0
    out = bytearray()
    for ch in value:
        if ch not in lookup:
            return None
        bits = (bits << 5) | lookup[ch]
        nbits += 5
        if nbits >= 8:
            nbits -= 8
            out.append((bits >> nbits) & 0xFF)
    return bytes(out)


def _decode_nix_b32(value: str) -> bytes | None:
    # Matches nix_base32::from_nix_base32 (reversed character positions).
    lookup = {c: i for i, c in enumerate(NIX_ALPHABET)}
    hash_size = len(value) * 5 // 8
    buf = bytearray(hash_size)
    n_chars = len(value)
    for n in range(n_chars):
        ch = value[n_chars - n - 1]
        if ch not in lookup:
            return None
        digit = lookup[ch]
        bit_offset = n * 5
        i = bit_offset // 8
        j = bit_offset % 8
        if i >= hash_size:
            return None
        buf[i] |= (digit << j) & 0xFF
        v2 = (digit >> (8 - j)) if j != 0 else 0
        if i < hash_size - 1:
            buf[i + 1] |= v2
        elif v2 != 0:
            return None
    return bytes(buf)


def decode_agl_hash(value: object) -> bytes | None:
    """Decode as Nix base32 or RFC4648 hex base32 like Hash::from_base32."""
    if not isinstance(value, str) or not value:
        return None
    raw_nix = _decode_nix_b32(value)
    if raw_nix is not None:
        return raw_nix[:16].ljust(16, b"\0")
    raw_hex = _decode_b32(value, HEX32_ALPHABET)
    if raw_hex is not None and raw_hex:
        return raw_hex[:16].ljust(16, b"\0")
    return None


def infer_resource_format(uri: str, fmt: str | None) -> str:
    if fmt in ("package", "file", "archive"):
        return fmt
    if uri.endswith("package.json"):
        return "package"
    if uri.endswith(ARCHIVE_EXTENSIONS):
        return "archive"
    return "file"


def load_json_object(path: Path, label: str) -> dict:
    parsed = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_no_duplicate_pairs)
    if not isinstance(parsed, dict):
        raise ValueError(f"{label} top-level JSON value must be an object, not {type(parsed).__name__}")
    return parsed


def has_direct_contact(text: str) -> bool:
    # URLs are checked with specific profile patterns only; generic URLs never
    # count as direct personal contact. Remove URLs before handle/email search.
    if (GITHUB_PROFILE_RE.search(text) or TELEGRAM_LINK_RE.search(text)
            or DISCORD_PROFILE_RE.search(text)):
        return True
    plain = re.sub(r"(?:https?://|www\.)\S+", " ", text, flags=re.I)
    plain = re.sub(r"(?:[\w-]+\.)*github\.com/\S*", " ", plain, flags=re.I)
    return bool(
        EMAIL_RE.search(plain)
        or HANDLE_RE.search(plain)
        or MATRIX_ID_RE.search(plain)
        or GITHUB_LABEL_RE.search(plain)
        or TELEGRAM_LABEL_RE.search(plain)
        or DISCORD_LABEL_RE.search(plain)
        or DISCORD_PAREN_RE.search(plain)
    )


def _primary_lang(lang: str) -> str:
    return lang.lower().split("-", 1)[0]


def is_localizable_map(value: object) -> bool:
    if not isinstance(value, dict) or not value:
        return False
    for key, item in value.items():
        if not isinstance(key, str) or not isinstance(item, str) or not item.strip():
            return False
        if not LANG_TAG_RE.match(key) or _primary_lang(key) not in ISO_639_1:
            return False
    return True


def find_non_ai_languages(obj: object, found: set[str]) -> None:
    if isinstance(obj, dict):
        if is_localizable_map(obj):
            for key in obj:
                if _primary_lang(key) not in ("en", "ru"):
                    found.add(key)
            return
        for value in obj.values():
            find_non_ai_languages(value, found)
    elif isinstance(obj, list):
        for item in obj:
            find_non_ai_languages(item, found)


def _long_bracket_level(text: str, pos: int) -> int | None:
    if pos >= len(text) or text[pos] != "[":
        return None
    j = pos + 1
    while j < len(text) and text[j] == "=":
        j += 1
    if j < len(text) and text[j] == "[":
        return j - pos - 1
    return None


def _interpolation_end(text: str, open_pos: int) -> int:
    depth = 1
    i = open_pos + 1
    n = len(text)
    while i < n:
        ch = text[i]
        if text.startswith("--", i):
            nl = text.find("\n", i)
            i = n if nl == -1 else nl
            continue
        if ch in ("\"", "'"):
            q = ch
            i += 1
            while i < n:
                if text[i] == "\\":
                    i += 2
                    continue
                i += 1
                if text[i - 1] == q:
                    break
            continue
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return n


def strip_luau_comments_and_strings(text: str, keep_comments: bool = False) -> str:
    """Blank strings (optionally keeping comments); preserve code in `...{expr}`."""
    out: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        if text.startswith("--", i):
            level = _long_bracket_level(text, i + 2)
            if level is not None:
                close = "]" + ("=" * level) + "]"
                end = text.find(close, i + 2 + level + 2)
                stop = n if end == -1 else end + len(close)
            else:
                nl = text.find("\n", i)
                stop = n if nl == -1 else nl
            if keep_comments:
                out.append(text[i:stop])
            else:
                for ch in text[i:stop]:
                    out.append("\n" if ch == "\n" else " ")
            i = stop
            continue
        level = _long_bracket_level(text, i)
        if level is not None:
            close = "]" + ("=" * level) + "]"
            end = text.find(close, i + level + 2)
            stop = n if end == -1 else end + len(close)
            for ch in text[i:stop]:
                out.append("\n" if ch == "\n" else " ")
            i = stop
            continue
        ch = text[i]
        if ch in ("\"", "'"):
            quote = ch
            out.append(" ")
            i += 1
            while i < n:
                c = text[i]
                if c == "\\":
                    out.append("  ")
                    i += 2
                    continue
                out.append("\n" if c == "\n" else " ")
                i += 1
                if c == quote:
                    break
            continue
        if ch == "`":
            out.append(" ")
            i += 1
            while i < n:
                c = text[i]
                if c == "\\":
                    out.append("  ")
                    i += 2
                    continue
                if c == "{":
                    close_pos = _interpolation_end(text, i)
                    inner = text[i + 1:close_pos]
                    out.append(" " + strip_luau_comments_and_strings(inner, keep_comments) + " ")
                    i = close_pos + 1 if close_pos < n else n
                    continue
                out.append("\n" if c == "\n" else " ")
                i += 1
                if c == "`":
                    break
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def find_repo_root(starts: list[Path]) -> Path:
    script_repo = Path(__file__).resolve().parents[2]
    for start in [*starts, Path.cwd(), script_repo]:
        current = start.resolve()
        for candidate in (current, *current.parents):
            if (candidate / "scopes.json").is_file() and (candidate / "games").is_dir():
                return candidate
    raise SystemExit("could not find game-integrations root; pass --repo-root")


def current_git_branch(root: Path) -> str | None:
    try:
        value = subprocess.check_output(
            ["git", "-C", str(root), "branch", "--show-current"],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        return value or None
    except (OSError, subprocess.CalledProcessError):
        return None


def local_repo_file_from_url(url: str, root: Path, branch: str | None) -> Path | None:
    if url.startswith(LOCAL_BASE):
        rel = url[len(LOCAL_BASE):]
    elif branch == "master" and url.startswith(MASTER_BASE):
        rel = url[len(MASTER_BASE):]
    else:
        return None
    rel = unquote(rel.split("?", 1)[0].split("#", 1)[0])
    return root / rel
    return None


def safe_rel(path: Path, root: Path) -> str:
    try:
        return path.relative_to(root).as_posix()
    except ValueError:
        return str(path)


def self_test() -> None:
    bad_contacts = [
        "Jane Doe <https://github.com/org/repo/issues>",
        "github.com/an-anime-team/game-integrations/issues",
        "www.github.com/org/repo/issues",
        "https://github.com/an-anime-team/game-integrations",
        "Jane Doe (contact via Discord)",
        "Jane Doe matrix:",
        "Jane Doe GitHub profile", "https://github.com/org/repo?x=1", "https://github.com/janedoe/repo/",
    ]
    good_contacts = [
        "Todor Petrov <todor.petrov@mail.bg>",
        "Jane Doe <jane@dawn.wine> (issues: https://github.com/org/repo/issues)",
        "Discord: jane.doe",
        "jane.doe (Discord)",
        "GitHub: janedoe",
        "https://github.com/janedoe", "https://github.com/janedoe/",
        "t.me/janedoe123",
        "@jane_on_forum",
    ]
    for value in bad_contacts:
        assert not has_direct_contact(value), f"unexpected contact pass: {value}"
    for value in good_contacts:
        assert has_direct_contact(value), f"unexpected contact fail: {value}"
    assert not PLACEHOLDER_RE.search("Todor Petrov <todor@ivanov.org>")
    assert PLACEHOLDER_RE.search("TODO <todo@example.org>")

    s1: set[str] = set()
    find_non_ai_languages({"id": "1", "name": "foo"}, s1)
    assert not s1 and not is_localizable_map({"id": "1", "name": "foo"})
    assert is_localizable_map({"en": "Hello", "id": "Halo"})
    sid: set[str] = set()
    find_non_ai_languages({"en": "Hello", "id": "Halo"}, sid)
    assert sid == {"id"}
    s2: set[str] = set()
    find_non_ai_languages({"ar": "مرحبا", "he": "שלום"}, s2)
    assert s2 == {"ar", "he"}
    s3: set[str] = set()
    find_non_ai_languages({"en-US": "hi", "ru-RU": "привет"}, s3)
    assert not s3

    clean = strip_luau_comments_and_strings(
        '-- process.exec in comment\nlocal s = "process.exec"\n'
        'local t = [=[process.exec]=]\nlocal u = `process.exec`\nlocal p = process\n'
    )
    assert "process.exec" not in clean and "process" in clean
    interp = strip_luau_comments_and_strings('local v = `x: {process.exec("id")}`\n')
    assert "process.exec" in interp
    lic_fake = 'local s = [[\n-- SPDX-License-Identifier: MIT\n]]\n'
    lic_view = strip_luau_comments_and_strings(lic_fake, keep_comments=True)
    assert not any(COMMENT_LICENSE_RE.match(l) for l in lic_view.splitlines())
    assert nix_base32(decode_agl_hash("42qa35lgvy6vq56v7qsm4rfds6")) == "42qa35lgvy6vq56v7qsm4rfds6"
    assert nix_base32(decode_agl_hash("8orpeielv1m57s1mfovll1m2g8")) == "42qa35lgvy6vq56v7qsm4rfds6"
    print("check_game self-tests passed")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game", nargs="?", type=Path, help="game directory or slug under games/")
    parser.add_argument("--repo-root", type=Path, help="game-integrations checkout root")
    parser.add_argument(
        "--branch",
        choices=["auto", "local-testing", "master", "other"],
        default="auto",
        help="branch URL convention to check (default: current git branch)",
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="treat REVIEW items as errors (recommended for a new upstream submission)",
    )
    parser.add_argument("--self-test", action="store_true", help="run heuristic unit tests and exit")
    args = parser.parse_args()

    if args.self_test:
        self_test()
        return 0
    if args.game is None:
        parser.error("game argument is required unless --self-test is used")

    cwd_game = (Path.cwd() / args.game).resolve()
    start_paths = [cwd_game] if cwd_game.is_dir() else [args.game]
    root = (args.repo_root.resolve() if args.repo_root else find_repo_root(start_paths))

    if cwd_game.is_dir():
        game_dir = cwd_game
    elif (root / args.game).is_dir():
        game_dir = (root / args.game).resolve()
    else:
        game_dir = (root / "games" / args.game).resolve()
    slug = game_dir.name

    report_errors: list[str] = []
    reviews: list[str] = []
    infos: list[str] = []

    def error(message: str) -> None:
        report_errors.append(message)

    def review(message: str) -> None:
        reviews.append(message)

    branch = args.branch if args.branch != "auto" else (current_git_branch(root) or "other")
    expected_base = LOCAL_BASE if branch == "local-testing" else (MASTER_BASE if branch == "master" else None)
    infos.append(f"checking {game_dir} (branch mode: {branch})")

    def check_branch_url(label: str, url: object) -> None:
        if not isinstance(url, str):
            return
        if branch == "master" and ("127.0.0.1" in url or "localhost" in url):
            review(f"{label} uses localhost URL on master: {url}")
        if branch == "local-testing":
            is_local_wrong_host = ("127.0.0.1" in url or "localhost" in url) and not url.startswith(LOCAL_BASE)
            is_master_repo_url = url.startswith(MASTER_BASE)
            if is_local_wrong_host or is_master_repo_url:
                review(f"{label} does not use {LOCAL_BASE} base on local-testing: {url}")

    def check_repo_url_target(label: str, url: object) -> None:
        if not isinstance(url, str):
            return
        check_branch_url(label, url)
        local_file = local_repo_file_from_url(url, root, branch)
        if local_file is not None and not local_file.is_file():
            error(f"{label} points to missing local file: {safe_rel(local_file, root)}")

    def check_localizable(label: str, value: object) -> None:
        ok = isinstance(value, str) and bool(value.strip())
        if isinstance(value, dict) and value:
            ok = all(isinstance(k, str) and isinstance(v, str) and v.strip() for k, v in value.items())
            bad_keys = [k for k in value if not LANG_TAG_RE.match(k) or _primary_lang(k) not in ISO_639_1]
            if bad_keys:
                error(f"{label} has invalid language keys: {', '.join(map(str, bad_keys))}")
            if "en" not in value and not any(_primary_lang(k) == "en" for k in value if isinstance(k, str)):
                review(f"{label} has no English ('en') fallback translation")
        if not ok:
            error(f"{label} must be a non-empty string or non-empty {{lang: string}} object")

    def parse_resource(resource: object, label: str) -> tuple[list[str], str | None, str | None]:
        fmt = None
        expected_hash = None
        uris: list[str] = []
        if isinstance(resource, str):
            uris = [resource]
        elif isinstance(resource, list) and resource and all(isinstance(x, str) for x in resource):
            uris = list(resource)
        elif isinstance(resource, dict):
            uri = resource.get("uri")
            if isinstance(uri, str):
                uris = [uri]
            elif isinstance(uri, list) and uri and all(isinstance(x, str) for x in uri):
                uris = list(uri)
            else:
                error(f"{label} has invalid 'uri' (need string or non-empty string array)")
            fmt = resource.get("format")
            if fmt is not None and fmt not in ("package", "file", "archive"):
                # Rust ignores unknown format silently; we reject it to prevent mistakes.
                error(f"{label} has unknown format {fmt!r} (Rust would silently ignore it)")
            expected_hash = resource.get("hash")
            if expected_hash is not None:
                decoded = decode_agl_hash(expected_hash)
                if decoded is None:
                    error(
                        f"{label} hash {expected_hash!r} fails both Nix and hex base32 "
                        "decoders (Rust would silently drop it and skip verification)"
                    )
                elif not CANONICAL_HASH_RE.fullmatch(expected_hash):
                    review(
                        f"{label} hash {expected_hash} uses non-canonical base32 encoding; "
                        f"write canonical Nix base32 {nix_base32(decoded)}"
                    )
        else:
            error(f"{label} must be a URI string, mirror string array, or resource object")
        return uris, fmt, expected_hash

    def looks_non_text(uri: str, fmt: str | None) -> bool:
        if fmt == "archive":
            return True
        clean = uri.split("?", 1)[0].split("#", 1)[0].lower()
        return clean.endswith(NON_TEXT_EXTENSIONS)

    manifest = None
    package = None
    try:
        manifest = load_json_object(game_dir / "manifest.json", "manifest.json")
    except Exception as exc:
        error(f"invalid manifest.json: {exc}")
    try:
        package = load_json_object(game_dir / "package.json", "package.json")
    except Exception as exc:
        error(f"invalid package.json: {exc}")

    pkg_info: dict = {}
    output_name = None
    if manifest is not None:
        if manifest.get("format") != 1:
            error('manifest.json must contain "format": 1')
        game = manifest.get("game")
        if not isinstance(game, dict):
            error("manifest.game must be an object")
            game = {}
        for field in ("title", "description", "developer", "publisher"):
            check_localizable(f"game.{field}", game.get(field))
        if "name" in game and (not isinstance(game["name"], str) or not game["name"]):
            error("game.name must be a non-empty string when present")
        if "agreement" in game:
            check_localizable("game.agreement", game["agreement"])

        images = game.get("images")
        if not isinstance(images, dict):
            error("game.images must be an object")
        else:
            for field in ("icon", "poster", "background"):
                if not isinstance(images.get(field), str) or not images[field]:
                    error(f"game.images.{field} must be a non-empty URL string")
                else:
                    check_repo_url_target(f"game.images.{field}", images[field])
            slides = images.get("slides")
            if not isinstance(slides, list) or not all(isinstance(s, str) for s in slides):
                error("game.images.slides must be an array of strings")
            elif isinstance(slides, list):
                for index, slide in enumerate(slides):
                    check_repo_url_target(f"game.images.slides[{index}]", slide)

        maintainers = manifest.get("maintainers")
        if not isinstance(maintainers, list) or not maintainers:
            error("manifest.maintainers must be a non-empty array with name and direct contact")
        else:
            for index, maintainer in enumerate(maintainers):
                check_localizable(f"maintainers[{index}]", maintainer)
                texts = maintainer if isinstance(maintainer, list) else (
                    [maintainer] if isinstance(maintainer, str) else list(maintainer.values()) if isinstance(maintainer, dict) else []
                )
                for text in texts:
                    if not isinstance(text, str):
                        continue
                    if PLACEHOLDER_RE.search(text):
                        error(f"maintainers[{index}] looks like a placeholder: {text!r}")
                    elif not has_direct_contact(text):
                        error(
                            f"maintainers[{index}] has no direct contact (email, Discord handle, "
                            f"personal handle); an issue/repo tracker URL alone is invalid: {text!r}"
                        )

        raw_pkg_info = manifest.get("package")
        if not isinstance(raw_pkg_info, dict) or not isinstance(raw_pkg_info.get("url"), str) or not isinstance(raw_pkg_info.get("output"), str):
            error("manifest.package must contain string fields 'url' and 'output'")
        else:
            pkg_info = raw_pkg_info
            check_repo_url_target("manifest.package.url", pkg_info["url"])
            output_name = pkg_info["output"]
            if expected_base and not pkg_info["url"].startswith(expected_base):
                review(f"manifest.package.url does not use {branch} base: {pkg_info['url']}")

        title_texts = [game["title"]] if isinstance(game.get("title"), str) else (
            list(game["title"].values()) if isinstance(game.get("title"), dict) else []
        )
        if branch == "local-testing" and title_texts and isinstance(title_texts[0], str) and "[local]" not in title_texts[0]:
            review("local-testing game titles normally carry a ' [local]' suffix")
        if branch == "master" and any(isinstance(t, str) and "[local]" in t for t in title_texts):
            review("master game title still has a '[local]' suffix")

        non_ai_langs: set[str] = set()
        find_non_ai_languages(game, non_ai_langs)
        if non_ai_langs:
            review(
                f"manifest has non-English/non-Russian strings ({', '.join(sorted(non_ai_langs))}); "
                "AI may only write en/ru vibe translations, confirm manual approval"
            )

    if package is not None:
        if "format" in package and package["format"] != 1:
            error("package.json 'format', when present, must be 1")
        inputs = package.get("inputs", {})
        outputs = package.get("outputs", {})
        if not isinstance(inputs, dict) or not isinstance(outputs, dict):
            error("package.json inputs and outputs must be objects")
        else:
            for section_name, section in (("inputs", inputs), ("outputs", outputs)):
                for name, resource in section.items():
                    label = f"{section_name}.{name}"
                    uris, fmt, expected_hash = parse_resource(resource, label)
                    for uri in uris:
                        local_url_file = local_repo_file_from_url(uri, root, branch)
                        clean_rel = uri.split("?", 1)[0].split("#", 1)[0]
                        if local_url_file is not None:
                            if not local_url_file.is_file():
                                error(f"{label} URL points to missing file: {safe_rel(local_url_file, root)}")
                        elif not uri.startswith(("http://", "https://")):
                            local_file = (game_dir / clean_rel).resolve()
                            if not local_file.is_file():
                                error(f"{label} relative file does not exist: {uri}")
                            local_url_file = local_file

                        # Non-text files/archives must use extended syntax with hash.
                        if section_name == "inputs" and looks_non_text(uri, fmt):
                            if expected_hash is None:
                                error(
                                    f"{label} non-text input {uri} must use extended syntax "
                                    '{"uri": ..., "format": ..., "hash": "<26-char hash>"}'
                                )
                            elif (infer_resource_format(uri, fmt) == "file"
                                  and local_url_file is not None and local_url_file.is_file()):
                                decoded_pin = decode_agl_hash(expected_hash)
                                pinned_canonical = nix_base32(decoded_pin) if decoded_pin else None
                                actual_hash = module_hash(local_url_file)
                                if pinned_canonical != actual_hash:
                                    error(
                                        f"{label} pinned hash {expected_hash} does not match local file "
                                        f"hash {actual_hash}"
                                    )

                        # Module resources must end with .lua/.luau on full URL (no query).
                        if uri.split("?", 1)[0].endswith((".lua", ".luau")) and not uri.endswith((".lua", ".luau")):
                            review(f"{label} module URI has query/fragment so runtime will treat it as a file: {uri}")
                        check_branch_url(label, uri) if uri.startswith(("http://", "https://")) else None

            if isinstance(output_name, str):
                if output_name not in outputs:
                    error(f"manifest.package.output {output_name!r} is not a root package.json output")
                else:
                    uris, _, _ = parse_resource(outputs[output_name], f"outputs.{output_name}")
                    for uri in uris:
                        if not uri.endswith((".lua", ".luau")):
                            error(f"entrypoint output {uri!r} must end in .lua or .luau (full URL)")

    scopes: dict = {}
    try:
        scopes = load_json_object(root / "scopes.json", "scopes.json")
    except Exception as exc:
        error(f"cannot read scopes.json: {exc}")
    scopes_md_path = root / "SCOPES.md"
    scopes_md = scopes_md_path.read_text(encoding="utf-8") if scopes_md_path.is_file() else ""

    for lua_file in sorted(game_dir.rglob("*.luau")) + sorted(game_dir.rglob("*.lua")):
        text = lua_file.read_text(encoding="utf-8", errors="replace")
        rel = safe_rel(lua_file, root)
        license_view = strip_luau_comments_and_strings(text, keep_comments=True)
        head_lines = license_view.splitlines()[:35]
        if not any(COMMENT_LICENSE_RE.match(line) for line in head_lines):
            error(f"{rel} is missing a license header inside '--' comments")
        digest = module_hash(lua_file)
        code_without_comments_or_strings = strip_luau_comments_and_strings(text)
        if re.search(r"\bprocess\b", code_without_comments_or_strings) and digest not in scopes:
            error(
                f"{rel} references global 'process' (hash {digest} not in scopes.json). "
                "Prefer an existing scoped package or a minimal verified sub-package; "
                "otherwise update scopes.json and justify it in SCOPES.md."
            )
        if digest in scopes and digest not in scopes_md:
            review(f"{rel} hash {digest} is in scopes.json but missing from SCOPES.md")

    readme = game_dir / "README.md"
    if not readme.is_file():
        review(f"{slug} has no README.md (needed for AI disclosure, license, support contact)")
    else:
        readme_text = readme.read_text(encoding="utf-8", errors="replace")
        if not re.search(r"generative AI", readme_text, re.IGNORECASE):
            review("README.md should explicitly state generative AI usage (or non-use) for review")
        if not re.search(r"(licen[cs]e|GPL|MIT)", readme_text, re.IGNORECASE):
            review("README.md should state the integration license")
        if not re.search(r"(support|discord|contact|issue)", readme_text, re.IGNORECASE):
            review("README.md should give a support/contact channel")

    locales_file = game_dir / "locales.toml"
    if locales_file.is_file():
        try:
            locales = tomllib.loads(locales_file.read_text(encoding="utf-8"))
            extra_langs: set[str] = set()
            for value in locales.values():
                if isinstance(value, dict):
                    for lang in value:
                        if isinstance(lang, str) and _primary_lang(lang) not in ("en", "ru"):
                            extra_langs.add(lang)
            if extra_langs:
                review(
                    f"locales.toml has non-en/ru languages ({', '.join(sorted(extra_langs))}); "
                    "AI must not add AI translations for them without manual approval"
                )
        except Exception as exc:
            error(f"cannot parse locales.toml: {exc}")

    registry_path = root / "games" / "registry.json"
    try:
        registry = load_json_object(registry_path, "games/registry.json")
        entries = registry.get("games", [])
        if not isinstance(entries, list):
            error("games/registry.json 'games' must be an array")
            entries = []
        matching = [
            entry for entry in entries
            if isinstance(entry, dict) and isinstance(entry.get("url"), str)
            and entry["url"].endswith(f"/games/{slug}/manifest.json")
        ]
        for entry in matching:
            check_branch_url("games/registry.json entry", entry["url"])
        if matching:
            infos.append(f"{slug} is listed in games/registry.json")
        elif branch == "local-testing":
            review(f"{slug} is not in games/registry.json, so local store registry will not show it")
        else:
            infos.append(f"{slug} is not in games/registry.json")
    except Exception as exc:
        error(f"cannot read games/registry.json: {exc}")

    for message in infos:
        print(f"INFO   {message}")
    for message in reviews:
        print(f"REVIEW {message}")
    for message in report_errors:
        print(f"ERROR  {message}")

    failing = len(report_errors) + (len(reviews) if args.strict else 0)
    print(
        f"summary: {len(report_errors)} errors, {len(reviews)} review items "
        f"({failing} failing in {'strict' if args.strict else 'normal'} mode)"
    )
    return 1 if failing else 0


if __name__ == "__main__":
    raise SystemExit(main())
