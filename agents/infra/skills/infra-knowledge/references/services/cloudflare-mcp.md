# Cloudflare MCP Access via Pi Agent

## What's configured

`.pi/mcp.json` defines Cloudflare MCP servers. The main one is `cloudflare-api` — a remote Code Mode server covering all 2,500+ API endpoints with 2 tools. `cloudflare-api-dns-write` ist derselbe Server mit dem DNS-Write-Account-Token (tommmi.com).

## Connecting

```
mcp({ connect: "cloudflare-api" })
```

Lazy-connects on first use. No startup cost until you need it.

## Usage

### Search for endpoints

```
mcp({ tool: "cloudflare_api_search", args: '{"code": "..."}' })
```

Write JS to query the OpenAPI spec:

```javascript
// Find all DNS endpoints
async () => {
  const results = [];
  for (const [path, methods] of Object.entries(spec.paths)) {
    if (path.includes("dns_records")) {
      results.push({ path, methods: Object.keys(methods) });
    }
  }
  return results;
}
```

### Execute API calls

```
mcp({ tool: "cloudflare_api_execute", args: '{"code": "..."}' })
```

```javascript
// List zones
async () => {
  const r = await cloudflare.request({ method: "GET", path: "/zones" });
  return r.result.map(z => ({ name: z.name, status: z.status }));
}

// List DNS records
async () => {
  const r = await cloudflare.request({
    method: "GET",
    path: "/zones/{zone_id}/dns_records"
  });
  return r.result;
}

// List Workers
async () => {
  const r = await cloudflare.request({
    method: "GET",
    path: "/accounts/{account_id}/workers/scripts"
  });
  return r.result.map(w => w.id);
}
```

## Quick Reference

| What | Action |
|------|--------|
| Connect | `mcp({ connect: "cloudflare-api" })` |
| Search spec | `mcp({ search: "dns" })` |
| List tools | `mcp({ server: "cloudflare-api" })` |
| Call API | `mcp({ tool: "cloudflare_api_execute", args: '...' })` |

## Other Servers

| server | purpose |
|--------|---------|
| cloudflare-docs | Cloudflare documentation lookup |
| cloudflare-bindings | Workers bindings (KV, R2, D1) |
| cloudflare-observability | Logs and analytics |
| cloudflare-radar | Internet traffic insights |
| cloudflare-browser | Browser rendering |

All use `mcp-remote` bridge. Connect the same way: `mcp({ connect: "cloudflare-docs" })`

## Token Permissions

### Read-Token (`cfut_...` → server `cloudflare-api`)
- ✅ Zones — read
- ✅ DNS — read
- ✅ Workers — read/write
- ✅ Accounts — read

### DNS-Write-Token (`cfat_...` → server `cloudflare-api-dns-write`, Name: „silent-lab-e9f3")
Account-Token (Account `1ee331df…`), erstellt 2026-10-13 für das Minecraft-Projekt:
- ✅ DNS — Edit, scoped auf Zone **tommmi.com**
- Zweck: `mc.tommmi.com`-Record anlegen + DDNS-Aktualisierung vom pi5 (Home-IP dynamisch)
- Verify: `GET /accounts/1ee331dfd225ac49d67c521a73ca7fe8/tokens/verify` (Account-Tokens gehen NICHT über `/user/tokens/verify`)

For more permissions (write DNS, manage KV, deploy Workers), edit the token at [dash.cloudflare.com/profile/api-tokens](https://dash.cloudflare.com/profile/api-tokens).
