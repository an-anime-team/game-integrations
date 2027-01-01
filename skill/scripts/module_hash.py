#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Compute Anime Games Launcher module hashes (BLAKE3-128 in Nix base32).

Uses only the Python standard library. BLAKE3 implementation follows the
reference specification and is self-tested against known digest vectors.
For file resources this hash also matches `Hash::digitize` (raw file bytes).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import stat
import struct
import sys
import tempfile
from pathlib import Path

IV = (
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
)
MSG_PERMUTATION = (2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8)
CHUNK_START = 1
CHUNK_END = 2
PARENT = 4
ROOT = 8
MASK32 = 0xFFFFFFFF
NIX_ALPHABET = "0123456789abcdfghijklmnpqrsvwxyz"
# Canonical 16-byte digest in Nix base32 has 26 chars and top char in 0..7.
CANONICAL_HASH_RE = re.compile(
    r"^[0-7][0123456789abcdfghijklmnpqrsvwxyz]{25}$"
)


def _rotr32(value: int, bits: int) -> int:
    return ((value >> bits) | (value << (32 - bits))) & MASK32


def _mix(state: list[int], a: int, b: int, c: int, d: int, mx: int, my: int) -> None:
    state[a] = (state[a] + state[b] + mx) & MASK32
    state[d] = _rotr32(state[d] ^ state[a], 16)
    state[c] = (state[c] + state[d]) & MASK32
    state[b] = _rotr32(state[b] ^ state[c], 12)
    state[a] = (state[a] + state[b] + my) & MASK32
    state[d] = _rotr32(state[d] ^ state[a], 8)
    state[c] = (state[c] + state[d]) & MASK32
    state[b] = _rotr32(state[b] ^ state[c], 7)


def _compress(
    cv: list[int], block_words: list[int], counter: int, block_len: int, flags: int
) -> list[int]:
    state = list(cv) + list(IV[:4]) + [
        counter & MASK32,
        (counter >> 32) & MASK32,
        block_len,
        flags,
    ]
    m = list(block_words)

    for round_index in range(7):
        _mix(state, 0, 4, 8, 12, m[0], m[1])
        _mix(state, 1, 5, 9, 13, m[2], m[3])
        _mix(state, 2, 6, 10, 14, m[4], m[5])
        _mix(state, 3, 7, 11, 15, m[6], m[7])
        _mix(state, 0, 5, 10, 15, m[8], m[9])
        _mix(state, 1, 6, 11, 12, m[10], m[11])
        _mix(state, 2, 7, 8, 13, m[12], m[13])
        _mix(state, 3, 4, 9, 14, m[14], m[15])
        if round_index < 6:
            m = [m[index] for index in MSG_PERMUTATION]

    return (
        [state[i] ^ state[i + 8] for i in range(8)]
        + [state[i + 8] ^ cv[i] for i in range(8)]
    )


def _words(block: bytes) -> list[int]:
    padded = block + b"\0" * (64 - len(block))
    return list(struct.unpack("<16I", padded))


class _Output:
    def __init__(
        self, cv: list[int], block_words: list[int], counter: int, block_len: int, flags: int
    ) -> None:
        self.cv = cv
        self.block_words = block_words
        self.counter = counter
        self.block_len = block_len
        self.flags = flags

    def chaining_value(self) -> list[int]:
        return _compress(
            self.cv, self.block_words, self.counter, self.block_len, self.flags
        )[:8]


def _chunk_output(data: bytes, counter: int) -> _Output:
    cv = list(IV)
    flags = CHUNK_START
    offset = 0

    while len(data) - offset > 64:
        block = data[offset:offset + 64]
        cv = _compress(cv, _words(block), counter, 64, flags)[:8]
        offset += 64
        flags = 0

    last = data[offset:]
    return _Output(cv, _words(last), counter, len(last), flags | CHUNK_END)


def _subtree_output(chunks: list[bytes], start_counter: int) -> _Output:
    if len(chunks) == 1:
        return _chunk_output(chunks[0], start_counter)

    left_len = 1 << ((len(chunks) - 1).bit_length() - 1)
    left_cv = _subtree_output(chunks[:left_len], start_counter).chaining_value()
    right_cv = _subtree_output(chunks[left_len:], start_counter + left_len).chaining_value()
    return _Output(list(IV), left_cv + right_cv, 0, 64, PARENT)


def blake3_digest(data: bytes, size: int = 16) -> bytes:
    chunks = [data[i:i + 1024] for i in range(0, len(data), 1024)] or [b""]
    root = _subtree_output(chunks, 0)
    result = bytearray()

    output_counter = 0
    while len(result) < size:
        words = _compress(
            root.cv, root.block_words, output_counter, root.block_len, root.flags | ROOT
        )
        result.extend(struct.pack("<16I", *words))
        output_counter += 1

    return bytes(result[:size])


