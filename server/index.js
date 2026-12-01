import express from 'express'
import multer from 'multer'
import path from 'node:path'
import fs from 'node:fs'
import { exec } from 'node:child_process'
import { promisify } from 'node:util'
import { fileURLToPath } from 'node:url'
import { getBus } from './event-bus.js'
import * as Mime from './mime.js'
import { authEnabled, verifyCredentials, issueSession, revokeSession, revokeAllSessionsFor, userLimit, setSessionCookie, clearSessionCookie, clearStaleSessionCookies, readSessionCookies, currentSession, requireAuth, noteLoginAttempt, isAdmin } from './auth.js'
import { registerUser, verifyRegistration, resendVerification, requestReset, consumeReset, maybeSendWelcome, registrationMode, listRegisteredUsers, setRegisteredQuota, deactivateRegisteredUser, inviteCodeUsage, peekRegistrationBudget } from './email-auth.js'
import { widgetKeyEntry, originAllowed, noteMintAttempt, mintWidgetToken, getWidgetSecret, widgetQuotaAvailable, verifyWidgetToken, frameAncestorsFor } from './widget-auth.js'
import { consumeQuota, peekQuota } from './quota.js'
import { getOrCreateSession, disposeSession, prompt, abort, setModel, setThinkingLevel, getThinkingInfo, compactSession, abortCompaction, setAutoCompaction, listSessions, switchToSession, renameSession, deleteSession, resumeWidgetVisitor, getAvailableModels, getCommands, getSessionInfo, getSessionStats, getSessionHistory, newSession, workspaceCwd, getForkTargets, forkSession, scopedUser, widgetVisitorStatus, prepareWidgetContext, composeWidgetPrompt, resolveAsk, migrateLegacyWorkspace, getModelPrefs, setModelPrefs, VISITOR_RE } from './pi-session.js'
import { listAgents } from './agents.js'
import { sttConfigured, sttReachable, sttModel, sttStreaming, transcribe } from './stt.js'
import { resolveBashOutputPath, readBashOutput } from './bash-output.js'
import { resolveHostAction } from './host-actions.js'
import { listDir, readTextFile, resolveWorkspacePath, mimeFor } from './workspace-files.js'
import { toMarkdown } from '../shared/session-export.js'
import { searchCatalog } from './skills-catalog.js'
import { listLibrary } from './library.js'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const projectRoot = path.join(__dirname, '..')
const uploadsDir = path.join(__dirname, '..', 'uploads')
fs.mkdirSync(uploadsDir, { recursive: true })

const execAsync = promisify(exec)

// ── Workspace file listing (for @-mention autocomplete) ──
// Scoped to the requesting user's workspace dir (the only place the agent can
// read). Git-aware (git ls-files); falls back to a bounded walk if no git.
// uploads/ is LISTED on purpose — chat uploads stay visible + reusable
// (browsable, @-mentionable, re-readable via read_pdf).
const IGNORED_DIRS = new Set(['node_modules', '.git', 'dist', 'sessions', 'test-results', 'coverage'])

async function gitListFiles(dir) {
  // NO --exclude-standard: user workspaces usually sit inside a parent repo
  // (the aiui checkout) whose .gitignore excludes workspace/ — honoring it
  // would hide exactly the files we mean to list. keepFile does the cleanup.
  const { stdout } = await execAsync('git ls-files --cached --others', { cwd: dir, maxBuffer: 32 * 1024 * 1024 })
  return stdout.split('\n').filter(Boolean)
}

function walkFiles(dir, base, out, depth) {
  if (depth > 6 || out.length >= 3000) return
  let entries
  try { entries = fs.readdirSync(dir, { withFileTypes: true }) } catch { return }
  for (const e of entries) {
    if (e.name.startsWith('.')) continue
    if (IGNORED_DIRS.has(e.name)) continue
    const full = path.join(dir, e.name)
    const rel = base ? path.join(base, e.name) : e.name
    if (e.isDirectory()) walkFiles(full, rel, out, depth + 1)
    else if (out.length < 3000) out.push(rel.split(path.sep).join('/'))
  }
}

// Internal dirs / dotfiles never belong in the mention list (sessions/,
// .git/ etc.) — applied to both the git and walk fallbacks for parity.
function keepFile(rel) {
  if (!rel || rel.startsWith('.')) return false
  return !rel.split('/').some(seg => IGNORED_DIRS.has(seg))
}

async function listWorkspaceFiles(dir, query) {
  let files
  try {
    files = await gitListFiles(dir)
  } catch {
    files = []
    walkFiles(dir, '', files, 0)
  }
  files = files.filter(keepFile)
  if (query) {
    const q = query.toLowerCase()
    files = files.filter(f => f.toLowerCase().includes(q))
  }
  return files.slice(0, 40)
}

