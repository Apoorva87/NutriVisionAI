# NutriVisionAI - Known Issues

Code review performed on 2026-03-17.

## Fixed (2026-03-17)

- [x] **#1 `datetime.utcnow()` deprecated** — Replaced with `datetime.now(timezone.utc)` in `main.py` and `db.py`.
- [x] **#2 Full table scan in fuzzy matching** — `normalize_food_name()` loaded all ~7,800 nutrition items on every call. Added `search_nutrition_names()` (returns only names) and a 60-second in-memory cache.
- [x] **#3 Duplicate JS globals across files** — `app.js` redefined `escapeHtml`, `safeNumber`, `normalizeLabel`, `formatMealDate`, `parseRange`, `compressImage`, `nutritionLookup`, `perGram` that already exist in `shared.js`. Removed duplicates; `app.js` now relies on `shared.js` and seeds fallback data into the shared `nutritionLookup` via `Object.assign`.
- [x] **#4 `app.js` crashes on null elements** — `analyzeForm`, `resultsForm`, `addItemButton` were accessed unconditionally. Added null guards.
- [x] **#6 Separate `nutritionLookup` objects** — `app.js` created its own `nutritionLookup` object, so `analyze.js` and `app.js` wrote to different caches. Fixed by having `app.js` use the shared one.

## Fixed (2026-03-18)

- [x] **#8 LLM proxy is an open relay** — Added auth check (requires signed-in user, rejects system/default user) and payload whitelist (only `model`, `messages`, `temperature` keys forwarded).
- [x] **#9 SQL string formatting in `ensure_column`** — Added table whitelist (`_ALLOWED_TABLES`) and `column.isidentifier()` check to block injection via future callers.
- [x] **#10 Session cookie missing `Secure` flag** — Now set conditionally: `secure=True` when request is HTTPS (detected via scheme or `x-forwarded-proto` header), `secure=False` for local HTTP dev.
- [x] **#11 SQLite concurrency issues** — Enabled WAL mode (`PRAGMA journal_mode=WAL`) and busy timeout (`PRAGMA busy_timeout=5000`) in `get_connection()`. Prevents `database is locked` errors under concurrent requests.
- [x] **#12 `resolve_current_user` can return `None`** — Added in-memory fallback dict when `fetch_user_by_email("default@local.nutrisight")` returns `None` (corrupted DB), so routes never crash.
- [x] **#14 Double `normalize_food_name` calls in `run_analysis`** — Collapsed two calls per candidate item into one by caching the result in a local variable.
- [x] **#16 `on_startup` uses deprecated FastAPI event syntax** — Migrated from `@app.on_event("startup")` to `lifespan` async context manager.
- [x] **#17 No email validation** — Added regex-based email format validation to `AuthPayload` via `@field_validator`. Invalid emails now return a redirect with error message instead of a 500.

## Fixed (2026-03-18) — AI & UI

- [x] **#20 Default provider was `stub`** — Changed default `model_provider` from `stub` to `lmstudio` with migration for existing databases. AI suggestions section now always visible with clear "unavailable" message when provider not reachable.
- [x] **#21 Admin templates unstyled** — `admin_db.html` and `admin_users.html` rewrote to extend `base.html` with proper inline scoped styles, admin nav bar, and responsive layouts.
- [x] **#22 AI Food Lookup feature** — New centered modal on Quick Log page. LLM estimates nutrition for any food/dish, optional DuckDuckGo web search for second opinion. Edit button to customize name and macros before saving to DB. Endpoints: `POST /api/ai-food-lookup`, `POST /api/ai-food-lookup/save`.
- [x] **#23 Browser caching stale JS/CSS** — Added `?v=N` cache-busting query strings to all static file references in `base.html` and `log.html`.

## Fixed (2026-11-27) — project review

- [x] **#24 Settings save wiped API keys** — `PUT /api/v1/settings` wrote every field, so saving goals (web or iOS never send keys) reset `openai_api_key`/`google_api_key` to `""`. Now only sent fields persist and blank keys never overwrite; `GET` returns `*_configured` flags instead of the keys.
- [x] **#25 iOS server-mode History never decoded** — `grouped_meals` was a list; iOS expects `{day: [meals]}`.
- [x] **#26 Expired Bearer token silently became Default User** — meals were saved to the shared user. Now JSON 401; sessions slide their expiry; iOS clears the token and says so.
- [x] **#27 Stored XSS via upload extension** — `evil.html` was stored and served as `text/html`. Extensions are now allowlisted (`app/api/uploads.py`).
- [x] **#28 Server-mode saves dropped client nutrition** — AI/barcode/custom items failed with "Map or remove" or saved a fuzzy match's nutrition; macro overrides were ignored. Client-confirmed nutrition is now stored.
- [x] **#29 Deleting a meal orphaned its items** — FKs are off so the cascade never ran; items are now deleted explicitly.
- [x] **#30 AI lookup save overwrote catalogue foods** — now 409 for an existing name.
- [x] **#31 v1 returned text/plain 500s** for bad items, non-numeric values and LLM schema violations — all v1 errors are now JSON `{"error"}` (400/502/500).
- [x] **#13 (partial)** — uploads are removed when the last meal using them is deleted, and when analysis fails.

## Open — Security

- [ ] **#8 regressed** — the LLM proxy's `if not current_user` check can never trigger (`get_current_user` always returns a user), so unauthenticated callers can use `/api/v1/llm/chat`. Requiring sign-in would also require iOS server mode to sign in first; needs a product decision together with #7.
- [ ] **No password on login** — `/auth/login` upserts by email and issues a token, so anyone who knows an email can sign in as that user. Fine for a single-household LAN deployment; must change before any public hosting (and makes an email allowlist for #7 meaningless).
- [ ] **Settings are global and writable without sign-in** — any LAN client can change the provider or `lmstudio_base_url` (which `/llm/chat` then calls).

- [ ] **#5 No CSRF protection** — All POST endpoints accept form data without CSRF tokens. `samesite="lax"` helps but doesn't fully protect against cross-origin form POSTs. See `ISSUE_CSRF.md` for detailed analysis and implementation options.
- [ ] **#7 Admin routes have no authentication** — `/admin/db`, `/admin/users`, `/admin/nutrition-items`, `/admin/label-import` are accessible by anyone. Add auth checks (e.g., require an admin session or specific user flag).

## Open — Reliability

- [ ] **#13 Uploaded files never cleaned up (mostly fixed, see above)** — Images in `uploads/` persist forever, even after meal deletion. Add cleanup on meal delete or a periodic purge.

## Open — Reliability (timezones)

- [ ] **Server day bucketing uses server-local time** — meals are stored as naive `datetime.now()` and "today" is the server's `date.today()`; the iOS time-zone setting is ignored in server mode. Store UTC with offsets and accept a `tz` parameter.

## Open — Code Quality

- [ ] **#15 `app.js` is 1,100 lines serving multiple pages** — Monolithic file handles dashboard, history, settings, and old analyze flow. Should be split per-page (the newer `analyze.js` and `log.js` already follow the right pattern). Note: `index.html` (the only template loading `app.js`) is a dead template — no route references it.
- [ ] **#18 N+1 query in `fetch_meals_grouped_by_day`** — Fetches trends, then runs a separate query per day (up to 15 queries for 14 days). Refactor to a single query.
- [ ] **#19 `foodSearchCache` never evicts entries** — The JS `Map` grows unbounded. Not critical for typical sessions but consider an LRU or size cap.
