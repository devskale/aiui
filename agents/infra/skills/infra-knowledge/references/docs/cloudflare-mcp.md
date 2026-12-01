# Agentic Cloudflare access via MCP

> **Field guide:** how to drive Cloudflare from pi / scripts without the web
> dashboard — through the `cloudflare-api` remote MCP server. Covers the
> code-execution model, the **Error 1010 WAF gotcha** that silently 403s Python
> clients, and the verified zone inventory.
> **Verified:** 2026-07-31. **Account:** `1ee331dfd225ac49d67c521a73ca7fe8` (Free plan).

The bearer token lives in [`../.pi/mcp.json`](../.pi/mcp.json) (`cfut_…`). Do **not**
duplicate the token value into docs or commits.

## TL;DR

- `cloudflare-api` is a **remote, code-execution MCP** at `https://mcp.cloudflare.com/mcp` — 3 tools: `docs`, `search`, `execute`.
- You write JS; `execute` runs it live via `cloudflare.request({method, path, body})`. The account ID is auto-injected as `accountId`.
- **Gotcha:** Cloudflare's edge returns **Error 1010 (`browser_signature_banned`)** → `403` for Python `urllib`. `curl`, browsers, and node/pi's MCP client pass. If a CF MCP call 403s, it is the *client signature*, not the token.
- **5 zones** live in the account (not 6 — `dok.so` is on `parity.domains`, a lander).
- **Boundary:** CF MCP only reaches CF zones + Tunnels + Workers. `skale.dev` is at **all-inkl** — not reachable here.

## The MCP stack (`.pi/mcp.json`)

All `lifecycle: lazy` (connect on first call):

| server | endpoint | role |
|---|---|---|
| `cloudflare-api` | `mcp.cloudflare.com/mcp` | main — full REST API via code exec |
| `cloudflare-docs` | `docs.mcp.cloudflare.com` | semantic doc search |
| `cloudflare-bindings` | `bindings.mcp.cloudflare.com` | Workers KV / R2 / D1 / Durable Objects |
| `cloudflare-observability` | `observability.mcp.cloudflare.com` | logs / analytics |
| `cloudflare-radar` | `radar.mcp.cloudflare.com` | internet traffic insights |
| `cloudflare-browser` | `browser.mcp.cloudflare.com` | remote browser rendering |
| `oracle-oci-api` | local `uvx` | Oracle Cloud API (amd/amp/amd2 are OCI instances) |

## The 3 tools

`cloudflare-api` does **not** expose one tool per endpoint. It exposes a generic
pair over the full OpenAPI spec (157 products):

- **`docs`** `{query}` — semantic search over CF docs (read-only).
- **`search`** `{code}` — a JS async fn that iterates `spec.paths` to find endpoints (method/path/summary/requestBody). Read-only.
- **`execute`** `{code}` — a JS async fn run **live**; call `cloudflare.request({method, path, query, body, contentType, rawBody})`. Returns `{success, status, result, errors, messages, result_info}`. `accountId` is pre-set → use it in paths.

### Cheat-sheet

```js
// list zones
async () => { const r = await cloudflare.request({method:"GET", path:"/zones", query:{per_page:50}});
  return r.result.map(z=>({name:z.name, status:z.status, id:z.id})); }

// list a zone's DNS records
async () => { const r = await cloudflare.request({method:"GET", path:`/zones/${zoneId}/dns_records`});
  return r.result; }

// create a DNS record
async () => cloudflare.request({method:"POST", path:`/zones/${zoneId}/dns_records`,
  body:{type:"CNAME", name:"lbu", content:"xxx.cfargotunnel.com", proxied:true}});
```

## Driving it

- **From pi:** the `mcp` tool — `mcp({tool:"execute", args:{code:"..."}})`. Requires the server in the project's `.pi/mcp.json` **and a pi reload** (config is read at startup; a server added mid-session won't register until restart).
- **From shell:** `curl` or python (mind the gotcha). The endpoint is **stateless** — no `Mcp-Session-Id`; just bearer + protocol headers per request.

Raw HTTP shape:
```bash
curl -sS -X POST https://mcp.cloudflare.com/mcp \
  -H "Authorization: Bearer $CF_MCP_TOKEN" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -H "MCP-Protocol-Version: 2025-03-26" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"execute","arguments":{"code":"async()=>{...}"}}}'
# response is SSE:   event: message \n data: {"result":{"content":[{"type":"text","text":"..."}]}}
```

## ⚠️ Gotcha — Error 1010 `browser_signature_banned`

**Symptom:** an MCP `tools/call` over Python `urllib` returns `HTTP 403`:
```json
{"error_code":1010,"error_name":"browser_signature_banned",
 "detail":"The site owner has blocked access based on your browser's signature."}
```
`initialize` and `tools/list` (metadata) may still return `200`, which misleads
you into thinking the token is bad or scoped too narrowly. It isn't.

**Cause:** Cloudflare's edge WAF bans client signatures; `Python-urllib/3.x` is
on the list. `curl/*`, browsers, and node fetch pass.

**Fix:** use `curl` (or node / pi's MCP client), or send a browser `User-Agent`.
**Do not** "fix" this by widening token scopes or re-running OAuth — it is a
transport/WAF issue, not an auth issue.

## Verified zones (2026-07-31)

Live via `execute` → `GET /zones`:

| zone | status |
|---|---|
| llaurens.com | active |
| rokkasa.com | active |
| skale.io | active |
| tommmi.com | active |
| ukrainereconstructionbank.org | active |

`dok.so` is **not** here. Its NS is `ns1/ns2.lander.d.parity.domains` (a domain
lander), apex `72.251.7.22/23`. The old "6 zones / dok.so on CF" note in the
READMEs was stale and is corrected there too.

## DNS boundaries — what CF MCP can and can't reach

| target | provider | via CF MCP? |
|---|---|---|
| the 5 CF zones above | Cloudflare | ✅ |
| Cloudflare **Tunnels** (`cloudflared` → `*.cfargotunnel.com`) | Cloudflare | ✅ |
| `rokkasa2pind` Worker | Cloudflare | ✅ |
| **`skale.dev`** (`amd`/`amp`/`amd2`) | **all-inkl** (`ns5/ns6.kasserver.com`) | ❌ — KAS web panel or KAS API only |
| `dok.so` | parity.domains (lander) | ❌ |

### skale.dev facts (all-inkl — for the rename plan)

- NS: `ns5/ns6.kasserver.com`. Apex `@` **and** wildcard `*` → `76.76.21.21` (Vercel). Unknown labels currently resolve to Vercel via the wildcard, so adding specific A records shadows it cleanly (no Vercel conflict).
- Oracle static IPs (no DynDNS needed): `amd1` = `138.2.179.13`, `amp` = `130.61.130.149`, `amd2` = `158.180.42.218`. Cross-check live via the `oracle-oci-api` MCP.
- **Rename plan:** add A records `amd` / `amp` / `amd2` `.skale.dev` at KAS; switch SSH `HostName` in `ssh/config` (+ live `~/.ssh/config`); keep `*.mooo.com` as the HTTPS-service layer (nginx + Let's Encrypt certs still bind those names).
- **Home (pi5/lubu)** — dyn IP, ISP blocks inbound 80/443: either CNAME `pi5/lbu.skale.dev` → existing FreeDNS/DuckDNS (free rename, no new infra), or build a **Cloudflare Tunnel** (which the CF MCP *can* create) to retire FreeDNS + DuckDNS + the Worker in one move.
