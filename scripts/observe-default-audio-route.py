#!/usr/bin/env python3
"""Emit the current macOS default input/output route as JSON Lines."""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
from typing import Any, Iterator


def nested_items(items: list[dict[str, Any]]) -> Iterator[dict[str, Any]]:
    for item in items:
        yield item
        for key in ("_items", "spaudio_items"):
            children = item.get(key)
            if isinstance(children, list):
                yield from nested_items([child for child in children if isinstance(child, dict)])


def observe() -> dict[str, Any]:
    raw = subprocess.check_output(
        ["/usr/sbin/system_profiler", "SPAudioDataType", "-json"],
        stderr=subprocess.DEVNULL,
    )
    payload = json.loads(raw)
    default_input: str | None = None
    default_output: str | None = None
    for item in nested_items(payload.get("SPAudioDataType", [])):
        name = item.get("_name")
        if not isinstance(name, str) or not name:
            continue
        if item.get("coreaudio_default_audio_input_device") == "spaudio_yes":
            default_input = name
        if item.get("coreaudio_default_audio_output_device") == "spaudio_yes":
            default_output = name
    return {
        "observed_unix_ms": int(time.time() * 1_000),
        "default_input": default_input,
        "default_output": default_output,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--interval", type=float, default=0)
    arguments = parser.parse_args()
    if arguments.interval < 0:
        parser.error("--interval must be non-negative")

    try:
        while True:
            print(json.dumps(observe(), separators=(",", ":")), flush=True)
            if arguments.interval == 0:
                return 0
            time.sleep(arguments.interval)
    except KeyboardInterrupt:
        return 0
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError) as error:
        print(f"audio route observation failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
