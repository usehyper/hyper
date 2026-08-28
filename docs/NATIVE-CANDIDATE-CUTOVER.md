# Core native candidate cutover

This is a procedure, not authorization. It deliberately contains no permanent
PID, hash, or candidate path: those values become stale as soon as source or a
running process changes. Generate a fresh acceptance packet for every cutover.

## Invariants

- Building, staging, preflighting, cutover, acceptance, and rollback are
  separate operations.
- A build must never overwrite a bundle from which Core is running.
- The candidate and rollback bundles must both be strictly signed.
- The rollback bundle must match the **running process CDHash**, not merely the
  executable currently found at the declared live path.
- Bundle identifier and signing-team continuity are required to preserve macOS
  permissions.
- No process is stopped and no declared live path is changed without explicit
  action-time approval.

## Build and stage without touching live

```bash
candidate="$PWD/dist/candidates/release-$(date -u +%Y%m%dT%H%M%SZ)/Core.app"
CORE_ISLAND_SIGNING_MODE=distribution \
CORE_ISLAND_APP_DIR="$candidate" \
./scripts/build-app.sh
./scripts/package-beta.sh --app "$candidate"
```

Distribution mode requires a `Developer ID Application` identity. The package
step requires the exact candidate path and refuses an implicit `dist/Core.app`,
preventing a stale bundle from being archived. The script refuses an explicit
output path if any Core process is executing from it.

Preserve an exact rollback bundle before requesting cutover. Its signature and
CDHash must match the running process. A copy of an on-disk bundle is not an
exact rollback if that path was rebuilt underneath the process.

## Read-only preflight

```bash
./scripts/verify-native-cutover-readiness.sh \
  --candidate-app "/absolute/path/to/Core.app" \
  --live-app "$PWD/dist/Core.app"
```

This inspection form reports a missing rollback explicitly. Add
`--rollback-app "/absolute/path/to/exact-running-rollback.app"` only when that
artifact exists; never supply a merely convenient previous build to make the
command run.

The only ready state is `ready_for_explicit_native_cutover_approval` with
`mutation_performed: false` and every check true. The report records candidate,
live-path, running-process, and rollback identities. A failure is evidence; do
not work around it by weakening the checks.

## Running/on-disk drift

If `running_process_matches_declared_live_bundle` is false, the bundle was
changed beneath a running process. Ordinary rollback-safe cutover is impossible
unless an exact copy of the running binary still exists.

In that state:

1. Do not call the on-disk bundle live or proven.
2. Do not stop the running process during inspection.
3. Search preserved signed candidates and previous bundles for an exact CDHash.
4. If none exists, report `normalization_required` and retain the best known
   previously proven signed bundle.
5. A one-time normalization restart requires explicit action-time approval and
   must name the signed target and the best-known rollback bundle. It is not an
   ordinary rollback-safe cutover and must not be described as one.

Gate A voice capture also fails closed in this state. Its start and final
evidence include the running PID, command, CDHash, signed-bundle CDHash, release
identity, and executable digest; the verifier requires that one matching
process remain stable for the full capture.

## Approved cutover procedure

Run only after a fresh passing preflight and explicit action-time approval:

1. Re-run the preflight and preserve its JSON output.
2. Gracefully stop only the verified Core PID.
3. Confirm that PID exited and no second Core process exists.
4. Copy the candidate to a uniquely named staging bundle beside the declared
   live app; verify signature, executable SHA-256, CDHash, build ID, release ID,
   bundle identifier, and signing team.
5. Rename the declared live bundle to a unique previous path. Never delete it.
6. Rename the verified staged candidate to the declared live path.
7. Launch the declared live path once.
8. Verify one PID, exact candidate CDHash, permission continuity, stable user,
   device, conversation, and mission coordinates, Core ingress, SSE activity,
   streamed text, phrase-aware speech, interruption, and no duplicate effect.
9. Run the current Gate A acceptance sequence from `core/docs/goal.md` and
   preserve the evidence packet.

## Rollback procedure

Rollback immediately if launch, permission continuity, transport, event
projection, speech, identity, or effect behavior is ambiguous:

1. Stop only the candidate Core PID and confirm it exited.
2. Rename the failed live bundle aside; do not delete it.
3. Restore the exact preflighted rollback bundle to the declared live path.
4. Strictly verify signature, SHA-256, CDHash, bundle identifier, and signing
   team again.
5. Launch once and verify identity, permissions, read-only reconciliation, and
   absence of duplicate or indeterminate effects.
6. Preserve candidate logs and ambiguous receipts; do not blindly retry work.

## Acceptance record

Record source/build/release identity, executable SHA-256, CDHash, signing team,
old/new PID, declared/staged/previous paths, permission state, user/device/
conversation/mission coordinates, backend correlation IDs, latency chain,
speech/interruption observations, and rollback decision. A successful launch
alone is not acceptance.
