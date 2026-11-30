# Model-code conformance

A green TLC run proves the model. This file covers how to connect the model to
the code that runs, so the proof keeps meaning something after the next
refactor.

Real formal-verification failures cluster at this boundary, not in the checker:
a verified Raft model assumed atomic steps that the Go code did not have; a
verified file system shipped a bug in its unverified FUSE wrapper; proofs held
for a model that no longer described the code (see
https://formalverification.fail/). Pick the cheapest level that covers the
risk, and say in the report which level you reached.

## Levels

| Level | What it gives | Cost | Use when |
| --- | --- | --- | --- |
| 0. Mapping table | Each action names its code function and commit point | Minutes | Always |
| 1. Regression test | The counterexample interleaving replayed against code | Hours | A counterexample was found |
| 2. Trace validation | Real executions are checked to be behaviors of the spec | A day | The spec passes and people will rely on it; the code will change |
| 3. Runtime invariants | Spec invariants asserted in code, run under stress or DST | Varies | The invariant is cheap to evaluate locally |

Level 0 without level 2 is a claim. Level 2 is the only level that detects
drift in a direction you did not anticipate.

## Trace validation

Idea: instrument the code to log one event per spec action, run the code
(tests, stress, deterministic simulation), then ask TLC whether the spec can
produce that exact sequence of events. A rejected log means the code did
something the model says is impossible: either a code bug or a model that no
longer describes the code. Both are findings.

### Steps

1. **Pick the events.** One event per spec action, named like the action. Log
   at the commit point (after the lock is taken, inside the transaction, after
   the write is durable), not at function entry. Logging at entry records
   intent, not effect.
2. **Log the nondeterministic choices.** Every value the action picks with
   `\E` (which worker, which job, which message) must be in the event. If you
   can, also log observed state after the step (`queueLen`, `term`).
3. **Get one total order.** The log must be a valid linearization:
   - single process: log under the same lock or transaction as the commit;
   - multiple processes: attach a logical clock (Lamport or vector) at the
     commit and merge by it.
   Do not sort by wall-clock time. Skew produces impossible orders and false
   rejections.
4. **Write NDJSON.** One JSON object per line, for example
   `{"event":"Claim","w":"w1","j":"i1"}`. Strings, integers, booleans,
   arrays (become sequences), and objects (become records) are supported.
   Field names must be TLA+ identifiers.
5. **Write the trace spec.** Copy `templates/SpecTrace.tla` and
   `templates/SpecTrace.cfg`. Edit `Matches(e)`: one disjunct per event type
   that calls the real action and pins every logged value. Use the constants
   of the run that produced the log.
6. **Run.**
   ```bash
   bash <skill-dir>/scripts/tlc-trace SpecTrace.tla SpecTrace.cfg run.ndjson
   ```
   `ACCEPTED` (exit 0) or `REJECTED` (exit 1) with the first unmatched event.
   Any other exit is a broken trace spec; read the TLC error.
7. **Prove the check is not vacuous.** Mutate one log: duplicate an event,
   swap two dependent events, or change an id. It must be `REJECTED`. If a
   mutated log is accepted, `Matches` is too loose.
8. **Run it in CI.** Log during the existing integration or DST tests and run
   `tlc-trace` on each log. Copy `scripts/tlc`, `scripts/trace2tla`, and
   `scripts/tlc-trace` into the repository so CI does not depend on the
   skill directory.

### Partial logs

If the code performs an action it cannot log (a library timeout, a broker
redelivery), define `Silent` in the trace spec as that action. Each silent
action widens what the check accepts and increases the state space. Prefer
logging over `Silent`. List every silent action in the README as a limit.

### Reading a rejection

- Look at the event before the unmatched one: the state after it is what the
  spec believed.
- Ask which side is wrong. If the code is right, the model is missing a
  behavior (a non-atomic step, a retry path, a failure): fix the model, then
  re-run the model check, because the new behavior can break a property.
- If the model is right, you found a code bug with a real reproduction.

## Runtime invariants

When a spec invariant can be evaluated from local state (`AtMostOneLeader`
per term from the leader's view, `processed` count never decreases), assert it
in code behind a debug or test flag. Run it under stress or deterministic
simulation testing (DST). Name the assertion after the TLA+ invariant.
