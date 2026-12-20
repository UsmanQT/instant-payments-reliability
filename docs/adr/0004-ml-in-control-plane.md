# ADR 0004: Machine learning advises in the control plane; the money path stays deterministic

**Date:** 2026-12-19 · **Status:** Accepted

## Context

The project adds a fifth theme: using machine learning to find money-safety bugs and to resolve unknown payment outcomes ([Theme 5](../../research/05-learning-guided-reliability)). Payment correctness is binary. A payment is debited once or it is not. A model that is right most of the time is not acceptable as the thing that decides whether money moves.

## Decision

Models in this project only choose **among actions that are already safe**, and only decide **which** and **when**:

- **Control plane (models allowed):** which fault to inject next in a test, when to send a status inquiry, how long to wait before the next one, whether to route new payments to another rail.
- **Money path (no models):** whether a payment is recorded as settled, whether it may be sent again, ledger postings, and the invariant checks. These stay deterministic and are enforced in code, whatever a model predicts.

Every Theme 5 result is reported with:

1. the model's own metrics (speed, cost, accuracy);
2. the same metrics for a non-ML baseline (random fault injection, or a fixed rule-based policy);
3. the invariant violation count from the Theme 4 checker, which must be zero for any runtime component.

## Reasons

- A wrong prediction then costs time or extra inquiries, never money.
- It makes the comparison honest: a model is useful only if it beats a simple rule under the same guarantees.
- It matches how a regulated payment operator could adopt such a component.

## Consequences

- payments-lab exposes its decision points (wait, inquire, escalate to reconciliation, route new payments to another rail) as an interface that a fixed policy or a model can implement. Marking an unknown payment failed or settled is not one of them: it happens only on confirmation from the rail, in the money path.
- payments-lab logs structured events from the start, so experiments produce training data.
- Theme 5 does not start until the invariant checker (Phase 6) exists, except for the event-log work in Phase 4.
- This extends [ADR 0001](0001-single-repository.md): Theme 5 lives in this repository with its own folder and `theme:5-learning` label.
