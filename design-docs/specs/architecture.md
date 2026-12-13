# Light Rust

**Design proposal · 2026-12-14**

Light Rust aims to shorten the time between an AI agent editing Rust and learning whether the edit is plausible. The initial workload is Bukko on a Mac shared by several coding sessions. The design should work across independent Cargo projects and Git worktrees.

## Decision

Keep the ordinary edit loop outside Cargo. Try a resident rust-analyzer session for semantic feedback and a single-file parser for fast syntax feedback. Coordinate expensive final checks across participating agents. Measure these options before investing in a custom compiler.

The key question is how much time an agent saves **per completed, verified change**, including any rework caused by errors that escape the fast checks. The assumption that small edits rarely break compilation needs to be tested.

| Read next | Purpose |
|---|---|
| [Evidence from Bukko](notes.md) | Measurements, machine load and limitations |
| [Command design](command.md) | Proposed agent interface and runnable baseline commands |
| [Compiler experiments](design-compiler.md) | Earlier stopping points, wrappers, selective queries and fork criteria |
| [Benchmark plan](../../impl-plans/active/feedback-baseline.md) | First experiments, controls and decision criteria |
| [Open decisions](../user-qa/pending-scope.md) | Policy choices before wider deployment |

## Edit and verification flow

```mermaid
flowchart TD
    A[Editor or coding agent] --> B[Local client]
    B --> C{Request}
    C -->|Syntax| D[Parse changed files]
    C -->|Semantics| E[Resident rust-analyzer per workspace]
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

1. **During edits** use syntax feedback for a local expression or incomplete patch. Ask for semantics when signatures, calls, ownership or imports change. Avoid starting a new analysis process for each file.
2. **Escalate early** when native diagnostics lack context or an unresolved question blocks further work. Changes to features, macros, generated inputs, public APIs and workspace wiring can invalidate analysis beyond the edited files.
3. **At completion** the implementing agent runs the required Cargo check and applicable tests once for the combined change. Preserve project-specific lint, format, feature, platform and CI gates. Recheck failed or invalidated results after repairs. A clean partial result never satisfies a compiler or test requirement.

For example, changing a private function body can use native diagnostics while an agent edits two callers. If the function becomes public and changes a shared trait, include the relevant dependents in final verification. Line count alone is a poor risk signal.

## Resident analysis

Use one per-user service with a local Unix socket. Partition analysis by canonical worktree root, manifest, selected toolchain, target, features and configuration. Never share an unsaved buffer across client sessions. Start with saved files. Add buffer overlays only with explicit session ownership.

- Start rust-analyzer through the project's environment. Disable `checkOnSave` for that session and retain native diagnostics. Project loading may still invoke Cargo for build scripts and procedural macros. Account for that startup separately and allow it only for trusted workspaces.
- Open changed documents and send versioned updates. Match diagnostics to the requested revision. If the server cannot establish freshness, return an incomplete result. Silence, an empty queue or a timeout cannot prove success.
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

Provisional warm p95 goals are under 20 ms for single-file parsing, 300 ms for native semantic diagnostics and 500 ms end to end for a small private-function edit. Measure from the client and report cold starts separately. These goals have not been demonstrated. A faster response that hides stale analysis or increases total repair time is a failure.
