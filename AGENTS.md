# MM Gear Capture — Plugin Update System

## Architecture
- `mmgearcap.xml` (plugin) tries 5 methods to fetch remote XML, in order:
  1. **Custom llthreads2 thread** with `protocol = "tlsv1_2"` (self-contained, no async.lua dependency)
  2. `async.request()` from `async.lua` (stock, works for HTTP)
  3. `ssl.https.request()` direct (with TLS 1.2 via table URL)
  4. MSXML (Windows COM XMLHTTP)
  5. `socket.http` (plain TCP, no SSL)
- The custom thread spawns an `llthreads2` thread, loads `ssl.https`, uses `protocol = "tlsv1_2"` to bypass LuaSec's TLS 1.0 default

## Critical Discoveries

### llthreads2:join() return layout
`thread:join()` returns `(success_bool, return_value, nil, nil, ...)`.
- **`r1`** (2nd return) = the thread function's first return value
- When thread returns a table, access it as `r1`

### TLS 1.2 required
LuaSec 0.5 (`ssl/https.lua`) defaults to `protocol = "tlsv1"` (TLS 1.0). Modern servers (GitHub, etc.) reject this.

**Fix**: Pass `protocol = "tlsv1_2"` in the URL table:
```lua
https.request({
    url = "https://...",
    sink = ltn12.sink.table(result_table),
    protocol = "tlsv1_2",
})
```

### String vs Table URL for ssl.https.request
- **String URL**: calls `urlstring_totable()` → minimal table with only `url`, `method`, `sink` — no way to pass extra params
- **Table URL**: passed directly to `tcp()` as `params`, so extra fields (`protocol`, `options`, `verify`) override defaults

### ssl.https blocks `url.create` and `url.redirect`
In `ssl.https.lua:126-129`:
```lua
elseif url.redirect then return nil, "redirect not supported"
elseif url.create then return nil, "create function not permitted"
```
These checks run **before** `url.create = tcp(url)`. The URL table must NOT have `create` or `redirect` fields.

### URL fallback order in fetchUrl
1. `GITHUB_URL` — `https://raw.githubusercontent.com/...` → 200 (works with TLS 1.2)
2. `UPDATE_URL` — `https://hukodb.com/...`
3. `GITHUB_API_URL` — `https://api.github.com/repos/.../contents/...?ref=master`

### GitHub API JSON decoding
`/contents/` endpoint returns `{content: "<base64>", encoding: "base64", ...}`. Decode with `mime.unb64()` or pure Lua `base64_decode()`.

## async.lua reverted to stock
Plugin is **self-contained** — doesn't need modified async.lua. The local async.lua was reverted so other plugins (`plugins_updater_v2`) still work.

## Testing
- `mcg debug` — toggle verbose logging
- `mcg update` — check for plugin update

## Database: items_db Deduplication (June 2026)

`items_db` had thousands of duplicate entries — same item name, different hash `itemid`, each with its own location in `itemsloc_db`. Worst offenders:
- "Cure disease Spell": 20+ copies
- "Cure exotic disease Spell": 20+ copies  
- "Enhanced strength Spell": 20+ copies
- "a page of parchment": 114 copies

**Fix**: `deduplicate-items_db.sql` consolidates each name group to one canonical `itemid` (prefers the itemid with the most location entries, then numeric EQDB ids). Re-points `itemsloc_db` references, deletes duplicates. 0 duplicate name groups remain after running in Supabase SQL Editor.

## Upload path and "Failed: 401" (November 2026)

The plugin does not write to Supabase directly. It sends `POST /rest/v1/equipment` to the relay `https://mm-gear-relay.mm-gear.workers.dev`, which forwards `/rest/v1/*` to project `fpvwpxtsrmrmdvnswrzx` with its own key. That key is the **anon** role, and the relay ignores any client `apikey` header (a bogus one still returns 200 on GET).

So a plugin `Failed: 401` is never a plugin or TLS problem — the request reached PostgREST and was refused. Distinguish the two refusals by response header:
- `Proxy-Status: PostgREST; error=42501` + `WWW-Authenticate: Bearer` → the role is missing a table GRANT on `public.equipment` (this is what happened). GET kept working, INSERT/UPDATE/DELETE were revoked during the casino security work.
- `sb-error-code: UNAUTHORIZED_MISSING_API_KEY` → the relay stopped attaching its key.

Probe without writing anything: `POST /rest/v1/equipment` with body `[]` returns 201 when writes are allowed and 401 `42501` when they are not.

**Fix**: `schema-equipment-writes.sql` re-grants `select, insert, update, delete` on `public.equipment` to `anon` and `authenticated` and adds permissive `equipment_*_open` policies for the case where RLS is enabled. It does not change whether RLS is on. After running it, re-run the empty-array POST and expect 201.
