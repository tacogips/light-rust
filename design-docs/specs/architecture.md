# Light Rust

**Design proposal · 2026-12-14**

Light Rust aims to shorten the time between an AI agent editing Rust and learning whether the edit is plausible. The initial workload is Bukko on a Mac shared by several coding sessions. The design should work across independent Cargo projects and Git worktrees.

## Decision

Keep the ordinary edit loop outside Cargo. Use a resident rust-analyzer session for syntax and semantic feedback, queried with pull requests. Coordinate expensive final checks across participating agents. Measure these options before investing in a custom compiler.

The key question is how much time an agent saves **per completed, verified change**, including any rework caused by errors that escape the fast checks. The assumption that small edits rarely break compilation needs to be tested.

| Read next | Purpose |
|---|---|
| [Evidence from Bukko](notes.md) | Measurements, machine load and limitations |
| [Command design](command.md) | Proposed agent interface and runnable baseline commands |
| [Compiler experiments](design-compiler.md) | Earlier stopping points, wrappers, selective queries and fork criteria |
| [Diagnostic coverage](design-coverage.md) | What each fast check detected on a control crate, and what that changed here |
| [Benchmark plan](../../impl-plans/active/feedback-baseline.md) | First experiments, controls and decision criteria |
| [Open decisions](../user-qa/pending-scope.md) | Policy choices before wider deployment |

## What the first experiment changed

The [coverage probe](design-coverage.md) ran 20 broken edits and 3 valid edits against a small control crate. It supports the direction and corrects four details of the earlier proposal.

- **Ask, do not listen.** rust-analyzer pushed syntax errors only. Semantic errors arrived only in answers to `textDocument/diagnostic` requests. A request also gives a definite answer for a valid edit, where a push client can only wait for silence.
- **Enable experimental diagnostics.** Detection rose from 10 to 16 of 20 with no false alarm on the valid edits. Unresolved names, missing methods and unsatisfied trait bounds are all in the experimental set.
- **Ownership errors always escape.** Moves, borrows, lifetimes and mutability were missed by every fast check. They are found only at final verification, so the cost of late repair for this class is the number to measure on real edits.
- **The edited file is the wrong scope.** A signature change produced a clean answer for the edited file and an error in its caller. Fast checks must cover dependents.

A separate single-file parser no longer earns a place next to a resident session, which reported the same syntax errors in the same request. Keep `rustfmt` as the fallback when no session is available.

## Priority and risks

The [Bukko observations](notes.md) were taken at a load average near 133 with heavy swapping. Under those conditions every option is slow, including a check that rebuilds nothing. Two consequences follow.

1. The build queue is worth building regardless of the analysis backend. It targets host contention, the one cost the evidence shows directly. The queue itself is still untested.
2. A resident session per worktree adds memory to a host that is already paging. Its footprint on Bukko is unmeasured. Measure it before running more than one session, and treat a session that pushes the host further into swap as a failure even if its answers are fast.

Startup is also heavy. On the control crate, which has no dependencies, a session took tens of seconds to become ready on the shared host, and its `cargo metadata` call waited on the shared package cache lock. A session must be long-lived to pay this back.

## Edit and verification flow

```mermaid
flowchart TD
    A[Editor or coding agent] --> B[Local client]
    B --> C{Request}
    C -->|No session available| D[Parse changed files with rustfmt]
    C -->|Syntax and semantics| E[Resident rust-analyzer per workspace]
    D --> F[Versioned partial diagnostics]
    E --> F
    F --> A
    C -->|Finished change| G[Shared build queue]
    G --> H[Cargo check and project gates]
    H --> I[Selected behavioral tests]
    I --> J[Verification record for this snapshot]
    H -->|Failure| A
    I -->|Failure| A
```

1. **During edits** ask the resident session after each saved change. One request returns syntax and semantic findings. Request the edited files and the files that depend on them. Avoid starting a new analysis process for each file.
2. **Escalate early** when native diagnostics lack context or an unresolved question blocks further work. Changes to features, macros, generated inputs, public APIs and workspace wiring can invalidate analysis beyond the edited files.
3. **At completion** the implementing agent runs the required Cargo check and applicable tests once for the combined change. Preserve project-specific lint, format, feature, platform and CI gates. Recheck failed or invalidated results after repairs. A clean partial result never satisfies a compiler or test requirement.

