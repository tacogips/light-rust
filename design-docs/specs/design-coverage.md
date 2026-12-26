# What do the fast checks detect?

**Measured 2026-12-14** on a control crate. This is the first result for workstream 2 of the [baseline plan](../../impl-plans/active/feedback-baseline.md). The harness, fixture and full output are in [`prototypes/diagnostic-coverage`](../../prototypes/diagnostic-coverage/README.md).

## Result

A resident rust-analyzer session, queried with pull requests and with experimental diagnostics enabled, detected 16 of 20 broken edits and raised no false alarm on 3 valid edits. Its median answer time was 2 ms in the recorded run and 12 ms in an earlier one, with a worst case near 100 ms. The 4 it missed were all ownership errors. Every cheaper option detected 4 or fewer.

| Check | Broken edits detected | What it missed |
|---|---:|---|
| `rustfmt` on stdin, nightly root-only parse | 2 of 20 | Everything except syntax |
| `rustc --emit=dep-info`, nightly `-Zno-analysis` | 4 of 20 | Everything except syntax and unresolved names |
| rust-analyzer, push notifications | 2 of 20 | Everything except syntax |
| rust-analyzer, pull requests, default settings | 10 of 20 | Unresolved names, missing methods, trait bounds, ownership |
| rust-analyzer, pull requests, experimental diagnostics | 16 of 20 | Ownership |
| rust-analyzer batch CLI | 15 of 20 | Ownership and the test-only error |
| `cargo check --lib` | 19 of 20 | The test-only error |
| `cargo check --all-targets` | 20 of 20 | Ground truth |

The valid edits passed every check. The per-case matrix is in the [generated report](../../prototypes/diagnostic-coverage/results/latest.md).

## Findings

### Push delivery reports syntax only

With a client that does not advertise pull support, the server published syntax errors within milliseconds and nothing else. A type error that the same server reported on request was never pushed, even after 30 seconds. The older rust-analyzer build on this machine behaved the same way. Once a client advertises pull support, the server stops pushing altogether.

This was observed with the harness client only. It has not been compared with an editor, so the cause is unknown. The design consequence does not depend on the cause. A pull request returns an answer for every edit, including a valid one. A push client cannot tell a clean result from a result that has not arrived.

### Half of the semantic coverage is behind the experimental switch

Six errors were reported only with `diagnostics.experimental.enable`: an unresolved import, an unresolved function, two missing methods, an unsatisfied trait bound and the error inside the test module. The valid edits stayed clean with the switch on. Three valid edits are too few to bound the false alarm rate. Measure it on real Bukko code before trusting it.

### Ownership errors are invisible to every fast check

Use after move, a conflicting borrow, a reference to a local and mutation through a shared reference all passed every check short of `cargo check`. An agent learns about them only at final verification. How often real edits fail this way decides how much time the fast loop saves, and the fixture cannot answer that.

### The edited file is the wrong scope

Changing a method signature in one file produced a clean answer for that file and an error in the file that calls it. Removing a method did the same. A check limited to changed files would have passed both edits.

### Syntax errors bring false semantic errors with them

With experimental diagnostics on, an unclosed brace produced the syntax error plus eight semantic errors, four of them in a file that was not edited. When a file has syntax errors, report only those.

### Rapid edits were handled correctly by pull

Four edits sent back to back, then one request, returned the state of the last edit in both directions. The push session published nothing for the same sequence.

### Two ways to pass a broken test module

`cargo check --lib` and the rust-analyzer batch CLI both accepted an edit that broke a `#[cfg(test)]` module. Final verification needs `--all-targets`. The resident session did analyze the test module.

### Startup is slow on the shared host

A session took between 16 and 41 seconds in the recorded run, and up to 59 seconds in earlier ones, to become ready for a crate with no dependencies. The trace showed its `cargo metadata` call waiting for the package cache lock, and the toolchain sysroot is on external storage. One launch of the batch CLI took 3 to 4 seconds. `cargo check` on this crate took 0.1 to 0.2 seconds, so the resident session has no speed advantage here. Its advantage has to be shown on a crate where `cargo check` takes seconds.

## Limits

- The control crate has about 130 lines, three modules and no dependencies, procedural macros or build scripts. Bukko has none of those properties.
- Each number comes from one run on a machine shared with other builds.
- Latency was measured for in-memory edits on a warm session. Memory use was not measured.
- One rust-analyzer build was used for the matrix. Its native diagnostics change between releases.

## Next

1. Run the same sessions against a disposable Bukko checkout. Record resident memory, cold start, answer latency and false alarms on unmodified code.
2. Find a way to request diagnostics for dependents without opening every file.
3. Replay a sample of real agent edits to estimate how often the failure is an ownership error.
