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
- [x] Lexical retrieval with bounded, source-labelled context.
- [x] Optional 1536-dimensional pgvector embeddings and reciprocal-rank fusion; lexical retrieval remains the fallback.
- [x] Source-label citation validation.
- [x] Idempotent usage-event ledger with token counts, provider/model metadata, and account isolation.
- [x] Human handoff path and autonomous-reply gating when grounding is absent.
- [x] Rails 8.1 compatibility and dependency maintenance work on the hardening branch.
- [x] Main-branch environment-backup removal and ignore rules merged in PR #14.
- [x] CE packaging checks and fail-closed release approval workflow; image destination is the CandyAI GHCR package, not the upstream Chatwoot image.

## Current verification

- The latest full CE CI run before the response-job fix had 487 examples with three failures in `CandyAI::RespondToMessageJob`.
- The hardening branch now fixes stale-message ordering, response idempotency, and preservation of `waiting_since` during bot handoff.
- The workflow also removes unsupported inputs from `pnpm/action-setup`.
- CI for the corrective commits is running; do not mark the suite green until the GitHub Actions run completes successfully.
- Brakeman now scans the Community Edition tree only. The latest completed CE scan reported four medium-confidence findings: two intentionally extensible JSON metadata fields, Slack's dynamic event payload, and the generated widget script (its environment URL and secure token are now JSON-encoded). The full report remains visible and non-blocking while these design-specific findings are reviewed; a separate Brakeman gate now fails on any High-confidence finding. Bundle Audit reported no known Ruby dependency vulnerabilities.

## Remaining release gates

### Critical security and legal gates

- [ ] Revoke/rotate the exposed Cloudflare API token and Supabase service-role key from the committed environment backup; update dependent deployment secrets and verify services. PR #14 removes the file from the current `main` tree but does not invalidate credentials or erase Git history.
- [ ] Review Cloudflare/Supabase access logs and audit branches, forks, CI artifacts, and backups for copies of the exposed values.
- [ ] Coordinate any Git-history rewrite with collaborators; do not force-push as part of routine cleanup.
- [ ] Complete a file-level and dependency-level license inventory for the exact Community Edition release tree. The packaging guard only strips `enterprise/` and `spec/enterprise/`; it is not a legal determination.
- [ ] Keep `CANDYAI_RELEASE_APPROVED` unset until the license/source inventory has been reviewed and approved.

### Product and commercial gates

- [ ] Implement Paystack subscription checkout, signed webhook verification, idempotent payment processing, subscription lifecycle, plan entitlements, grace periods, cancellation, and reconciliation.
- [ ] Define the actual CandyAI plans, prices, billing interval, included usage, overage rules, and suspension policy before enforcing quotas. Do not invent production prices or limits.
- [ ] Add usage aggregation, quota enforcement, and customer-facing usage/billing views on top of the existing usage-event ledger.
- [ ] Add document chunking and refresh lifecycle controls for large sources; verify deletion removes embeddings and prevents future retrieval.
- [ ] Finish CandyAI product branding across metadata, mailers, auth pages, widget, and admin surfaces.

### Runtime and operational gates

- [ ] Run the complete CI suite green, including all backend shards, frontend tests, lint, dependency audit, and security checks.
- [ ] Run a real Rails + PostgreSQL/pgvector + Redis + Sidekiq boot and smoke test against the release candidate.
- [ ] Verify embedding generation and semantic retrieval against a configured embeddings-capable provider; verify lexical fallback when embeddings are unavailable.
- [ ] Test tenant/inbox isolation, permissions, abuse controls, retries, handoff, payment webhook replay, and secret redaction end to end.
- [ ] Select and validate production hosting for the Rails/Sidekiq/PostgreSQL/Redis stack. Vercel alone is not the runtime for this application.
- [ ] Publish a container only after licensing approval and explicit repository-variable release approval; use the CandyAI-owned GHCR package.

## Release rule

No production deployment, public redistribution, or Community Edition image publication until the critical security/legal gates, CI, runtime smoke tests, and product-specific launch requirements are complete.