For example, changing a private function body can use native diagnostics while an agent edits two callers. If the function becomes public and changes a shared trait, include the relevant dependents in final verification. Line count alone is a poor risk signal.

## Resident analysis

Use one per-user service with a local Unix socket. Partition analysis by canonical worktree root, manifest, selected toolchain, target, features and configuration. Never share an unsaved buffer across client sessions. Start with saved files. Add buffer overlays only with explicit session ownership.

- Start rust-analyzer through the project's environment. Disable `checkOnSave` for that session and retain native diagnostics. Project loading may still invoke Cargo for build scripts and procedural macros. Account for that startup separately and allow it only for trusted workspaces.
- Open changed documents and send versioned updates. Then request diagnostics with `textDocument/diagnostic` on the same connection. The answer follows the edit in protocol order, which ties it to the revision. Do not wait for published notifications. If no answer arrives, return an incomplete result. Silence, an empty queue or a timeout cannot prove success. The rule is stated and proved in [`Verdict.lean`](../../prototypes/diagnostic-coverage/Coverage/Verdict.lean).
- Enable `diagnostics.experimental.enable`. When a file has syntax errors, report only those. The semantic findings that accompany a syntax error are mostly noise.
- Request diagnostics for dependents of the edited files as well. How to do this cheaply on a large workspace is open. The probe simply requested every open file.
- Keep the full diagnostic set available. A delta view compares equivalent configurations and identifies new, persistent and resolved findings. Invalidate the baseline after a configuration change.
- Coalesce rapid edits, discard obsolete responses and evict idle workspaces under memory pressure. Measure resident memory before choosing a pool size. Evaluate embedding rust-analyzer libraries only if the protocol demonstrably limits coverage or latency.
- Restrict socket access to the owner, validate paths relative to the workspace and allow only defined operations. Do not log source text, secrets or raw process environments.

## Coordinating builds

A per-user queue should regulate cooperating clients across repositories. Each Cargo invocation can use its own parallelism budget. Independent invocations can collectively exhaust memory.

Start with one heavy invocation at a time and test three Cargo build jobs and three nextest threads per invocation. These are experimental settings. Build jobs, test processes and compiler frontend threads consume different resources. Allow small analysis requests to proceed while builds wait. Use fair scheduling so repeated edits cannot starve final checks.

Share an in-flight result only when the worktree, source snapshot, dependency inputs, toolchain, flags, features, target and requested operation match. Include dirty and untracked inputs. If equivalence is uncertain, queue separate checks. Do not silently reuse a previous test run. Drop superseded queued requests, preserve active work needed by other clients and mark a result stale if inputs change during execution. A service failure must leave direct Cargo verification available.

## Other independent experiments

| Change | Why it might help | What would justify adoption |
|---|---|---|
| Put Cargo intermediate artifacts on internal storage | Repeated metadata reads and incremental writes may be expensive on external storage | Faster warm edits after equal warm-up with acceptable disk growth |
| Align sccache server configuration | The observed server and project requested different cache roots | Confirm effective configuration and improved cacheable rebuilds across projects |
| Narrow test targets before filtering individual tests | Avoid compiling and linking unrelated integration binaries | Same intended tests run with fewer build units |
| Consolidate related integration binaries | Reduce linking and discovery cost | Demonstrate lower elapsed time without changing isolation or introducing order dependence |
| Split expensive crate boundaries | Keep independent code reusable when frequently edited UI changes | Dependency and timing evidence shows reduced invalidation across representative edits |

For Bukko, possible boundaries include domain, storage, protocol, AI, ingestion, reader, UI and application wiring. First measure one boundary. A split can add metadata and linking overhead. Keep application changes in their own repositories.

## Success criteria

Provisional warm p95 goals are under 20 ms for single-file parsing, 300 ms for native semantic diagnostics and 500 ms end to end for a small private-function edit. Measure from the client and report cold starts separately. A faster response that hides stale analysis or increases total repair time is a failure.

The control crate met the semantic goal by a wide margin. That says little about Bukko, which is several hundred times larger and has 945 dependency artifacts. The goals remain undemonstrated for the real workload.
