# Diagnostic coverage probe

Measures which Rust errors each fast-feedback option reports, using `cargo check --all-targets` as ground truth. It answers workstream 2 of the [fast feedback baseline](../../impl-plans/active/feedback-baseline.md) for a small control crate. Findings are summarized in [design-coverage.md](../../design-docs/specs/design-coverage.md).

## Layout

| Path | Purpose |
|---|---|
| `fixture/` | Dependency-free control crate with three modules, a macro and a test module |
| `cases.json` | One find/replace edit per case with the expected outcome |
| `Coverage/Verdict.lean` | The response contract as a function with proofs: only an answer for the requested revision can be clean |
| `Coverage/Lsp.lean` | Minimal LSP client over stdio |
| `Coverage/Resident.lean` | Resident rust-analyzer session with push and pull delivery |
| `Coverage/Probes.lean` | One-shot probes: rustfmt, rustc stopping points, Cargo and the rust-analyzer batch CLI |
| `Coverage/Report.lean` | Markdown rendering |
| `results/latest.md`, `results/latest.json` | Output of the most recent run |

## Run

Build with the Lean toolchain declared in the repository `mise.toml`, then pass explicit tool locations. The harness copies the fixture into a temporary directory, sets its own Cargo target and build directories, disables `RUSTC_WRAPPER`, and removes the directory afterwards.

```sh
cd prototypes/diagnostic-coverage
mise exec -- lake build
./.lake/build/bin/coverage \
  --stable-bin "$(dirname "$(rustup which --toolchain stable cargo)")" \
  --nightly-bin "$(dirname "$(rustup which --toolchain nightly rustc)")" \
  --rust-analyzer "$(command -v rust-analyzer)"
```

`--nightly-bin` is optional and enables the two nightly probes. `--only id,id` restricts the cases. `--wait-ms` bounds how long a session waits for an answer tied to the edited revision. `--quiet-ms` is the silence that ends a push observation.

## Adding a case

Add an entry to `cases.json`. `find` must occur exactly once in the named fixture file. Set `expect` to `error` or `ok`. The report states whether Cargo agreed with every expectation, so a wrong expectation is visible.

## Limits

- The fixture has no dependencies, procedural macros or build scripts. Coverage on a real application can be worse.
- Launch times and latencies come from a single run on a shared machine. Use them for order of magnitude only.
- The resident sessions send in-memory edits. They do not write the edited file to disk.

Set `COVERAGE_TRACE=1` to print every server notification to stderr when a session behaves unexpectedly.
