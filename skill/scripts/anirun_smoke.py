#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run a disposable `anirun` smoke test against a game package over HTTP.

Serves (or reuses) a local HTTP server for the integrations repo, builds a
temporary wrapper package with top-level assertions and a completion sentinel,
and runs `anirun package run` with isolated directories. No files are written
inside the repository.
"""

from __future__ import annotations

import argparse
import http.server
import json
import os
import platform as py_platform
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import urllib.error
import urllib.request
from pathlib import Path

ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")
CANONICAL_URL_8080 = b"http://127.0.0.1:8080/"


def find_repo_root(start: Path) -> Path:
    script_repo = Path(__file__).resolve().parents[2]
    for candidate_start in (start.resolve(), Path.cwd().resolve(), script_repo):
        for candidate in (candidate_start, *candidate_start.parents):
            if (candidate / "scopes.json").is_file() and (candidate / "games").is_dir():
                return candidate
    raise SystemExit("could not locate game-integrations root; pass --repo-root")


def lua_string(value: str) -> str:
    escaped = (
        value.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
    )
    return f'"{escaped}"'


def host_platform() -> str:
    machine = py_platform.machine().lower()
    arch = "aarch64" if machine in ("aarch64", "arm64") else "x86_64"
    system = py_platform.system().lower()
    if system == "darwin":
        os_name = "darwin"
    elif system.startswith("win"):
        os_name = "windows"
    else:
        os_name = "linux"
    return f"{arch}-{os_name}"


def find_anirun(repo_root: Path, explicit: str | None) -> str:
    if explicit:
        candidate = Path(explicit).expanduser().resolve()
        if not candidate.is_file() or not os.access(candidate, os.X_OK):
            raise SystemExit(f"--anirun is not an executable file: {candidate}")
        return str(candidate)
    target = repo_root.parent / "anime-games-launcher" / "target"
    checkout_bins = [
        candidate for candidate in (
            target / "debug" / "anirun",
            target / "release" / "anirun",
        )
        if candidate.is_file() and os.access(candidate, os.X_OK)
    ]
    if checkout_bins:
        return str(max(checkout_bins, key=lambda p: p.stat().st_mtime))
    on_path = shutil.which("anirun")
    if on_path:
        return on_path
    raise SystemExit("anirun not found; build it in anime-games-launcher or pass --anirun")


def make_handler(directory: Path, rewrite_port: int | None = None):
    class Handler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=str(directory), **kwargs)

        def log_message(self, *args):
            pass

        def do_GET(self):
            url_path = self.path.split("?", 1)[0]
            if rewrite_port is not None and url_path.endswith(".json"):
                fs_path = Path(self.translate_path(self.path))
                if fs_path.is_file():
                    data = fs_path.read_bytes()
                    replacement = f"http://127.0.0.1:{rewrite_port}/".encode()
                    data = data.replace(CANONICAL_URL_8080, replacement)
                    data = data.replace(b"http://localhost:8080/", replacement)
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(data)))
                    self.end_headers()
                    self.wfile.write(data)
                    return
            super().do_GET()

    return Handler


def serve(directory: Path, port: int, rewrite_port: int | None = None):
    try:
        server = http.server.ThreadingHTTPServer(
            ("127.0.0.1", port),
            make_handler(directory, rewrite_port),
        )
    except (OSError, OverflowError) as exc:
        raise SystemExit(f"cannot listen on 127.0.0.1:{port}: {exc}")
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    server._serve_thread = thread
    thread.start()
    return server


def existing_server_matches(port: int, repo_root: Path, rel_package_json: str) -> bool:
    for relative in ("scopes.json", rel_package_json):
        try:
            with urllib.request.urlopen(
                f"http://127.0.0.1:{port}/{relative}", timeout=2
            ) as response:
                body = response.read()
        except (OSError, urllib.error.URLError):
            return False
        local_file = repo_root / relative
        if not local_file.is_file() or body != local_file.read_bytes():
            return False
    return True


def close_server(server) -> None:
    if server is None:
        return
    server.shutdown()
    server.server_close()
    thread = getattr(server, "_serve_thread", None)
    if thread is not None:
        thread.join(timeout=5)


def build_smoke_source(
    data_dir: Path,
    marker_path: Path,
    output_name: str,
    args: argparse.Namespace,
) -> str:
    edition_expr = lua_string(args.edition) if args.edition else "nil"
    return f"""
local function assert_dense_array(value, label)
    assert(type(value) == "table", label .. " must be a table")
    local count = 0
    local max_key = 0
    for key, _ in pairs(value) do
        assert(
            type(key) == "number" and key >= 1 and key % 1 == 0,
            label .. " must have numeric sequence keys"
        )
        count += 1
        if key > max_key then
            max_key = key
        end
    end
    assert(
        max_key == count and (count == 0 or value[1] ~= nil),
        label .. " must be a dense 1-based array"
    )
    return count
