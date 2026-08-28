from __future__ import annotations

import importlib.util
import json
import plistlib
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).parents[1] / "verify-gate-a-voice.py"
SPEC = importlib.util.spec_from_file_location("verify_gate_a_voice", SCRIPT)
assert SPEC and SPEC.loader
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


def write_jsonl(path: Path, rows: list[dict[str, object]]) -> None:
    path.write_text("".join(json.dumps(row) + "\n" for row in rows))


class GateAVoiceVerifierTests(unittest.TestCase):
    def fixture(self, *, finished_second_turn: bool = True, airpods_duration_ms: int = 62_000) -> Path:
        root = Path(tempfile.mkdtemp())
        (root / "bundle-info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "com.hyper.core-island",
            "CFBundleShortVersionString": "0.1.0",
            "CFBundleVersion": "1",
            "HyperBuildID": "core.source.sha256.abc123",
            "HyperReleaseID": "core.0.1.0.1.abc123",
            "HyperSourceDigest": "abc123",
        }))
        (root / "bundle-executable.sha256").write_text("a" * 64 + "  CoreIsland\n")
        (root / "capture-start-executable.sha256").write_text("a" * 64 + "  CoreIsland\n")
        (root / "codesign-details.txt").write_text("Identifier=com.hyper.core-island\nCDHash=abc123\n")
        (root / "codesign-details.final.txt").write_text("Identifier=com.hyper.core-island\nCDHash=abc123\n")
        (root / "bundle-build-identity.json").write_text(json.dumps({
            "build_id": "core.source.sha256.abc123",
            "release_id": "core.0.1.0.1.abc123",
            "source_digest": "abc123",
            "version": "0.1.0",
            "build_number": "1",
        }))
        runtime_identity = {
            "status": "match",
            "app": "/Applications/Core.app",
            "release_id": "core.0.1.0.1.abc123",
            "executable_sha256": "a" * 64,
            "pid": 1234,
            "bundle_cdhash": "abc123",
            "running_cdhash": "abc123",
            "checks": {"running_path_matches_bundle": True},
        }
        (root / "capture-start-running-process.json").write_text(json.dumps(runtime_identity))
        (root / "capture-final-running-process.json").write_text(json.dumps(runtime_identity))
        write_jsonl(root / "latency-snapshots.jsonl", [
            {
                "turn_id": "voice-long",
                "input": "voice",
                "voice_capture_duration_ms": 61_000,
                "input_to_first_token_ms": 900,
                "input_to_response_commit_ms": 1_800,
                "input_to_first_speech_ms": 1_200,
                "input_to_speech_finished_ms": None,
            },
            {
                "turn_id": "voice-barge-in",
                "input": "voice",
                "voice_capture_duration_ms": 4_000,
                "endpointer_silence_ms": 1_100,
                "barge_in_to_listening_ms": 80,
                "input_to_first_token_ms": 700,
                "input_to_response_commit_ms": 1_500,
                "input_to_first_speech_ms": 1_000,
                "input_to_speech_finished_ms": 3_000 if finished_second_turn else None,
            },
        ])
        write_jsonl(root / "run-performance.jsonl", [
            {
                "model": "Qwen3.8-27B",
                "prompt_tokens": 100,
                "completion_tokens": 20,
                "completion_tokens_per_second": 100.0,
                "first_token_ms": 300,
            },
            {
                "model": "Qwen3.8-27B",
                "prompt_tokens": 120,
                "completion_tokens": 25,
                "completion_tokens_per_second": 105.0,
                "first_token_ms": 280,
            },
        ])
        route_samples = [
            {
                "observed_unix_ms": 1_000 + elapsed,
                "default_input": "Rob's AirPods Pro",
                "default_output": "Rob's AirPods Pro",
            }
            for elapsed in range(0, airpods_duration_ms, 2_000)
        ]
        route_samples.append({
            "observed_unix_ms": 1_000 + airpods_duration_ms,
            "default_input": "Rob's AirPods Pro",
            "default_output": "Rob's AirPods Pro",
        })
        write_jsonl(root / "audio-route-samples.jsonl", route_samples)
        return root

    def test_interrupted_first_response_and_completed_second_response_pass(self) -> None:
        report, passed = MODULE.verify(self.fixture())
        self.assertTrue(passed, report)
        self.assertTrue(report["checks"]["barge_in_to_listening_observed"])
        self.assertEqual(report["counts"]["completed_spoken_turns"], 1)

    def test_missing_post_interruption_completion_fails(self) -> None:
        report, passed = MODULE.verify(self.fixture(finished_second_turn=False))
        self.assertFalse(passed)
        self.assertFalse(report["checks"]["post_interruption_spoken_turn_finished"])

    def test_completion_on_unrelated_turn_does_not_satisfy_post_interruption(self) -> None:
        root = self.fixture(finished_second_turn=False)
        rows = [json.loads(line) for line in (root / "latency-snapshots.jsonl").read_text().splitlines()]
        rows[0]["input_to_speech_finished_ms"] = 3_200
        write_jsonl(root / "latency-snapshots.jsonl", rows)

        report, passed = MODULE.verify(root)

        self.assertFalse(passed)
        self.assertEqual(report["counts"]["completed_spoken_turns"], 1)
        self.assertEqual(report["counts"]["post_barge_in_completed_turns"], 0)
        self.assertFalse(report["checks"]["post_interruption_spoken_turn_finished"])

    def test_airpods_must_remain_observed_for_sixty_seconds(self) -> None:
        report, passed = MODULE.verify(self.fixture(airpods_duration_ms=59_999))
        self.assertFalse(passed)
        self.assertFalse(report["checks"]["airpods_route_observed_for_60_seconds"])

    def test_disconnected_airpods_intervals_are_not_added_together(self) -> None:
        root = self.fixture()
        first_interval = [
            {
                "observed_unix_ms": 1_000 + elapsed,
                "default_input": "Rob's AirPods Pro",
                "default_output": "Rob's AirPods Pro",
            }
            for elapsed in range(0, 30_001, 2_000)
        ]
        second_interval = [
            {
                "observed_unix_ms": 33_000 + elapsed,
                "default_input": "Rob's AirPods Pro",
                "default_output": "Rob's AirPods Pro",
            }
            for elapsed in range(0, 30_001, 2_000)
        ]
        write_jsonl(root / "audio-route-samples.jsonl", first_interval + [
            {
                "observed_unix_ms": 32_000,
                "default_input": "MacBook Pro Microphone",
                "default_output": "MacBook Pro Speakers",
            }
        ] + second_interval)

        report, passed = MODULE.verify(root)

        self.assertFalse(passed)
        self.assertEqual(report["airpods_route_duration_ms"], 30_000)
        self.assertFalse(report["checks"]["airpods_route_observed_for_60_seconds"])

    def test_duplicate_performance_projection_does_not_count_as_two_runs(self) -> None:
        root = self.fixture()
        performance_path = root / "run-performance.jsonl"
        first = json.loads(performance_path.read_text().splitlines()[0])
        write_jsonl(performance_path, [first, first])

        report, passed = MODULE.verify(root)

        self.assertFalse(passed)
        self.assertEqual(report["counts"]["model_performance_records"], 2)
        self.assertEqual(report["counts"]["distinct_model_performance_records"], 1)
        self.assertFalse(report["checks"]["two_distinct_model_performance_records"])

    def test_embedded_identity_mismatch_fails(self) -> None:
        root = self.fixture()
        identity_path = root / "bundle-build-identity.json"
        identity = json.loads(identity_path.read_text())
        identity["source_digest"] = "different"
        identity_path.write_text(json.dumps(identity))

        report, passed = MODULE.verify(root)

        self.assertFalse(passed)
        self.assertFalse(report["checks"]["embedded_build_identity_consistent_if_present"])

    def test_capture_start_executable_mismatch_fails(self) -> None:
        root = self.fixture()
        (root / "capture-start-executable.sha256").write_text("b" * 64 + "  CoreIsland\n")

        report, passed = MODULE.verify(root)

        self.assertFalse(passed)
        self.assertFalse(report["checks"]["capture_start_executable_consistent_if_present"])

    def test_capture_codesign_mismatch_fails(self) -> None:
        root = self.fixture()
        (root / "codesign-details.final.txt").write_text(
            "Identifier=com.hyper.core-island\nCDHash=different\n"
        )

        report, passed = MODULE.verify(root)

        self.assertFalse(passed)
        self.assertFalse(report["checks"]["capture_codesign_consistent"])

    def test_running_process_bundle_mismatch_fails(self) -> None:
        root = self.fixture()
        path = root / "capture-final-running-process.json"
        identity = json.loads(path.read_text())
        identity["status"] = "mismatch"
        identity["running_cdhash"] = "different"
        path.write_text(json.dumps(identity))

        report, passed = MODULE.verify(root)

        self.assertFalse(passed)
        self.assertFalse(report["checks"]["running_process_stable_during_capture"])
        self.assertFalse(report["checks"]["running_process_matched_bundle_at_finish"])


if __name__ == "__main__":
    unittest.main()
