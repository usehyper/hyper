#!/usr/bin/env python3
"""Verify the machine-observable portion of the Gate A native voice proof."""

from __future__ import annotations

import argparse
import hashlib
import json
import plistlib
import sys
from collections import defaultdict
from pathlib import Path
from typing import Any


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    if not path.exists():
        return rows
    for number, raw in enumerate(path.read_text().splitlines(), start=1):
        if not raw.strip():
            continue
        try:
            value = json.loads(raw)
        except json.JSONDecodeError as error:
            raise ValueError(f"{path.name}:{number}: invalid JSON: {error}") from error
        if not isinstance(value, dict):
            raise ValueError(f"{path.name}:{number}: expected a JSON object")
        rows.append(value)
    return rows


def latest_turn_snapshots(rows: list[dict[str, Any]]) -> dict[str, dict[str, Any]]:
    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for row in rows:
        turn_id = row.get("turn_id")
        if isinstance(turn_id, str) and turn_id:
            grouped[turn_id].append(row)

    latest: dict[str, dict[str, Any]] = {}
    for turn_id, snapshots in grouped.items():
        # Snapshots are emitted monotonically as each boundary becomes known.
        # Prefer the row with the greatest number of measured boundaries and
        # preserve file order as the tie breaker.
        latest[turn_id] = max(
            enumerate(snapshots),
            key=lambda item: (
                sum(value is not None for key, value in item[1].items() if key.endswith("_ms")),
                item[0],
            ),
        )[1]
    return latest


def longest_airpods_route_duration_ms(
    rows: list[dict[str, Any]],
    *,
    maximum_sample_gap_ms: int = 10_000,
) -> int:
    longest = 0
    run_started_at: float | None = None
    previous_observed_at: float | None = None
    valid_rows = sorted(
        (
            row for row in rows
            if isinstance(row.get("observed_unix_ms"), (int, float))
        ),
        key=lambda row: row["observed_unix_ms"],
    )
    for row in valid_rows:
        observed_at = float(row["observed_unix_ms"])
        is_airpods = (
            "airpods" in str(row.get("default_input", "")).lower()
            and "airpods" in str(row.get("default_output", "")).lower()
        )
        if not is_airpods:
            run_started_at = None
            previous_observed_at = None
            continue
        if (
            run_started_at is None
            or previous_observed_at is None
            or observed_at - previous_observed_at > maximum_sample_gap_ms
        ):
            run_started_at = observed_at
        previous_observed_at = observed_at
        longest = max(longest, int(observed_at - run_started_at))
    return longest


