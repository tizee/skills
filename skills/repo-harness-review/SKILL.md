---
name: repo-harness-review
description: >-
  Audit a repository's engineering harness to evaluate whether it can safely
  sustain high-throughput autonomous coding agents (hundreds or thousands of
  PRs per month at low rollback rates) without accumulating AI slop or stalling
  on human review. Read-only by default. Assesses the inverted pyramid of
  earned trust: enforced architecture boundaries and pattern hygiene,
  mechanical static constraints (types, opinionated lints, escape hatches),
  autonomous runtime and risk-tiered formal verification loops, parallel
  worktree isolation, and prose-rule debt in AGENTS.md/CLAUDE.md. Use whenever
  the user asks to evaluate a codebase's agent-readiness, software-factory
  readiness, engineering harness, or ability to scale AI coding agents safely
  — even if they only ask "is this repo ready for autonomous agents" or "how do
  we stop agents from generating slop here". Do not use for CLI UX
  (cli-agent-ux-review) or single PR review (clean-arch).
---

# Repo Harness Review

Audit a repository's engineering environment — its **harness** — to answer one
core question:

> If autonomous coding agents multiply PR volume 10x–100x tomorrow, does this
> repository's engineering harness catch slop and prevent collisions
> automatically, or does quality collapse onto human reviewers?

High-throughput autonomous coding (merging hundreds or thousands of PRs a month
at sub-1% rollback rates) is a **consequence**, not a switch you flip. Agents
earn trust through the environment you put around them, ordered as an **inverted
pyramid** from highest leverage to lowest:

1. **Codebase architecture & pattern hygiene** — agents imitate existing code;
   clean boundaries compound and sloppy patterns spread fast.
2. **Mechanical static constraints** — types, strict compilers, and opinionated
   lints ban footguns cheaply on every edit.
3. **Autonomous verification & observability** — fast, deterministic checks and
   runtime self-verification (plus formal verification where risk warrants it)
   remove human eyeballs as the serial merge bottleneck.
4. **Execution & concurrency isolation** — independent worktrees can build and
   test side by side without fighting over ports, databases, or global state.
5. **Prose rules last** (`AGENTS.md`, `CLAUDE.md`, comments) — unenforceable
   prose rots silently; every prose rule that could be a lint, type, or test is
   an unbuilt mechanical gate.

## Execution boundary

This review is **read-only by default**. Inspect source files, build/lint/CI
configs, test suites, instruction files, and `git log`. You may run
non-destructive, read-only inspection commands (`git log`, type-check, lint in
check mode, fast unit test runs when safe and bounded).

Do not edit, create, move, or delete project files. Do not run formatters or
linters in `--fix`/write mode, install dependencies, or mutate git state.
Why: an audit judges the harness as it exists today; modifying the repo mixes
findings with unrequested changes. Only an explicit user request authorizes
edits or remediation code.

## How to conduct the review

### 1. Orient in the repository

Identify what the repository builds (web app, backend service, desktop/Electron
app, library, monorepo, CLI), the language/runtime stack, package manager, CI
system, and approximate size. Note what kind of failures actually hurt users
(UI regressions, data corruption, concurrency races, API breakage, perf
regressions) so your verification critique matches real risk instead of generic
checklists.

### 2. Collect real evidence across the five harness layers

Read [references/harness-criteria.md](references/harness-criteria.md) for the
concrete inspection signals and commands across all five layers. Do not rely on
README claims or the mere existence of config files — inspect what is actually
enforced:

- **Layer 1 — Architecture, boundaries & contention**: Check whether module or
  layer boundaries are mechanically enforced (import-boundary lints, workspace
  crates, package visibility) vs. informal convention. Inspect `git log` (when
  git history is available) for high-contention hotspot files touched by
  unrelated features. Sample representative source files to spot toxic patterns
  that agents will copy.