const app = express()
app.set('trust proxy', 2) // Genau die reale Topologie: max 2 Proxy-Hops (skale.dev: amd2→lubu; direkt: lubu). trust=true wäre links-trusting — ein Client könnte X-Forwarded-For fälschen und die Login-Throttle per Fake-IP umgehen; trust=2 nimmt das 2. von rechts (der vom Proxy bestätigte Client). App bindet an 127.0.0.1 — direkter Spoof-Zugriff ist ohnehin unmöglich.
// JSON body limits, scoped: only /api/prompt gets the generous parser (prompts
// carry image dataUrls — base64 — and a multi-page scan set is several MB even
// after client-side downscaling). It's mounted before the default parser so it
// wins for that path; everything else (login, model, thinking, …) keeps
// Express' small default — a public route like /api/login has no business
// accepting 200 MB bodies.
app.use('/api/prompt', express.json({ limit: '200mb' }))
app.use(express.json())

// ── Security headers (before routes so they apply to every response) ──
app.use((_req, res, next) => {
  res.setHeader('X-Content-Type-Options', 'nosniff')
  // Allow skale.dev to embed aiui in an iframe (URL bar stays skale.dev/aiui
  // while the app streams direct from here). Replaces X-Frame-Options:
  // SAMEORIGIN, which blocked cross-origin embedding.
  res.setHeader('Content-Security-Policy', "frame-ancestors 'self' https://skale.dev https://www.skale.dev")
  next()
})

// ── File upload setup ──
const storage = multer.diskStorage({
    // Upload into the user's workspace so the agent's read tool can reach the
    // file (the shared uploads/ dir is outside the sandbox cwd). 'uploads' is
    // listed in the file browser + mention autocomplete + document library,
    // so users can see and reuse what they uploaded (read_pdf etc.).
  destination: (req, file, cb) => {
    // Target dir: the FileExplorer passes ?dir= (the browsed folder, even ''
    // for root); the InputBar omits it and defaults to 'uploads/'. Validated
    // by resolveWorkspacePath (assertInside) so a crafted dir can't escape cwd.
    try {
      const sub = req.query.dir !== undefined ? req.query.dir.toString() : 'uploads'
      const dir = resolveWorkspacePath(workspaceCwd(req.user), sub)
      fs.mkdirSync(dir, { recursive: true })
      file._libDir = dir // für den filename-cb (Kollisions-Check)
      cb(null, dir)
    } catch (e) {
      cb(e)
    }
  },
  filename: (_req, file, cb) => {
    const ext = path.extname(file.originalname)
    const base = path.basename(file.originalname, ext).replace(/[^a-zA-Z0-9._-]/g, '_')
    // Originalname zuerst (die Bibliothek/#dokname zeigen und matchen ihn),
    // Datums-Präfix nur als Kollisions-Ausweich — nie ein bestehendes File
    // überschreiben.
    const plain = `${base}${ext}`
    try {
      if (file._libDir && fs.existsSync(path.join(file._libDir, plain))) {
        const date = new Date().toISOString().slice(0, 10)
        return cb(null, `${date}_${base}${ext}`)
      }
    } catch { /* Fallthrough auf den sicheren Namen */ }
    cb(null, plain)
  },
})
const upload = multer({ storage, limits: { fileSize: 50 * 1024 * 1024 } })

// ═══ API ROUTES (must be before Vite middleware) ═══

// Uniform 429 body for the IP rate walls (login + all five email-auth routes).
const ipRateLimited = (res) => res.status(429).json({ error: 'too many attempts, slow down' })

// ── Email registration (public — uniform responses, enumeration-safe by design;
//    rich module results never cross the wire) ──
app.get('/api/auth/config', (_req, res) => {
  res.json({ registration: registrationMode() })
})
const REGISTERED_OK = { ok: true, message: 'If this address is eligible, a mail is on its way.' }
app.post('/api/auth/register', async (req, res) => {
  const { email, passphrase, inviteCode } = req.body || {}
  const r = await registerUser({ email, passphrase, inviteCode, ip: req.ip })
  if (r.status === 'closed') return res.status(403).json({ error: 'registration is closed' })
  if (r.status === 'rate-ip') return ipRateLimited(res)
  if (r.status === 'day-cap') return res.status(429).json({ error: 'registration is full for today — try again tomorrow' })
  if (r.status === 'bad-invite') return res.status(403).json({ error: 'invalid invite code' })
  if (r.status === 'invalid-email') return res.status(400).json({ error: 'that does not look like an email address' })
  if (r.status === 'weak-passphrase') return res.status(400).json({ error: 'passphrase needs at least 8 characters' })
  if (r.status === 'cooldown') return res.status(429).json({ error: 'a mail was just sent — check your inbox, try again in a minute' })
  res.json(REGISTERED_OK) // created | pending-resent | exists | mail-failed → all uniform
})
app.post('/api/auth/verify', (req, res) => {
  const r = verifyRegistration(String((req.body || {}).token || ''), req.ip)
  if (r.status === 'rate-ip') return ipRateLimited(res)
  if (r.status !== 'ok') return res.status(400).json({ error: 'link invalid or expired — request a new one' })
  clearStaleSessionCookies(res, req.secure)
  setSessionCookie(res, issueSession(r.user), req.secure) // auto-login on activation
  maybeSendWelcome(r) // fire-and-forget, budget-guarded in mailer
  res.json({ ok: true, user: r.user })
})
app.post('/api/auth/resend', async (req, res) => {
  const r = await resendVerification({ email: (req.body || {}).email, ip: req.ip })
  if (r.status === 'rate-ip') return ipRateLimited(res)
  if (r.status === 'cooldown') return res.status(429).json({ error: 'a mail was just sent — try again in a minute' })
  res.json(REGISTERED_OK)
})
app.post('/api/auth/reset-request', async (req, res) => {
  const r = await requestReset({ email: (req.body || {}).email, ip: req.ip })
  if (r.status === 'rate-ip') return ipRateLimited(res)
  if (r.status === 'cooldown') return res.status(429).json({ error: 'a mail was just sent — try again in a minute' })
  res.json(REGISTERED_OK)
})
app.post('/api/auth/reset', (req, res) => {
  const { token, passphrase } = req.body || {}
  const r = consumeReset(token, passphrase, req.ip)
  if (r.status === 'rate-ip') return ipRateLimited(res)
  if (r.status === 'weak-passphrase') return res.status(400).json({ error: 'passphrase needs at least 8 characters' })
  if (r.status === 'invalid-token') return res.status(400).json({ error: 'link invalid or expired — request a new one' })
  revokeAllSessionsFor(r.user) // OWASP: credential change kills its sessions
  clearStaleSessionCookies(res, req.secure)
  setSessionCookie(res, issueSession(r.user), req.secure) // auto-login after reset
  res.json({ ok: true, user: r.user })
})

