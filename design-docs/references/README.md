# Light Rust reference index

The [local observations](../specs/notes.md) describe a particular machine and workload. The sources below explain the mechanisms. Recheck unstable interfaces against the exact revision used for each experiment.

## Compiler

- [rustc 1.100.0 driver, lines 290–316](https://github.com/rust-lang/rust/blob/0ef1bc386059596dada8fb65b50425aab2ea637a/compiler/rustc_driver_impl/src/lib.rs#L290-L316) shows early returns before analysis.
- [Analysis passes in the same revision](https://github.com/rust-lang/rust/blob/0ef1bc386059596dada8fb65b50425aab2ea637a/compiler/rustc_interface/src/passes.rs#L1146-L1235) show the relationship between crate analysis and borrow checking.
- [Compiler driver interfaces](https://rustc-dev-guide.rust-lang.org/rustc-driver/intro.html) describe callbacks and the stability limits of compiler internals.
- [Demand-driven queries](https://rustc-dev-guide.rust-lang.org/query.html) explain dependencies between computations.
- [rustc command-line options](https://doc.rust-lang.org/rustc/command-line-arguments.html) document emission modes.

## Diagnostics and build orchestration

- [LSP pull diagnostics](https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/#textDocument_diagnostic) define the request that returns diagnostics for one document on demand.
- [Native rust-analyzer diagnostics](https://rust-analyzer.github.io/book/diagnostics.html) distinguish built-in analysis from Cargo findings.
- [rust-analyzer configuration](https://rust-analyzer.github.io/book/configuration.html) covers check-on-save, build scripts and procedural macros.
- [Cargo check](https://doc.rust-lang.org/cargo/commands/cargo-check.html) defines target selection and errors that require code generation.
- [Cargo environment variables](https://doc.rust-lang.org/cargo/reference/environment-variables.html) describe compiler wrappers and nesting.
- [Cargo rustc](https://doc.rust-lang.org/cargo/commands/cargo-rustc.html) explains which target receives additional arguments.
- [Cargo configuration](https://doc.rust-lang.org/cargo/reference/config.html) and [build cache layout](https://doc.rust-lang.org/cargo/reference/build-cache.html) cover job limits and artifact placement.
- [Cargo build scripts](https://doc.rust-lang.org/cargo/reference/build-scripts.html) cover compiler inputs and jobserver coordination.
- [sccache Rust support](https://github.com/mozilla/sccache/blob/main/docs/Rust.md) documents incremental compilation and cache eligibility.
- [Nextest filters](https://nexte.st/docs/filtersets/) describe selecting tests within the built targets.
