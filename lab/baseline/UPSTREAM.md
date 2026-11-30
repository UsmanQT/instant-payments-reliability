# Upstream provenance

| | |
|---|---|
| Upstream | https://github.com/brandur/rocket-rides-atomic |
| Commit | `94b370ddbdc8d08fb263f07c221bab42190d48e6` (2022-12-01) |
| License | MIT (see `LICENSE` in this folder) |
| Author | Brandur Leach |
| Imported | 2026-11-05 as a file snapshot; upstream git history is not included |
| Related article | Brandur Leach, "Implementing Stripe-like Idempotency Keys in Postgres", https://brandur.org/idempotency-keys |

## Why it is here

This is the **reference system** for Theme 2. It implements idempotency keys, atomic phases with recovery points, a completer, a transactionally staged job queue and a key reaper around an external charge that cannot be rolled back. Experiments in this project test how that design behaves under faults. See [ADR 0002](../../docs/adr/0002-baseline-as-reference-system.md).

## Changes from upstream

Keep this list complete. Every change to files in this folder must be recorded here.

| Date | File | Change | Reason |
|---|---|---|---|
| 2026-11-05 | `.env` | Not imported; replaced with `.env.example` | The upstream file contains a Stripe test API key. Secrets, even test ones, are not committed here |
| 2026-11-05 | `spec/spec_helper.rb` | Stripe test key replaced with `sk_test_placeholder` | Same reason. Specs that call Stripe for real will need stripe-mock (tracked as an issue) |
| 2026-11-05 | `UPSTREAM.md`, `.env.example` | Added | Provenance and configuration example |
| 2026-11-30 | `.ruby-version` | Added, pinned to `4.0.10` | Upstream targeted Ruby 2.4.2, which is end-of-life and cannot build the old native gems (#1) |
| 2026-11-30 | `Gemfile.lock` | Regenerated from scratch with current gem versions (Bundler 4.0.20), with platforms for Linux and macOS | The upstream lock (pg 0.18, puma 4.3, byebug 9, Bundler 1.14) does not install on current Ruby (#1) |
| 2026-11-30 | `Gemfile` | Added `gem "rackup"` | Sinatra 4 / Rack 3 moved the server launcher into the `rackup` gem. Without it, `ruby api.rb` exits with "Sinatra could not start" (#1) |

No application code (`*.rb`, `schema.sql`, specs) has been changed to support the upgrade.

## Major dependency changes (2026-11-30)

| Gem | Upstream lock | Now |
|---|---|---|
| Ruby | 2.4.2 (Travis) | 4.0.10 |
| stripe | 3.3.2 | 21.1.0 |
| sinatra / rack | 2.2.3 / 2.2.4 | 4.2.2 / 3.2.9 |
| puma | 4.3.12 | 8.1.3 |
| pg | 0.18.3 | 1.7.0 |
| sequel | 5.0.0 | 5.110.0 |
| rspec | 3.4.0 | 3.13.2 |
| webmock | 2.3.2 | 4.0.0 |

## Verification (2026-11-30)

Run in Docker (`ruby:4.0`, `postgres:17`, `stripe/stripe-mock:latest`). The Stripe client was pointed at stripe-mock through a temporary preload file that was not committed. Making this permanent is #2.

- **RSpec:** 28 of 29 examples pass. The one failure, `API idempotency keys and recovery stores results for a permanent failure`, expects real Stripe to decline the test card `tok_chargeCustomerFail`. stripe-mock is stateless and accepts every charge, so this test needs real Stripe or a stubbed decline. It is not caused by the upgrade.
- **API server:** starts with Puma 8. A new idempotency key returns 201. Repeating the same key returns the stored 201 and creates no second ride or charge (checked in the database). The same key with different parameters returns 409.
- **Workers:** `completer`, `enqueuer` and `reaper` start and poll. `simulator` sends traffic; about half its requests return 500 on purpose (`raise_error=true`, `simulator.rb` lines 29–35).

## Known limitations

- `.travis.yml` is from upstream and no longer used. CI moves to GitHub Actions in #2.
- With stripe-mock, nothing can be learned about Stripe-side idempotency or card declines, because stripe-mock is stateless. This matters for E01 (#4).
