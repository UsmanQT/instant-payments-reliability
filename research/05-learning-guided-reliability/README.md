# Theme 5: Learning-Guided Reliability for Instant Payments

**Status:** Defined, not started · Milestones: Faults and money invariants, Learning-guided resolution, Multi-rail chaos

## Research question

Can machine learning make an instant-payment system resolve unknown outcomes faster and find money-safety bugs sooner, **without ever deciding money movement on its own**?

## Design principle: the model advises, the rules guarantee

Every model in this theme works in the **control plane**: it chooses *which* safe action to take and *when*. Deterministic code in the **money path** still enforces the invariants from [Theme 4](../04-money-invariants): no duplicate debit, no lost payment, balanced ledger. A wrong prediction may make the system slower or more expensive (more status inquiries, longer waits). It must never make the system incorrect. Each experiment in this theme reports invariant violations alongside the model's metrics, and the target for violations is exactly zero. See [ADR 0004](../../docs/adr/0004-ml-in-control-plane.md).

## Three applications

### 5A. Learned fault search (testing) — #17

Chaos testing usually injects faults at random. Double-charge bugs need very specific timing, for example "the process crashes after the charge and before the commit, and the database fails over two seconds later". Random search rarely hits that.

- **Idea:** learn a policy over fault schedules (which fault, where, when) that steers toward runs that come close to breaking a money invariant. Candidate methods: reinforcement learning, Bayesian optimization.
- **Reward:** distance to an invariant violation (for example, a charge exists at the rail with no committed record), not generic state coverage.
- **Benchmark:** F2 in [`docs/ARCHITECTURE.md`](../../docs/ARCHITECTURE.md) is only a sanity check: any network error to the payment provider triggers it, so random injection finds it quickly too. The real targets need a specific combination of faults, for example a crash between the charge and the commit followed by a database failover, and bugs seeded on purpose into payments-lab whose trigger conditions are known.
- **Metric:** invariant violations found per 1,000 runs and time to first violation, against random fault injection with the same budget.

### 5B. Unknown-outcome resolver (runtime) — #18

When a payment times out, the system must choose between waiting, sending a status inquiry to the rail (pacs.028 in ISO 20022), or escalating it to reconciliation while it stays `UNKNOWN`. It must not simply give up: marking an unknown payment as failed is exactly F2 in the baseline, and blind retries risk paying twice. A payment becomes failed only when the rail confirms it did not settle, and that step belongs to the deterministic money path.

- **Idea:** predict the probability that an unknown payment has already settled from the signals at that moment (elapsed time, error type, rail, recent rail health, retry history). Use it to choose and schedule the next safe action.
- **Guardrail:** the resolver may only pick from actions that cannot double-pay: wait, inquire, or escalate. It cannot mark a payment failed or settled. Sending a payment again on another rail is allowed only after the first is confirmed not settled.
- **Metric:** time to resolution, number of status inquiries, and customer-visible delay, compared with fixed rule-based policies. Duplicate debits must stay at zero.

### 5C. Early warning of rail degradation (operations) — #19

Outages often show warning signs before payments start failing: latency drifts, sporadic timeouts, growing queues.

- **Idea:** detect degradation from metrics early enough to route new payments to a second rail before they become unknown.
- **Metric:** unknown-outcome payments avoided, false alarms, and detection lead time, compared with switching rails only after failures start.
- **Inputs from other themes:** the warning signs that real postmortems describe (Theme 1) and the second rail (Theme 3, Phase 8).

## Where the data comes from

There is no real bank data in this project, and none is needed to study the method. The lab generates its own: every experiment records each payment step, fault and outcome. Running experiments repeatedly, locally and later on cloud infrastructure, produces labeled training data.

This makes structured event logging a requirement for payments-lab from the start (Phase 4): without it there is nothing to train on.

## Hypotheses

These are untested hypotheses, not findings.

- **H5.1:** A fault-search policy rewarded by distance to an invariant violation finds failures that need a specific combination of faults in fewer runs than random fault injection with the same budget. (F2 alone is too easy to tell them apart.)
- **H5.2:** A learned resolver resolves unknown outcomes with fewer status inquiries or less delay than the best fixed rule-based policy, with zero duplicate debits.
- **H5.3:** Rail degradation can be detected early enough to reroute new payments before their outcomes become unknown, at a false-alarm rate low enough to be useful.

## Method

1. Make every lab component emit a structured event log (Phase 4, #16).
2. Build the fault-injection harness and invariant checker (Phase 6), then train and compare fault-search policies against random injection (5A).
3. Generate labeled unknown-outcome episodes from rail simulations with faults, train the resolver, and compare it with fixed policies (5B, Phase 7).
4. Train the early-warning detector on rail metrics from degradation scenarios (5C, Phase 7), then use it for failover with two rails (Phase 8).

## Limitations to keep in view

- Models trained on simulated faults learn the simulator. Results are about the method; whether they transfer to production systems needs real-world validation, which this project can only discuss, not perform.
- A resolver tuned to one rail's timing may not generalize to another. Report per-rail results.
- An ML result counts only with its non-ML baseline next to it.

## Prior work

- Ruijie Meng, George Pîrlea, Abhik Roychoudhury and Ilya Sergey, "Greybox Fuzzing of Distributed Systems" (CCS 2023), https://arxiv.org/abs/2305.02601. Mallory uses Q-learning to choose which faults to inject, guided by happens-before summaries of runs, and reports finding bugs faster than Jepsen. 5A differs in its reward: proximity to a money-invariant violation rather than new system behavior.
- Andrea Borgarelli, Constantin Enea, Rupak Majumdar and Srinidhi Nagendra, "Reward Augmentation in Reinforcement Learning for Testing Distributed Systems" (arXiv 2024), https://arxiv.org/abs/2409.02137.
- Peter Alvaro et al., "Lineage-driven Fault Injection" (SIGMOD 2015): guided fault search without ML, a natural non-ML baseline for 5A.

See [reading notes](../reading-notes).

## Findings

None yet.