// ── Auth (public — login/logout/me sit BEFORE requireAuth) ──
app.post('/api/login', (req, res) => {
  const { username, passphrase } = req.body || {}
  if (!noteLoginAttempt(req.ip)) return ipRateLimited(res)
  const user = verifyCredentials(username, passphrase) // canonical identity (null = bad credentials)
  if (!user) return res.status(401).json({ error: 'invalid credentials' })
  // Registered users are their NORMALIZED email (CONTEXT.md; the mail-link
  // flows already issue normalized sessions). Merge any workspace the
  // as-typed spelling created before login caught up — quota and slug key
  // on the session user, so without this one account stayed split in two.
  if (user !== username) migrateLegacyWorkspace(username, user)
  // Expire stale session cookies at other paths (accumulated from past deploys)
  // before setting the fresh Path=/ cookie — so only one aiui_session sticks.
  clearStaleSessionCookies(res, req.secure)
  setSessionCookie(res, issueSession(user), req.secure)
  res.json({ ok: true, user })
})
app.post('/api/logout', (req, res) => {
  if (req.user) disposeSession(req.user) // drop the in-memory session → next login is fresh
  for (const t of readSessionCookies(req)) revokeSession(t)
  clearSessionCookie(res, req.secure)
  res.json({ ok: true })
})
app.get('/api/me', (req, res) => {
  if (!authEnabled()) return res.json({ authed: true, authRequired: false, user: null, quota: null })
  const s = currentSession(req)
  if (!s) return res.json({ authed: false, authRequired: true })
  res.json({ authed: true, authRequired: true, user: s.user, quota: peekQuota(s.user, userLimit(s.user)) })
})

// ── Widget embed (public — key-authentifiziert, KEINE Cookie-Session; ADR-0006 D1) ──
// CORS: Embed-Hosts sind cross-origin. Preflight bekommt Wildcard (Auth
// trägt das Token, nie Cookies); die eigentliche Domain-Erzwingung passiert
// im POST selbst — gegen die Allowlist des Keys, fail closed.
app.options('/api/widget/*splat', (_req, res) => {
  res.set({
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Access-Control-Max-Age': '86400',
  })
  res.status(204).end()
})
app.post('/api/widget/session', (req, res) => {
  const key = req.body?.key
  const origin = req.headers.origin || req.headers.referer || ''
  if (!noteMintAttempt(key)) return res.status(429).json({ error: 'too many session requests, slow down' })
  const entry = widgetKeyEntry(key)
  // Unbekannt und revoked antworten identisch (kein Existenz-Orakel).
  if (!entry || entry.revoked) return res.status(403).json({ error: 'invalid key' })
  // Iframe-Modus (/embed?key=… läuft SAME-ORIGIN zur aiui-Instanz): Origin
  // gleich dem eigenen Host → erlaubt; die Key-Domains bleiben trotzdem die
  // Regel für cross-origin script-Embeds.
  const sameOrigin = (() => {
    try { return new URL(origin).host === req.headers.host } catch { return false }
  })()
  if (!sameOrigin && !originAllowed(entry, origin)) return res.status(403).json({ error: 'origin not allowed' })
  if (!widgetQuotaAvailable(entry.user)) return res.status(429).json({ error: 'quota exhausted' })
  const { token, expiresAt } = mintWidgetToken({ user: entry.user, key }, getWidgetSecret())
  // Strukturierte Mint-Log-Line (Key-attribuiert) — Datenbasis für spätere
  // Analytics, ab Tag 1 (ADR-0006 D5).
  console.log(JSON.stringify({ t: 'widget-mint', key, user: entry.user, origin: origin || null }))
  res.set('Access-Control-Allow-Origin', '*')
  res.json({ token, expiresAt, config: entry.config })
})

