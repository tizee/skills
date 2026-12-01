---
name: perf-rewrite
description: Make a hot kernel dramatically faster by changing its data representation or control structure instead of micro-tuning it. Covers representation transposition, solver-synthesized bit layouts (Z3/SAT/CSP), breaking serial dependency chains for instruction-level parallelism, and differential verification against a reference oracle. Use when code is too slow, when optimizing a parser, validator, scanner, decoder, encoder, tokenizer, or serializer, and when the user mentions throughput, latency, hot loops, branchless code, lookup tables, magic constants, SIMD-free speedups, or wants a portable fast fallback.
---

# perf-rewrite

Make a hot kernel faster by removing work, not by tuning it. The usual win is a
different representation of the same state: one lookup plus one ALU op per
element, a shorter dependency chain, or no per-element work at all.

When the shape of a fast implementation is known but its constants are not, state
the shape as constraints and let a solver find the constants. This inverts the
usual order. The human declares what "fast" means; the machine searches for a
structure that satisfies the declaration.

The worked case in [references/case-utf8-dfa.md](references/case-utf8-dfa.md) is a
13-state UTF-8 validator that fits its whole transition function into twelve
`uint32_t` constants. It beats the classic scalar DFA by about 8.5x and stays
within 2.6x of SIMD. Both numbers are measured, not quoted. The design is
orlp's [A Better UTF-8 Automaton](https://orlp.net/blog/utf8-dfa/); the case file
reproduces it and records its limits.

## Scope gate

Use this skill only when all four conditions hold.

1. One function or loop dominates a benchmark you can run.
2. The hot path reads small symbols -- bytes, 16-bit code units, characters --
   and the per-symbol work is a small automaton, a table lookup, or a bit test.
3. A slower implementation exists that you trust, or you can write one in under
   an hour. That implementation is the oracle.
4. You expect at least 2x. Below 2x, compiler flags, data layout, and allocation
   usually dominate.

If a condition fails, name the failed condition and stop. Route elsewhere:
build flags and PGO to the language skill, ownership to the language skill,
concurrency to `tlaplus`, API shape to `system-design-doc`, and cold-path
cleanup to `kiss`.

A rewrite that is 1.3x faster but twice as hard to review is a net loss. Say so.

## Execution order

Each phase has a gate. Do not advance on a guess.

0. Freeze the benchmark.
1. Classify the bottleneck.
2. Audit the representation.
3. Compute the information budget.
4. Synthesize the constants.
5. Break the dependency chain.
6. Verify against the oracle.
7. Report with two baselines.

## Phase 0 -- Freeze the benchmark

Without a fixed benchmark, every later number is noise.

- Pin the input distribution. Validation speed depends on the mix: mostly ASCII
  is not the same workload as mostly CJK. Record the mix in the report.
- Pin the machine, compiler, flags, and buffer size.
- Record the baseline throughput and the variance. If variance is above 5%,
  fix the benchmark before you optimize.
- Keep a correctness oracle: the slow implementation, plus a test that compares
  the two on shared inputs. The oracle is the specification.

Rules for measurement: warm up, take the minimum of at least 20 runs, prevent
dead-code elimination by consuming the result, and report GB/s plus the command
to reproduce. Details in
[references/verification-oracle.md](references/verification-oracle.md).

Gate: a baseline number you can reproduce twice.

## Phase 1 -- Classify the bottleneck

The three classes need different fixes, and only two of them belong here.

| Symptom | Likely class | Fix |
| --- | --- | --- |
| ns per element grows linearly and never saturates | dependency latency | Phase 5 |
| redundant work per element, branches, table sizes | work per element | Phases 2-4 |
| throughput drops when the input grows past L1/L2 | memory | layout, blocking, not this skill |
| flat profile, many small costs | allocation, flags, API | not this skill |

Measure the dependency chain directly: count the operations that depend on the
previous element. In the UTF-8 case, a byte-at-a-time DFA has 32 dependent steps
per 32-byte block, so the chain, not the instruction count, is the limit.

Gate: one named class, backed by a number.

## Phase 2 -- Audit the representation

Ask what the same state could look like if the hot operation were one lookup and
one ALU op. Read
[references/representation-audit.md](references/representation-audit.md) and
walk the five transforms there:

1. Transpose the table: `(State x Symbol) -> State` becomes `Symbol -> (State -> State)`.
2. Choose the numbering: make a transition an identity such as `>> (s & 31)`.
3. Pack fields into one word, allowing overlap.
4. Augment the state with values you would otherwise recompute.
5. Precompute a bitmask that replaces a comparison.

Gate: a written before/after shape for the hot operation, with the data
dependency removed named explicitly.

## Phase 3 -- Compute the information budget

Do the arithmetic before you write code.

```
naive_bits = states * ceil(log2(states))
budget     = register width in bits
gap        = naive_bits - budget
```

If `gap <= 0`, the packing is free and the work is mechanical. If `gap > 0`, the
gap is the design problem: find slack, do not assume the design is impossible.
Slack comes from unused state values, overlapping fields, and values that only
need to be "not valid" rather than distinct.

