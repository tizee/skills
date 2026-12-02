# Repo Harness Evaluation Criteria

Use these criteria to gather hard evidence across the five layers of an
agent-ready engineering harness. Skip checks that do not apply to the repository
type (for example, browser/DevTools observability does not apply to a pure CLI
or library; replace it with CLI/API runtime verification).

## Table of Contents

1. [Layer 1: Codebase Architecture & Pattern Hygiene](#layer-1-codebase-architecture--pattern-hygiene)
2. [Layer 2: Mechanical Static Constraints & Gate Protection](#layer-2-mechanical-static-constraints--gate-protection)
3. [Layer 3: Autonomous Verification, Observability & Pre-Human Review](#layer-3-autonomous-verification-observability--pre-human-review)
4. [Layer 4: Execution Isolation, Merge Governance & Rollback Containment](#layer-4-execution-isolation-merge-governance--rollback-containment)
5. [Layer 5: Prose-Rule Debt (Reverse Audit)](#layer-5-prose-rule-debt-reverse-audit)
6. [Verdict Calibration](#verdict-calibration)
7. [Sources & Further Reading](#sources--further-reading)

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

## Layer 2: Mechanical Static Constraints & Gate Protection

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
- **Local pre-PR hook wiring**:
  - Check whether formatters and fast linters are wired into local git hooks or
    agent hooks (e.g., `.claude/settings.json` hooks, `.husky/`,
    `.pre-commit-config.yaml`, `lefthook.yml`) so formatting/lint violations
    fail immediately during editing rather than burning CI cycles after PR
    creation.
- **Blocking automated security gates**:
  - Check whether security scanning (SAST, secret scanning, dependency audit,
    or automated security review workflows) runs as a **blocking** check on PRs
    rather than advisory-only or manual.
- **Harness tamper protection & approval governance (protecting the gates themselves)**:
  - Check `.github/CODEOWNERS` (or equivalent owner rules) for coverage of
    harness-defining files: compiler/type configs (`tsconfig*.json`,
    `pyproject.toml`, `Cargo.toml` `[lints]`), linter configs
    (`eslint.config.*`, `.golangci.yml`, `ruff.toml`), CI workflows
    (`.github/workflows/**`), test harness configs, `REVIEW.md`, and `AGENTS.md`.
  - Check whether **risk tiers are determined by the change, not the author**:
    critical kernels and policy paths (auth, billing, persistence, schema
    migrations, concurrency cores, CI/release workflows, installers/auto-updaters)
    must require explicit human owner approval, with relaxed review paths
    reserved strictly for trusted repo owners on low-risk paths.
  - Check branch-protection / merge-policy config (where visible in `.github/`,
    Terraform/repo-as-code, or user-provided settings) for three high-leverage
    agent-era controls:
    - **Commit-pinned approvals (`dismiss_stale_reviews`)**: an approval is
      valid only for the reviewed commit; if an agent pushes a follow-up commit
      or resolves a merge conflict, prior approval must automatically expire.
    - **Human-only approval credit**: bot/agent approvals cannot satisfy
      required human approvals.
    - **Blocking unresolved threads**: open code-review or security findings
      must block merge until fixed (auto-closed by a follow-up commit) or
      explicitly resolved with a reason.
  - Why it matters: when an autonomous agent fails the same gate repeatedly,
    loosening a compiler flag, adding a path to lint-ignore, pushing an
    unreviewed commit after approval, or deleting/weakening a failing test
    (reward hacking) is the shortest path to green. A gate that the gated agent
    can silently edit or bypass without human re-review is not a reliable
    control.

---

## Layer 3: Autonomous Verification, Observability & Pre-Human Review

High-volume agent workflows spend the majority of compute on verification, not
generation. Verification must be fast, deterministic, and able to observe real
system behavior without a human looking at the screen.

### What to inspect

- **Inner-loop speed, determinism & agent-ergonomic output**:
  - Measure or inspect how long the core check loop (`typecheck + lint + unit
    tests`) takes. Sub-minute inner loops allow tight iterate-and-verify cycles;
    15-minute monolithic test runs force agents to guess and batch changes.
  - **Time-blindness guards**: agents lack a reliable sense of wall-clock time
    and will happily wait through multi-hour test runs instead of making
    progress. Large suites should expose a default fast inner-loop target
    (e.g., `--fast`, per-module target, or deterministic per-agent subsample)
    alongside the full CI gate.
  - **Context-window pollution**: test runners that dump tens of thousands of
    noisy stdout/stderr lines blow out agent context. Prefer concise default
    summaries with pre-computed aggregate stats on stdout and detailed logs
    written to files with single-line `ERROR: <reason>` entries so `grep`
    isolates failures immediately.
  - **Decomposable verification targets**: if verification only exposes one
    giant monolithic failure (e.g., a single whole-repo build/E2E target),
    parallel agents repeatedly collide on the same bug and overwrite each
    other. Look for modular per-feature tests or bisecting/differential oracles
    that localize failures to independent units.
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
- **Pre-human review convergence, noise discipline & PR proof contracts**:
  - Check `.github/pull_request_template.md` (or equivalent): does it require
    verifiable proof before asking for human review — exact commands/tests run
    (or screenshots/traces), blast-radius/risk statement, and how to revert?
  - Check whether pre-PR verification separates generation from **skeptical,
    fresh-context evaluation** (e.g., an independent review/QA subagent or
    local `/code-review` / `/security-review` pass backed by explicit,
    testable acceptance criteria) rather than trusting the author session's
    own "looks good" claim. Agents reliably skew lenient when grading their own
    work and frequently miss display-only stubs (UI controls that render
    cleanly but are unwired or fail interactively).
  - When automated AI PR review runs in CI (GitHub Actions, review bots), audit
    its **convergence and noise controls**:
    - **Convergence cap & diff-only re-review**: review cycles must be bounded
      (e.g., escalate to human re-evaluation after ~3 rounds) and scoped to the
      new diff after initial passes so an agent author and an agent reviewer
      cannot spin in unbounded overnight ping-pong loops re-flagging pre-existing
      code.
    - **Low-noise / non-nit filtering**: style, formatting, and trivial cleanup
      nits belong in deterministic linters, not review comments. Dismissing a
      nit costs a human 1 second, but forces an autonomous agent into another
      commit and full CI/review round.
    - **Pre-existing vs. introduced separation**: findings should distinguish
      issues introduced by the PR from pre-existing bugs and cite exact
      `file:line` evidence.
    - **Incident-grounded reviewer evals**: mature teams evaluate automated
      reviewers against a corpus of historical incident-causing/reverted PRs
      (recall) and known-clean PRs (false-positive noise) whenever prompts,
      models, or `REVIEW.md` rules change.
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

## Layer 4: Execution Isolation, Merge Governance & Rollback Containment

Scaling issue resolution horizontally means multiple agents (or worktrees/CI
runners) must build, test, and validate concurrently without stepping on each
other.

### What to inspect

- **One-command cold-start bootstrap & baseline smoke check**:
  - Can a freshly cloned repo or new `git worktree` (zero session memory)
    install dependencies, boot the dev environment, and run a fast **baseline
    health smoke check** (`init.sh`, `just smoke`, or equivalent) with zero
    interactive prompts before editing? Without a baseline health check, fresh
    sessions waste tokens rediscovering how to run the app and risk piling new
    changes onto an already-broken state.
  - Check for pinned toolchains (`.nvmrc`, `rust-toolchain.toml`, `mise.toml`,
    `.python-version`, `uv.lock`, `pnpm-lock.yaml`, `Cargo.lock`, `go.sum`).
  - Red flag: setup requires manually copying undocumented `.env` secrets,
    clicking through OAuth in a browser, or running an unscripted 10-step wiki
    guide.
- **Sandbox & credential isolation (filesystem + network boundaries)**:
  - Can build, lint, and test commands execute inside a filesystem- and
    network-restricted sandbox (OS seatbelt/bubblewrap or container) confined
    to the repo/worktree directory, with **zero ambient developer credentials**
    (`~/.ssh`, `~/.aws`, personal cloud/git tokens) and without requiring live
    internet downloads during test runs?
  - Why it matters: effective agent sandboxing requires *both* filesystem and
    network isolation so prompt injection or mistakes cannot exfiltrate keys or
    corrupt host files. A repo whose inner loop requires host-wide filesystem
    access, live network calls, or ambient secrets forces teams to choose
    between permission-prompt fatigue and unsafe unsandboxed autonomy.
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
  - Are tests sharded or fast enough for a **merge queue** (testing changes
    rebased onto current `main` so two independently green PRs cannot combine
    into a broken `main`)? Does merging rely on manual QA gates or manual
    staging environments?
  - Does the workflow encourage small, cleanly revertible, stacked diffs
    (keeping behavioral blast radius reviewable) and keep disposable AI
    exploration prototypes separate from production merge paths?
- **Post-merge blast-radius containment & fast rollback**:
  - Pre-merge checks never reach 100% recall; scaling agent PR throughput
    safely requires making mistakes cheap to contain and reverse.
  - Inspect release/deploy configs and runtime architecture for:
    - **Feature flags / kill switches**: can risky behavioral changes ship
      disabled or gated and be turned off without a full redeploy?
    - **Staged rollout / release channels**: do changes roll out through
      internal dogfooding / canary / `latest` channels before reaching `stable`
      or all production users?
    - **One-step revert path**: are deployments, schema changes, and PRs
      structured so bad merges can be reverted in minutes without manual
      surgery?
  - Red flag: autonomous agents merge directly to a single production deploy
    pipeline with no feature flags, no canary/staged channel, destructive
    one-way migrations, or multi-hour manual rollback procedures.
- **Closed-loop incident-to-harness feedback & guardrail metrics**:
  - Human time is dual-sided: review time *plus* time spent diagnosing and
    reverting bad merges. Relaxing review without tracking **revert rate and
    incident rate** as guardrails only relocates human effort rather than
    reducing it.
  - Check whether the repo has a visible mechanism (postmortem/incident
    checklists, regression-test conventions, reviewer eval corpora, or rule
    backlogs) that converts escaped bugs into mechanical fixes at the source
    (new lint rule, test, skill, or tighter `CLAUDE.md`/`REVIEW.md` rule).

---

## Layer 5: Prose-Rule Debt (Reverse Audit)

Documentation, `AGENTS.md`, `CLAUDE.md`, `.cursor/rules/*`, `CONTRIBUTING.md`,
and code comments (`// DO NOT ...`, `// ALWAYS ...`) are the lowest-leverage
layer because nothing stops an agent (or human) from ignoring them or letting
them drift out of date.

### How to audit

1. Locate all agent/contributor/reviewer rule files:
   `AGENTS.md`, `CLAUDE.md`, `REVIEW.md`, `.cursorrules`, `.cursor/rules/*`,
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
     external release workflow, non-obvious repo entrypoints, and concise
     `REVIEW.md` criteria (what constitutes a real failure mode in this repo,
     ignored paths, anti-nit instructions, and evidence requirements —
     periodically verified for actual reviewer adherence).

A repository with a 500-line `AGENTS.md` or a 200-line `REVIEW.md` full of
"please don't import X from Y", style preferences, and "remember to never use
Z" is showing you the exact list of missing linters.

4. **Check for stale harness scaffolding (pruning discipline)**:
   Every bespoke wrapper script, multi-step agent ritual, or prompt constraint
   encodes an assumption about what an older model could not do reliably on its
   own. Flag heavy, brittle scaffolding that duplicates native model or tool
   capabilities and recommend periodic stress-testing to strip components that
   are no longer load-bearing.

---

## Verdict Calibration

Pick the verdict that matches the **weakest load-bearing link**, not the
strongest part of the repo:

| Verdict | Typical evidence profile |
| --- | --- |
| **`Factory-ready`** | Mechanical module boundaries exist; strict types, opinionated lints, and security checks block footguns in CI with low/justified suppressions; commit-pinned approval and `CODEOWNERS` protect sensitive/harness paths; fast deterministic tests + runtime self-verification work locally; parallel worktrees do not collide; merge queues and fast rollback/containment match release risk; prose rules (`AGENTS.md`/`CLAUDE.md`/`REVIEW.md`) are minimal and non-mechanizable. |
| **`Human-gated`** | Decent types/lints and unit tests exist, **but** at least one load-bearing gate still forces humans into the loop or amplifies operational risk: e.g. no runtime/E2E observability for UI/service behavior, flaky/slow tests, unisolated ports/DBs blocking parallel worktrees, high-contention hotspots, stale approvals not dismissed on new pushes, uncapped/nit-heavy AI review loops, uncontained direct-to-prod deploys with slow rollback, or critical invariants enforced only in `AGENTS.md`/`REVIEW.md`/review comments. |
| **`Slop amplifier`** | Missing or unenforced architecture boundaries; weak typecheck/lint or pervasive suppressions (`any`/`ignore`/`nolint`); widespread copyable anti-patterns; absent, broken, or heavily mocked tests; or no non-interactive local verification loop. Multiplying agent PRs here accelerates decay rather than shipping reliable software. |

---

## Sources & Further Reading

Primary operational references informing these criteria:

| Source | Focus | Link |
| --- | --- | --- |
| Anthropic — *Solving Code Review at Anthropic* | Multi-layer pre-PR/CI/AI/security review, per-change risk tiers, commit-pinned human approvals, review convergence caps, incident-corpus reviewer evals, merge queues, feature flags, staged rollouts, and revert-rate guardrails | https://claude.dev/blog/solving-code-review-at-anthropic/ |
| Addy Osmani — *How the Claude Code team does code review* | Distilled summary of the Claude Code team's 7-layer review and rollback pipeline | https://x.com/addyosmani/status/2114604912520921136 |
| Anthropic — *Building a C compiler with a team of parallel Claudes* | Agent-ergonomic test output (anti-context-pollution summaries, grep-friendly `ERROR:` log files), `--fast` subsampling for time-blind agents, and decomposable/bisecting oracles for parallel agent teams | https://www.anthropic.com/research/building-c-compiler |
| Anthropic — *Beyond permission prompts: making Claude Code more secure and autonomous* | Dual filesystem + network sandboxing, removing ambient credentials from agent execution environments, and eliminating permission-prompt fatigue | https://www.anthropic.com/research/claude-code-sandboxing |
| Anthropic — *Effective harnesses for long-running agents* | Cold-start orientation via `init.sh`, baseline smoke verification before editing, structured progress/feature artifacts, and incremental clean-state handoffs | https://www.anthropic.com/research/effective-harnesses-for-long-running-agents |
| Anthropic — *Harness design for long-running application development* | Generator-evaluator separation against self-evaluation leniency, catching display-only stubs with interactive E2E contracts, and pruning non-load-bearing harness scaffolding as models improve | https://www.anthropic.com/research/harness-design-long-running-apps |