// Token-Middleware: User NUR aus dem signed Claim (ADR-0006 D1-Schicht 3).
// Revocation ist sofortwirksam — der Key wird bei JEDER Request neu geprüft,
// nicht nur beim Mint. CORS-Wildcard ist ok: Auth trägt das Token, nie Cookies.
function widgetAuth(req, res, next) {
  res.set('Access-Control-Allow-Origin', '*')
  const h = req.headers.authorization || ''
  // Bearer-Header primär; Query-Fallback nur für den SSE-Stream (EventSource
  // kann keine Header setzen). Acceptabel: das Token ist ephemeral (1h) und
  // der Mint ist rate-limited — URLs landen höchstens in eigenen Logs.
  const token = h.startsWith('Bearer ') ? h.slice(7) : (typeof req.query.token === 'string' ? req.query.token : null)
  const claim = token && verifyWidgetToken(token, getWidgetSecret())
  if (!claim) return res.status(401).json({ error: 'invalid or expired token' })
  const entry = widgetKeyEntry(claim.key)
  if (!entry || entry.revoked || entry.user !== claim.user) return res.status(403).json({ error: 'key no longer valid' })
  req.widget = { user: claim.user, key: claim.key, entry }
  next()
}

// ── Widget stream + prompt (visitor-scoped; ADR-0006 D2) ──
// visitor = client-generierte stabile ID (localStorage des Host-Ursprungs,
// charset-beschränkt) → eigene Runtime-Instanz, eigener Bus-Key, eigener
// Workspace-Subdir. Geteilt: agentDir + Quota-Budget des Widget-Users.
app.get('/api/widget/stream', widgetAuth, async (req, res) => {
  const visitor = String(req.query.visitor || '')
  if (!VISITOR_RE.test(visitor)) return res.status(400).json({ error: 'invalid visitor id' })
  const scope = scopedUser(req.widget.user, visitor)
  // Cap gilt auch hier: ein Stream mit beliebig vielen frischen Visitor-IDs
  // würde contexts (Sandbox-Profile, Dirs) aufblähen. Bestehende Besucher
  // sind immer admitted (probe-Semantik).
  if (!widgetVisitorStatus(req.widget.user, { probeInstance: visitor }).admitted) {
    return res.status(429).json({ error: 'widget busy — too many concurrent visitors' })
  }
  // Key-Config (Agent + readonly + Host-Action-Allowlist) VOR der ersten
  // ctx-Berührung setzen — customTools/Agent binden bei der ctx-Erzeugung.
  prepareWidgetContext(scope, { agent: req.widget.entry.agent, readonly: req.widget.entry.readonly, hostActions: req.widget.entry.hostActions })
  // Persistenz (ADR-0006 Phase 2): nach einem Server-Restart die neueste
  // Visitor-Session resumen, bevor Status/History gereplayt werden — sonst
  // startet jedes Restart eine neue, leere Konversation.
  try { await resumeWidgetVisitor(scope) } catch {}
  const bus = getBus(scope)
  bus.attach(res)
  // Replay wie beim normalen /api/events: Status + (falls vorhanden) History.
  bus.send(res, 'session_status', getSessionInfo(scope))
  const history = getSessionHistory(scope)
  if (history.length) bus.send(res, 'session_history', { entries: history })
})

app.post('/api/widget/prompt', widgetAuth, async (req, res) => {
  const { text, pageContext } = req.body || {}
  const visitor = String(req.query.visitor || req.body?.visitor || '')
  if (!VISITOR_RE.test(visitor)) return res.status(400).json({ error: 'invalid visitor id' })
  if (!text?.trim()) return res.status(400).json({ error: 'empty prompt' })
  // Quota: Budget liegt auf dem Widget-User; der Prompt ist die abrechenbare
  // Aktion (Mint verbrennt nichts — ADR-0006 D3).
  const limit = userLimit(req.widget.user)
  if (limit !== null && !consumeQuota(req.widget.user, limit).allowed) {
    return res.status(429).json({ error: 'daily limit reached' })
  }
  const scope = scopedUser(req.widget.user, visitor)
  if (!widgetVisitorStatus(req.widget.user, { probeInstance: visitor }).admitted) {
    return res.status(429).json({ error: 'widget busy — too many concurrent visitors' })
  }
  // Key-Config binden (Agent + readonly + Host-Action-Allowlist), bevor die
  // erste Session gebaut wird (ADR-0004 + D3 + Phase 2).
  prepareWidgetContext(scope, { agent: req.widget.entry.agent, readonly: req.widget.entry.readonly, hostActions: req.widget.entry.hostActions })
  res.json({ ok: true })
  try {
    // Persistenz: bestehende Visitor-Konversation fortsetzen, kein neues
    // Session-File pro Restart (sonst fragmentiert die Historie).
    try { await resumeWidgetVisitor(scope) } catch {}
    await prompt(scope, composeWidgetPrompt(text, pageContext))
    const bus = getBus(scope)
    bus.push('session_status', getSessionInfo(scope))
    bus.push('session_stats', getSessionStats(scope))
    console.log(JSON.stringify({ t: 'widget-prompt', key: req.widget.key, user: req.widget.user, visitor }))
  } catch (err) {
    getBus(scope).push('error', { message: err.message })
  }
})

