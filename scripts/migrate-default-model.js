#!/usr/bin/env node
// One-time migration: new default model for EXISTING agentDirs.
//
// Runs on the deploy host (lubu) — agentDirs live in workspace/.agent/,
// which rsync never touches. Updates settings.json defaultModel ONLY where
// it still equals the previous default (exact match) — users who picked
// their own model are untouched, and the runtime model pref
// (.aiui-model.json) always wins anyway.
//
// Usage:  node scripts/migrate-default-model.js [oldDefault] [newDefault]
//         defaults: tu@qwen-3.8-27b → tu@deepseek-v4-vision-exp-284b
// Idempotent: second run finds nothing to change.
import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import { fileURLToPath } from 'node:url'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const AGENT_ROOT = path.join(__dirname, '..', 'workspace', '.agent')
const OLD_DEFAULT = process.argv[2] || 'tu@qwen-3.8-27b'
const NEW_DEFAULT = process.argv[3] || 'tu@deepseek-v4-vision-exp-284b'

if (!fs.existsSync(AGENT_ROOT)) {
  console.log(`migrate-default-model: no ${AGENT_ROOT} — nothing to do`)
  process.exit(0)
}

let changed = 0
let kept = 0
for (const entry of fs.readdirSync(AGENT_ROOT, { withFileTypes: true })) {
  if (!entry.isDirectory()) continue
  const file = path.join(AGENT_ROOT, entry.name, 'settings.json')
  if (!fs.existsSync(file)) continue
  let settings
  try { settings = JSON.parse(fs.readFileSync(file, 'utf8')) } catch { continue }
  if (settings.defaultModel !== OLD_DEFAULT) { kept++; continue }
  settings.defaultModel = NEW_DEFAULT
  fs.writeFileSync(file, JSON.stringify(settings, null, 2) + '\n')
  changed++
  console.log(`  ${entry.name}: ${OLD_DEFAULT} → ${NEW_DEFAULT}`)
}
console.log(`migrate-default-model: ${changed} updated, ${kept} untouched (not the old default)`)
