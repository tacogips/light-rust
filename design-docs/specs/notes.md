# Evidence from Bukko

**Observed 2026-12-13. Recorded 2026-12-14.** These are exploratory measurements from the original investigation. No benchmark harness or raw time series was retained. They motivate the [controlled experiment](../../impl-plans/active/feedback-baseline.md).

## Workload and environment

Bukko was one Cargo package with about 97,884 Rust lines under `src/`, 22 integration targets, a library, a binary and an example. It used Rust and Cargo 1.100.0 on Apple Silicon, Edition 2024, with a 10-core CPU and 32 GiB RAM. The nightly syntax probe used 1.102.0-nightly dated 2026-11-25. These versions identify the experiment and do not establish a minimum version for Light Rust.

## File parsing

Median wall time across 21 warmed invocations per combination, including child process launch inside one mise environment. The stable command sent a file through rustfmt on stdin and discarded formatted output. The nightly command treated each file as a crate root.

| File under Bukko | Lines | Stable rustfmt | Nightly parser |
|---|---:|---:|---:|
| `src/ui/rich_doc_view/toolbars.rs` | 160 | 53 ms | 46 ms |
| `src/ui/knowledge_paint.rs` | 995 | 109 ms | 78 ms |

Both approaches rejected the tested syntax error but accepted the type mismatch, unresolved import and use after move. A standalone dependency-only invocation took 64 ms median on a tiny snippet. It cannot predict full-project expansion cost. See the [compiler probes](design-compiler.md).

## Project measurements under contention

| Operation | Wall time | Interpretation |
|---|---:|---|
| Frozen library check | 38.94 s | Cargo reported 945 fresh artifacts and only Bukko rebuilt |
| Immediate repeat | 10.51 s | No artifacts rebuilt |
| Direct dependency-only rustc replay | 10.40 s and 9.55 s | Reused the library invocation context with 41 externs and disposable outputs |
| Frozen metadata without dependencies | 0.23 s | Package description only |
| Frozen metadata filtered to host | 11.49 s | Included dependency graph resolution |
| Direct metadata replay | Stopped after 87 s | Fresh temporary incremental directory under heavy pressure. Exclude from comparisons |

A temporary workspace wrapper captured the final library compiler arguments and intentionally stopped that invocation. Its exit status was part of the probe. The replay omitted normal Cargo output and incremental paths. No production artifact was substituted.

These are individual observations from different moments. The machine had concurrent Rust builds, a one-minute load average around 133, about 58 GiB of swap in use and active paging. The filesystem event service also showed high memory use. The samples do not isolate lock waits, filesystem cost, paging or type checking. Subtracting the two Cargo timings would not give a reliable compiler phase duration.

## Cache observations

Cargo placed intermediate outputs and the Rust toolchain on an external Samsung SSD. Source and registry files were on internal storage. The package's incremental directory occupied about 19 GiB. Measure the actual build directory as well as the final target directory.

The active sccache server reported a Noko cache path while Bukko requested its own. It reported 1,340 compile requests, 934 non-cacheable calls, 735 incremental exclusions and 253 hits out of 398 hits plus misses. The 63.57% hit rate describes those cache lookups across the server. It cannot be attributed to Bukko or generalized to all requests. Keep incremental compilation enabled for the initial comparison.

For compiler implementation details and configuration sources, see the [reference index](../references/README.md).
