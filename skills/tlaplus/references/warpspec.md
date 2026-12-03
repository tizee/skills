# High-performance checking with warpspec

`warpspec` is an early-alpha explicit-state TLA+ model checker that compiles a
spec and its `.cfg` into fixed-size bit-packed `no_std` Rust, then runs BFS on
all CPU cores, an NVIDIA GPU (CUDA), or an Apple Silicon GPU (Metal). When it
accepts a spec, its distinct states, generated states, search depth, and exit
codes match TLC 1.8.0.

Treat `warpspec` as the fast engine and TLC (`scripts/tlc`) as the reference
oracle. Because `warpspec` is early-stage and covers a finite, statically
packable subset of TLA+, fall back to TLC whenever `warpspec` refuses a spec,
leaves assumptions unchecked, or behaves unexpectedly.

## Install

Prebuilt releases (`v0.1.0+`, Linux x86_64/arm64, macOS arm64, Windows x64):

```bash
curl -LSfs https://github.com/praveenperera/warpspec/releases/latest/download/install.sh | sh
# or run without installing:
npx warpspec check Spec.tla --json
# or install globally via npm:
npm install -g warpspec
```

Apple Silicon Metal backend (macOS 15+, merged on `master` ahead of `v0.2.0`;
requires Rust 1.89+):

```bash
cargo install --git https://github.com/praveenperera/warpspec warpspec tla-gpu-gen
```

Prerequisites:

- **CPU runner**: Rust 1.88+ (`cargo`) and a C compiler. Compiled runners are
  cached under `~/.cache/warpspec` (first run builds shared driver crates;
  subsequent spec edits rebuild in ~1-3 s; unchanged specs start immediately).
- **Apple Silicon Metal** (macOS 15+): compiles lowered MSL in-process in
  ~0.05-0.3 s with no Java and no `rustc` for safety checks. Reconstructing a
  counterexample trace on a violation still builds the CPU runner (needs
  `cargo`). Inside a sandboxed shell, Metal's shader compiler may fail to write
  to `com.apple.metalfe` under `/var/folders/.../C/` (`Operation not permitted`)
  and fall back to CPU; run unsandboxed for Metal, or pass `--cpu` explicitly.
- **NVIDIA CUDA**: CUDA 12.8+ driver and `cuda-oxide` (`cargo xtask build
  install-oxide` in a checkout). First GPU run per spec compiles PTX, which can
  take seconds to minutes.

## Engine and backend matrix

| Backend | Safety | Liveness (`WF`/`SF`) | Trace validation (`tlc-trace`) | Best for |
| --- | --- | --- | --- | --- |
| `warpspec` Metal (macOS 15+) | Yes | Falls back to CPU | No | Fast local iteration and large safety checks on Apple Silicon |
| `warpspec` CUDA (NVIDIA) | Yes | Falls back to CPU | No | Very large safety checks (10M-2B+ states) |
| `warpspec` CPU (all cores) | Yes | Yes (in RAM, no `SYMMETRY`) | No | Medium/large safety + liveness, `--dfid`, `--simulate`, `--continue`, `--compact`, `--spill`, `--checkpoint` |
| TLC (`scripts/tlc`) | Yes | Yes | Yes (`scripts/tlc-trace`) | Reference oracle, trace validation, `VIEW`/`POSTCONDITION`, unsupported constructs, portable CI baseline |

Default behavior of `warpspec check`: uses Metal on macOS 15+ (when built with
Metal) or CUDA when an NVIDIA GPU + `cuda-oxide` are present, and falls back to
all CPU cores with a note when a check is GPU-ineligible. Pass `--cpu` or
`--gpu` to force a backend (`--gpu` stops with a diagnostic instead of falling
back).

## Common commands

```bash
# Default run (auto GPU/CPU, structured JSON for scripts and agents)
warpspec check Spec.tla --json

# Explicit config path
warpspec check Spec.tla Spec.cfg --json

# Safety-only on GPU for a spec that also defines liveness PROPERTIES
warpspec check --skip-liveness Spec.tla --json

# Force CPU (all cores) or specific thread count
warpspec check --cpu --threads 8 Spec.tla --json

# Scale past default 2^27-slot (1 GiB) table
warpspec check --slots 2^28 Spec.tla --json          # 8 B/slot (2^k, max 2^32)
warpspec check --compact 2^26 Spec.tla --json        # ~6 B/state (CPU/CUDA)
warpspec check --compact 2^26 --spill /tmp/ws --spill-ram 8G Spec.tla --json

# Bounded / exploratory modes (CPU only)
warpspec check --dfid 12 Spec.tla --json             # depth-first iterative deepening
warpspec check --simulate --num-traces 10000 --depth 100 Spec.tla --json
warpspec check --continue Spec.tla --json            # find all failing invariants in one pass

# Pause/resume long CPU safety runs (Ctrl-C/SIGTERM exits 3)
warpspec check --checkpoint /tmp/ws-ckpt Spec.tla --json
warpspec check --recover /tmp/ws-ckpt Spec.tla --json
```

