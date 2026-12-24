# R11 release gate — 2026-12-23
Production baseline: main 23aaead5b118ba46a8a9e3ca54c4aa16eb43c19f. Main ruleset active (PR required, no deletion or force push); no deployment or production migration performed.

## Local acceptance
- Static/logic checks: 38/38 PASS (rerun only after affected portal changes).
- Chromium mock-data customer interface: 30/30 PASS at 320/390/768px; all nine assets loaded; merged food category and service image fallbacks verified. Network routes intercepted; no production requests.
- Chromium mock-data admin/provider interface: 12/12 PASS (trial-only buttons, flexible payment RPC fields, trial extension RPC, countdown, warnings, scheduled visibility, no runtime errors).
- PGlite 0.6.4 local PostgreSQL engine: reconstructed relevant schema, production policy definitions and auth-claim stub using synthetic accounts only; all five review SQL migrations and transaction-rollback scenarios passed. Confirmed flexible receipt/payment, trial grant/extension/end, overlap rejection, duplicate confirmation rejection, unchanged paid dates, scheduled-publication gap and automatic visibility when paid period starts, portal preservation, audit log, role access, ad visibility.
- Supabase hosted staging creation quoted $0 but rejected because account has reached two active free-project slots. No existing project paused and no paid plan started.

## Remaining release requirements
These local results are not hosted Supabase, Android, or iOS end-to-end validation. Before publication: take appropriate backup of production; review migration order (catalog, service types, ads, flexible payment, free-trial management); verify hosted RLS/auth/RPC and scheduler in an isolated environment when available; verify actual devices and signed app packages; ensure owner approval for the production migration and protected PR merge. Do not label this a production release yet. No fake providers or prices have been added to production.
