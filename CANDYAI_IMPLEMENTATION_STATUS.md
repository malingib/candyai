# CandyAI Implementation Status

Last updated: 2026-12-03

## Architecture and branch boundaries

- The default `main` branch remains the legacy CandyAI application and production deployment.
- The Chatwoot-derived CandyAI implementation remains isolated on `candyai/unified-v2` and `candyai/implementation-hardening`.
- Do not merge the source-derived implementation into `main` or deploy it until the release gates below are closed.
- Chatwoot remains the source of truth for conversations, channels, agents, and support workflow state.
- CandyAI-owned settings, knowledge, usage, billing, and analytics belong in Rails/PostgreSQL.
- Do not add a Chatwoot Cloud dependency or paid Chatwoot API bridge.

## Implemented foundations

- [x] SSRF-aware URL ingestion through Chatwoot `SafeFetch`, with HTTP(S)-only validation, response-size/time limits, and content-type checks.
- [x] Provider-registry-based LLM routing with separate system and user message roles.
- [x] Prompt/provider response redaction in orchestration error paths.
- [x] Account-scoped and inbox-scoped knowledge documents.
- [x] Knowledge source create, list, show, update, archive, refresh, and delete endpoints.
- [x] Persistent overlapping knowledge chunks, bounded chunk-level lexical retrieval, and archive/content-refresh lifecycle are implemented on the hardening branch. Chunk refresh now runs atomically during document saves; archive removes chunks and document deletion cascades cleanup. The complete backend test matrix has passed on the current hardening PR head.
- [x] Lexical retrieval with bounded, source-labelled context.
- [x] Optional 1536-dimensional pgvector embeddings and reciprocal-rank fusion; lexical retrieval remains the fallback.
- [x] Source-label citation validation.
- [x] Idempotent usage-event ledger with token counts, provider/model metadata, and account isolation.
- [x] Human handoff path and autonomous-reply gating when grounding is absent.
- [x] Rails 8.1 compatibility and dependency maintenance work on the hardening branch.
- [x] Main-branch environment-backup removal and ignore rules merged in PR #14.
- [x] CE packaging checks and fail-closed release approval workflow; image destination is the CandyAI GHCR package, not the upstream Chatwoot image.

## Current verification

- The hardening branch fixes stale-message ordering, response idempotency, and preservation of `waiting_since` during bot handoff.
- The web-widget inbox API regression is fixed in the API view; dynamic values are JSON-escaped and the GET inbox endpoint has a regression spec.
- Implementation commit `3144f4fb3085f03aaa398fecee2e26cb6d1dce2b` passed the complete push-triggered `Run Chatwoot CE spec` workflow `47090953327`: all 16 backend test shards, frontend tests, backend/frontend lint, and security scan passed. The Deploy Check also passed. The push-triggered MFA workflow `47090953345` passed; the PR-triggered MFA check is skipped by workflow conditions. PR #13's CE workflow is queued separately.
- Brakeman scans the Community Edition tree only, with a separate gate for High-confidence findings. Confirm the current scan's detailed findings before release; do not infer that a clean security gate constitutes legal or operational approval.

## Remaining release gates

### Critical security and legal gates

- [x] User explicitly accepted skipping credential rotation for this release effort. Record this as a residual security risk, not as credential remediation: the exposed Cloudflare API token and Supabase service-role key may remain valid. PR #14 removes the file from the current `main` tree but does not invalidate credentials or erase Git history.
- [ ] Residual risk review: inspect Cloudflare/Supabase access logs and audit branches, forks, CI artifacts, and backups for copies of the exposed values. This remains recommended risk investigation, but credential rotation itself is waived by the user.
- [ ] Coordinate any Git-history rewrite with collaborators; do not force-push as part of routine cleanup.
- [ ] Complete a file-level and dependency-level license inventory for the exact Community Edition release tree. The packaging guard only strips `enterprise/` and `spec/enterprise/`; it is not a legal determination.
- [ ] Keep `CANDYAI_RELEASE_APPROVED` unset until the license/source inventory has been reviewed and approved.

### Product and commercial gates

- [x] Port the MobiWave WA Paystack security primitives into Rails: timestamped raw-body HMAC-SHA512 webhook verification (with legacy transition support), server-side transaction initialize/verify client, request validation/timeouts, secret log filtering, and Test Mode first / Live Mode disabled-by-default guard.
- [x] Add account-scoped billing plans, subscriptions, invoices, invoice items/payments, Paystack transaction/event ledgers, account-admin checkout/invoice APIs, signed public webhook intake, Sidekiq processing, independent transaction verification, atomic settlement, duplicate protection, setup-fee-once handling, and manual review on mismatches. Regression specs cover signatures, client requests, invoice issuance, checkout reuse, settlement, webhook intake, event processing, and recovery of stale/in-flight webhook processing leases. Full CI passed on implementation commit `3144f4fb3085f03aaa398fecee2e26cb6d1dce2b` in workflow `47090953327`. CandyAI rejects `sk_live_` credentials unless `PAYSTACK_LIVE_MODE_ENABLED=true` is explicitly set after test acceptance and release approval; Live Mode is not enabled.
- [ ] Complete plan administration, recurring invoice generation, failed-payment grace periods, cancellation, hourly dunning/reconciliation, entitlement/quota enforcement, and customer-facing billing/usage UI. Define CandyAI's actual prices and usage allowances before enforcing quotas. See `docs/CANDYAI_PAYSTACK_INTEGRATION.md`.
- [ ] Define the actual CandyAI plans, prices, billing interval, included usage, overage rules, and suspension policy before enforcing quotas. Do not invent production prices or limits.
- [ ] Add usage aggregation, quota enforcement, and customer-facing usage/billing views on top of the existing usage-event ledger.
- [ ] Complete chunking verification in CI and end-to-end runtime tests; verify document deletion removes chunks/embeddings and prevents future retrieval, and confirm semantic retrieval remains correctly grounded.
- [ ] Finish CandyAI product branding across metadata, mailers, auth pages, widget, and admin surfaces.

### Runtime and operational gates

- [x] Complete PR CI on the hardening head: all 16 backend shards, frontend tests, backend/frontend lint, and security scan passed; Deploy Check passed. MFA push workflow passed. PR MFA workflow was skipped by its workflow condition.
- [ ] Run a real Rails + PostgreSQL/pgvector + Redis + Sidekiq boot and smoke test against the release candidate.
- [ ] Verify embedding generation and semantic retrieval against a configured embeddings-capable provider; verify lexical fallback when embeddings are unavailable.
- [ ] Test tenant/inbox isolation, permissions, abuse controls, retries, handoff, payment webhook replay, and secret redaction end to end. Paystack signature, checkout, invoice, settlement, webhook, and job regression specs have been added; their full CI results passed on implementation commit `3144f4fb3085f03aaa398fecee2e26cb6d1dce2b` in workflow `47090953327`. A real billable CandyAI Test Mode checkout has not yet been completed; this requires the CandyAI server secrets and an authorized Paystack test transaction. Concurrency/replay/reconciliation acceptance remains outstanding; MobiWave WA's hourly dunning worker still needs a CandyAI Rails equivalent.
- [ ] Select and validate production hosting for the Rails/Sidekiq/PostgreSQL/Redis stack. Vercel alone is not the runtime for this application.
- [ ] Publish a container only after licensing approval and explicit repository-variable release approval; use the CandyAI-owned GHCR package.

## Release rule

No production deployment, public redistribution, or Community Edition image publication until the critical security/legal gates, CI, runtime smoke tests, and product-specific launch requirements are complete.
