# <Feature> TLA+ spec

## Question

One sentence. Name the bug class, not the feature.

## Scope and assumptions

- Nodes, items, and constants used by the model.
- Failure model: crash, timeout, duplicate delivery, reorder, partition, clock skew.
- What is deliberately not modeled, and why.

### Environment assumption audit

Check each row against code or config. Status is Modeled, Enforced, or
Residual risk. Missing evidence is residual risk.

| Class | Assumption in this model | Status | Evidence |
| --- | --- | --- | --- |
| Delivery | | | |
| Atomicity | | | `src/...:line` |
| Initial state and carryover | | | |
| Crash and persistence | | | |
| Time | | | |
| Configuration and scale | | | |
| Unmodeled neighbors | | | |
| Property intent | | | mutation that makes it fail |

## Model

| Action | Code | Commit point | Notes |
| --- | --- | --- | --- |
| `Init` | | | |
| `Claim` | `src/...` | lock, transaction, or write that makes it visible | |
| `Complete` | `src/...` | | |

## Properties

- `TypeOK`: every variable stays in its intended domain.
- Safety: nothing bad happens. Name the invariant.
- Liveness: something good eventually happens. Name the fairness assumption.

## Run

```bash
# With warpspec (fast CPU / Metal / CUDA checker, if installed)
warpspec check <Feature>.tla --json

# Portable CI baseline with a local tla2tools.jar
java -cp tla2tools.jar tlc2.TLC -config <Feature>.cfg <Feature>.tla

# Or with the agent's TLA+ skill TLC runner
bash <skill-dir>/scripts/tlc <Feature>.tla
```

## Results

- Checker engine and backend (for example: `warpspec` Metal/CPU, or `TLC` 1.8.0).
- Pass or counterexample.
- States generated, distinct states, search depth.
- The shortest trace, if a property failed.

## Findings

- Root cause in code, not only in the model.
- Regression test added.
- Design or constraint changed.

## Conformance

Level reached: mapping table / regression test / trace validation / runtime
invariants.

```bash
# Trace validation, if set up
bash <skill-dir>/scripts/tlc-trace <Feature>Trace.tla <Feature>Trace.cfg run.ndjson
```

- Logs checked and result (ACCEPTED / REJECTED).
- Mutated log that is REJECTED, to show the check is not vacuous.
- Silent (unlogged) actions, if any.

## What this does not prove

- Bounded constants or bounded search depth.
- Every audit row marked Residual risk.
- Code paths not covered by the conformance level above.
- Follow-up models that are still needed.
