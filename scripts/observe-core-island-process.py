#!/usr/bin/env python3
"""Report whether the running Core process matches a signed app bundle."""

from __future__ import annotations

import argparse
import ctypes
import hashlib
import json
import os
import plistlib
import subprocess
import sys
from pathlib import Path
from typing import Any


def run(*arguments: str) -> str:
    return subprocess.check_output(arguments, text=True, stderr=subprocess.STDOUT).strip()


def running_cdhash(pid: int) -> str:
    libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib", use_errno=True)
    digest = (ctypes.c_ubyte * 20)()
    if libc.csops(pid, 5, ctypes.byref(digest), 20) != 0:
        error = ctypes.get_errno()
        raise OSError(error, "Could not read the running CoreIsland CDHash")
    return bytes(digest).hex()


def signing_details(app: Path) -> dict[str, str]:
    output = run("codesign", "-dv", "--verbose=4", str(app))
    values: dict[str, str] = {}
    for line in output.splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        if key in {"CDHash", "TeamIdentifier", "Identifier"}:
            values[key] = value
    return values


def inspect(app: Path) -> tuple[dict[str, Any], bool]:
    executable = app / "Contents" / "MacOS" / "CoreIsland"
    if not executable.is_file():
        raise ValueError(f"Missing Core executable: {executable}")

    subprocess.run(
        ["codesign", "--verify", "--deep", "--strict", str(app)],
        check=True,
        capture_output=True,
        text=True,
    )
    pids = [int(value) for value in run("pgrep", "-x", "CoreIsland").splitlines() if value]
    if len(pids) != 1:
        report = {
            "status": "fail",
            "app": str(app),
            "running_pids": pids,
            "checks": {"exactly_one_core_island_process": False},
        }
        return report, False

    pid = pids[0]
    command = run("ps", "-p", str(pid), "-o", "command=")
    signature = signing_details(app)
    info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
    executable_sha256 = hashlib.sha256(executable.read_bytes()).hexdigest()
    process_cdhash = running_cdhash(pid)
    expected_prefix = f"{executable}"
    checks = {
        "exactly_one_core_island_process": True,
        "running_path_matches_bundle": command == expected_prefix or command.startswith(expected_prefix + " "),
        "running_cdhash_matches_bundle": process_cdhash == signature.get("CDHash"),
        "bundle_identifier_matches": info.get("CFBundleIdentifier") == "com.hyper.core-island",
        "signing_team_present": bool(signature.get("TeamIdentifier")),
    }
    report = {
        "status": "match" if all(checks.values()) else "mismatch",
        "app": str(app),
        "bundle_identifier": info.get("CFBundleIdentifier"),
        "release_id": info.get("HyperReleaseID"),
        "build_id": info.get("HyperBuildID"),
        "team_identifier": signature.get("TeamIdentifier"),
        "bundle_cdhash": signature.get("CDHash"),
        "executable_sha256": executable_sha256,
        "pid": pid,
        "command": command,
        "running_cdhash": process_cdhash,
        "checks": checks,
    }
    return report, all(checks.values())


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True, type=Path)
    arguments = parser.parse_args()
    try:
        report, passed = inspect(arguments.app.resolve())
    except (OSError, subprocess.CalledProcessError, ValueError) as error:
        report = {"status": "fail", "app": str(arguments.app), "error": str(error)}
        passed = False
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