`CommunityModules`, `TLCExt`, `Randomization`, `Bags`, and TLAPS proof modules
are built in; pass `--lib DIR` only for local extra modules.

## Exit codes and JSON fields

| Exit | `result` | Meaning | Next move |
| ---: | --- | --- | --- |
| `0` | `ok` | No error found in the explored state space | Check `unchecked_assumptions`; validate the spec (mutation + coverage) |
| `10` | `error` | `ASSUME` is false (`error.kind = "assumption"`) | Fix the constants in `.cfg` or the `ASSUME` |
| `11` | `deadlock` | Deadlock (`trace` has shortest path) | Inspect `trace`, fix the model/code, or set `CHECK_DEADLOCK FALSE` |
| `12` | `violation` | Safety invariant, initial, or action property failed (`trace` on invariants) | Inspect `trace`; fix the design or code |
| `13` | `violation` | Temporal liveness property failed (`violation.lasso` + `lasso_trace`) | Inspect `lasso_trace` (`stem`, `cycle`, `back_to`); check fairness |
| `75` | `error` | `encoding_overflow`: successor value outgrew its bit width or action eval failed | Bound the variable in `TypeOK`/`CONSTRAINT`, raise `--int-bits N` (1-32), or verify with TLC |
| `76` | `error` | Invariant evaluation error (e.g. failed `Assert`, out-of-domain read) | Inspect `trace` and `error.hint` |
| `3` | `paused` | `--checkpoint` run paused on signal | Resume with `--recover DIR` |
| `1` | `stopped` | `generation`, `capacity`, `build`, `gpu_unavailable`, or `usage` | See rules below |

Key `--json` fields to inspect:

- `mode`: `"exhaustive"`, `"dfid"`, or `"simulate"`.
- `stats`: `distinct`, `generated`, `depth`, `seconds`, `distinct_per_s` (and
  `stats.dfid` under `--dfid`). Confirm `distinct > 1` so the model is not
  vacuous.
- `trace`: array of `{state, action, vars, tla}` for safety/deadlock failures.
- `lasso_trace`: `{stem, cycle, back_to}` for liveness failures.
- `violations`: populated under `--continue` with per-invariant failing state
  counts and shortest traces.
- `unchecked_assumptions`: list of `ASSUME` expressions the generator could not
  evaluate statically. **If non-empty, the pass holds only if those assumptions
  are TRUE; verify them with `scripts/tlc` or rewrite them as constant
  expressions.**
- `gpu_ineligible`: `null` when checked on GPU or asked for `--cpu`; otherwise
  lists `{backend, outcome, blockers}` where each blocker names the variable,
  property, or flag (with file/line/column) and the exact `hint` to make it
  GPU-eligible.

## Writing dual-engine (and GPU/Metal-friendly) specs

Specs that follow the skill's normal modeling rules usually compile cleanly in
`warpspec` as well. Four habits maximize compatibility and Metal eligibility:

1. **Write explicit `TypeOK` conjuncts.** Give every variable a finite domain
   (`x \in 0..N`, `f \in [D -> R]`, `m \in SUBSET Msgs`). Avoid leaving types
   implicit.
2. **Bound sequence lengths explicitly.** For `s \in Seq(S)`, add
   `Len(s) <= k` in `TypeOK` (or an invariant). On Metal, each packed variable
   must fit in 64 bits (no `u128`); if a sequence is too wide, `gpu_ineligible`
   prints the exact `Len(v) <= k` bound that fits.
3. **Bound counters and clocks.** Use `0..N` in `TypeOK` or a `CONSTRAINT`.
   Unbounded integers default to 5 bits (`--int-bits N` widens up to 32) and
   stop with exit `75` if exceeded.
4. **Separate safety and liveness when scaling.** Check safety at larger
   constants on GPU (with `--skip-liveness` or a safety-only `.cfg`), and check
   liveness on CPU at smaller constants without `SYMMETRY`.

## Mandatory fallback rules to TLC

Switch to `bash scripts/tlc` (and state why in the report) when any of these
happen:

1. **Generation refusal (`exit 1`, `error.kind = "generation"`).** Common
   causes: `VIEW`, `POSTCONDITION`, `_PERIODIC`, dynamic/unbounded value shapes
   (`Seq(Seq(Node))`), runtime recursion, or `TLCGet`/`TLCSet` side effects. Do
   not contort a clear spec just to please the compiler when TLC checks it in
   seconds.
2. **Trace validation.** Always run `scripts/tlc-trace` (uses TLC `TLCGet` /
   `TLCSet` / `PrintT`).
3. **`unchecked_assumptions` is non-empty.** Run `scripts/tlc` to confirm the
   `ASSUME`s hold.
4. **Invariants on `CONSTRAINT`-pruned successors.** `warpspec` prunes
   successors that violate `CONSTRAINT` or `ACTION_CONSTRAINT` before checking
   invariants, whereas TLC checks invariants on those successors before pruning
   them. If your invariant must catch a bad state right at the constraint
   boundary, verify with TLC.
5. **Early-alpha sanity check.** If a verdict or counterexample looks
   unexpected, cross-check a small-constant run with `scripts/tlc`.
