# Fast feedback baseline

**Status** In progress
**Created** 2026-12-14
**Last updated** 2026-12-14
**Design reference** [Light Rust architecture](../../design-docs/specs/architecture.md#decision)

Determine whether lightweight diagnostics and scheduling reduce elapsed time from the first edit to a verified result. Start with a trusted, disposable Bukko checkout and a small Rust control project. Keep release builds, permanent machine changes, application refactoring and compiler forks outside this experiment.

## Workstreams and dependencies

| Task | Dependency | Parallelizable | Deliverable | Status |
|---|---|---|---|---|
| 1. Baseline | None | Yes | `design-docs/specs/design-baseline.md` | Ready |
| 2. Diagnostic coverage | 1 for Bukko, none for the control crate | Yes, on separate hardware or time slots | `design-docs/specs/design-coverage.md` | In progress |
| 3. Resource contention | 1 | Yes, on separate hardware or time slots | `design-docs/specs/design-contention.md` | Pending |
| 4. Recommendation | 2 and 3 | No | Decision in `design-docs/specs/architecture.md` | Pending |

### 1. Establish a reproducible baseline

- [ ] Record commit, OS, hardware, storage locations, compiler revision, tool versions, target, profile, features, cache state and active workloads. Preserve existing caches and remove only disposable outputs created by the experiment.
- [ ] Measure cold startup, warm no-op, private body edit, shared signature edit and test-only edit separately. Record the selected package and targets. Separate time spent waiting for locks, loading the project, running rustc, linking and executing tests where observable.
- [ ] Use a monotonic clock at the client boundary. Alternate competing configurations and collect at least 30 warm samples per case when practical. Record sample counts, p50, p95, peak memory and exclusions. Report small samples individually. Exclude interrupted runs from latency summaries and count them separately.

Validation requires a repeatable procedure and an explanation of any difference from the [exploratory measurements](../../design-docs/specs/notes.md).

### 2. Compare diagnostic coverage

- [x] Prepare valid controls and isolated errors covering syntax, imports, missing methods, arity, wrong types, moves, borrows, lifetime errors, macro expansion and cfg-gated tests. Include an edit breaking a caller outside the changed file. Done for the control crate in `prototypes/diagnostic-coverage/cases.json`.
- [ ] Compare file parsing and warm native rust-analyzer diagnostics against compiler results for the same revision and target configuration. Use the [compiler experiments](../../design-docs/specs/design-compiler.md) for a dependency-only comparison if justified. Done for the control crate. Bukko remains.
- [ ] Measure resident memory, cold start and false alarms on unmodified Bukko code with pull requests and experimental diagnostics enabled.
- [ ] Inject rapid successive edits and a workspace reload. Confirm that obsolete or missing diagnostics never become a clean current result. Rapid edits are done for the control crate. The reload case remains.
- [ ] Measure false positives, missed compiler errors, incomplete responses and time spent repairing late discoveries. Estimate real edit failure frequency separately from intentionally broken fixtures.

Validation requires a per-case matrix. Report unsupported diagnostics explicitly. Do not claim a behavioral test failure is a missed compiler error.

### 3. Isolate contention and cache effects

- [ ] Compare a single client with two concurrent clients, then a shared queue. Test one heavy invocation at a time and a small per-process job budget. Measure completion time for both clients and worst queue wait. Stop if sustained paging makes the host unresponsive.
- [ ] Compare internal and external build directories after equivalent warm-up. Keep toolchain, source, target and compiler flags fixed. Verify effective sccache location and use counter deltas for isolated workloads.
- [ ] Compare scoped test targets with filter-only selection. Record linked binaries, executed test identities and elapsed time. Defer crate splitting and test consolidation until a cost is demonstrated.

Validation requires one changed variable per comparison or a clear statement of confounding factors.

### 4. Decide what to build

- [ ] Compare ordinary checks after each edit, final verification alone, and lightweight edit feedback plus identical final verification. Include all retries and startup costs.
- [ ] Rank the parser, resident analysis, scheduler and storage changes by improvement in total verified time and resource cost. Record whether the [latency goals](../../design-docs/specs/architecture.md#success-criteria) were met.
- [ ] Recommend a driver prototype only for a measured diagnostic gap worth its maintenance cost. Record the fallback and unresolved [deployment questions](../../design-docs/user-qa/pending-scope.md).

## Completion criteria

- [ ] Reproducible timings and coverage results exist for both workloads.
- [ ] All compared workflows use the same final verification scope and reject stale results.
- [ ] The recommendation identifies the main bottleneck, confidence limits and next experiment.

## Progress log

### 2026-12-14

Recorded the original observations and defined the comparison. Controlled measurements and implementation remain pending.

Built the coverage harness in Lean and ran it on the control crate. The [findings](../../design-docs/specs/design-coverage.md) changed the architecture to pull requests with experimental diagnostics, added dependents to the fast check scope, and required `--all-targets` at final verification. Workstream 2 continues on Bukko. Workstream 1 has not started.
