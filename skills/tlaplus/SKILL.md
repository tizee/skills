---
name: tlaplus
description: Model-check concurrent, stateful, and failure-prone designs with TLA+ (TLC and GPU/multi-core CPU warpspec). Use whenever the user mentions TLA+, TLC, warpspec, formal verification, model checking, invariants, liveness, race conditions, distributed protocols, retries, timeouts, queues, idempotency, or cross-device sync, or asks to prove that a design cannot lose, duplicate, or reorder messages. Also use to review whether an existing spec still matches the code, to audit what a passing model really assumes, or to set up trace validation between a spec and the implementation. Also use proactively when changing code that coordinates concurrent workers, background jobs, caches, leases, or multi-step workflows, even if the user does not ask for a spec -- a small TLA+ model often finds the bug faster than another round of tests. Do not use for pure algorithm proofs (use Lean) or simple sequential code.
---

# TLA+ model checking

Use TLA+ to find design bugs that tests miss: races, lost or duplicated messages, stale leases, non-idempotent retries, and deadlocks. The checker (TLC or `warpspec`) explores the interleavings of a small model exhaustively (or samples them in simulation) and returns a concrete trace when a property fails.

The deliverable is not a pretty spec. It is a runnable model, the properties you checked, and either a counterexample trace or a bounded pass with its assumptions stated.

## Decide whether TLA+ is the right tool

Use it when the bug depends on ordering or failure:

- concurrent workers, locks, leases, leader election
- queues, retries, timeouts, visibility timeouts, idempotency
- message loss, duplication, reordering, partitions
- cross-device or cross-service sync, cache coherence
- multi-step workflows with partial failure (saga, 2PC)
- protocols where "it works on the happy path" is not enough

Skip it when:

- the bug is a pure function or algorithm error: use property tests, or Lean for a proof
- the bug is a type or shape error: use the compiler, types, or a schema
- the bug is single-threaded control flow: use tests or a debugger
- the model would need to mirror implementation details: raise the abstraction or use runtime verification

Read `references/triage.md` when the choice is unclear.

## Cheaper constraints first

TLA+ is one layer of a quality system, not the first line. Before writing a spec, ask:

1. Can a type, schema, or API signature make the bad state unrepresentable?
2. Can a lint rule, CI check, or database constraint reject it?
3. Can a deterministic test reproduce it?
4. Only then: is the remaining risk an interleaving or failure-ordering problem?

This order matters. A spec that proves a design the codebase cannot express is wasted work. Fix the codebase and the enforceable constraints first. Use TLA+ for behavior that static analysis cannot express.

## The loop

### Step 0: Write the question in one sentence

Name the bug class before you write a line of TLA+.

- Good: "Can two workers process the same job after a visibility timeout?"
- Good: "Can a device that reconnects receive the same notification twice?"
- Bad: "Verify the notification system."

If you cannot name the question, stop. A spec without a question becomes a second implementation with no owner.

### Step 1: Build the smallest model

Model the protocol, not the code.

- **State variables**: only what the property needs. Messages are tokens, not payloads. Time is an ordering or a boolean, not milliseconds.
- **Actions**: one atomic step each. Name them after the real operations (`Claim`, `Complete`, `Retry`, `Crash`). Comment the code function each action maps to.
- **Environment**: include only failures that can produce the bug class: crash, timeout, duplicate delivery, reorder, partition, clock skew.
- **Constants**: start with 2-3 nodes and 1-2 items. Small scopes find shallow bugs quickly.
- **TypeOK**: always add it. It catches modeling mistakes such as a variable becoming the wrong shape.

Atomicity is a modeling decision. If you merge "claim" and "remove from queue" into one action, you hide the race between them. Model the real commit point, not the operation you wish were atomic. When code is available, read it to find the commit points; do not take the user's prose description of atomicity on trust.

### Step 2: Write properties before running

- **Safety**: nothing bad happens. `NoDoubleClaim`, `NoLostNotification`, `AtMostOneLeader`.
- **Liveness**: something good eventually happens. `EventuallyDone`, `EventuallyDelivered`. Liveness needs fairness; without it, TLC reports a stuttering trace that may not be a real bug.
- **TypeOK**: every variable stays in its intended domain.

Prefer properties that a reviewer can read without knowing the actions. Avoid properties that merely restate the next-state relation.

### Step 3: Run the model checker