// Host-Action-Antwort (ADR-0006 Phase 2): der Visitor bestätigt oder lehnt
// im Widget ab. Bei Bestätigung führt der HOST die Aktion aus und meldet das
// Ergebnis über die Element-Methode zurück — das Widget relayt die Antwort
// mit seinem Token (der Host bekommt nie aiui-Credentials, D5).
app.post('/api/widget/host-action/answer', widgetAuth, (req, res) => {
  const visitor = String(req.query.visitor || req.body?.visitor || '')
  if (!VISITOR_RE.test(visitor)) return res.status(400).json({ error: 'invalid visitor id' })
  const { id, declined, ok, result } = req.body || {}
  if (typeof id !== 'string' || !id) return res.status(400).json({ error: 'no id' })
  const payload = declined === true
    ? { declined: true }
    : { ok: ok !== false, result: typeof result === 'string' ? result.slice(0, 4000) : '' }
  const scope = scopedUser(req.widget.user, visitor)
  if (!resolveHostAction(scope, id, payload)) return res.status(404).json({ error: 'no pending host action' })
  res.json({ ok: true })
})

// Everything else under /api requires a session when auth is configured.
app.use('/api', requireAuth)

// ── Admin (proposal §4 phase 3 — admin = `admins` array or first auth user) ──
function requireAdmin(req, res, next) {
  if (!isAdmin(req.user)) return res.status(403).json({ error: 'admin only' })
  next()
}
app.get('/api/admin/users', requireAdmin, (_req, res) => {
  res.json({
    users: listRegisteredUsers(), // sanitized — hashes never leave email-auth
    registration: peekRegistrationBudget(), // day-cap: createdToday / dailyMax
    ...(registrationMode() === 'invite' ? { inviteUsage: inviteCodeUsage() } : {}),
  })
})
app.post('/api/admin/users/quota', requireAdmin, (req, res) => {
  const { email, quota } = req.body || {}
  const ok = setRegisteredQuota(email, quota)
  if (!ok) return res.status(404).json({ error: 'no such user' })
  res.json({ ok: true })
})
app.post('/api/admin/users/deactivate', requireAdmin, (req, res) => {
  const { email } = req.body || {}
  const ok = deactivateRegisteredUser(email)
  if (!ok) return res.status(404).json({ error: 'no such user' })
  // OWASP: the credential change kills the account's live sessions. Sessions
  // store the login name as typed — revoke the given and the folded form.
  revokeAllSessionsFor(email)
  revokeAllSessionsFor(String(email || '').trim().toLowerCase())
  res.json({ ok: true })
})

// ── SSE stream (per-user bus: Events only fan out to this user's clients) ──
app.get('/api/events', (req, res) => {
  const userBus = getBus(req.user)
  userBus.attach(res)

  getOrCreateSession(req.user).then(() => {
    userBus.send(res, 'session_status', getSessionInfo(req.user))
    const history = getSessionHistory(req.user)
    if (history.length) userBus.send(res, 'session_history', { entries: history })
    const stats = getSessionStats(req.user)
    if (stats) userBus.send(res, 'session_stats', stats)
  }).catch(err => {
    userBus.send(res, 'error', { message: err.message })
  })

  req.on('close', () => userBus.detach(res))
})

// ── Prompt ──
app.post('/api/prompt', async (req, res) => {
  const { text, attachments } = req.body
  if (!text?.trim() && (!attachments || attachments.length === 0)) return res.status(400).json({ error: 'empty prompt' })

  // Per-user daily quota (e.g. guest: 10/day). Auth off → req.user null → no cap.
  const limit = req.user ? userLimit(req.user) : null
  if (limit !== null) {
    const q = consumeQuota(req.user, limit)
    getBus(req.user).push('quota', { used: q.used, limit }) // live counter (topbar)
    if (!q.allowed) {
      getBus(req.user).push('error', { message: `Daily limit reached (${limit} queries/day for "${req.user}").` })
      return res.status(429).json({ error: 'daily limit reached' })
    }
  }

  res.json({ ok: true })
  try {
    await getOrCreateSession(req.user)
    await prompt(req.user, text, attachments)
    getBus(req.user).push('session_status', getSessionInfo(req.user))
    getBus(req.user).push('session_stats', getSessionStats(req.user))
  } catch (err) {
    getBus(req.user).push('error', { message: err.message })
  }
})

// ── /embed — iframe-Fallback für Hosts mit strikter CSP (ADR-0006 Phase 2) ──
// Gleiche Server-Fläche, anderes Mounting: der Host iframet diese Seite
// (same-origin zur aiui-Instanz → Mint erlaubt, s.o.), sie lädt das normale
// embed.js. frame-ancestors wird pro Key aus dessen domains gesetzt — die
// // globale CSP (nur skale.dev) wird dafür gezielt überschrieben.
app.get('/embed', (req, res) => {
  const key = String(req.query.key || '')
  if (!/^[\w-]{1,128}$/.test(key)) return res.status(400).type('html').send('invalid key')
  const entry = widgetKeyEntry(key)
  if (!entry || entry.revoked) return res.status(403).type('html').send('invalid key')
  const ancestors = frameAncestorsFor(entry.domains)
  res.setHeader('Content-Security-Policy', `frame-ancestors ${ancestors.join(' ')}`)
  const base = process.env.VITE_BASE || '/'
  res.type('html').send(`<!DOCTYPE html>
<html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Chat</title><style>html,body{margin:0;height:100%;background:transparent}</style></head>
<body><script src="${base}embed.js" data-key="${key}" defer></script></body></html>`)
})