def nix_base32(raw: bytes) -> str:
    chars = []
    for n in reversed(range((len(raw) * 8 - 1) // 5 + 1)):
        bit_offset = n * 5
        byte_index = bit_offset // 8
        bit_index = bit_offset % 8
        low = raw[byte_index] >> bit_index
        high = 0
        if byte_index < len(raw) - 1 and bit_index != 0:
            high = raw[byte_index + 1] << (8 - bit_index)
        chars.append(NIX_ALPHABET[(low | high) & 31])
    return "".join(chars)


def module_hash(path: Path) -> str:
    return nix_base32(blake3_digest(path.read_bytes(), 16))


def _looks_like_repo(path: Path) -> bool:
    return (path / "scopes.json").is_file() and (path / "games").is_dir()


def find_repo_root(starts: list[Path]) -> Path | None:
    script_repo = Path(__file__).resolve().parents[2]
    candidates: list[Path] = []
    for start in [*starts, Path.cwd(), script_repo]:
        resolved = start.resolve()
        base = resolved if resolved.is_dir() else resolved.parent
        for candidate in (base, *base.parents):
            if candidate not in candidates:
                candidates.append(candidate)
    for candidate in candidates:
        if _looks_like_repo(candidate):
            return candidate
    return None


def resolve_file_arg(file: Path, root: Path) -> Path:
    if file.is_absolute():
        return file.resolve()
    cwd_candidate = (Path.cwd() / file).resolve()
    if cwd_candidate.is_file():
        return cwd_candidate
    return (root / file).resolve()


def write_json_atomic(path: Path, data: dict) -> None:
    content = json.dumps(data, indent=4, ensure_ascii=False) + "\n"
    fd, temp_name = tempfile.mkstemp(prefix=".scopes-", suffix=".json", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(content)
        if path.exists():
            os.chmod(temp_name, stat.S_IMODE(path.stat().st_mode))
        os.replace(temp_name, path)
    except Exception:
        if os.path.exists(temp_name):
            os.unlink(temp_name)
        raise


def self_test() -> None:
    vectors = [
        (b"", "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"),
        (b"Hello, World!", "288a86a79f20a3d6dccdca7713beaed178798296bdfa7913fa2a62d9727bf8f8"),
        (
            bytes((i * 37 + 11) % 256 for i in range(5000)),
            "83b1aa3bb7baf812ba1c9bffef3e5753b426b170e0fb1425103fc49e1a4e856f",
        ),
    ]
    for data, expected in vectors:
        actual = blake3_digest(data, 32).hex()
        if actual != expected:
            raise AssertionError(f"BLAKE3 self-test failed: {actual} != {expected}")

    if nix_base32(blake3_digest(b"Hello, World!", 16)) != "6imsz16xyarpfdd8r0kykqd2i8":
        raise AssertionError("Nix base32 self-test failed")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="*", type=Path, help="module or binary files")
    parser.add_argument("--repo-root", type=Path, help="game-integrations checkout root")
    parser.add_argument("--all", action="store_true", help="hash all .lua/.luau files in games/ and packages/")
    parser.add_argument(
        "--replace-scope",
        metavar="OLD_HASH",
        help="replace OLD_HASH in scopes.json with the hash of the single given file",
    )
    parser.add_argument("--self-test", action="store_true", help="run digest self-tests and exit")
    args = parser.parse_args()

    self_test()
    if args.self_test:
        print("self-tests passed")
        return 0

    root = args.repo_root.resolve() if args.repo_root else find_repo_root(list(args.files))

    if args.replace_scope:
        if len(args.files) != 1:
            parser.error("--replace-scope requires exactly one module file")
        if root is None or not (root / "scopes.json").is_file():
            parser.error("could not locate scopes.json; pass --repo-root")
        target = resolve_file_arg(args.files[0], root)
        if not target.is_file():
            print(f"missing file: {target}", file=sys.stderr)
            return 2
        scopes_path = root / "scopes.json"
        try:
            scopes = json.loads(scopes_path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as exc:
            parser.error(f"cannot read scopes.json as JSON object: {exc}")
        if not isinstance(scopes, dict):
            parser.error("scopes.json must be a JSON object")
        if args.replace_scope not in scopes:
            parser.error(f"{args.replace_scope} is not present in {scopes_path}")
        new_hash = module_hash(target)
        if new_hash == args.replace_scope:
            print(f"hash unchanged: {new_hash}")
            return 0
        if new_hash in scopes:
            parser.error(f"new hash {new_hash} already exists in scopes.json")
        items = [
            (new_hash if key == args.replace_scope else key, value)
            for key, value in scopes.items()
        ]
        write_json_atomic(scopes_path, dict(items))
        print(f"replaced scope key {args.replace_scope} -> {new_hash}")
        print("Also update the hash in SCOPES.md and re-check the privilege justification.")
        return 0

    if root is None:
        root = Path.cwd().resolve()

    files: list[Path] = []
    if args.all:
        files.extend(sorted((root / "games").rglob("*.luau")))
        files.extend(sorted((root / "games").rglob("*.lua")))
        files.extend(sorted((root / "packages").rglob("*.luau")))
        files.extend(sorted((root / "packages").rglob("*.lua")))
    files.extend(args.files)

    if not files:
        parser.error("provide module files, --all, --replace-scope, or --self-test")

    scopes_path = root / "scopes.json"
    scopes_md_path = root / "SCOPES.md"
    scopes = json.loads(scopes_path.read_text(encoding="utf-8")) if scopes_path.is_file() else {}
    scopes_md = scopes_md_path.read_text(encoding="utf-8") if scopes_md_path.is_file() else ""

    for file in files:
        path = resolve_file_arg(file, root)
        if not path.is_file():
            print(f"missing file: {path}", file=sys.stderr)
            return 2
        digest = module_hash(path)
        notes = []
        if digest in scopes:
            notes.append("in scopes.json")
        if digest in scopes_md:
            notes.append("in SCOPES.md")
        suffix = f" ({', '.join(notes)})" if notes else ""
        try:
            display = path.relative_to(root)
        except ValueError:
            display = path
        print(f"{digest}  {display}{suffix}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