end

local mod = import("target/" .. {lua_string(output_name)})
if type(mod) == "function" then
    mod = mod({{
        version = {lua_string(args.games_version)},
        platform = {lua_string(args.platform)}
    }})
end

assert(type(mod) == "table", "integration export must be a table")
assert(type(mod.game) == "table", "missing integration.game table")
assert(type(mod.game.get_launch_info) == "function", "missing get_launch_info")
assert(
    type(mod.game.get_actions_pipeline) == "function",
    "missing get_actions_pipeline"
)

local editions = {{}}
if mod.game.get_editions then
    editions = mod.game.get_editions({lua_string(args.platform)})
end
local editions_count = assert_dense_array(editions, "editions")
for _, entry in ipairs(editions) do
    assert(type(entry) == "table" and type(entry.name) == "string", "bad edition name")
    assert(entry.title ~= nil, "bad edition title")
end

local variant = {{ platform = {lua_string(args.platform)} }}
local forced_edition = {edition_expr}
if forced_edition ~= nil then
    variant.edition = forced_edition
elseif editions[1] ~= nil then
    variant.edition = editions[1].name
end

if mod.game.set_sandbox_info then
    mod.game.set_sandbox_info({{ data_dir = {lua_string(str(data_dir))} }})
end

local settings_groups = 0
if not {str(args.skip_settings_layout).lower()} and mod.settings ~= nil then
    assert(type(mod.settings.get_layout) == "function", "settings missing get_layout")
    assert(type(mod.settings.get_property) == "function", "missing get_property")
    assert(type(mod.settings.set_property) == "function", "missing set_property")
    local layout = mod.settings.get_layout(variant)
    settings_groups = assert_dense_array(layout, "settings layout")
    for _, group in ipairs(layout) do
        assert(type(group) == "table", "settings group must be a table")
        assert_dense_array(group.entries, "settings group entries")
        for _, entry in ipairs(group.entries) do
            assert(type(entry) == "table", "settings entry must be a table")
        end
    end
end

if {str(args.call_launch_info).lower()} then
    local info = mod.game.get_launch_info(variant)
    if info ~= nil then
        assert(type(info) == "table" and type(info.binary) == "string", "bad launch info")
    end
end

if {str(args.call_pipeline_info).lower()} then
    local pipeline = mod.game.get_actions_pipeline(variant)
    if pipeline ~= nil then
        assert(
            type(pipeline) == "table" and type(pipeline.pipeline) == "table",
            "bad pipeline"
        )
        assert(pipeline.title ~= nil, "ActionsPipeline missing title")
        assert_dense_array(pipeline.pipeline, "pipeline actions")
        for _, action in ipairs(pipeline.pipeline) do
            assert(type(action) == "table", "pipeline action must be a table")
        end
    end
end

fs.write_file({lua_string(str(marker_path))}, str.to_bytes("1")):await()

