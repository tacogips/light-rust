# Deployment decisions

These decisions can wait until the [baseline experiment](../../impl-plans/active/feedback-baseline.md) is complete.

| Decision | Initial investigation | Evidence needed before expanding |
|---|---|---|
| Which environments should the first release support? | Apple Silicon macOS and a trusted local Git checkout | Additional target projects and platform requirements |
| Which processes share a build budget? | Opt-in Light Rust clients under one user account | Queue fairness, memory use and compatibility with editors and CI |
| Should nightly be a supported dependency? | Stable default with isolated experimental nightly probes | Measurable improvement over native diagnostics plus an owner for compiler upgrades |
| How much resident memory is acceptable? | Start with one active workspace and evict idle state | Peak memory, swap activity and cold restart penalty on concurrent workloads |

No global Cargo wrapper, shared cache migration or machine-wide configuration change is implied by this design.