def read_bundle_identity(evidence_dir: Path) -> tuple[dict[str, Any], dict[str, bool]]:
    info_path = evidence_dir / "bundle-info.plist"
    digest_path = evidence_dir / "bundle-executable.sha256"
    build_identity_path = evidence_dir / "bundle-build-identity.json"
    capture_start_digest_path = evidence_dir / "capture-start-executable.sha256"
    capture_start_codesign_path = evidence_dir / "codesign-details.txt"
    capture_final_codesign_path = evidence_dir / "codesign-details.final.txt"

    info: dict[str, Any] = {}
    if info_path.exists():
        value = plistlib.loads(info_path.read_bytes())
        if not isinstance(value, dict):
            raise ValueError("bundle-info.plist: expected a dictionary")
        info = value

    executable_digest = ""
    if digest_path.exists():
        fields = digest_path.read_text().strip().split()
        if fields:
            executable_digest = fields[0].lower()

    capture_start_digest = ""
    if capture_start_digest_path.exists():
        fields = capture_start_digest_path.read_text().strip().split()
        if fields:
            capture_start_digest = fields[0].lower()
    start_digest_required = bool(capture_start_digest)

    def read_cdhash(path: Path) -> str:
        if not path.exists():
            return ""
        for line in path.read_text().splitlines():
            if line.startswith("CDHash="):
                return line.removeprefix("CDHash=").strip().lower()
        return ""

    capture_start_cdhash = read_cdhash(capture_start_codesign_path)
    capture_final_cdhash = read_cdhash(capture_final_codesign_path)
    start_codesign_required = capture_start_codesign_path.exists()

    build_identity: dict[str, Any] | None = None
    if build_identity_path.exists():
        value = json.loads(build_identity_path.read_text())
        if not isinstance(value, dict):
            raise ValueError("bundle-build-identity.json: expected an object")
        build_identity = value

    embedded_build_id = info.get("HyperBuildID")
    identity_required = isinstance(embedded_build_id, str) and bool(embedded_build_id)
    identity_consistent = not identity_required
    if identity_required and build_identity is not None:
        identity_consistent = all((
            build_identity.get("build_id") == embedded_build_id,
            build_identity.get("release_id") == info.get("HyperReleaseID"),
            build_identity.get("source_digest") == info.get("HyperSourceDigest"),
            str(build_identity.get("version")) == str(info.get("CFBundleShortVersionString")),
            str(build_identity.get("build_number")) == str(info.get("CFBundleVersion")),
        ))

    checks = {
        "signed_bundle_metadata_captured": (
            info.get("CFBundleIdentifier") == "com.hyper.core-island"
            and len(executable_digest) == hashlib.sha256().digest_size * 2
            and all(character in "0123456789abcdef" for character in executable_digest)
        ),
        "embedded_build_identity_consistent_if_present": identity_consistent,
        "capture_start_executable_consistent_if_present": (
            not start_digest_required or capture_start_digest == executable_digest
        ),
        "capture_codesign_consistent": (
            not start_codesign_required
            or (
                bool(capture_start_cdhash)
                and capture_start_cdhash == capture_final_cdhash
            )
        ),
    }
    report = {
        "bundle_identifier": info.get("CFBundleIdentifier"),
        "version": info.get("CFBundleShortVersionString"),
        "build_number": info.get("CFBundleVersion"),
        "build_id": embedded_build_id,
        "release_id": info.get("HyperReleaseID"),
        "source_digest": info.get("HyperSourceDigest"),
        "executable_sha256": executable_digest,
        "embedded_build_identity_present": identity_required,
        "capture_start_executable_sha256": capture_start_digest or None,
        "capture_start_cdhash": capture_start_cdhash or None,
        "capture_final_cdhash": capture_final_cdhash or None,
    }
    return report, checks


def read_runtime_identity(evidence_dir: Path) -> tuple[dict[str, Any], dict[str, bool]]:
    start_path = evidence_dir / "capture-start-running-process.json"
    final_path = evidence_dir / "capture-final-running-process.json"
    if not start_path.exists() or not final_path.exists():
        return {
            "capture_start": None,
            "capture_final": None,
        }, {
            "running_process_identity_captured": False,
            "running_process_stable_during_capture": False,
            "running_process_matched_bundle_at_start": False,
            "running_process_matched_bundle_at_finish": False,
        }

    start = json.loads(start_path.read_text())
    final = json.loads(final_path.read_text())
    if not isinstance(start, dict) or not isinstance(final, dict):
        raise ValueError("running process evidence must contain JSON objects")

    start_matches = (
        start.get("status") == "match"
        and start.get("running_cdhash") == start.get("bundle_cdhash")
        and start.get("checks", {}).get("running_path_matches_bundle") is True
    )
    final_matches = (
        final.get("status") == "match"
        and final.get("running_cdhash") == final.get("bundle_cdhash")
        and final.get("checks", {}).get("running_path_matches_bundle") is True
    )
    stable = all((
        start.get("pid") == final.get("pid"),
        start.get("running_cdhash") == final.get("running_cdhash"),
        start.get("executable_sha256") == final.get("executable_sha256"),
        start.get("release_id") == final.get("release_id"),
    ))
    checks = {
        "running_process_identity_captured": True,
        "running_process_stable_during_capture": stable,
        "running_process_matched_bundle_at_start": start_matches,
        "running_process_matched_bundle_at_finish": final_matches,
    }
    return {"capture_start": start, "capture_final": final}, checks


