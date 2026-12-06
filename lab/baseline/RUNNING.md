# Running the baseline

*Added in this repository.* `README.md` in this folder is Brandur Leach's original and describes the upstream setup (forego and a real Stripe test account). This file describes how to run the baseline here, with Docker and no Stripe account.

## Requirements

Docker with Docker Compose. Nothing else is installed on your machine.

## Commands

Run these from `lab/baseline/`.

| What | Command |
|---|---|
| Start everything | `docker compose up -d --build` |
| Check it works | `./scripts/smoke_test.sh` |
| Run the test suite | `docker compose run --rm test` |
| Add simulated traffic | `docker compose --profile simulator up -d simulator` |
| Follow logs | `docker compose logs -f api completer` |
| Open a database shell | `docker compose exec postgres psql -U postgres -d rocket-rides-atomic` |
| Stop and delete all data | `docker compose --profile test --profile simulator down -v --remove-orphans` |

The API listens on http://localhost:5004. Example request:

```bash
curl -X POST localhost:5004/rides \
  -H "Authorization: user@example.com" \
  -H "Idempotency-Key: my-first-key-0000000001" \
  -d "origin_lat=0.0&origin_lon=0.0&target_lat=0.0&target_lon=0.0"
```

Idempotency keys must be at least 20 characters.

## What runs

| Service | Role |
|---|---|
| `postgres` | PostgreSQL 17. `docker/initdb.sh` creates the `rocket-rides-atomic` and `rocket-rides-atomic-test` databases and loads `schema.sql` into both on first start |
| `stripe-mock` | Stripe's official mock server, in place of the real Stripe API |
| `setup` | Runs `up.rb` once to create the two users and their Stripe customers, then exits |
| `api`, `completer`, `enqueuer`, `reaper` | The baseline processes from `Procfile` |
| `simulator` | Optional (`simulator` profile): sends traffic, about half of which fails on purpose |
| `test` | Optional (`test` profile): runs the RSpec suite against the test database |

## Limits of stripe-mock

stripe-mock is stateless. It accepts every request and remembers nothing, so:

- It never declines a card. The spec that expects a decline is tagged `requires_real_stripe` and skipped when `STRIPE_API_BASE` is set.
- It does not enforce Stripe's idempotency keys. Experiments about Stripe-side deduplication need a different approach (see #4).

To use a real Stripe test account instead, remove `STRIPE_API_BASE` and set your own test key in `STRIPE_API_KEY`. Never commit a key.

## Checks for documented findings

`scripts/checks/` holds scripts that reproduce the findings in [`docs/ARCHITECTURE.md`](../../docs/ARCHITECTURE.md). Each file's header gives its command. They write to the development database, so run them on a stack you can throw away. Stop the stack's `enqueuer` before running `enqueuer_batch.rb`, or it will drain the same jobs.

## CI

`.github/workflows/baseline.yml` (repository root) runs the same steps on every push to `main` and every pull request: build, test suite, start the stack, smoke test.
