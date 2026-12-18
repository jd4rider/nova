(() => {
  if (window.top !== window || location.origin !== 'https://jd4rider.github.io') return
  const path = location.pathname
  if (!path.startsWith('/nova/')) return
  if (navigator.globalPrivacyControl === true || navigator.doNotTrack === '1' || window.doNotTrack === '1') return

  const pathPart = path.slice('/nova/'.length).split('/')[0]
  const docs = new Set(['docs', 'getting-started', 'language', 'stdlib', 'libraries', 'toolchain',
    'studio', 'apps', 'internals', 'contributing', 'cookbook', 'website', 'status'])
  const area = pathPart === 'blog' ? 'devlog' : docs.has(pathPart) && path !== '/nova/language/' && path !== '/nova/studio/' ? 'docs' : 'site'
  let counted = false
  const count = () => {
    if (counted || document.visibilityState !== 'visible') return
    counted = true
    void fetch('https://raqdwwjznhlpqhianqpe.supabase.co/functions/v1/record-nova-pageview', {
      method: 'POST',
      headers: { apikey: 'sb_publishable_OrWBzfSY64xRgLh50dsBmg_3UMSxnaa', 'Content-Type': 'text/plain' },
      body: area,
      keepalive: true,
      credentials: 'omit',
      referrerPolicy: 'no-referrer',
    }).catch(() => { /* Do not interrupt the documentation if analytics is unavailable. */ })
  }
  document.addEventListener('visibilitychange', count)
  count()
})()
