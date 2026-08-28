#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/verify-native-cutover-readiness.sh --candidate-app APP [--rollback-app APP] [--live-app APP]

Performs a read-only preflight for a signed Core candidate. It verifies
the current source identity, embedded release metadata, signing continuity, the
exact currently launched app, and an exact rollback bundle when supplied. A
missing rollback is reported explicitly rather than substituted. It does not
stop, copy, replace, or launch an application.
EOF
}

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
candidate_app=''
rollback_app=''
live_app="$root/dist/Core.app"

while (($#)); do
  case "$1" in
    --candidate-app) candidate_app="${2:?--candidate-app requires a value}"; shift 2 ;;
    --rollback-app) rollback_app="${2:?--rollback-app requires a value}"; shift 2 ;;
    --live-app) live_app="${2:?--live-app requires a value}"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

[[ -n "$candidate_app" ]] || { usage >&2; exit 2; }
[[ -d "$candidate_app" ]] || { printf 'Missing candidate app: %s\n' "$candidate_app" >&2; exit 1; }
if [[ -n "$rollback_app" && ! -d "$rollback_app" ]]; then
  printf 'Missing rollback app: %s\n' "$rollback_app" >&2
  exit 1
fi
[[ -d "$live_app" ]] || { printf 'Missing live app: %s\n' "$live_app" >&2; exit 1; }

for executable in codesign plutil pgrep ps python3 shasum; do
  command -v "$executable" >/dev/null || {
    printf 'Required executable is unavailable: %s\n' "$executable" >&2
    exit 2
  }
done

codesign --verify --deep --strict "$candidate_app"
codesign --verify --deep --strict "$live_app"
if [[ -n "$rollback_app" ]]; then
  codesign --verify --deep --strict "$rollback_app"
fi

candidate_info="$(mktemp)"
live_info="$(mktemp)"
candidate_signature="$(mktemp)"
live_signature="$(mktemp)"
rollback_info="$(mktemp)"
rollback_signature="$(mktemp)"
trap 'rm -f "$candidate_info" "$live_info" "$candidate_signature" "$live_signature" "$rollback_info" "$rollback_signature"' EXIT
plutil -convert json -o "$candidate_info" "$candidate_app/Contents/Info.plist"
plutil -convert json -o "$live_info" "$live_app/Contents/Info.plist"
codesign -dv --verbose=4 "$candidate_app" > "$candidate_signature" 2>&1
codesign -dv --verbose=4 "$live_app" > "$live_signature" 2>&1
if [[ -n "$rollback_app" ]]; then
  plutil -convert json -o "$rollback_info" "$rollback_app/Contents/Info.plist"
  codesign -dv --verbose=4 "$rollback_app" > "$rollback_signature" 2>&1
fi

candidate_executable="$candidate_app/Contents/MacOS/CoreIsland"
live_executable="$live_app/Contents/MacOS/CoreIsland"
candidate_executable_sha256="$(shasum -a 256 "$candidate_executable" | awk '{print $1}')"
live_executable_sha256="$(shasum -a 256 "$live_executable" | awk '{print $1}')"
rollback_executable_sha256=''
if [[ -n "$rollback_app" ]]; then
  rollback_executable="$rollback_app/Contents/MacOS/CoreIsland"
  rollback_executable_sha256="$(shasum -a 256 "$rollback_executable" | awk '{print $1}')"
fi
current_source_digest="$($root/scripts/compute-source-identity.sh)"
candidate_cdhash="$(sed -n 's/^CDHash=//p' "$candidate_signature" | head -n 1)"
live_cdhash="$(sed -n 's/^CDHash=//p' "$live_signature" | head -n 1)"
candidate_team="$(sed -n 's/^TeamIdentifier=//p' "$candidate_signature" | head -n 1)"
live_team="$(sed -n 's/^TeamIdentifier=//p' "$live_signature" | head -n 1)"
rollback_cdhash=''
rollback_team=''
if [[ -n "$rollback_app" ]]; then
  rollback_cdhash="$(sed -n 's/^CDHash=//p' "$rollback_signature" | head -n 1)"
  rollback_team="$(sed -n 's/^TeamIdentifier=//p' "$rollback_signature" | head -n 1)"
fi

running_pid="$(pgrep -x CoreIsland | head -n 1 || true)"
[[ -n "$running_pid" ]] || {
  printf 'CoreIsland is not currently running\n' >&2
  exit 1
}
running_command="$(ps -p "$running_pid" -o command=)"
case "$running_command" in
  "$live_executable"*) ;;
  *)
    printf 'Running CoreIsland is not the declared live app\nexpected: %s\nactual:   %s\n' \
      "$live_executable" "$running_command" >&2
    exit 1
    ;;
