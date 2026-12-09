# Baseline architecture: rocket-rides-atomic

> **Inherited.** This document describes the design of [rocket-rides-atomic](https://github.com/brandur/rocket-rides-atomic) by Brandur Leach (MIT), kept in [`lab/baseline/`](../lab/baseline). The design is his, explained in his article [Implementing Stripe-like Idempotency Keys in Postgres](https://brandur.org/idempotency-keys). Sections marked **Added in this project** are this project's own analysis. Line numbers refer to the files in `lab/baseline/` as of issue #3.

The goal of this document: someone who has not read the code can predict what happens after a crash at any point of a request.

## The problem it solves

`POST /rides` creates a ride and charges the user $20 through Stripe. The charge is an external side effect that cannot be rolled back with the database. If the server crashes or the network fails halfway, the client does not know whether it was charged. The baseline makes the request safe to retry: the client sends an `Idempotency-Key` header, and every retry with the same key continues the original request instead of starting a new one.

## Processes

| Process | File | What it does |
|---|---|---|
| `api` | [`api.rb`](../lab/baseline/api.rb) | Serves `POST /rides`. Runs the request as a series of **atomic phases**, each a `SERIALIZABLE` Postgres transaction, and records progress on the idempotency key as a **recovery point**. |
| `completer` | [`completer.rb`](../lab/baseline/completer.rb) | Every 5 s, finds keys that are unfinished, created more than 5 minutes ago, not tried in the last minute, and unlocked or locked more than 90 s ago (lines 22–31), and replays each request through the API in-process with the stored parameters (lines 44–52). This finishes requests whose client gave up. |
| `enqueuer` | [`enqueuer.rb`](../lab/baseline/enqueuer.rb) | Every 5 s, takes up to 1000 rows from `staged_jobs`, "enqueues" them (here it only logs them), and deletes them (lines 17–36). This is a transactional outbox: the receipt job is written in the same transaction as the request's final state, so it exists if and only if that state was committed. |
| `reaper` | [`reaper.rb`](../lab/baseline/reaper.rb) | Every 5 s, deletes idempotency keys older than 72 hours, whatever their recovery point (lines 18–26). Rides keep their row; their `idempotency_key_id` becomes `NULL` (`schema.sql` lines 98–99). |
| `simulator` | [`simulator.rb`](../lab/baseline/simulator.rb) | Test traffic. Sends a request with a new random key every 0–1 s; about half carry `raise_error=true`, which makes the API fail just before the charge (`api.rb` line 120). That flag is not stored on the key, so the completer later finishes those requests. |

`setup` ([`up.rb`](../lab/baseline/up.rb)) seeds two users and their Stripe customers once.

## Data

| Table | Purpose | `schema.sql` |
|---|---|---|
| `idempotency_keys` | One row per `(user_id, idempotency_key)`, unique. Holds the stored request (`request_method`, `request_path`, `request_params`), progress (`recovery_point`), a lock (`locked_at`), the last attempt (`last_run_at`) and, once finished, the stored response (`response_code`, `response_body`). | lines 7–32 |
| `rides` | The ride. `idempotency_key_id` is unique, so one key can never have two rides. `stripe_charge_id` is `NULL` until a charge succeeds. | lines 90–113 |
| `audit_records` | Written in the same transaction as the ride. | lines 65–83 |
| `staged_jobs` | Outbox for the receipt job. | lines 123–127 |
| `users` | The two seeded users and their Stripe customer IDs. | lines 37–48 |

## Timeouts and limits

| Constant | Value | Meaning | `api.rb` |
|---|---|---|---|
| `IDEMPOTENCY_KEY_LOCK_TIMEOUT` | 90 s | A lock older than this is treated as abandoned and can be taken again | line 202 |
| `IDEMPOTENCY_KEY_COMPLETER_TIMEOUT` | 300 s | The completer only touches keys created at least this long ago | line 196 |
| `IDEMPOTENCY_KEY_COMPLETER_LAST_RUN_THRESHOLD` | 60 s | ...and not attempted within this window | line 192 |
| `IDEMPOTENCY_KEY_REAP_TIMEOUT` | 72 h | The reaper deletes keys older than this | line 220 |
| `IDEMPOTENCY_KEY_MIN_LENGTH` | 20 | Shorter keys get 400 | line 208 |

## How an atomic phase works

`atomic_phase` (`api.rb` lines 375–413) runs a block in one `SERIALIZABLE` transaction. The block returns one of three things, and the matching update to the key is made **in the same transaction**:

| Return value | Effect on the key |
|---|---|
| `NoOp` | none |
| `RecoveryPoint(name)` | `recovery_point = name` |
| `Response(status, body)` | `recovery_point = finished`, response stored, lock released |

So the work of a phase and the recovery point that says "this phase is done" commit together or not at all. That is the property everything below depends on: after any crash, the recovery point says exactly which phases are committed.

If the block raises, the transaction rolls back, and the `ensure` clause releases the key's lock straight away (lines 400–411) so a retry can proceed. A serialization conflict returns 409 "retry"; any other error returns 500 "retry with the same key". A **crash** (the process dies) skips the `ensure`, so the lock stays until the 90 s lock timeout.

## One request, through every recovery point

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant A as API
    participant DB as Postgres
    participant S as Stripe

    C->>A: POST /rides, Idempotency-Key: K
    rect rgba(128,128,128,0.08)
    Note over A,DB: Phase 0: lookup or insert key (lines 43–78)
    A->>DB: BEGIN SERIALIZABLE
    A->>DB: find key K for user
    alt new key
        A->>DB: INSERT key (recovery_point = started, locked_at = now)
    else existing key
        Note over A: params differ → 409. Locked under 90 s ago → 409. Otherwise take the lock (unless finished)
    end
    A->>DB: COMMIT
    end
    rect rgba(128,128,128,0.08)
    Note over A,DB: started → ride_created (lines 86–109)
    A->>DB: BEGIN, then INSERT ride (stripe_charge_id NULL), then INSERT audit record
    A->>DB: UPDATE key SET recovery_point = ride_created, then COMMIT
    end
    rect rgba(128,128,128,0.08)
    Note over A,S: ride_created → charge_created (lines 111–148)
    A->>DB: BEGIN
    A->>S: Charge.create($20, Idempotency-Key: rocket-rides-atomic-{key id})
    alt charge succeeds
        S-->>A: charge ch_…
        A->>DB: UPDATE ride SET stripe_charge_id, then UPDATE key SET recovery_point = charge_created
    else card declined
        S-->>A: CardError
        A->>DB: UPDATE key: finished, response 402
    else any other Stripe error (including network errors and timeouts)
        S--xA: StripeError
        A->>DB: UPDATE key: finished, response 503
    end
    A->>DB: COMMIT
    end
    rect rgba(128,128,128,0.08)
    Note over A,DB: charge_created → finished (lines 150–164)
    A->>DB: BEGIN, then INSERT staged_job (send_ride_receipt)
    A->>DB: UPDATE key: finished, response 201, unlock, then COMMIT
    end
    A-->>C: stored response (201, 402 or 503)
```

The Stripe call is made while the phase's transaction is open, so the database transaction stays open for the whole network call. The idempotency key sent to Stripe is derived from the key's database ID, not from the client's header (line 136), so it is unique across all users of one database. It is not unique across database resets: key IDs restart at 1 after `docker compose down -v`. Against a real Stripe test account, a reset within 24 hours reuses Stripe keys, and Stripe either replays an earlier charge or, if the parameters differ, returns an idempotency error that the baseline stores as 503.

## What a crash at each point leaves behind

"Crash" means the API process dies (for example `kill -9`, or the host is lost). The open transaction is rolled back by Postgres and the `ensure` does not run.

| # | Crash happens | Committed in the database | Not committed | What a client retry with the same key does | What the completer does |
|---|---|---|---|---|---|
| 1 | Before phase 0 commits | First attempt with this key: nothing. Later attempt: the key as it was | First attempt: the key. Later attempt: the new lock | First attempt: starts fresh, as a new request. Later attempt: resumes from the key's recovery point (after the old lock expires, if one was held) | First attempt: nothing (there is no key). Later attempt: as in the row for the key's recovery point |
| 2 | In phase `started` | Key at `started`, **locked** | Ride, audit record | 409 "in progress" until the lock is 90 s old, then creates the ride and continues | After 5 min: replays the request, which continues from `started` |
| 3 | In phase `ride_created`, before the Stripe call | Key at `ride_created`, locked; ride with no charge | Nothing else | 409 until 90 s, then calls Stripe and continues | After 5 min: same as the retry |
| 4 | In phase `ride_created`, **after Stripe made the charge**, before `COMMIT` | Same as row 3. The database does not know the charge exists | `stripe_charge_id`, recovery point | 409 until 90 s, then calls Stripe again **with the same Stripe idempotency key**. Stripe returns the original charge instead of charging again, and the request continues. See the 24 h limit below | After 5 min: same as the retry |
| 5 | In phase `charge_created` | Key at `charge_created`, locked; ride with `stripe_charge_id` | Staged job, response | 409 until 90 s, then writes the receipt job and returns 201. **No second Stripe call** | After 5 min: same as the retry |
| 6 | After the final `COMMIT`, before the response reaches the client | Everything: key `finished` with 201, ride, charge ID, staged job | — | Returns the stored 201. No work is repeated | Nothing (key is finished) |

Two rules make the table easy to predict:

1. **The recovery point is the truth.** A retry always resumes at the phase after the last committed recovery point. Work in an uncommitted phase is redone.
2. **Only the charge phase has a side effect outside the database**, so only row 4 depends on something other than Postgres: Stripe's own idempotency key.

### Failures that are not crashes

| Situation | Response | Key afterwards | Retrying the same key |
|---|---|---|---|
| Exception inside a phase (bug, database error, `raise_error=true`) | 500 | Unchanged recovery point, unlocked | Resumes immediately |
| Serialization conflict with a concurrent request | 409 "retry" | Unchanged, unlocked | Resumes immediately |
| Same key sent again while the first request holds the lock | 409 "in progress" | Unchanged | Works once the first finishes or its lock is 90 s old |
| Same key, different parameters | 409 "mismatch" | Unchanged | Always 409 |
| Card declined | 402 | `finished`, 402 stored; ride kept with no charge | Returns the stored 402 |
| Any other Stripe error | 503 | `finished`, 503 stored; ride kept with no charge | Returns the stored 503 (see F2) |

## Findings from reading and running the code

**Added in this project.** These came up while writing this document. They are recorded here, not fixed: the baseline is a reference system and its code is kept as upstream wrote it ([ADR 0002](adr/0002-baseline-as-reference-system.md)).

### F1. The enqueuer can delete jobs it never enqueued — **Verified**

`enqueuer.rb` line 31 deletes `id <= jobs.last.id`. `jobs` is `order(:id).limit(1000)`, but Sequel's `Dataset#last` replaces the limit and runs `ORDER BY id DESC LIMIT 1`, so it returns the newest job in the whole table. With more than 1000 staged jobs, one pass enqueues 1000 and deletes all of them.

Separately, line 22 passes `isolation_level: :repeatable_read`, but Sequel's option is `isolation:`. The unknown option is ignored and the transaction runs at Postgres's default, read committed (confirmed with `SHOW transaction_isolation` in Sequel 5.110). The comment above it says repeatable read is needed so the `DELETE` sees the same jobs as the `SELECT`. At read committed, a job committed between the two can also be deleted without being enqueued. This race was found by reading the code and was not reproduced.

- Check: [`lab/baseline/scripts/checks/enqueuer_batch.rb`](../lab/baseline/scripts/checks/enqueuer_batch.rb). Result: `staged=1500 enqueued=1000 remaining=0 lost=500`.
- `enqueuer.rb` is unchanged from upstream at `94b370d`.
- Why it matters here: the outbox is the pattern payments-lab will use for money side effects (ledger postings, notifications to other rails). A lost receipt is minor; a lost settlement message is not.

### F2. A network error on the charge becomes a permanent 503 — **Verified** for connection errors

The `ride_created` phase catches every `Stripe::StripeError` that is not a card error and stores `503 "Please contact support"` as the **final** response (`api.rb` lines 142–143). In stripe-ruby 21.1.0, connection failures **and read timeouts** (`Net::ReadTimeout`) are raised as `Stripe::APIConnectionError`, a subclass of `StripeError` (`stripe/api_requestor.rb`, `NETWORK_ERROR_MESSAGES_MAP`).

A read timeout is the classic unknown outcome: Stripe may have made the charge. The baseline records it as finished with no charge. A retry with the same key returns the stored 503, and the completer skips finished keys, so the request is never resumed. To try again, the client must use a new key, which creates a new ride and sends Stripe a **new** idempotency key, so if the first charge did go through, the user is charged twice.

- Check: [`lab/baseline/scripts/checks/stripe_network_error.rb`](../lab/baseline/scripts/checks/stripe_network_error.rb), with Stripe unreachable (connection refused). Result: first request 503, key `finished` with 503, ride with `stripe_charge_id = nil`, same key again 503.
- **Not yet verified:** an actual read timeout after Stripe has made the charge. Connection refused proves the error path; it cannot show a charge that exists at Stripe, and stripe-mock cannot either because it is stateless. This is the core scenario for experiment E01 (#4).
- The rescue clauses are unchanged from upstream. Whether stripe-ruby 3.3.2 (the upstream version) classified timeouts the same way was not checked.

### F3. Stripe forgets idempotency keys after 24 hours; the baseline keeps retrying for 72 — not verified

Row 4 of the crash table is safe only while Stripe still remembers the idempotency key. Stripe's v1 API says keys can be removed once they are at least 24 hours old, and a reused key after that is treated as a new request ([Stripe: Idempotent requests](https://docs.stripe.com/api/idempotent_requests)). The completer keeps retrying unfinished keys until the reaper deletes them at 72 hours. A key stays at `ride_created` only when that phase rolls back after the Stripe call: a crash, a database error, or a serialization failure at `COMMIT` (a Stripe outage does not do it, because Stripe errors finish the key with 503, see F2). If that keeps happening for more than 24 hours after the first attempt, for example through repeated crashes or a long database failover, the completer retries against a Stripe that may no longer deduplicate the key.

- Source: code reading plus Stripe's documentation. Not tested; stripe-mock does not implement idempotency.

### F4. The reaper deletes unfinished keys — not verified

`reaper.rb` deletes keys older than 72 h whatever their `recovery_point`. A key still at `ride_created` is deleted with its ride left at `stripe_charge_id = NULL` and `idempotency_key_id = NULL`: an unpaid ride that nothing will finish or report. A client retrying with the same key after that starts a brand-new request.

- Source: code reading. Not tested.

## Limitations

- F2 is verified only for connection errors, not for read timeouts after a successful charge.
- F3 and F4 are from reading the code and documentation and have no reproduction yet.
- Everything here runs against stripe-mock, which accepts every request and remembers nothing.
- Line numbers will drift if files in `lab/baseline/` change; `UPSTREAM.md` lists every change.