Use **two complementary engines**: `warpspec` (early-alpha compiled Rust / GPU checker, 10x-4,000x faster on large models, native `--json`) and **TLC** (`scripts/tlc`, the reference Java oracle).

| Situation | Engine |
| --- | --- |
| `warpspec` installed, finite-state safety or liveness check | `warpspec check Spec.tla --json` (uses Metal on macOS 15+ or CUDA for safety; falls back to all CPU cores for liveness) |
| `warpspec` not installed, refuses a construct (exit `1`), reports non-empty `unchecked_assumptions`, or early-alpha sanity check | `bash scripts/tlc Spec.tla` |
| Trace validation (`SpecTrace.tla`) | Always `bash scripts/tlc-trace` (requires TLC `TLCGet`/`TLCSet`/`PrintT`) |

Fast path with `warpspec` (read `references/warpspec.md` for install, Metal/CUDA details, scaling flags, and JSON fields):

```bash
warpspec check specs/notifications/Notify.tla --json
warpspec check --skip-liveness specs/notifications/Notify.tla --json   # safety-only on GPU
warpspec check --cpu specs/notifications/Notify.tla --json             # force multi-core CPU
```

Reference path with TLC (downloads `tla2tools.jar` into the user cache on first use and keeps metadata out of the repository; use the absolute path to `scripts/tlc` if your working directory is not the skill directory):

```bash
bash scripts/tlc specs/notifications/Notify.tla
bash scripts/tlc --workers 1 specs/notifications/Notify.tla specs/notifications/Notify.cfg
bash scripts/tlc --workers auto spec.tla          # larger models, less deterministic traces
bash scripts/tlc --simulate --depth 100 --timeout 60 spec.tla # random traces, stop on timeout
bash scripts/tlc --timeout 120 spec.tla          # requires the timeout command
```

Exit codes (shared between TLC 1.8.0 and `warpspec`):

| Code | Meaning | Next move |
| --- | --- | --- |
| 0 | No error found in the explored state space | If using `warpspec`, confirm `unchecked_assumptions` is empty (else check with TLC); validate the spec |
| 10 | An `ASSUME` is false | Fix the constants or the assumption |
| 11 | Deadlock | Decide whether the terminal state is legal; if not, fix the model or code |
| 12 | Safety invariant violated | Read the trace; this is the usual deliverable |
| 13 | Temporal property violated | Read the trace / `lasso_trace`; check fairness and the liveness property |
| 75 | `warpspec` encoding overflow / action eval error | Bound the variable in `TypeOK`/`CONSTRAINT`, raise `--int-bits`, or verify with TLC |
| 76 | `warpspec` invariant evaluation error | Read the trace and `error.hint` (failed `Assert`, out-of-domain read) |
| 1 | `warpspec` tool, capacity, or generation refusal | Check `error.kind`: raise `--slots`/`--compact` for capacity, or fall back to `scripts/tlc` for `generation` |
| 150/151/255 | TLC parse, semantic, or config error | Read the first error; check the module name, config name, and constants |
| other | Checker error | Read the first `Error:` line or JSON `error`; the exit code alone is not enough |

### Step 4: Read the counterexample

TLC prints each state with its variable values and the action that produced it. Find the first state where the property fails. The action that led there is the suspect.

Map the trace to real code:

- Which function or line implements each action?
- Which interleaving does the trace represent? Two workers, a timeout, a reconnect, a crash?
- Is the model wrong (an impossible interleaving) or is the code wrong (a real bug)?

If the model is wrong, fix the model and rerun. Do not weaken the property to make the model pass.

### Step 5: Validate the spec before trusting a green run

A passing TLC run proves only that the model satisfies the properties under the stated assumptions. Validate the spec itself:

- **Mutation test**: remove the guard, dedupe check, or fencing token and rerun. If the property still passes, the property is vacuous or the model never exercises the bug. Restore the mutation after the test.
- **Coverage probe**: add a temporary invariant that is the negation of "all interesting behaviors were reached" (duplicate delivery, crash inside the transaction, the skip path). Run TLC; a violation is the good outcome. Remove the probe before the final run.
- **Coverage**: every action fired; the state count is more than 1; the search depth is plausible. A one-state model proves nothing.
- **Assumptions**: constants are bounded, fairness is intentional, and `CHECK_DEADLOCK` matches the design. Run the environment assumption audit below.
- **Abstraction**: the bug you fear must be representable. If the model cannot express the bad interleaving, it cannot find it.