// ── Abort ──
// Returns the drained queue as `queued` texts — the client restores them into
// the input draft, so aborting never loses what was typed while streaming.
app.post('/api/abort', async (req, res) => {
  let queued = []
  try {
    const q = await abort(req.user)
    queued = [...(q?.steering || []), ...(q?.followUp || [])]
  } catch {}
  res.json({ ok: true, queued })
})

// ── Ask (choice cards — the model's `ask` tool parks here until answered) ──
app.post('/api/ask/answer', (req, res) => {
  const { id, answers } = req.body || {}
  if (!id || !Array.isArray(answers)) return res.status(400).json({ error: 'id and answers required' })
  if (!resolveAsk(req.user, id, answers)) return res.status(404).json({ error: 'no pending question' })
  res.json({ ok: true })
})

// ── Models (per-User catalog under hybrid keys — ADR-0002) ──
app.get('/api/models', async (req, res) => {
  try {
    res.json(await getAvailableModels(req.user))
  } catch (err) {
    res.status(500).json({ error: err.message })
  }
})

// ── Set model ──
app.post('/api/model', async (req, res) => {
  const { model } = req.body
  if (!model) return res.status(400).json({ error: 'no model' })
  try {
    await setModel(req.user, model)
    getBus(req.user).push('session_status', getSessionInfo(req.user))
    res.json({ ok: true })
  } catch (err) {
    res.status(500).json({ error: err.message })
  }
})

// ── Model prefs (favorites + client allow-list, per User — cross-device) ──
app.get('/api/model-prefs', (req, res) => {
  res.json(getModelPrefs(req.user))
})
app.post('/api/model-prefs', (req, res) => {
  try {
    res.json(setModelPrefs(req.user, req.body || {}))
  } catch (err) {
    res.status(400).json({ error: err.message })
  }
})

// ── Agents (catalog + switching — ADR-0004) ──
app.get('/api/agents', async (_req, res) => {
  res.json({
    agents: listAgents(),
    stt: {
      enabled: sttConfigured() && await sttReachable(),
      model: sttModel(),
    },
  })
})

// Switch the active Agent. The persona binds at session build, so switching
// starts a new session (the old chat stays in history, runnable under its
// own agent via the sidecar).
app.post('/api/agent', async (req, res) => {
  const { agent } = req.body || {}
  if (!agent) return res.status(400).json({ error: 'no agent' })
  try {
    await newSession(req.user, agent)
    const bus = getBus(req.user)
    bus.push('session_status', getSessionInfo(req.user))
    bus.push('session_history', { entries: [] })
    bus.push('session_stats', getSessionStats(req.user))
    res.json({ ok: true })
  } catch (err) {
    res.status(400).json({ error: err.message })
  }
})

// ── Thinking level ──
app.get('/api/thinking-level', (req, res) => {
  res.json(getThinkingInfo(req.user))
})
app.post('/api/thinking-level', (req, res) => {
  const { level } = req.body
  if (!level) return res.status(400).json({ error: 'no level' })
  try {
    setThinkingLevel(req.user, level)
    getBus(req.user).push('session_status', getSessionInfo(req.user))
    res.json({ ok: true })
  } catch (err) {
    res.status(500).json({ error: err.message })
  }
})

// ── Commands ──
app.get('/api/commands', async (req, res) => {
  try {
    res.json(await getCommands(req.user))
  } catch (err) {
    res.status(500).json({ error: err.message })
  }
})

// ── Workspace files (for @-mention autocomplete) — scoped to the user's dir ──
app.get('/api/files', async (req, res) => {
  try {
    const files = await listWorkspaceFiles(workspaceCwd(req.user), (req.query.q || '').toString())
    res.json({ files })
  } catch {
    res.json({ files: [] })
  }
})

// ── Session stats / history ──
app.get('/api/stats', (req, res) => {
  const stats = getSessionStats(req.user)
  res.json(stats || null)
})
app.get('/api/history', (req, res) => {
  res.json({ entries: getSessionHistory(req.user) })
})

// ── Full bash output (truncated tool calls spill to a temp file) ──
app.get('/api/bash-output', async (req, res) => {
  const resolved = resolveBashOutputPath(req.query.path)
  if (!resolved) return res.status(400).json({ error: 'invalid path' })
  try {
    res.json(await readBashOutput(resolved))
  } catch {
    res.status(404).json({ error: 'not found' })
  }
})

// ── New session ──
app.post('/api/session/new', async (req, res) => {
  const { agent } = req.body || {}
  try {
    await newSession(req.user, agent)
    const bus = getBus(req.user)
    bus.push('session_status', getSessionInfo(req.user))
    bus.push('session_history', { entries: [] })
    bus.push('session_stats', getSessionStats(req.user))
    res.json({ ok: true })
  } catch (err) {
    res.status(400).json({ error: err.message })
  }
})

