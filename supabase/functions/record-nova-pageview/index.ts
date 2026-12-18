const origin = 'https://jd4rider.github.io'
const novaPublishableKey = 'sb_publishable_OrWBzfSY64xRgLh50dsBmg_3UMSxnaa'
// Legacy public key used by the live Pages build; store only its SHA-256.
const legacyPublicKeyDigest = 'cf7828803157e6d4d424fc9a10be343928ae52f3a32f72d4dd17ccbd6c9373eb'
const areas = new Set(['site', 'docs', 'devlog'])
const cors = {
  'Access-Control-Allow-Origin': origin,
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'apikey, content-type',
  'Access-Control-Max-Age': '600',
  'Cache-Control': 'no-store',
  Vary: 'Origin',
}

Deno.serve(async (request) => {
  if (request.headers.get('origin') !== origin) return new Response(null, { status: 403 })
  const respond = (status: number) => new Response(null, { status, headers: cors })
  if (request.method === 'OPTIONS') return respond(204)
  if (request.method !== 'POST') return respond(405)
  if (request.headers.get('sec-gpc') === '1' || request.headers.get('dnt') === '1') return respond(204)

  // A public app key scopes collection to this integration. It is not a
  // visitor ID or a secret; aggregate counts are approximate, not fraud-proof.
  const key = request.headers.get('apikey')
  let publishableKey: string | undefined
  let serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  try {
    publishableKey = JSON.parse(Deno.env.get('SUPABASE_PUBLISHABLE_KEYS') || '{}').default
    serviceKey = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') || '{}').default || serviceKey
  } catch {
    return respond(503)
  }
  if (!key || key.length > 2048) return respond(401)
  if (key !== publishableKey && key !== novaPublishableKey) {
    const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(key))
    const digest = [...new Uint8Array(bytes)].map((byte) => byte.toString(16).padStart(2, '0')).join('')
    if (digest !== legacyPublicKeyDigest) return respond(401)
  }
  const url = Deno.env.get('SUPABASE_URL')
  if (!url || !serviceKey) return respond(503)

  const reader = request.body?.getReader()
  if (!reader) return respond(400)
  let bytes = 0
  let area = ''
  try {
    for (;;) {
      const { value, done } = await reader.read()
      if (done) break
      bytes += value.byteLength
      if (bytes > 12) {
        await reader.cancel()
        return respond(413)
      }
      area += new TextDecoder().decode(value)
    }
  } catch {
    return respond(400)
  }
  if (!areas.has(area)) return respond(400)
  // Only the bucket is forwarded. No visitor identifiers or page URLs.
  try {
    const headers: Record<string, string> = { apikey: serviceKey, 'Content-Type': 'application/json' }
    if (!serviceKey.startsWith('sb_secret_')) headers.Authorization = `Bearer ${serviceKey}`
    const response = await fetch(`${url}/rest/v1/rpc/increment_nova_pageview`, {
      method: 'POST', headers, body: JSON.stringify({ view_area: area }),
      signal: AbortSignal.timeout(3500),
    })
    return respond(response.ok ? 204 : 502)
  } catch {
    return respond(502)
  }
})
