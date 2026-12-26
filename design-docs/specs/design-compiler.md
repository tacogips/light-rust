# How far should the compiler run?

## Overview

Cargo coordinates builds. rustc owns parsing, expansion, type analysis and code generation. A Cargo wrapper can capture an invocation or coordinate work. Changing which compiler queries run requires a different mechanism.

In the [inspected driver](../references/README.md#compiler), a root-only parse can return before loading child modules. The driver then triggers expansion and resolution. Requesting only dependency information or setting the nightly no-analysis option can stop execution before the main analysis query. This ordering is specific to the inspected revision.

## What the probes detected

The table reports isolated stdin examples. A positive result means the particular invalid example produced an error.

| Probe | Missing expression | Missing import | Wrong type | Use after move |
|---|---|---|---|---|
| Stable rustfmt on stdin | Detected | Missed | Missed | Missed |
| Nightly `-Zparse-crate-root-only` | Detected | Missed | Missed | Missed |
| Stable `--emit=dep-info` alone | Detected | Detected | Missed | Missed |
| Nightly `-Zno-analysis` | Detected | Detected | Missed | Missed |
| Stable `--emit=metadata` | Detected | Detected | Detected | Detected |

- A [later run on a multi-module control crate](design-coverage.md) repeated these probes across 20 broken edits. The two parsers found 2 and the dependency-only and no-analysis invocations found 4.
- Parsing the library root alone does not check externally declared modules. Parse each edited source file. Macro token trees may be well formed even when expanded code is invalid.
- On the tested installation, `rust-analyzer parse --no-dump` and `--json` both exited successfully on invalid syntax. A JSON error-node search also missed an unclosed body. Use the diagnostic interface for semantic feedback.
- Dependency-only emission caught missing modules and macros in additional examples. A standalone module with `use super::*` lacks its parent context. Dependencies, conditional compilation and macros must match the real package for meaningful results.
- `cargo check` already avoids final code generation. Nightly `-Zno-codegen` still performs analysis. Changing LLVM to Cranelift primarily targets generated binaries and test builds. Benchmark it separately from the edit loop.

## Experiments in increasing order of maintenance

### 1. Keep analysis resident

Start with [native rust-analyzer diagnostics](architecture.md#resident-analysis). On the control crate they found 16 of 20 errors and missed only ownership errors. A selective driver is therefore worth building only if it adds borrow checking, which is the one gap left. Compare missing diagnostics, false alarms and time to a version-matched result. A persistent parser can also remove most of the process launch cost in the syntax experiment.

### 2. Replay a real compiler invocation

For a trusted workspace, use `RUSTC_WORKSPACE_WRAPPER` to observe Cargo's workspace invocation. Forward normal invocations unchanged. Cargo may nest the wrapper with sccache and change artifact hashes. Record the wrapper configuration in every comparison.

Capture the working directory, compiler revision, edition, crate type, target, cfg flags, dependency search paths, externs and required build-script inputs. Retain only approved environment inputs. Expire the context when manifests, the lockfile, toolchain, features, artifacts, generated sources or path dependencies change.

For an isolated replay, replace the entire emission list with dependency information only. Redirect all outputs, including explicit paths and incremental state, into disposable storage. Appending another emit option to Cargo's command can leave metadata enabled. Never report a partial invocation as a successful Cargo build or populate its cache with placeholder metadata.

Continue only if this catches useful failures beyond parsing and beats a warm ordinary check. The initial Bukko replay still took seconds.

### 3. Select compiler queries

Prototype a separate driver on a pinned nightly with matching compiler development components. Use a callback after expansion to map source ranges to affected HIR owners and request body type checking for a private function. Optionally evaluate MIR borrow checking separately. Stop before the full analysis entry point.

Rust queries have dependencies. Type inference can trigger trait resolution, constant evaluation and work outside the selected body. Query names and prerequisites vary by revision. Treat missing diagnostics, compiler crashes, unsupported inputs and ambiguous mappings as incomplete results.

Start with edits wholly inside one private, non-macro function whose signature is unchanged. Escalate changes involving imports, trait implementations, public interfaces, generics, macros, build scripts, cfg or multiple owners. A changed span alone cannot establish the complete impact set.

### 4. Fork only for a measured blocker

Consider a rustc fork if an unstable driver cannot access a necessary query or a measured compiler cost cannot be bypassed externally. Consider a Cargo patch only for measured orchestration or freshness costs that remain after controlling contention and storage. Document the exact upstream limitation, regression corpus, update cost and fallback first. Neither fork should become a prerequisite for ordinary project verification.

## Decision rule

Compare every option with the same edits and final gates. Prefer the simplest backend that reduces end-to-end time while reporting its limitations accurately. If most missed errors are macro-related, improve project loading before building a selective type checker. If queueing dominates, prioritize the scheduler.

See the [sources](../references/README.md) and [experiment plan](../../impl-plans/active/feedback-baseline.md).