- **Layer 2 — Static constraints, typed kernels, escape hatches & gate protection**: Inspect
  compiler/typecheck strictness, small typed kernels that encode global
  invariants (unrepresentable illegal states, safe HTML/SQL builders,
  exhaustiveness), lint rules that ban footgun APIs, diagnostic quality of
  custom rules, CI enforcement, escape-hatch density (`any`, `@ts-ignore`,
  `eslint-disable`, `noqa`, `type: ignore`, `#[allow]`, `nolint`), and
  **harness tamper protection** (whether `CODEOWNERS` or branch protection
  enforces per-path scrutiny tiers and prevents agents from passing CI by
  loosening `tsconfig`, lint configs, CI workflows, or test assertions).
- **Layer 3 — Autonomous verification, oracle strength, behavioral legibility & observability**:
  Inspect test suites, runtime verification harnesses (Playwright, DevTools,
  headless browser, CLI smoke tests, API harnesses, screenshot/log capture),
  **textual behavioral traces / expect tests** (plain-text state or output
  diffs that both close the agent loop and make behavioral changes legible to
  human reviewers), inner-loop speed, flakiness signals (real sleeps, live
  network calls, shared mutable state), **oracle strength** (whether tests
  prove user-visible correctness rather than mock-mirroring or tautological
  self-consistency, and whether fakes share a contract suite with real
  implementations), deterministic simulation (library-level clock/network
  doubles or whole-system DST for distributed systems), and whether high-risk
  subsystems warrant property tests, differential/reference-equivalence
  verification, or formal methods (TLA+ for concurrent/stateful protocols, Lean
  or Verus/Kani for core algorithms).
- **Layer 4 — Parallel worktree isolation**: Inspect bootstrap/setup scripts,
  port allocation, database/cache scoping, temp-file paths, and CI merge-queue
  readiness. Ask: if two agents work in sibling worktrees at the same time,
  what collides?
- **Layer 5 — Prose-rule debt**: Read `AGENTS.md`, `CLAUDE.md`, `.cursor/rules`,
  `CONTRIBUTING.md`, and high-signal warning comments (`DO NOT`, `NEVER`,
  `MUST`, `IMPORTANT`). Flag every prose rule that should be upgraded into a
  lint rule, type constraint, or automated test.

Run non-destructive checks when feasible and record exact commands and outcomes.
Keep **verified**, **failed**, and **unrun** clearly separated — never claim a
test suite is fast or deterministic if you did not run or inspect it.

### 3. Pick the verdict

Choose one of three verdicts based on what breaks first under 10x–100x
agent-driven PR volume:

- **`Factory-ready`**: Enforced architectural boundaries, tight static gates
  with controlled escape hatches, fast deterministic tests plus runtime
  self-verification, and parallel-safe local execution. Ready for high-volume
  autonomous PRs; focus findings on the next scaling ceiling.
- **`Human-gated`**: Basic tooling and tests exist, but critical safety checks,
  runtime behavior inspection, or merge confidence still depend on human review,
  manual testing, prose rules, or serial execution. Name the exact bottleneck
  that stalls first.
- **`Slop amplifier`**: Missing boundaries, weak or bypassed static checks,
  toxic precedent in the codebase, or broken/slow/missing verification. Scaling
  autonomous agents now will accelerate codebase decay faster than humans can
  clean it up; fix the foundation before adding automation.

### 4. Write the report

Use this exact structure so the repo owner sees the verdict, the first failure
mode, and the highest-leverage build order immediately:

```markdown
# Repo Harness Review: <repo-name>

## Verdict
**<Factory-ready | Human-gated | Slop amplifier>**

2–3 sentences stating overall harness maturity and naming the #1 bottleneck
that breaks first if autonomous agents scale PR volume 10x–100x here.

**Evidence scope**: List what was inspected (configs, CI, source samples, git
history, instruction files) and which read-only commands ran vs. were skipped.

## What Already Works Well
Verified mechanical strengths worth preserving (with `file_path:line_number`
or command evidence).

## Bottlenecks by Inverted-Pyramid Leverage

### P0 — Foundation Blockers (Fix Before Scaling Agents)
Missing boundaries, broken/bypassed static gates, toxic copyable patterns, or
absent verification that would turn high PR volume into rapid decay. Omit if
none.

### P1 — Human-Review & Verification Bottlenecks
Gaps that force humans to stay in the loop: slow/flaky suites, inability for
agents to run and observe the app, weak integration/E2E coverage, or missing
CI parity. State `None found` if clean.

### P2 — Parallel Concurrency & Contention Friction
Hardcoded ports/DBs, non-hermetic setup, high-contention hotspot files, or
manual merge steps that serialize multi-agent execution. State `None found` if
clean.

## Prose-to-Constraint Upgrade Table
| Source (`file:line`) | Current prose rule / warning | Mechanical replacement |
| --- | --- | --- |
| ... | ... | Lint rule / type / test |

State `No upgradeable prose rules found` if instruction files are absent or
already strictly scoped to non-mechanizable context.

## Verification Maturity & Formal-Methods Triage
Briefly evaluate whether the agent can verify real runtime behavior (including
plain-text behavioral traces/expect tests where helpful), and identify any
specific subsystem that genuinely warrants property-based testing,
deterministic simulation (library-level or whole-system DST), differential /
reference-equivalence verification, TLA+ (concurrent/stateful protocols), or
Lean/Verus (core algorithmic invariants). Explicitly say `Standard mechanical
verification suffices` when formal methods would be premature or unnecessary.

## Sequenced Harness Roadmap
1. **Phase 1 — Stop slop propagation** (boundaries, static bans, escape-hatch caps, gate-config `CODEOWNERS` protection)
2. **Phase 2 — Close the autonomous verification loop** (speed, determinism, oracle strength, runtime observability, worktree isolation)
3. **Phase 3 — High-assurance & factory scaling** (merge queues, property/formal verification where justified, pruning redundant prose rules)
```

For every finding in P0–P2, include:
- **Evidence**: exact `file_path:line_number`, config snippet, grep count, or
  command output.
- **Failure mode at scale**: what concretely goes wrong when agents submit many
  PRs against this gap.
- **Mechanical fix**: the specific boundary, lint rule, type tightening, test
  harness, or isolation change to add — not generic advice like "add more
  tests".

## What to avoid

- **Numeric scores or percentages.** A "72/100" score invites gaming and hides
  which single bottleneck actually caps throughput.
- **Dogmatic formal-methods advice.** Never recommend TLA+ or Lean for ordinary
  CRUD or glue code, or before basic type/lint/deterministic-test gates exist.
  Always apply cheaper constraints first.
- **Generic platitudes.** "Improve test coverage" or "tighten linting" is
  useless. Name the exact config file, missing rule, hotspot file, or unverified
  runtime surface.
- **Treating automated AI review as a substitute for human comprehension.**
  Multi-pass LLM review is useful inside the harness for auditing known
  anti-patterns across a tree, but human code review exists to maintain shared
  understanding of critical systems. Because agents optimize to turn red checks
  green while eroding non-functional quality behind syntactically polished
  diffs, recommend mechanical gates plus review-legibility aids (expect/trace
  diffs, small stacked PRs, per-path scrutiny tiers) rather than "add an AI
  reviewer".
- **Confusing CLI UX or single-PR code review with harness review.** Stay
  focused on the repository's systemic guardrails and verification loops. When a
  specific subsystem needs deeper work, point to complementary practices (e.g.,
  `clean-arch` for module refactoring, `tlaplus` for concurrent protocol
  modeling, `cli-agent-ux-review` for CLI ergonomics).

## Reference

| Topic | File |
| --- | --- |
| Detailed 5-layer evaluation criteria, inspection commands, and red flags | [references/harness-criteria.md](references/harness-criteria.md) |