// ── Compaction ──
app.post('/api/compact', async (req, res) => {
  try {
    res.json({ ok: true })
    await compactSession(req.user)
    const bus = getBus(req.user)
    bus.push('session_status', getSessionInfo(req.user))
    bus.push('session_stats', getSessionStats(req.user))
  } catch (err) {
    if (!err.message.includes('Nothing to compact')) {
      getBus(req.user).push('error', { message: err.message })
    }
  }
})
app.post('/api/compact/abort', (req, res) => {
  abortCompaction(req.user)
  res.json({ ok: true })
})
app.post('/api/compaction/auto', (req, res) => {
  const { enabled } = req.body
  setAutoCompaction(req.user, enabled)
  getBus(req.user).push('session_status', getSessionInfo(req.user))
  res.json({ ok: true })
})

// ── Session list + switching ──
app.get('/api/sessions', async (req, res) => {
  try {
    res.json(await listSessions(req.user))
  } catch (err) {
    res.status(500).json({ error: err.message })
  }
})
app.post('/api/session/switch', async (req, res) => {
  const { path: sessionPath } = req.body
  if (!sessionPath) return res.status(400).json({ error: 'no path' })
  try {
    res.json({ ok: true })
    await switchToSession(req.user, sessionPath)
    const bus = getBus(req.user)
    bus.push('session_status', getSessionInfo(req.user))
    bus.push('session_history', { entries: getSessionHistory(req.user) })
    bus.push('session_stats', getSessionStats(req.user))
  } catch (err) {
    getBus(req.user).push('error', { message: err.message })
  }
})

// ── Session doc-mgmt: rename / export / delete ──
app.post('/api/session/rename', async (req, res) => {
  const { path: sessionPath, name } = req.body || {}
  if (!sessionPath) return res.status(400).json({ error: 'no path' })
  try {
    await renameSession(req.user, sessionPath, name)
    res.json({ ok: true })
  } catch (err) {
    res.status(400).json({ error: err.message })
  }
})

app.get('/api/session/export', async (req, res) => {
  const sessionPath = (req.query.path || '').toString()
  if (!sessionPath) return res.status(400).json({ error: 'no path' })
  try {
    // Kein eigener Guard nötig: listSessions liest user-scoped, und der Read
    // geht über den Pfad aus der eigenen Liste — kein Traversal.
    const list = await listSessions(req.user)
    const wanted = path.resolve(sessionPath)
    const meta = list.find(s => path.resolve(s.path) === wanted)
    if (!meta) return res.status(404).json({ error: 'session not found' })
    const jsonl = fs.readFileSync(meta.path, 'utf8') // Pfad aus der eigenen Liste — kein Traversal
    const md = toMarkdown(jsonl, { name: meta.name, id: meta.id })
    const safe = (meta.name || meta.id || 'session').replace(/[^\w\-]+/g, '_').slice(0, 60)
    res.setHeader('Content-Type', 'text/markdown; charset=utf-8')
    res.setHeader('Content-Disposition', `attachment; filename="${safe}.md"`)
    res.send(md)
  } catch (err) {
    res.status(400).json({ error: err.message })
  }
})

app.post('/api/session/delete', async (req, res) => {
  const { path: sessionPath } = req.body || {}
  if (!sessionPath) return res.status(400).json({ error: 'no path' })
  try {
    await deleteSession(req.user, sessionPath)
    res.json({ ok: true })
  } catch (err) {
    res.status(400).json({ error: err.message })
  }
})

// ── Skills catalog (read-only discovery; admin curates enablement — ADR-0001) ──
app.get('/api/skills/search', async (req, res) => {
  try {
    res.json(await searchCatalog((req.query.q || '').toString(), 30))
  } catch {
    res.json({ error: 'search failed' })
  }
})

// ── Document library (uploads/-Sicht; #dokname holt Inhalt in den Kontext) ──
app.get('/api/library', (req, res) => {
  try {
    res.json({ docs: listLibrary(workspaceCwd(req.user), (req.query.q || '').toString()) })
  } catch {
    res.json({ docs: [] })
  }
})

// ── Workspace file browser (G5) ──
app.get('/api/tree', (req, res) => {
  try {
    res.json(listDir(workspaceCwd(req.user), (req.query.path || '').toString()))
  } catch {
    res.status(400).json({ error: 'invalid path' })
  }
})
app.get('/api/file', async (req, res) => {
  try {
    res.json(readTextFile(workspaceCwd(req.user), (req.query.path || '').toString()))
  } catch {
    res.status(400).json({ error: 'invalid path' })
  }
})
// Raw bytes with a real content type for previewable types (images, pdf —
// the browser renders PDFs in its native viewer); everything else stays
// application/octet-stream (download-only, no render surface).
app.get('/api/file/raw', async (req, res) => {
  try {
    const sub = (req.query.path || '').toString()
    const file = resolveWorkspacePath(workspaceCwd(req.user), sub)
    res.setHeader('Content-Type', Mime.rawContentType(path.extname(file)) || 'application/octet-stream')
    fs.createReadStream(file).on('error', () => res.status(404).end()).pipe(res)
  } catch {
    res.status(400).json({ error: 'invalid path' })
  }
})