#### Environment assumption audit

Published formal-verification failures (https://formalverification.fail/) rarely come from the checker. They come from a spec that says the wrong thing, from an environment assumption the real system breaks, or from unverified code next to the verified part. A model that is friendlier than production passes for the wrong reason. Check each row against the code or the configuration, not against the design doc:

| Class | Ask | Example failure |
| --- | --- | --- |
| Delivery | Can messages be lost, duplicated, reordered, or delayed past a timeout? | Chapar assumed reliable delivery; duplicate packets broke causal order |
| Atomicity | Is each action one atomic step in code? Look for read-then-write across an `await`, a released lock, a goroutine, or two transactions | HashiCorp Raft model assumed atomic steps; concurrent heartbeats diverged |
| Initial state and carryover | Does the code start where `Init` starts? Counters, sessions, caches, or leases carried across a handshake, restart, or failover | SSH Terrapin: the proof assumed sequence counters start at zero |
| Crash and persistence | What survives a crash? Unflushed writes, partial writes, restart from a stale snapshot | FSCQ: the proved spec allowed an old file length after sync |
| Time | Timeouts, clock skew, a GC pause while a lease holder still acts | Common: a paused lease holder writes after its lease expired |
| Configuration and scale | Membership change mid-protocol; production config outside the model's constants or options | seL4 crashed in configurations the proof did not cover |
| Unmodeled neighbors | Wrappers, SDK retries, broker redelivery, the database isolation level actually configured | Yxv6: the bug was in the unverified FUSE wrapper |
| Property intent | Does each property say what the user means, and can it fail? | A proof checked `+` where the code used `*`; a rule that was vacuously true |

Give every row one status:

- **Modeled**: name the action or constant that represents it.
- **Enforced**: cite the code or config (`path:line`) that makes the assumption true.
- **Residual risk**: neither. Put it in the report's "What this does not prove" list.

There is no "unknown". Missing evidence is residual risk. If a row turns up a behavior the model forbids but the code allows, add it to the model and rerun before you report a pass.

Simulation is not exhaustive and does not stop at `--depth`; it keeps generating traces until it is interrupted or reaches coverage. It is useful for safety traces, not for liveness proofs. Always pair it with `--timeout` when you want a quick look. For an exhaustive search with a bound, add a state `CONSTRAINT` to the `.cfg` (for example, `CONSTRAINT DepthBound` with `DepthBound == clock < 8`). State the bound in the README.

### Step 6: Map the result back to code

- Fix the root cause in code, not only in the spec.
- Add a regression test that reproduces the interleaving: two workers, a pause between claim and complete, a timeout, a reconnect.
- If the fix changes the design, update the spec first, then the code. Keep them in sync.
- Record the mapping in the README: action -> code function and commit point, invariant -> database constraint or test.
- Choose a conformance level and state it in the report: mapping table only, regression test, trace validation, or runtime invariants. A mapping table is a claim; only trace validation checks that real executions are behaviors of the spec. When the spec passes and the team will rely on it, set up trace validation: log one NDJSON event per action at its commit point, copy `templates/SpecTrace.tla`, and run `bash scripts/tlc-trace SpecTrace.tla SpecTrace.cfg run.ndjson` (exit 0 accepted, 1 rejected). Then mutate one log line and show it is rejected. Read `references/conformance.md` for the steps and traps.

### Step 7: Commit the spec with the code

Keep the spec next to the code it describes:

```
specs/<feature>/
├── <Feature>.tla
├── <Feature>.cfg
└── README.md
```

The README must state:

- the question and the bug class
- the model scope and assumptions
- state variables and actions, mapped to code
- safety and liveness properties
- how to run the spec
- the environment assumption audit table
- results: pass or counterexample, state counts, depth
- findings and code changes
- the conformance level reached
- what this does not prove: residual risks and silent assumptions

Run the spec in CI with small constants. A spec that is not executed is documentation, and documentation rots. If the full state space is too large, add a state `CONSTRAINT` to the `.cfg` and state the bound; run the deeper search locally.

Keep the spec runnable without the agent's local skill directory. Commit the raw `java -cp tla2tools.jar tlc2.TLC ...` command in the README or a Makefile target as the portable CI baseline, and optionally include `warpspec check ...` for fast local or larger-bound runs. The skill runner is a convenience, not a repository dependency.

## Reading a trace: queue example

```text
State 2: <Claim(w1, j1)>
/\ inFlight = {<<w1, j1>>}
/\ queue = {"j1"}

State 3: <Claim(w2, j1)>
/\ inFlight = {<<w1, j1>>, <<w2, j1>>}
/\ queue = {"j1"}
```

The trace below is from a buggy variant where `Claim` adds a job to `inFlight` but leaves it in `queue`. A second worker can claim the same job before the first completes. The root cause is not "the queue is slow"; it is that claim and removal are not one atomic step, and completion does not check a fencing token. Fix the commit point or add a fencing token that `Complete` must present.

This is the shape of a useful result: a short trace, a named interleaving, and a root-cause fix.

## Modeling rules

- **Bound everything.** Use `0..N`, not `Nat`. For `s \in Seq(S)`, add an explicit `Len(s) <= k` bound in `TypeOK` or an invariant so both TLC and `warpspec` (including Metal's 64-bit word limit) can pack the state.
- **Abstract payloads.** Model a message as an id or a small record. Do not model JSON, strings, or timestamps unless the property depends on them.
- **Prefer sets and functions.** `[Node -> State]` is clearer than parallel variables, and `EXCEPT` keeps updates local.
- **Use symmetry for interchangeable nodes.** `SYMMETRY Symmetry` with a permutation set cuts the state space. Only use it when the nodes are truly symmetric.
- **Keep fairness narrow.** `WF_vars(Next)` is a blunt instrument. Prefer fairness on the actions that must progress.
- **Use `ASSUME` for constants.** Encode "at least one worker" or "quorum is a majority" as an assumption, not a comment.
- **Add `TypeOK`.** Write explicit `v \in S` conjuncts for every variable; it catches modeling errors early and lets `warpspec` derive compact bit-packed layouts.
- **Name actions after code.** A trace is easier to map back when `Claim` and `Complete` match the function names.

## Verification discipline

- **A green run is not a proof of the code.** It is a proof of the model, under the model's assumptions. State those assumptions, and end every report with what the run does not prove.
- **Do not weaken an invariant to get green.** That is the formal-verification equivalent of deleting a failing test. If the invariant is wrong, explain why and change it deliberately.
- **Spend effort on verification, not generation.** Budget time to run TLC, read traces, mutate the model, and map findings back. A spec that is written but never run is prose.
- **Make the verification executable.** The script, the config, and the CI command are part of the deliverable. A reviewer must be able to rerun the result.
- **Earn trust with evidence.** Show the trace, the command, and the exit code. Do not claim "verified" without a run.
- **Fix the root cause.** A counterexample is a design signal, not a prompt to add a retry or a sleep.
- **Complement runtime verification.** TLA+ models design. Run the app, inspect logs, use DevTools, and take screenshots for implementation behavior. Neither layer replaces the other.

## TLA+ or Lean?

| Question | Tool |
| --- | --- |
| Can these concurrent actions interleave badly? | TLA+ / TLC |
| Can this protocol lose, duplicate, or reorder a message? | TLA+ / TLC |
| Can two leaders be active at once? | TLA+ / TLC |
| Is this pure algorithm correct for all inputs? | Lean, Coq, or property tests |
| Is this data structure's invariant preserved? | Lean or property tests |
| Does this implementation match the design? | Trace validation (`scripts/tlc-trace`), regression tests, runtime checks |

Read `references/triage.md` for the full decision table. Do not use TLA+ to prove a sorting algorithm; do not use Lean to find a lease-renewal race.

## References

| File | Read it when |
| --- | --- |
| `references/syntax.md` | You need exact TLA+ syntax, operators, config keys, or common errors |
| `references/patterns.md` | You need a starting shape for queues, retries, fan-out, leases, caches, or sagas |
| `references/pitfalls.md` | A run is slow, green but suspicious, or the trace is hard to interpret |
| `references/triage.md` | You are unsure whether TLA+, Lean, tests, or runtime checks fit |
| `references/conformance.md` | You need to connect a spec to running code, set up trace validation, or review whether an existing spec still matches the code |
| `references/warpspec.md` | You want faster CPU/Metal/CUDA model checking with `warpspec`, `--json` output, scaling flags, or fallback rules to TLC |

Templates live in `templates/`. Copy `templates/Spec.tla` and `templates/Spec.cfg` to start a new spec, then replace the example actions. Copy `templates/SpecTrace.tla` and `templates/SpecTrace.cfg` for trace validation. Copy `templates/README.md` for the spec report.
