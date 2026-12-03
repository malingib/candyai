# CandyAI Paystack integration

## Reference implementation

This integration is adapted from the MobiWave WA Paystack flow:

- Server-side hosted checkout with amounts read from the trusted invoice ledger.
- Timestamped raw-body webhook signature verification, with legacy signature transition support.
- Independent server-side Transaction Verify API confirmation before granting access.
- Unique references, idempotent payment processing, account ownership checks, amount/currency/email matching, and manual review on mismatches.
- KES amounts represented in the smallest currency unit (KES cents).

CandyAI is Rails/PostgreSQL, so the payment flow is ported to Rails services, Active Record persistence, and Sidekiq jobs. MobiWave WA's Supabase Edge Functions and tenant schema are not copied into the Rails application.

## Implemented

- `CandyAI::PaystackSignature` verifies the exact raw request body using HMAC-SHA512.
- Timestamped `Paystack-Signature` signatures enforce a 300-second clock-skew window and support multiple `v1` signatures during signing-secret rotation.
- Deprecated `X-Paystack-Signature` verification is retained as a migration fallback; an invalid modern signature does not fall back to the legacy header when the modern signing secret is configured.
- `CandyAI::PaystackClient` initializes hosted transactions and verifies references server-side. It validates customer email, positive integer minor-unit amounts, supported currencies, references, metadata size, callback URL scheme, and applies network timeouts.
- Account-scoped plan, subscription, invoice, invoice-item, invoice-payment, Paystack-transaction, and webhook-event persistence.
- Admin-only account billing API routes to list available plans/invoices, issue an invoice from a persisted plan, and initialize hosted checkout.
- A public `POST /webhooks/paystack` endpoint verifies the signature before storing a minimal event payload and enqueueing background processing.
- Sidekiq event processing independently verifies successful transactions with Paystack before settlement. Processing leases recover automatically after worker interruption; delayed recovery jobs reclaim stale events, and regression specs cover both active and stale leases.
- Atomic invoice settlement, subscription activation only for a verified subscription line item, setup-fee-once behavior, duplicate checkout reuse, and manual-review state for amount/currency/email/reference/invoice mismatches.
- Unique database indexes protect provider references, gateway transaction IDs, payment references, one open invoice per account, and one open checkout per invoice.
- Paystack secret parameter names are filtered from Rails request logs.

The migration and regression specs are committed on `candyai/implementation-hardening`. Implementation commit `3144f4fb3085f03aaa398fecee2e26cb6d1dce2b` passed all 16 backend test shards, frontend tests, backend/frontend lint, and security scan in push workflow `47090953327`; Deploy Check and push-triggered MFA tests also passed. This confirms automated regression coverage, not a live Paystack transaction or production runtime acceptance.

## Server configuration

Set these only in the Rails server's secret environment:

- `PAYSTACK_SECRET_KEY`: use the Test Secret Key (`sk_test_...`) for acceptance. Live Secret Keys (`sk_live_...`) are rejected by default.
- `PAYSTACK_WEBHOOK_SECRET`: the Paystack webhook signing secret (`whsec_...`). Keep test and live signing secrets separate.
- `PAYSTACK_CALLBACK_URL` (optional): an HTTPS URL on the CandyAI application to return the customer after checkout.
- `PAYSTACK_LIVE_MODE_ENABLED`: leave unset or `false`; the application rejects Live Secret Keys unless this is explicitly set to `true` after successful Test Mode acceptance and release approval. No Live Mode enablement is authorized or assumed here.

Never set these as `VITE_*` variables, expose them to browser code, commit them, or include them in migrations. The API secret key is used only by Rails. CandyAI follows MobiWave WA's Test Mode first / Live Mode disabled-by-default guard.

Configure the Paystack webhook URL as:

`https://<CandyAI-host>/webhooks/paystack`

## API flow

- `GET /api/v1/accounts/:account_id/candy_ai/billing` — list active plans, the account subscription, and invoices.
- `POST /api/v1/accounts/:account_id/candy_ai/billing/invoices` — create or reuse an invoice for a persisted active plan. Accepts a plan key and optional billing contact details; the amount always comes from the database plan.
- `POST /api/v1/accounts/:account_id/candy_ai/billing/checkout` — initialize or reuse Paystack hosted checkout for an invoice owned by the authenticated account.

These endpoints require an account administrator. The webhook endpoint is public but accepts only valid Paystack signatures.

## Payment lifecycle

1. An authenticated account administrator chooses a persisted plan.
2. Rails loads the plan price, currency, billing interval, setup fee, and account ownership from PostgreSQL. The browser cannot set the charge amount.
3. Rails creates or reuses one outstanding invoice and one pending checkout for it.
4. Paystack returns the hosted authorization URL; the browser is redirected to Paystack and never receives the secret key.
5. The webhook endpoint verifies the exact raw body, persists a minimal event record, and queues Sidekiq processing.
6. For `charge.success`, the worker verifies the transaction reference with Paystack's Transaction Verify API and checks success status, amount, currency, customer email, reference, and test/live environment.
7. A database transaction records the payment once, marks the invoice paid, and activates or extends the subscription only when the invoice includes a subscription line item.
8. Duplicate deliveries are harmless. Unknown references and mismatches do not grant access; mismatches enter manual review.

The customer return/callback URL is not proof of payment. Fulfilment depends on a signed webhook and independent server-side verification. Paystack's hosted checkout uses the merchant account's settlement configuration; do not send customer workspace M-Pesa Till, shortcode, consumer key, or passkey values to Paystack.

## Remaining work

- A platform-owner plan-management interface and controlled creation/update of plan records.
- Actual CandyAI plan prices, billing intervals, included usage, overage rules, and suspension policy. These are deliberately not seeded or hard-coded.
- Automated renewal invoice generation, failed-payment grace periods, cancellation, hourly dunning, and reconciliation workflows. MobiWave WA already has an hourly dunning worker; CandyAI still needs its Rails equivalent.
- Enforcement of plan entitlements against the existing AI usage-event ledger.
- Customer-facing billing/usage UI and platform billing administration.
- End-to-end test-mode acceptance against Paystack covering success, failure, abandoned checkout, duplicate/concurrent/replayed events, invalid/stale signatures, amount/currency/email mismatches, and settlement reconciliation. A real billable CandyAI test checkout has not yet been completed.

Do not enable live payments or claim subscription billing is operational until these gates and fresh CI/runtime verification are complete.


## Failed-payment follow-up and overdue invoices

CandyAI runs `CandyAI::ProcessBillingDunningJob` hourly from `config/schedule.yml`. It checks issued invoices after their due date, marks an associated active subscription as `past_due`, and queues a reminder to the invoice's billing email when SMTP is configured. Reminder delivery is rate-limited per invoice.

Configuration:

- `CANDYAI_DUNNING_REMINDER_INTERVAL_HOURS`: reminder interval, integer from 1 to 720; defaults to 24 hours.
- `CANDYAI_BILLING_GRACE_PERIOD_DAYS`: optional grace period, integer from 1 to 90. When omitted, CandyAI does not automatically suspend a subscription for non-payment. When set, the grace deadline is anchored to the invoice due date; a subscription is suspended only after that deadline.
- SMTP must be configured for reminder delivery. Failed SMTP delivery is logged and does not mark a notice as sent.

This release does not automatically debit a saved Paystack authorization or retry a failed charge: the current checkout flow does not persist a reusable authorization mandate. The reminder directs the customer to billing settings to resume hosted checkout. A verified successful payment reactivates the subscription and clears its grace deadline. No plan prices, usage entitlements, or default suspension terms are set by this dunning worker.
