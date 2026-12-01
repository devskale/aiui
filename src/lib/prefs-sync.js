// ════════════════════════════════════════════════════════════════════
// prefs-sync — push/pull of model prefs (favorites + allow-list)
//
// localStorage is the fast cache; the server sidecar
// (agentDir/.aiui-models.json via /api/model-prefs) is the synced truth
// across devices. pushModelPrefs() fires after every local write,
// pullModelPrefs() seeds localStorage from the server on load (server
// wins). Both are fire-and-forget — a failed sync never blocks the UI.
// ════════════════════════════════════════════════════════════════════
import { apiUrl } from './api'
import { getFavModels, getAllowedModels, setFavModels, setAllowedModels } from './models'

/** Push the current local prefs to the server (last write wins). */
export function pushModelPrefs() {
  const body = JSON.stringify({ favModels: getFavModels(), allowedModels: getAllowedModels() })
  return fetch(apiUrl('/api/model-prefs'), {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body,
  }).catch(() => {})
}

/** Pull server prefs into localStorage. Returns true when something was
 *  applied (caller re-computes its model views). */
export async function pullModelPrefs() {
  try {
    const r = await fetch(apiUrl('/api/model-prefs'))
    if (!r.ok) return false
    const d = await r.json()
    if (!d || typeof d !== 'object') return false
    if (Array.isArray(d.favModels)) setFavModels(d.favModels)
    if ('allowedModels' in d) setAllowedModels(d.allowedModels)
    return true
  } catch {
    return false
  }
}
