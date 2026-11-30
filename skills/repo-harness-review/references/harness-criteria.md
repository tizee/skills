# Repo Harness Evaluation Criteria

Use these criteria to gather hard evidence across the five layers of an
agent-ready engineering harness. Skip checks that do not apply to the repository
type (for example, browser/DevTools observability does not apply to a pure CLI
or library; replace it with CLI/API runtime verification).

## Table of Contents

1. [Layer 1: Codebase Architecture & Pattern Hygiene](#layer-1-codebase-architecture--pattern-hygiene)
2. [Layer 2: Mechanical Static Constraints](#layer-2-mechanical-static-constraints)
3. [Layer 3: Autonomous Verification & Observability](#layer-3-autonomous-verification--observability)
4. [Layer 4: Execution & Concurrency Isolation](#layer-4-execution--concurrency-isolation)
5. [Layer 5: Prose-Rule Debt (Reverse Audit)](#layer-5-prose-rule-debt-reverse-audit)
6. [Verdict Calibration](#verdict-calibration)

---

## Layer 1: Codebase Architecture & Pattern Hygiene

Agents learn local conventions by reading nearby files. At 100+ PRs/week, every
structural flaw becomes a template that gets replicated across the codebase.

### What to inspect

- **Mechanically enforced boundaries**:
  - JS/TS: `eslint-plugin-boundaries`, `no-restricted-imports`, Nx/Turborepo
    module tags, `package.json` `exports` maps, workspace isolation (e.g.,
    Electron `main` vs. `renderer`, `server` vs. `client`).
  - Rust: Cargo workspace crates, `pub(crate)` visibility discipline,
    `cargo-deny` / crate dependency graph.
  - Go: `internal/` packages, `depguard`, clean package DAG without cycles.
  - Python: `import-linter`, `tach`, strict package layout (`src/`).
  - Red flag: boundaries exist only in a diagram, `README.md`, or reviewer
    memory — any file can import any internal module freely.
- **Pattern consistency vs. toxic precedent**:
  - Sample 3–5 representative modules across the codebase.
  - Look for competing ways to do the same core operation (two ORMs, three
    state managers, mixed sync/async patterns, half-migrated abstractions).
  - Look for copy-pasteable footguns sitting in production code (hand-rolled
    caching, unchecked casts, global singletons, tangled lifecycle effects).
  - Red flag: "we stopped doing X, ignore the old files" — agents do not ignore
    old files unless a lint rule forbids X.
  - **Non-functional quality erosion ("winning the video game")**: Agents are
    trained to turn red checks green and satisfy immediate functional specs,
    but reliably erode non-functional properties (duplication, dead code,
    structural drift, footguns) behind grammatically polished diffs that defeat
    human visual heuristics. Check whether non-functional invariants (import
    boundaries, dead code, duplication, complexity) are guarded mechanically
    rather than left to reviewer vigilance.
- **Change locality & contention hotspots**:
  - Run a read-only git churn check when git history is present:
    ```bash
    git log -n 200 --name-only --pretty=format: | sort | uniq -c | sort -rn | head -20
    ```
  - Look for non-lockfile source files touched by unrelated features: giant
    router/registry files, central barrel `index.ts` re-exports, monolithic
    schema/enum files, shared fixtures.
  - Why it matters: if every feature PR appends a line to `registry.ts` or
    `routes.go`, concurrent agents constantly conflict and stall the merge
    queue.

---

## Layer 2: Mechanical Static Constraints

The goal is to turn senior-engineer taste and past postmortems into automated
checks that fail fast with actionable messages.

### What to inspect

- **Compiler & type-system strictness**:
  - TS: `strict: true`, `noUncheckedIndexedAccess`, `exactOptionalPropertyTypes`,
    `noImplicitOverride`, `isolatedModules`.
  - Python: `pyright` (strict or standard without wide ignores) or `mypy --strict`,
    `ruff` with broad rule sets beyond formatting.
  - Rust: `clippy` with `-D warnings`, workspace lints (`unwrap_used`,
    `expect_used`, `panic` in library/prod code where appropriate).
  - Go: `golangci-lint` with `errcheck`, `staticcheck`, `govet`, `exhaustive`,
    `depguard`.
- **Small typed kernels & invariant-encoding types (`∀` guarantees)**:
  - Strict compiler flags are the floor, not the ceiling. Stochastic agents
    lose track of cross-cutting invariants across long contexts; a small typed
    kernel gives them millisecond, just-in-time static feedback and enforces
    universal (`∀`) guarantees across every file they edit.
  - Check whether core domain, state-machine, and security seams encode
    invariants in types (unrepresentable illegal states via tagged unions/ADTs,
    exhaustive matching on closed variants, typed SQL/HTML builders that make
    injection/XSS a type error, capability or phase tokens preventing
    out-of-order/escaped use) rather than relying on callers remembering
    runtime checks.
  - Check whether type escape hatches (`any`, `unsafe`, `Obj.magic`, unchecked
    casts) are strictly forbidden inside critical kernels, not merely low on
    average repo-wide.
- **Opinionated bans on error-prone APIs**:
  - Does the repo explicitly ban footguns common to its stack? Examples:
    - React/frontend: banning raw `useEffect` (requiring domain wrappers),
      `dangerouslySetInnerHTML`, raw `fetch` bypassing typed client.
    - Backend: banning raw string-interpolated SQL, `time.Now()` directly
      without clock injection (when deterministic tests matter), unbounded
      goroutines/tasks, silent error swallowing.
    - Cross-cutting: banning `console.log` / `println!` in prod paths, banning
      imports from test helpers in prod code.
- **Diagnostic quality (steering agents toward root causes)**:
  - Inspect custom lint rules (ESLint custom rules, `ast-grep` rules, Semgrep,
    architecture tests) and custom build scripts.
  - Good error message: explains *why* the pattern is banned and points to the
    exact approved replacement API or module.
  - Bad error message: opaque rule ID or vague warning that encourages the
    agent to add a local suppression comment or hacky workaround.
- **Escape-hatch density**:
  - Count suppressions across source files (excluding vendored/generated code):
    - TS/JS: `eslint-disable`, `@ts-ignore`, `@ts-expect-error`, `: any`, `as any`
    - Python: `# noqa`, `# type: ignore`, `cast(Any`
    - Rust: `#[allow(`, `.unwrap()` in non-test code
    - Go: `//nolint`
    - Git/CI: `--no-verify`, `continue-on-error: true` in workflow YAMLs
  - A strict config with 400 inline suppressions and no rule requiring a
    justification comment is functionally permissive — agents will copy the
    suppression habit.
- **CI vs. local parity**:
  - Compare `.github/workflows/*` (or other CI configs) against local task
    runners (`Makefile`, `justfile`, `package.json` scripts, `Cargo.toml`,
    `pyproject.toml`).
  - Red flag: checks exist only in CI shell inline scripts, or exist locally
    but are optional/non-blocking in CI (`continue-on-error: true`).
- **Harness tamper protection & per-path scrutiny tiers (protecting the gates themselves)**:
  - Check `.github/CODEOWNERS` (or equivalent owner rules) for coverage of
    harness-defining files: compiler/type configs (`tsconfig*.json`,
    `pyproject.toml`, `Cargo.toml` `[lints]`), linter configs
    (`eslint.config.*`, `.golangci.yml`, `ruff.toml`), CI workflows
    (`.github/workflows/**`), test harness configs, and `AGENTS.md`.
  - Check whether critical kernels (auth, money, persistence, schema
    migrations, concurrency cores) have stricter owner/scrutiny tiers than
    low-risk leaf modules, so human review attention concentrates where
    correctness matters most.
  - Why it matters: when an autonomous agent fails the same gate repeatedly,
    loosening a compiler flag, adding a path to lint-ignore, or deleting/weakening
    a failing test (reward hacking) is the shortest path to green. A gate that
    the gated agent can silently edit without human review is not a reliable
    control.

---

## Layer 3: Autonomous Verification & Observability

High-volume agent workflows spend the majority of compute on verification, not
generation. Verification must be fast, deterministic, and able to observe real
system behavior without a human looking at the screen.

### What to inspect

- **Inner-loop speed & determinism**:
  - Measure or inspect how long the core check loop (`typecheck + lint + unit
    tests`) takes. Sub-minute inner loops allow tight iterate-and-verify cycles;
    15-minute monolithic test runs force agents to guess and batch changes.
  - Search tests for flakiness smells:
    - Fixed sleeps (`sleep(`, `setTimeout(`, `time.Sleep`, `tokio::time::sleep`)
      used for synchronization instead of polling/conditions/fake clocks.
    - Real external network calls or live third-party endpoints in unit tests.
    - Hardcoded timestamps, timezone assumptions, or unseeded randomness.
    - Tests that depend on execution order or mutate shared module/DB state.
  - Note: a 1% flaky test rate is an annoyance at 5 PRs/day; at 200 PRs/day it
    breaks the merge queue continuously.
- **Runtime self-verification & observability**:
  - Can an agent actually *run* the built artifact and inspect its behavior?
  - Web / Desktop UI apps: headless browser harness (Playwright/Puppeteer),
    DevTools/console error assertions, screenshot or video capture, deterministic
    dev/preview server with seeded fixtures, Storybook or component harness.
  - Backend services / APIs: local ephemeral boot command (in-memory or
    containerized DB/mocks), HTTP/gRPC contract tests, structured logs that an
    agent can grep on failure, healthcheck endpoint.
  - CLIs / libraries: end-to-end subprocess tests exercising real binaries,
    golden/snapshot tests, fuzz/property tests.
  - **Textual behavioral traces / expect tests (dual agent + human payoff)**:
    Check whether stateful flows, parsers, protocols, compilers, or CLIs emit
    compact, human-readable plain-text behavioral traces (inline expect tests /
    golden trace diffs). Plain text closes the agent feedback loop far more
    reliably than screenshots or opaque pass/fail assertions, and lets human
    reviewers read *behavioral diffs* alongside code diffs instead of skimming
    plausible-looking AI code.
  - Red flag: agents can only read code and run heavily mocked unit tests; verifying
    actual behavior requires a human to open a browser, click around, or inspect
    staging.
- **Oracle strength (correctness vs. self-consistency)**:
  - Sample 2–3 test files and check *what* a green suite actually proves:
    - **Mock-mirroring**: tests that heavily mock the real seam
      (`expect(mockFn).toHaveBeenCalledTimes(1)`) only prove the agent was
      internally consistent while missing real integration/protocol drift.
    - **Unverified fakes**: when fast unit tests rely on an in-memory fake of a
      database, queue, or transport, check whether a shared contract test suite
      runs against *both* the fake and the real implementation. Otherwise the
      fake silently drifts from real semantics (leases, locks, SQL constraints).
    - **Tautological properties**: a single algebraic property such as
      `patch(diff(a, b), a) == b` proves internal self-consistency (even a
      trivial `Replace(b)` passes it), not semantic or user-expected
      correctness. Look for semantic/differential oracles or a curated golden
      corpus of real inputs alongside round-trip laws.
- **Risk-tiered higher-assurance verification (triage, not dogma)**:
  - Apply cheaper constraints first (types -> lints -> deterministic unit/E2E
    tests). Agents shift the verification calculus — writing code is cheap,
    verification is the bottleneck, and agents can shoulder proof/harness
    drudgery — but heavier tools still only pay off on matching risk zones:
    - **Property-based testing / fuzzing** (Hypothesis, proptest, fast-check,
      `go test -fuzz`, AFL): parsers, serializers, encoders, state reducers,
      pagination/virtualization math, pricing/accounting calculations.
    - **Deterministic simulation (library-level & whole-system DST)**:
      - *Library-level deterministic simulation* (injectable clocks, virtual
        networks, deterministic service doubles): gives millisecond inner-loop
        testing of multi-component interactions with zero flakiness.
      - *Whole-system deterministic simulation testing* (e.g., Antithesis or
        seeded fault-injection harnesses with rewindable replay): for
        high-availability distributed/stateful systems to surface unexpected
        crash, snapshot-recovery, and network-partition combinations no human
        thought to write a unit test for.
    - **Differential & reference-equivalence verification**: for performance
      optimizations, caches, query planners, or backend rewrites — pair a
      simple, obviously correct reference implementation with differential
      fuzzing or equivalence proofs ("correct by construction": human defines
      the clear reference model, agent builds and proves the fast version).
    - **Model checking (TLA+ / TLC)**: concurrent workers, queues/retries with
      visibility timeouts, distributed locks/leases, cross-device/offline sync,
      multi-step sagas/2PC where interleaving and partial failure cause subtle
      bugs.
    - **Formal proofs & refinement types (Lean, Rocq, Dafny, Kani, Verus)**:
      high-leverage core algorithms, memory/ownership kernels, or security/crypto
      primitives where universal invariants matter and AI assistance makes
      proof authoring tractable.
  - If the repo is standard CRUD or glue code without these risk zones, say so
    explicitly rather than padding the report with formal-methods advice.

---

## Layer 4: Execution & Concurrency Isolation

Scaling issue resolution horizontally means multiple agents (or worktrees/CI
runners) must build, test, and validate concurrently without stepping on each
other.

### What to inspect

- **One-command, non-interactive bootstrap**:
  - Can a freshly cloned repo or new `git worktree` install dependencies and
    run verification with zero interactive prompts?
  - Check for pinned toolchains (`.nvmrc`, `rust-toolchain.toml`, `mise.toml`,
    `.python-version`, `uv.lock`, `pnpm-lock.yaml`, `Cargo.lock`, `go.sum`).
  - Red flag: setup requires manually copying undocumented `.env` secrets,
    clicking through OAuth in a browser, or running an unscripted 10-step wiki
    guide.
- **Parallel worktree safety**:
  - Search test/dev configs for collision hazards:
    - Hardcoded localhost ports (`:3000`, `:5432`, `:6379`, `:8080`) without
      port-0/ephemeral allocation or env-var override.
    - Shared local database names (`app_test`) without per-worker/per-test
      isolation (schema/DB suffix, SQLite temp file, testcontainers).
    - Fixed temp paths (`/tmp/myapp.sock`, `/tmp/cache`, repo-external state in
      `~/.config/...`).
    - Shared build/cache directories that corrupt under concurrent writes.
- **Automated merge path & reviewable change shape**:
  - Inspect CI workflows, branch protection assumptions (where visible in config
    such as `.github/`), and release/deploy hooks.
  - Are tests sharded or fast enough for a merge queue? Does merging rely on
    manual QA gates or manual staging environments?
  - Does the workflow encourage small, stacked diffs (keeping behavioral blast
    radius reviewable) and keep disposable AI exploration prototypes separate
    from production merge paths?

---

## Layer 5: Prose-Rule Debt (Reverse Audit)

Documentation, `AGENTS.md`, `CLAUDE.md`, `.cursor/rules/*`, `CONTRIBUTING.md`,
and code comments (`// DO NOT ...`, `// ALWAYS ...`) are the lowest-leverage
layer because nothing stops an agent (or human) from ignoring them or letting
them drift out of date.

### How to audit

1. Locate all agent/contributor rule files:
   `AGENTS.md`, `CLAUDE.md`, `.cursorrules`, `.cursor/rules/*`,
   `.github/copilot-instructions.md`, `CONTRIBUTING.md`, architecture docs.
2. Scan source comments for imperative rules (`DO NOT`, `NEVER`, `MUST`,
   `ALWAYS`, `IMPORTANT:` — sample, do not dump noise).
3. Classify every concrete rule into one of three buckets:
   - **Upgrade to static check**: import restrictions, forbidden APIs, naming
     conventions, required file locations, banned patterns -> turn into an
     ESLint/Ruff/Clippy/depguard/ast-grep rule or type constraint, then delete
     the prose.
   - **Upgrade to test or runtime assertion**: state invariants, "keep A and B
     in sync", schema compatibility, ordering requirements -> turn into a unit
     test, contract test, or runtime assertion.
   - **Keep as prose**: product context, architectural rationale ("why"),
     external release workflow, non-obvious repo entrypoints.

A repository with a 500-line `AGENTS.md` full of "please don't import X from Y"
and "remember to never use Z" is showing you the exact list of missing linters.

---

## Verdict Calibration

Pick the verdict that matches the **weakest load-bearing link**, not the
strongest part of the repo:

| Verdict | Typical evidence profile |
| --- | --- |
| **`Factory-ready`** | Mechanical module boundaries exist; strict types + opinionated lints block footguns in CI with low/justified suppressions; fast deterministic tests + runtime self-verification work locally; parallel worktrees do not collide; prose rules are minimal and non-mechanizable. |
| **`Human-gated`** | Decent types/lints and unit tests exist, **but** at least one load-bearing gate still requires human intervention: e.g. no runtime/E2E observability for UI/service behavior, flaky/slow tests, unisolated ports/DBs blocking parallel worktrees, high-contention hotspots, or critical invariants enforced only in `AGENTS.md`/review comments. |
| **`Slop amplifier`** | Missing or unenforced architecture boundaries; weak typecheck/lint or pervasive suppressions (`any`/`ignore`/`nolint`); widespread copyable anti-patterns; absent, broken, or heavily mocked tests; or no non-interactive local verification loop. Multiplying agent PRs here accelerates decay rather than shipping reliable software. |
