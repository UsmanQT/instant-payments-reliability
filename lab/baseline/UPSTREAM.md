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
| 2026-12-05 | `config.rb` | Added `Stripe.max_network_retries = 0` | stripe-ruby 3.3.2 (upstream) defaulted to 0 retries; stripe-ruby 21.1.0 defaults to 2 and retries on read timeouts, connection errors and 409s. Without this, a timed-out charge is retried silently inside the SDK while `atomic_phase` holds its serializable transaction, which changes the failure behavior this project studies (review of #11) |
| 2026-12-05 | `api.rb` | Added `set :host_authorization, { permitted_hosts: [] }` | Sinatra 4.2 rejects Host headers other than `localhost`, `.localhost`, `.test` and IP addresses in development with 403 "Host not permitted"; Sinatra 2 (upstream) had no such check. An empty list permits every host, as upstream did (review of #11) |
| 2026-12-05 | `config.rb` | Added `Stripe.api_base = ENV["STRIPE_API_BASE"]` when set | Lets the baseline use stripe-mock instead of the real Stripe API (#2) |
| 2026-12-05 | `api.rb` | Added `set :bind, ENV["API_BIND"]` when set | Sinatra binds to `localhost` in development, so other containers could not reach the API. docker-compose sets `API_BIND=0.0.0.0` (#2) |
| 2026-12-05 | `spec/api_spec.rb`, `spec/spec_helper.rb` | Tagged `stores results for a permanent failure` with `requires_real_stripe`; excluded such specs when `STRIPE_API_BASE` is set | stripe-mock accepts every charge and cannot produce the card decline the spec expects (#2) |
| 2026-12-05 | `.travis.yml` | Removed | Replaced by `.github/workflows/baseline.yml` at the repository root (#2) |
| 2026-12-05 | `Dockerfile`, `.dockerignore`, `docker-compose.yml`, `docker/initdb.sh`, `scripts/smoke_test.sh`, `RUNNING.md` | Added | Run the baseline and its tests with Docker and stripe-mock, locally and in CI (#2) |
| 2026-12-05 | `scripts/checks/enqueuer_batch.rb`, `scripts/checks/stripe_network_error.rb` | Added | Reproduce findings F1 and F2 in `docs/ARCHITECTURE.md`. They read and call the baseline code but do not change it (#3) |

Application logic is unchanged. The lines added to `config.rb` and `api.rb` restore upstream behavior that the dependency upgrade had changed, or are configuration switches that do nothing unless their environment variable is set.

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

## Verification of the review fixes (2026-12-05)

Same Docker setup as above.

- **Stripe retries:** a probe that answers every request with 503 received 3 requests from one `Stripe::Charge.create` with the SDK defaults, and 1 request after loading the baseline's `config.rb`.
- **Host check:** with the fix, requests with `Host: localhost:5004`, `api:5004` and `baseline.internal:5004` all return 201. Control run with the `host_authorization` line removed: `Host: api:5005` returns 403 "Host not permitted".
- **RSpec:** unchanged, 28 of 29 pass (same stripe-mock limitation as above).

## Known limitations

- The results in the two verification sections above were produced with a stripe-mock preload helper that was not committed. Since #2 the same checks can be rerun from the repository: see `RUNNING.md` and the section below.
- With stripe-mock, nothing can be learned about Stripe-side idempotency or card declines, because stripe-mock is stateless. This matters for E01 (#4).

## Verification of the Docker setup (2026-12-05, #2)

Reproducible from the repository with the commands in `RUNNING.md`. The same steps run in CI (`.github/workflows/baseline.yml`).

- `docker compose run --rm test`: 28 examples, 0 failures. The `requires_real_stripe` spec is excluded.
- `docker compose up -d` then `./scripts/smoke_test.sh`: all checks pass (new key → 201, replay → 201, changed parameters → 409, `Host: api` → 201, exactly one ride for the replayed key, all four processes running).
- `simulator` profile: traffic reaches the API through the shared network; requests split between 201 and deliberate 500s, leaving keys at `ride_created` for the completer.
