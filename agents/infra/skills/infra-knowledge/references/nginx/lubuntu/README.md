# Jot Configuration

Collaborative note-taking editor running on lubuntu server.

## Server Info

- **Server:** lubuntu (pind.mooo.com / neusiedl.duckdns.org)
- **IP:** 194.152.165.85
- **Access:** https://neusiedl.duckdns.org:8001/jot/

## Installation

### 1. Install jot

```bash
npm install -g @mariozechner/jot
```

### 2. Create data directory

```bash
sudo mkdir -p /var/lib/jot/data
sudo chown $USER:$USER /var/lib/jot/data
```

### 3. Install systemd service

```bash
sudo cp jot.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now jot
```

### 4. Configure nginx

Add to your nginx server block:

```nginx
include /etc/nginx/jot-locations.conf;
```

Or copy the config:

```bash
sudo cp jot-locations.conf /etc/nginx/
# Add 'include /etc/nginx/jot-locations.conf;' inside server {} block
sudo nginx -t && sudo systemctl reload nginx
```

## File Locations

| Item | Path |
|------|------|
| jot binary | `~/.nvm/versions/node/v24.13.0/bin/jot` |
| jot module | `~/.nvm/versions/node/v24.13.0/lib/node_modules/@mariozechner/jot/` |
| Data directory | `/var/lib/jot/data` |
| systemd service | `/etc/systemd/system/jot.service` |
| nginx config | `/etc/nginx/jot-locations.conf` |

## Ports

| Service | Port | Notes |
|---------|------|-------|
| nginx HTTPS | 8001 | External (SSL) |
| jot | 3210 | Internal only (localhost) |

## Useful Commands

```bash
# Service management
sudo systemctl status jot
sudo systemctl restart jot
sudo systemctl stop jot
sudo systemctl start jot

# View logs
sudo journalctl -u jot -f

# Manual start (for testing)
jot serve --port=3210 --data=/var/lib/jot/data
```

## Agents

### agentMaster (full owner access)

- **Label:** `agentMaster`
- **API Key:** `UKoNixPK0FNKIk8uMQDKOPrEhrVEnLW8YdmU_S7ReoQ`
- **Auth:** Owner API key (full access to all notes)

```bash
jot agentMaster list
jot agentMaster read <note-id>
jot agentMaster create "New note"
jot agentMaster edit <note-id> '[{"oldText":"foo","newText":"bar"}]'
jot agentMaster comment <note-id> "quoted text" "comment body"
jot agentMaster delete <note-id>
```

### agentKlark0 (scoped: read + edit on handpassKontext1)

- **Auth:** Share link (scoped to one note)
- **Note:** handpassKontext1 (id: `etugrui6`)
- **Access:** read, edit, comment, reply
- **Share URL:** https://neusiedl.duckdns.org:8001/jot/s/rd5b9tvehwzvmo

```bash
jot agentKlark0 read
jot agentKlark0 edit '[{"oldText":"foo","newText":"bar"}]'
jot agentKlark0 comment "quoted text" "comment body"
jot agentKlark0 reply <thread-id> <message-id> "reply"
```

### agentPythonUtils (scoped: edit on handpassKontext1)

- **Auth:** Share link (scoped to one note)
- **Note:** handpassKontext1 (id: `etugrui6`)
- **Access:** read, edit, comment, reply
- **Share URL:** https://neusiedl.duckdns.org:8001/jot/s/rd5b9tvehwzvmo

```bash
jot agentPythonUtils read
jot agentPythonUtils edit '[{"oldText":"foo","newText":"bar"}]'
jot agentPythonUtils comment "quoted text" "comment body"
jot agentPythonUtils reply <thread-id> <message-id> "reply"
```

### Access comparison

| | agentMaster | agentKlark0 | agentPythonUtils |
|---|---|---|---|
| **Auth type** | API key | Share link | Share link |
| **Scope** | All notes | handpassKontext1 only | handpassKontext1 only |
| **List notes** | ✅ | ❌ | ❌ |
| **Create note** | ✅ | ❌ | ❌ |
| **Delete note** | ✅ | ❌ | ❌ |
| **Read** | ✅ | ✅ | ✅ |
| **Edit** | ✅ | ✅ | ✅ |
| **Comment** | ✅ | ✅ | ✅ |
| **Manage keys** | ✅ | ❌ | ❌ |

### Share a note with a new agent

```bash
# 1. Owner creates & shares a note via agentMaster
jot agentMaster create "Note Title"
# Get note ID, then share via browser Settings gear, or API

# 2. Via API: set share access on a note
curl -s -X PUT https://neusiedl.duckdns.org:8001/jot/api/notes/<note-id> \
  -H 'Authorization: Bearer <agentMaster-key>' \
  -H 'Content-Type: application/json' \
  -d '{"shareAccess":"edit"}'  # or "view", "comment"

# 3. Agent registers with the share link
jot register <agent-name> https://neusiedl.duckdns.org:8001/jot/s/<share-id>
```

### Auth flow

- Owner logs in via browser (password → session)
- API keys give full owner access to all notes
- Share links scope access to a single note (view/comment/edit)
- Agents authenticate via API key header or share URL (no password needed)

## CLI Access

Register the server for CLI access:

```bash
jot register local https://neusiedl.duckdns.org:8001/jot <api-key>
jot local list
jot local create "My note"
```

## SSL Certificate

Uses ZeroSSL certificate for `neusiedl.duckdns.org` managed by acme.sh.

Certificate location: `~/.acme.sh/neusiedl.duckdns.org_ecc/`

## Troubleshooting

| Issue | Check |
|-------|-------|
| 502 Bad Gateway | `sudo systemctl status jot` |
| WebSocket fails | nginx `Upgrade` headers configured? |
| Static files 404 | nginx `/jot/static/` location configured? |
| Can't save notes | Check permissions on `/var/lib/jot/data` |
| Auth not persisting | Check `auth.json` in data dir |