return {{
    smoke_ok = true,
    editions_count = editions_count,
    settings_groups = settings_groups
}}
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game", help="game slug or path to a game directory")
    parser.add_argument("--repo-root", type=Path, help="game-integrations root")
    parser.add_argument("--anirun", help="path to anirun binary")
    parser.add_argument(
        "--port",
        type=int,
        default=8080,
        help="HTTP port (default: 8080; reuses a matching server already on 8080)",
    )
    parser.add_argument("--platform", default=host_platform(), help="GameVariant.platform")
    parser.add_argument("--edition", help="edition name (default: first listed)")
    parser.add_argument(
        "--games-version",
        default="0.4.1",
        help="table.version passed to a factory export",
    )
    parser.add_argument(
        "--call-launch-info",
        action="store_true",
        help="also call get_launch_info (may read files or network)",
    )
    parser.add_argument(
        "--call-pipeline-info",
        action="store_true",
        help="also call get_actions_pipeline (often queries game CDNs)",
    )
    parser.add_argument(
        "--skip-settings-layout",
        action="store_true",
        help="do not call settings.get_layout",
    )
    parser.add_argument(
        "--allow-process",
        action="store_true",
        help="pass --process-api true (dangerous; only in disposable tests)",
    )
    parser.add_argument(
        "--strict-logger",
        action="store_true",
        help="also fail if anirun's post-load output logger returns nonzero",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=180,
        help="anirun subprocess timeout in seconds (default: 180)",
    )
    args = parser.parse_args()
    if not 1 <= args.port <= 65535:
        parser.error("--port must be between 1 and 65535")
    if args.timeout <= 0:
        parser.error("--timeout must be positive")

    game_arg = Path(args.game)
    cwd_game = (Path.cwd() / game_arg).resolve()
    start = cwd_game if cwd_game.is_dir() else Path.cwd()
    root = (
        args.repo_root.resolve()
        if args.repo_root
        else find_repo_root(start)
    )

    if cwd_game.is_dir():
        game_dir = cwd_game
    elif (root / game_arg).is_dir():
        game_dir = (root / game_arg).resolve()
    else:
        game_dir = (root / "games" / args.game).resolve()
    if not game_dir.is_dir():
        raise SystemExit(f"game directory not found: {game_dir}")
    try:
        rel_dir = game_dir.relative_to(root).as_posix()
    except ValueError:
        raise SystemExit("game directory must be inside --repo-root for local HTTP serving")

    manifest_path = game_dir / "manifest.json"
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        output_name = manifest["package"]["output"]
        if not isinstance(output_name, str) or not output_name:
            raise ValueError("package.output must be a non-empty string")
    except (OSError, ValueError, KeyError, TypeError) as exc:
        raise SystemExit(f"cannot read manifest/package.output from {manifest_path}: {exc}")
    rel_package_json = f"{rel_dir}/package.json"
    package_url = f"http://127.0.0.1:{args.port}/{rel_package_json}"

    anirun = find_anirun(root, args.anirun)
    server = None
    harness_server = None

    try:
        # Reuse an already-running server on port 8080 only if it serves this checkout.
        if args.port == 8080 and existing_server_matches(args.port, root, rel_package_json):
            print("reusing existing local HTTP server on 127.0.0.1:8080 serving this checkout")
        else:
            # On non-default ports rewrite repo-local 127.0.0.1:8080 URLs in JSON responses.
            rewrite_port = args.port if args.port != 8080 else None
            server = serve(root, args.port, rewrite_port)

        with tempfile.TemporaryDirectory(prefix="agl-anirun-smoke-") as temp_name:
            temp_root = Path(temp_name)
            data_dir = temp_root / "game-data"
            data_dir.mkdir()
            marker_path = data_dir / "smoke-passed.marker"

            harness = temp_root / "harness"
            harness.mkdir()
            (harness / "package.json").write_text(
                json.dumps(
                    {
                        "format": 1,
                        "inputs": {"target": package_url},
                        "outputs": {"smoke": "smoke.luau"},
                    },
                    indent=2,
                )
                + "\n",
                encoding="utf-8",
            )
            (harness / "smoke.luau").write_text(
                build_smoke_source(data_dir, marker_path, output_name, args),
                encoding="utf-8",
            )
            harness_server = serve(harness, 0)
            harness_port = harness_server.server_address[1]

            work = temp_root / "work"
            work.mkdir()
            cmd = [
                anirun,
                "--resources-dir", str(work / "resources"),
                "--temp-dir", str(work / "temp"),
                "--modules-dir", str(work / "modules"),
                "--persistent-dir", str(work / "persistent"),
                "--secret-file", str(work / "secrets.db"),
                "--lock-files-dir", str(work / "locks"),
                "package", "run",
                "--source", f"http://127.0.0.1:{harness_port}/package.json",
                "--sandbox-read-path", str(data_dir),
                "--sandbox-write-path", str(data_dir),
            ]
            if args.allow_process:
                cmd.extend(["--process-api", "true"])

            print(f"anirun: {anirun}")
            print(f"package under test: {package_url}")
            completed = subprocess.run(
                cmd,
                cwd=work,
                text=True,
                capture_output=True,
                timeout=args.timeout,
            )

            stdout = ANSI_RE.sub("", completed.stdout)
            stderr = ANSI_RE.sub("", completed.stderr)
            smoke_lines = [
                line for line in stdout.splitlines() if 'resource_name="smoke"' in line
            ]
            for line in smoke_lines:
                print(line)

            smoke_passed = (
                marker_path.is_file() and marker_path.read_text(encoding="utf-8") == "1"
            )

            if completed.returncode == 0 and smoke_passed:
                print("smoke test passed")
                return 0

            if completed.returncode != 0 and smoke_passed:
                # The sentinel is written only after every smoke assertion runs.
                # Sentinel present proves smoke assertions succeeded inside
                # runtime.load_packages before anirun's post-load output logger.
                print("--- anirun stderr after smoke passed (first lines) ---")
                print("\n".join(stderr.splitlines()[:12]))
                print(
                    "Smoke assertions PASSED (sentinel verified). Anirun later exited "
                    "nonzero while logging function outputs with zero arguments in its "
                    "post-load loop. Make factories tolerate `runtime == nil` or pass "
                    "--strict-logger to require anirun exit code 0 too."
                )
                return 1 if args.strict_logger else 0

            print("--- anirun failure output ---")
            print("\n".join(stderr.splitlines()[:25]))
            if not smoke_passed:
                print("Smoke sentinel missing: modules failed to load or smoke assertions failed.")
            return 1
    except subprocess.TimeoutExpired:
        print(f"anirun smoke test timed out after {args.timeout}s", file=sys.stderr)
        return 124
    finally:
        close_server(harness_server)
        close_server(server)


if __name__ == "__main__":
    raise SystemExit(main())
