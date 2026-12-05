# Development Log

A dated record of what was done, what failed and what was decided. Only things that actually happened go here. Newest entries first.

## 2026-12-05 — Issue #2: Docker setup and CI for the baseline

- Added a Docker setup in `lab/baseline/`: a Dockerfile (Ruby 4.0.10), `docker-compose.yml` with Postgres 17.12, stripe-mock v0.206.0, a one-time `setup` job that seeds the users, and the four baseline processes. Optional `simulator` and `test` profiles.
- Code switches, each inactive unless its environment variable is set: `STRIPE_API_BASE` points Stripe at stripe-mock, `API_BIND` overrides Sinatra's localhost-only bind. Tagged the one spec that needs a real card decline as `requires_real_stripe` and skip it under stripe-mock.
- Two compose details worth remembering: the Postgres healthcheck uses TCP (`-h 127.0.0.1`), because during first-start initialization Postgres listens only on a Unix socket and a socket check would pass before the databases exist. And because `simulator.rb` and `spec_helper.rb` hard-code `localhost`, those containers share the network of `api` and `postgres` instead of changing upstream code.
- Added `scripts/smoke_test.sh` and a GitHub Actions workflow that builds, runs the specs, starts the stack and runs the smoke test. The workflow has no path filter so it always reports and can become a required check.
- Results, all local: specs 28 examples, 0 failures (1 excluded); smoke test passed; simulator traffic reached the API. This replaces the uncommitted preload helper used in #1, so results can now be rerun from the repository.
- Removed upstream `.travis.yml`.

## 2026-12-05 — Review fixes for PR #11

- Reviewed PR #11 and found two behavior changes caused by the dependency upgrade, both confirmed in the gems' source:
  - stripe-ruby went from 0 default network retries (3.3.2) to 2 (21.1.0). The SDK would silently retry a timed-out charge while `atomic_phase` holds its serializable transaction, hiding exactly the timeouts experiment E01 (#4) needs to see. Added `Stripe.max_network_retries = 0` to `config.rb`. A 503 probe showed 3 requests before the fix and 1 after.
  - Sinatra 4.2 rejects Host headers other than localhost in development with 403. This would have broken the docker-compose setup in #2, where the simulator calls the API by service name. Added `set :host_authorization, { permitted_hosts: [] }` to `api.rb`. With the fix, `Host: api` returns 201; without it, 403.
- Both lines restore upstream behavior and are recorded in `lab/baseline/UPSTREAM.md`. Specs unchanged at 28 of 29.
- Left for #2: the API binds to localhost in development mode (also true upstream), and the stripe-mock setup still has to be committed so results can be rerun from the repository.
- **Lesson:** a dependency upgrade can change behavior without failing any test. For a reference system, check default settings (retries, timeouts, security middleware) and not just whether the tests pass.

## 2026-11-30 — Issue #1: baseline on current Ruby

- Pinned the baseline to Ruby 4.0.10 (`lab/baseline/.ruby-version`). Worked entirely in Docker (`ruby:4.0`) so the host Ruby was not changed.
- Deleted the upstream `Gemfile.lock` and resolved fresh. `bundle install` succeeded with no Gemfile changes. Several gems jumped major versions (stripe 3 → 21, sinatra 2 → 4, rack 2 → 3, puma 4 → 8, pg 0.18 → 1.7).
- Ran the specs against Postgres 17 and stripe-mock: 28 of 29 passed with no code changes. The failing spec needs real Stripe to decline a test card, which stateless stripe-mock cannot do.
- **The specs missed one break:** the API server would not start ("Sinatra could not start, the required gems weren't found"). Rack 3 moved the server launcher into the `rackup` gem, and the specs never start a server because they use rack-test. Added `gem "rackup"` to the Gemfile. **Lesson:** the test suite alone is not enough to verify the baseline; a startup smoke test belongs in CI (#2).
- Smoke-tested the running API. A new key returned 201. A repeated key replayed the stored 201 with exactly one ride and charge in the database. A key with changed parameters returned 409. All workers started.
- My first two smoke runs reported HTTP 000. The first was my mistake: a preload file was loaded before Bundler. The second was the missing `rackup`. Neither was a baseline bug apart from `rackup`.
- All changes are recorded in `lab/baseline/UPSTREAM.md`.

## 2026-11-05

- Created the repository with the research structure: four theme folders, the postmortem dataset format, the experiment template, issue templates and the roadmap.
- Imported `lab/baseline` from brandur/rocket-rides-atomic at commit `94b370d` as a file snapshot. Left out the upstream `.env` and replaced the Stripe test key in `spec/spec_helper.rb` with a placeholder, so no API keys are committed. Changes are listed in `lab/baseline/UPSTREAM.md`.
- Recorded three decisions: [ADR 0001](adr/0001-single-repository.md) (one repository for all themes), [ADR 0002](adr/0002-baseline-as-reference-system.md) (baseline kept as a reference system), [ADR 0003](adr/0003-python-for-payments-lab.md) (Python for payments-lab).
- Not yet done: the baseline has not been run, and its tests have not been executed in this repository.
