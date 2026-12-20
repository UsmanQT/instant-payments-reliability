# Changelog

All notable changes to this project are listed here, one section per tagged release. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Theme 5, learning-guided reliability: research question, three applications (learned fault search, unknown-outcome resolver, early warning of rail degradation), hypotheses and prior work in `research/05-learning-guided-reliability`, and ADR 0004 (models advise in the control plane; the money path stays deterministic). The roadmap gains Phase 7, Learning-guided resolution; the former Phase 7 is now Phase 8.

## [0.1.0] - 2026-12-08

Phase 1: Foundation.

### Added

- Repository structure for the four research themes, the postmortem dataset format, the experiment template, issue templates and the roadmap.
- `lab/baseline`: snapshot of brandur/rocket-rides-atomic at `94b370d` (MIT) as a reference system.
- Architecture decision records 0001–0003.
- Docker setup for `lab/baseline` (Postgres, stripe-mock, all processes), a smoke-test script, and a GitHub Actions workflow running the specs and smoke test on every push and pull request (#2).
- `docs/ARCHITECTURE.md`: the baseline's processes, recovery points and what a crash at each point leaves behind, plus four findings from studying the code; two check scripts in `lab/baseline/scripts/checks/` reproduce the verified ones (#3).

### Changed

- `lab/baseline` runs on Ruby 4.0.10 with current gems. Its lockfile was regenerated and `rackup` added so the API server can start under Sinatra 4 (#1).
- `lab/baseline` can point Stripe at stripe-mock (`STRIPE_API_BASE`) and bind to all interfaces (`API_BIND`); the upstream `.travis.yml` was removed (#2).
- `lab/baseline` keeps upstream behavior under the new gems: Stripe SDK network retries are turned off (stripe-ruby 21 defaults to 2), and Sinatra 4's localhost-only host check is disabled (#1).

[Unreleased]: https://github.com/UsmanQT/instant-payments-reliability/compare/v0.1...HEAD
[0.1.0]: https://github.com/UsmanQT/instant-payments-reliability/releases/tag/v0.1