def verify(evidence_dir: Path) -> tuple[dict[str, Any], bool]:
    bundle_identity, bundle_checks = read_bundle_identity(evidence_dir)
    runtime_identity, runtime_checks = read_runtime_identity(evidence_dir)
    latency_rows = read_jsonl(evidence_dir / "latency-snapshots.jsonl")
    performance_rows = read_jsonl(evidence_dir / "run-performance.jsonl")
    unique_performance_rows = list({
        json.dumps(row, sort_keys=True, separators=(",", ":")): row
        for row in performance_rows
    }.values())
    route_rows = read_jsonl(evidence_dir / "audio-route-samples.jsonl")
    turns = latest_turn_snapshots(latency_rows)
    voice_turns = [row for row in turns.values() if row.get("input") == "voice"]
    started_spoken_turns = [
        row for row in voice_turns
        if row.get("input_to_first_speech_ms") is not None
    ]
    completed_turns = [
        row for row in voice_turns
        if row.get("input_to_speech_finished_ms") is not None
    ]
    barge_in_turns = [
        row for row in voice_turns
        if isinstance(row.get("barge_in_to_listening_ms"), (int, float))
        and row["barge_in_to_listening_ms"] >= 0
    ]
    post_barge_in_completed_turns = [
        row for row in barge_in_turns
        if row.get("input_to_speech_finished_ms") is not None
    ]
    airpods_route_rows = [
        row for row in route_rows
        if "airpods" in str(row.get("default_input", "")).lower()
        and "airpods" in str(row.get("default_output", "")).lower()
        and isinstance(row.get("observed_unix_ms"), (int, float))
    ]
    airpods_route_duration_ms = longest_airpods_route_duration_ms(route_rows)

    checks = {
        **bundle_checks,
        **runtime_checks,
        "two_unique_voice_turns": len(voice_turns) >= 2,
        "long_form_capture_at_least_60_seconds": any(
            isinstance(row.get("voice_capture_duration_ms"), (int, float))
            and row["voice_capture_duration_ms"] >= 60_000
            for row in voice_turns
        ),
        "automatic_endpoint_observed": any(
            isinstance(row.get("endpointer_silence_ms"), (int, float))
            and row["endpointer_silence_ms"] >= 0
            for row in voice_turns
        ),
        "first_response_reached_spoken_output": len(started_spoken_turns) >= 1,
        "barge_in_to_listening_observed": len(barge_in_turns) >= 1,
        "post_interruption_spoken_turn_finished": len(post_barge_in_completed_turns) >= 1,
        "completed_turn_has_full_latency_chain": len(post_barge_in_completed_turns) >= 1 and all(
            all(row.get(key) is not None for key in (
                "input_to_first_token_ms",
                "input_to_response_commit_ms",
                "input_to_first_speech_ms",
                "input_to_speech_finished_ms",
            ))
            for row in post_barge_in_completed_turns
        ),
        "airpods_input_and_output_observed": len(airpods_route_rows) >= 1,
        "airpods_route_observed_for_60_seconds": airpods_route_duration_ms >= 60_000,
        "two_distinct_model_performance_records": len(unique_performance_rows) >= 2,
        "model_metrics_complete": len(unique_performance_rows) >= 2 and all(
            isinstance(row.get("model"), str)
            and bool(row["model"])
            and isinstance(row.get("prompt_tokens"), int)
            and row["prompt_tokens"] > 0
            and isinstance(row.get("completion_tokens"), int)
            and row["completion_tokens"] > 0
            and isinstance(row.get("completion_tokens_per_second"), (int, float))
            and row["completion_tokens_per_second"] > 0
            and isinstance(row.get("first_token_ms"), (int, float))
            and row["first_token_ms"] >= 0
            for row in unique_performance_rows[-2:]
        ),
    }

    report = {
        "machine_evidence_status": "pass" if all(checks.values()) else "fail",
        "checks": checks,
        "bundle_identity": bundle_identity,
        "runtime_identity": runtime_identity,
        "counts": {
            "latency_snapshots": len(latency_rows),
            "unique_turns": len(turns),
            "voice_turns": len(voice_turns),
            "completed_spoken_turns": len(completed_turns),
            "post_barge_in_completed_turns": len(post_barge_in_completed_turns),
            "model_performance_records": len(performance_rows),
            "distinct_model_performance_records": len(unique_performance_rows),
            "audio_route_samples": len(route_rows),
            "airpods_route_samples": len(airpods_route_rows),
        },
        "airpods_route_duration_ms": airpods_route_duration_ms,
        "voice_turns": voice_turns,
        "model_performance": unique_performance_rows,
        "human_acceptance_still_required": [
            "The first utterance remained one coherent turn through pauses and correction.",
            "Speech contained no gaps, duplicate sentences, voice changes, or clipped final words.",
            "Barge-in felt immediate and the second turn preserved conversation meaning.",
        ],
    }
    return report, all(checks.values())


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("evidence_dir", type=Path)
    arguments = parser.parse_args()
    try:
        report, passed = verify(arguments.evidence_dir)
    except (OSError, ValueError) as error:
        report = {"machine_evidence_status": "fail", "error": str(error)}
        passed = False
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