// ── Branching (fork) ──
app.get('/api/fork-targets', async (req, res) => {
  try {
    res.json(await getForkTargets(req.user))
  } catch (err) {
    res.status(500).json({ error: err.message })
  }
})
app.post('/api/fork', async (req, res) => {
  const { entryId } = req.body || {}
  if (!entryId) return res.status(400).json({ error: 'no entryId' })
  try {
    res.json({ ok: true })
    await forkSession(req.user, entryId)
    const bus = getBus(req.user)
    bus.push('session_status', getSessionInfo(req.user))
    bus.push('session_history', { entries: getSessionHistory(req.user) })
    bus.push('session_stats', getSessionStats(req.user))
  } catch (err) {
    getBus(req.user).push('error', { message: err.message })
  }
})

// ── Release notes / changelog ──
app.get('/api/changelog', (_req, res) => {
  const file = path.join(__dirname, '..', 'CHANGELOG.md')
  fs.readFile(file, 'utf8', (err, data) => {
    if (err) return res.status(404).json({ error: 'CHANGELOG.md not found' })
    res.type('text/markdown').send(data)
  })
})

// ── File upload ──
// dataUrl is opt-in (?dataUrl=1): the input bar needs it to attach images as
// vision content; the file explorer ignores the response, so it skips the
// base64 round-trip entirely. Reads are async — a 50MB image must not freeze
// the event loop (and with it every other user's request).
app.post('/api/upload', upload.array('files', 20), async (req, res) => {
  const base = (process.env.VITE_BASE || '').replace(/\/+$/, '')
  const wantDataUrl = req.query.dataUrl === '1'
  const files = []
  for (const f of req.files || []) {
    const ext = path.extname(f.originalname).toLowerCase().replace('.', '')
    const mimetype = Mime.mimeFor(ext) || f.mimetype
    const isImage = Mime.isImage(mimetype)
    const relPath = path.relative(workspaceCwd(req.user), f.path)
    const info = {
      id: f.filename,
      name: f.originalname,
      relPath,                                       // workspace-relative; the agent reads this
      path: `${base}/api/file/raw?path=${encodeURIComponent(relPath)}`, // preview URL (images)
      size: f.size,
      mimetype,
      isImage,
    }
    if (isImage && wantDataUrl) {
      const data = await fs.promises.readFile(f.path)
      info.dataUrl = `data:${mimetype};base64,${data.toString('base64')}`
    }
    if (mimetype === 'application/pdf') {
      // Seitenzahl für den Attachment-Chip — best-effort (pdfjs liest den
      // Trailer; ein kaputter Scan darf den Upload nicht scheitern lassen).
      try {
        const { getDocument } = await import('pdfjs-dist/legacy/build/pdf.mjs')
        const doc = await getDocument({ data: await fs.promises.readFile(f.path), useSystemFonts: false }).promise
        info.pages = doc.numPages
        await doc.destroy()
      } catch {}
    }
    files.push(info)
  }
  res.json({ files })
})

// ── Speech-to-text (agent mic input — proxied so the gateway token never
// reaches the browser; ADR-0004). Audio is multipart WAV from the client. ──
const sttUpload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 25 * 1024 * 1024 } })
app.post('/api/stt', sttUpload.single('audio'), async (req, res) => {
  if (!sttConfigured()) return res.status(503).json({ error: 'STT is disabled on this server' })
  if (!req.file?.buffer) return res.status(400).json({ error: 'no audio' })
  const language = (req.body?.language || 'auto').toString().slice(0, 12)
  const result = await transcribe(req.file.buffer, language)
  if (result.error) return res.status(502).json(result)
  res.json(result)
})

// Client-side streaming config: lets the browser talk DIRECTLY to the STT
// gateway (WS streaming with live partials) when it has a route — the server
// may not (e.g. prod without mesh). The token goes to logged-in users only;
// browsers cannot set WS headers, hence the ?token= query-param pattern
// (same as the sttts web demo). Clients without a route fall back to
// /api/stt, and browsers with Web Speech use that first anyway.
app.get('/api/stt/config', (req, res) => {
  if (!sttConfigured()) return res.json({ enabled: false })
  res.json({
    enabled: true,
    gateway: process.env.STT_URL || 'https://uniinfer.skale.dev',
    token: process.env.STT_TOKEN || '',
    model: sttModel(),
    streaming: sttStreaming(), // REST-only-Gateways (uniinfer): false → Batch-Tier
  })
})

if (process.env.NODE_ENV === 'production') {
  app.use(express.static(path.join(__dirname, '..', 'dist')))
}
const base = (process.env.VITE_BASE || '').replace(/\/+$/, '')
// Mount uploads at both the base-prefixed path (direct access) and bare /uploads
// (nginx proxy_pass with trailing slash strips the /aiui/ prefix before reaching us).
// Authed: the dir is a legacy shared surface (uploads now land in per-user
// workspaces) — leftover pre-migration files must not be fetchable anonymously.
// Same-origin <img>/preview requests carry the session cookie, so logged-in
// previews keep working; no-auth local mode passes through (requireAuth).
app.use(`${base}/uploads`, requireAuth, express.static(uploadsDir))
app.use(`/uploads`, requireAuth, express.static(uploadsDir))

const PORT = process.env.PORT || 3107
const HOST = process.env.HOST || '127.0.0.1'
app.listen(PORT, HOST, () => console.log(`πui server running on http://${HOST}:${PORT}`))
