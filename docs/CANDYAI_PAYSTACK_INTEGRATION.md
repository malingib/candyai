# CandyAI Paystack integration

## Reference implementation

This integration is adapted from the production-oriented Paystack flow in MobiWave WA, especially:

- Server-side hosted checkout initialization with the amount loaded from the trusted billing ledger.
- Raw-body webhook signature verification, preferring the timestamped `Paystack-Signature` header and supporting the deprecated `X-Paystack-Signature` during migration.
- Independent server-side Transaction Verify API confirmation before granting subscription access.
- Unique provider references, transaction idempotency, tenant/account ownership checks, amount/currency/email matching, and manual review on mismatches.
- KES amounts represented in the smallest currency unit (KES cents) in the Paystack API.

CandyAI is Rails/PostgreSQL, so the implementation is being ported to Rails services and account-scoped persistence rather than copying MobiWave WA's Supabase Edge Functions and tenant schema.

## Implemented in this phase

- `CandyAI::PaystackSignature` verifies the exact raw request body using HMAC-SHA512.
- Timestamped `Paystack-Signature` signatures enforce a 300-second clock-skew window and support multiple `v1` signatures during signing-secret rotation.
- Deprecated `X-Paystack-Signature` verification is retained only as a migration fallback.
- An invalid modern signature never falls back to the legacy header.
- `CandyAI::PaystackClient` initializes hosted transactions and verifies references server-side.
- The API client validates email, positive integer minor-unit amounts, supported currencies, references, and metadata size; it applies network timeouts and never exposes the secret key to the browser.
- Paystack secret parameter names are filtered from Rails request logs.

## Server configuration

Set these only in the Rails server's secret environment:

- `PAYSTACK_SECRET_KEY`: Paystack test secret key for non-production verification; live secret key only after acceptance.
- `PAYSTACK_WEBHOOK_SECRET`: Paystack webhook signing secret (`whsec_...`).

Never set either value as a `VITE_*` variable, expose it to browser code, commit it, or include it in a database migration. Keep test and live credentials separate.

## Required payment flow

1. An authenticated account administrator selects a plan or an issued invoice.
2. Rails loads the authoritative amount, currency, billing email, and account ownership from persisted billing records. The browser cannot set the amount or account ID used for settlement.
3. Rails creates or reuses one pending transaction for that invoice/plan period and initializes Paystack hosted checkout.
4. Paystack returns the hosted authorization URL; the browser is redirected to Paystack and never receives the secret key.
5. The public webhook endpoint reads and verifies the exact raw body, acknowledges only verified events, and enqueues idempotent processing.
6. The processor loads the local pending transaction, verifies the reference with Paystack's Transaction Verify API, and matches success status, amount, currency, customer email, and reference.
7. A database transaction settles the invoice/payment once and activates or extends the subscription only when the verified payment matches the expected billing obligation.
8. Duplicate deliveries are harmless. Unknown references, mismatches, stale or invalid signatures, reversals, and ambiguous states do not grant access and are routed to reconciliation.

The customer return/callback URL is not proof of payment. A verified webhook and/or server-side Transaction Verify response is required before fulfilment.

## Not yet implemented

The signature verifier and API client are foundations only. The following remain release-blocking:

- Account-scoped plans, subscriptions, invoices, and Paystack transaction persistence.
- Authenticated checkout and public webhook controllers/routes.
- Webhook event inbox, durable background processing, and duplicate/replay protection.
- Transaction verification and atomic settlement, including mismatch/manual-review handling.
- Plan entitlement enforcement, renewal, cancellation, grace periods, failed-payment handling, and reconciliation.
- Billing admin/customer views and end-to-end test-mode acceptance.

Do not enable live payments or claim subscription billing is operational until these gates are complete and tested.