esac

running_cdhash="$(python3 - "$running_pid" <<'PY'
import ctypes
import sys

pid = int(sys.argv[1])
libc = ctypes.CDLL('/usr/lib/libSystem.B.dylib', use_errno=True)
digest = (ctypes.c_ubyte * 20)()
if libc.csops(pid, 5, ctypes.byref(digest), 20) != 0:
    error = ctypes.get_errno()
    raise OSError(error, 'Could not read the running CoreIsland CDHash')
print(bytes(digest).hex())
PY
)"

export candidate_info live_info rollback_info candidate_executable_sha256 live_executable_sha256 \
  rollback_executable_sha256 current_source_digest candidate_cdhash live_cdhash rollback_cdhash \
  candidate_team live_team rollback_team running_cdhash running_pid running_command \
  candidate_app live_app rollback_app
python3 - <<'PY'
import json
import os
import sys

candidate = json.load(open(os.environ["candidate_info"]))
live = json.load(open(os.environ["live_info"]))
rollback = None
if os.environ["rollback_app"]:
    rollback = json.load(open(os.environ["rollback_info"]))
identity_path = os.path.join(os.environ["candidate_app"], "Contents", "Resources", "build-identity.json")
if not os.path.isfile(identity_path):
    raise SystemExit("Candidate is missing Resources/build-identity.json")
identity = json.load(open(identity_path))

source_digest = os.environ["current_source_digest"]
expected_build_id = f"core.source.sha256.{source_digest}"
checks = {
    "bundle_identifier_continuity": candidate.get("CFBundleIdentifier") == live.get("CFBundleIdentifier") == "com.hyper.core-island",
    "team_identifier_continuity": bool(os.environ["candidate_team"]) and os.environ["candidate_team"] == os.environ["live_team"],
    "candidate_differs_from_running": os.environ["candidate_cdhash"] != os.environ["running_cdhash"],
    "running_process_matches_declared_live_bundle": os.environ["running_cdhash"] == os.environ["live_cdhash"],
    "rollback_matches_running_process": all((
        rollback is not None,
        rollback and rollback.get("CFBundleIdentifier") == live.get("CFBundleIdentifier"),
        os.environ["rollback_team"] == os.environ["live_team"],
        os.environ["rollback_cdhash"] == os.environ["running_cdhash"],
    )),
    "source_identity_current": candidate.get("HyperSourceDigest") == source_digest,
    "build_identity_current": candidate.get("HyperBuildID") == expected_build_id,
    "embedded_identity_consistent": all((
        identity.get("build_id") == candidate.get("HyperBuildID"),
        identity.get("release_id") == candidate.get("HyperReleaseID"),
        identity.get("source_digest") == candidate.get("HyperSourceDigest"),
        str(identity.get("version")) == str(candidate.get("CFBundleShortVersionString")),
        str(identity.get("build_number")) == str(candidate.get("CFBundleVersion")),
    )),
    "candidate_cdhash_present": bool(os.environ["candidate_cdhash"]),
    "live_cdhash_present": bool(os.environ["live_cdhash"]),
}
if not checks["running_process_matches_declared_live_bundle"]:
    status = "normalization_required"
elif not checks["rollback_matches_running_process"]:
    status = "exact_rollback_required"
elif all(checks.values()):
    status = "ready_for_explicit_native_cutover_approval"
else:
    status = "fail"
report = {
    "status": status,
    "mutation_performed": False,
    "checks": checks,
    "candidate": {
        "app": os.environ["candidate_app"],
        "build_id": candidate.get("HyperBuildID"),
        "release_id": candidate.get("HyperReleaseID"),
        "source_digest": candidate.get("HyperSourceDigest"),
        "executable_sha256": os.environ["candidate_executable_sha256"],
        "cdhash": os.environ["candidate_cdhash"],
        "team_identifier": os.environ["candidate_team"],
    },
    "live": {
        "app": os.environ["live_app"],
        "pid": int(os.environ["running_pid"]),
        "executable_sha256": os.environ["live_executable_sha256"],
        "cdhash": os.environ["live_cdhash"],
        "team_identifier": os.environ["live_team"],
        "running_cdhash": os.environ["running_cdhash"],
    },
    "rollback": ({
        "app": os.environ["rollback_app"],
        "executable_sha256": os.environ["rollback_executable_sha256"],
        "cdhash": os.environ["rollback_cdhash"],
        "team_identifier": os.environ["rollback_team"],
    } if os.environ["rollback_app"] else None),
}
print(json.dumps(report, indent=2, sort_keys=True))
sys.exit(0 if all(checks.values()) else 1)
PY
