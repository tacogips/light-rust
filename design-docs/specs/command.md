# Light Rust command design

## Proposed client

The following commands describe an interface proposal. No Light Rust executable exists in this repository yet. The provisional name is `light-rust`.

| Example | Intended behavior |
|---|---|
| `light-rust start` | Start or attach to the per-user service and register the current workspace |
| `light-rust check --syntax src/lib.rs` | Parse exactly the named file without a session |
| `light-rust check --changed --json` | Request native diagnostics for saved Rust edits relative to HEAD and for files that depend on them |
| `light-rust check --diff origin/main` | Select edits relative to an explicit base |
| `light-rust verify` | Queue the project's configured final checks and report each outcome |
| `light-rust status` | Show workspace readiness, memory, active work and queue time |
| `light-rust stop` | Drain requests and shut down the service without killing unrelated processes |

Changed-file selection includes staged, unstaged and untracked Rust sources. Account for renames and deletions when invalidating the module graph. Changes outside Rust sources can require a workspace reload. An unavailable Git base must produce an explicit error.

## Response contract

Illustrative response for a saved edit. The latency and revision are examples.

```json
{
  "mode": "semantic",
  "revision": "example-42",
  "state": "complete",
  "files": ["src/lib.rs"],
  "diagnostics": [],
  "elapsed_ms": 84,
  "not_covered": ["borrow_check"],
  "compiler_verified": false
}
```

`not_covered` names error classes the backend cannot report. A semantic answer from rust-analyzer always lists the borrow checker, because the [coverage probe](design-coverage.md) found that it misses every ownership error. An agent that has just changed moves, borrows or lifetimes should go to `verify` early.

A completed request covers only the named mode and revision. Each finding carries a path, span, severity, source, message and code when available. Final verification reports compiler and test outcomes separately, including skipped checks and selected targets. Never treat an empty selection as a passing behavioral test.

| Proposed exit | Meaning |
|---|---|
| 0 | Requested analysis finished without errors in its declared scope |
| 1 | Diagnostics contain errors or a required verification command failed |
| 2 | Invalid request, configuration or unavailable backend |
| 3 | Incomplete, stale, timed out or superseded analysis |

The mapping from evidence to exit code is implemented and proved in [`Verdict.lean`](../../prototypes/diagnostic-coverage/Coverage/Verdict.lean). Exit 0 requires an answer for exactly the requested revision with no errors. No answer, or an answer for another revision, is exit 3.

`verify` must check all targets. In the probe, `cargo check --lib` passed an edit that broke a test module. Only `cargo check --all-targets` rejected it.

A caller may continue editing after partial feedback. It must obtain current final evidence before declaring the change verified. If semantic analysis is unavailable, identify a syntax-only fallback explicitly and return an incomplete semantic request.

## Runnable probes

Run these in a trusted Rust project with mise and the relevant toolchain installed. Use the project edition. The following example file belongs to Bukko.

```sh
export CARGO_TERM_QUIET=true
changed_file=src/ui/rich_doc_view/toolbars.rs
mise exec -- rustfmt --edition 2024 --emit stdout < "$changed_file" > /dev/null
mise exec -- rustc +nightly --edition=2024 -Zparse-crate-root-only "$changed_file"
```

The second command needs nightly. Neither command checks Rust types. For the existing Bukko baseline, run the following in its repository. Frozen commands require an up-to-date lockfile and locally available dependencies.

```sh
export CARGO_TERM_QUIET=true
mise exec -- rustc -vV
mise exec -- cargo --version
mise exec -- cargo metadata --frozen --format-version 1 --no-deps
time mise exec -- cargo check --frozen -p bukko --lib
mise exec -- sccache --show-stats
```

To compare what each fast check detects, build and run the [coverage harness](../../prototypes/diagnostic-coverage/README.md). It needs the Lean toolchain from `mise.toml` and writes its report to `prototypes/diagnostic-coverage/results/latest.md`.

Keep raw metadata local. It can contain absolute paths. The timing above includes mise startup. The [original measurements](notes.md) timed subprocesses inside a running mise environment. Use one consistent boundary per comparison.