The UTF-8 case: 13 states x 4 bits = 52 bits against a 32-bit budget. Modulo 32
forces 5-bit fields, which makes it worse. The design recovers the gap by
overlapping fields and by replacing "error state" with "any of 20 invalid
values", checked by one bitmap shift.

Arithmetic and failure modes in
[references/information-budget.md](references/information-budget.md).

Gate: a number for the gap, and a named source of slack.

## Phase 4 -- Synthesize the constants

Write the constraints, run the solver, keep the generator.

Three constraint families:

1. Correctness: each (state, symbol class) maps to the right successor.
2. Shape: offsets are distinct and below the register width.
3. Closure: values outside the valid set stay outside under every transition.

Z3 does this in about 15 minutes for UTF-8. Budget the solve time as a one-time
cost; the runtime gain is free after that.

Non-negotiable discipline:

- Commit the generator script, not only the constants.
- Generate a header from the script; never hand-edit the output.
- Re-run the generator in CI and diff the header.
- Verify the emitted table with the oracle before you benchmark it.

Template and pitfalls in
[references/solver-synthesis.md](references/solver-synthesis.md).

Gate: a checked-in generator that reproduces the checked-in table byte for byte.

## Phase 5 -- Break the dependency chain

A serial automaton retires one symbol per dependent step. When the kernel is
latency-bound, extra work is free and latency is not.

- Add a synchronization state that absorbs continuation symbols.
- Overlap consecutive chunks by the maximum symbol width (4 bytes for UTF-8).
- Run k independent chains and merge.
- Prove the overlap is safe: exactly one chain validates each shared region, and
  an error inside the overlap cannot be swallowed by the other chain.

Cost accounting: 32 bytes in 18 dependent steps instead of 32 is 1.78x on paper.
Measure the rest; the model tells you where the ceiling is, not where you land.

Safety argument and limits in
[references/ilp-dependency.md](references/ilp-dependency.md).

Gate: a written argument for why the overlap cannot hide an error.

## Phase 6 -- Verify against the oracle

A bit-twiddling rewrite needs more testing than the code it replaces, not less.

- Exhaustive small inputs: every 1-, 2-, and 3-symbol string (16.8M cases for
  bytes) catches overlong forms, surrogates, and range boundaries.
- Differential fuzzing on longer inputs against the reference implementation.
- Semantic edge cases: empty input, truncation at every offset, error position,
  and return values (valid prefix length, partial state, error code).
- Undefined behavior: mask every shift count, check signed overflow, check
  alignment and aliasing, and state endianness assumptions.
- Sanitizers: run the whole suite under ASan and UBSan.

Gate: the fast path and the oracle agree on every case, and the suite is in the
tree.

## Phase 7 -- Report with two baselines

One number is marketing. Two numbers are evidence.

| Baseline | Purpose |
| --- | --- |
| The simple implementation you replaced | Shows the gain from this work |
| The best available implementation (library, SIMD) | Shows the remaining gap |

Report the machine, the compiler and flags, the input distribution, the exact
command, and the caveats. State what the fast path does not handle: a missing
ASCII fast path, a compiler extension, a hardware assumption, a one-time solver
cost.

In the UTF-8 case that reads: 8.5x over the classic scalar DFA, 2.6x slower than
simdutf, no ASCII fast path, GNU range initializers in the table literal.

## Anti-patterns

- Rewriting before profiling. You will optimize the wrong loop.
- Unrolling to hide a dependency chain. The chain is still there; only Phase 5
  shortens it.
- Copying a constants table without its generator. The table becomes an
  unreviewable artifact.
- Treating solver output as source of truth. The oracle is the source of truth;
  the solver proposes.
- Benchmarking one input distribution and calling it a speedup.
- Deleting the reference implementation. Without it, the fast path has no spec.
- Recording an error position that the state cannot reconstruct. If you merge
  states, you lose the ability to report where the input broke and how far to
  back up.
- Relying on unspecified behavior: shift counts, endianness, unaligned access,
  or strict aliasing.

## References

| Topic | File |
| --- | --- |
| Five representation transforms and how to choose one | [references/representation-audit.md](references/representation-audit.md) |
| Bit budget arithmetic, slack sources, when packing fails | [references/information-budget.md](references/information-budget.md) |
| Z3 constraint template, solve-time control, generator discipline | [references/solver-synthesis.md](references/solver-synthesis.md) |
| Dependency-chain model, synchronization state, overlap safety | [references/ilp-dependency.md](references/ilp-dependency.md) |
| Oracle construction, exhaustive tests, UB audit, benchmark hygiene | [references/verification-oracle.md](references/verification-oracle.md) |
| UTF-8 DFA case with reproducible harness and measured numbers | [references/case-utf8-dfa.md](references/case-utf8-dfa.md) |

## Resolve constraints

Higher-priority user instructions, repository `AGENTS.md`/`CLAUDE.md`, ABI and
wire-format freezes, and platform requirements win over this skill. When a
repository already has an optimized kernel, match its structure and conventions
before applying the transforms here.
