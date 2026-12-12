# QsSwiftBench

Standalone benchmark harness for `QsSwift` / `QsObjC`.

## Scenarios

- `list`: large comma-list decode payload.
- `deep`: deep decode key path payload (`foo[p][p]...`).
- `perf`: encode deep snapshot parity matrix (Swift + ObjC bridge).
- `perf-decode`: decode C1/C2/C3 snapshot parity matrix (Swift + ObjC bridge).
- `scaling`: decode/encode workloads at sizes 250…32k (repeated keys, `a[]` pushes, sequential, reversed and sparse
  indices, nested lists, conflicts, soft overflow, strict limits, object input), printed as a Markdown table with the
  ratio to the size a quarter as large (≈4 when linear). The timed region includes constructing the input and
  releasing the result. One warm-up precedes each workload, followed by three samples at each size. Override with
  `SIZES=1000,4000,16000 RUNS=5 BUDGET_MS=3000 ONLY=duplicates .build/release/QsSwiftBench scaling`.
  Use `ONLY='comma a='` for one comma-separated field. The strict rejection case must throw at the last append.
  The duplicate accumulator identity and limit tests in `DecodeMergeLimitTests` guard against copying each prefix
  without relying on wall-clock time. For a release scaling check outside the test suite, run
  `CHECK_SCALING=1 SIZES=1000,4000,16000 RUNS=5 ONLY=duplicates .build/release/QsSwiftBench scaling`.
  It fails if a 4× input increase takes over 10× as long at size 4000 or higher, or no such comparison ran.

`perf` uses:
- depths: `2000`, `5000`, `12000`
- iterations: `20`, `20`, `8`
- statistic: median of `7` samples

## Quick start

```bash
cd Bench
swift build -c release

# Decode micro benches
.build/release/QsSwiftBench list
N=5000 .build/release/QsSwiftBench deep

# Encode deep snapshot (Swift + ObjC bridge)
.build/release/QsSwiftBench perf

# Decode snapshot (C1/C2/C3, Swift + ObjC bridge)
.build/release/QsSwiftBench perf-decode
```

## Snapshot compare workflow

Run repeated snapshots and emit a JSON summary:

```bash
./scripts/perf_compare.sh --scenario encode --runs 3 --output /tmp/qs_swift_perf_encode.json
./scripts/perf_compare.sh --scenario decode --runs 3 --output /tmp/qs_swift_perf_decode.json
```

Compare against committed baseline:

```bash
./scripts/perf_compare.sh \
  --scenario encode \
  --runs 3 \
  --output /tmp/qs_swift_perf_encode.json \
  --compare ./baselines/encode_deep_snapshot_baseline.json

./scripts/perf_compare.sh \
  --scenario decode \
  --runs 3 \
  --output /tmp/qs_swift_perf_decode.json \
  --compare ./baselines/decode_snapshot_baseline.json
```

Baseline file:
- `./baselines/encode_deep_snapshot_baseline.json`
- `./baselines/decode_snapshot_baseline.json`

## Optional perf guardrail tests

These tests are opt-in and intended for release mode.

```bash
QS_ENABLE_PERF_GUARDRAILS=1 SWIFT_DETERMINISTIC_HASHING=1 swift test -c release -q \
  --filter PerformanceGuardrail
```

Debug override:

```bash
QS_ENABLE_PERF_GUARDRAILS=1 QS_PERF_ALLOW_DEBUG=1 SWIFT_DETERMINISTIC_HASHING=1 swift test -q \
  --filter PerformanceGuardrail
```

Tolerance override (`20` by default):

```bash
QS_PERF_REGRESSION_TOLERANCE_PCT=25 QS_ENABLE_PERF_GUARDRAILS=1 SWIFT_DETERMINISTIC_HASHING=1 swift test -c release -q \
  --filter PerformanceGuardrail
```

## Makefile helpers

```bash
make help
make clean
make reset
make profile
make perf-snapshot
make perf-compare
```
