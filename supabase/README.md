# Nova website pageviews

The public Astro site sends one of three buckets (`site`, `docs`, or `devlog`) once
per visible page load. It ignores other GitHub Pages projects, iframe loads, Do
Not Track and Global Privacy Control. No full URL, cookie, visitor ID or referrer
is sent by the collector. These are approximate pageviews, not unique visitors.

Use only the separate **nova-website** Supabase project. The migration denies
browser-role access to the daily count table and its increment RPC. The public
Edge Function accepts Nova's public app key and writes via its server-side key.
Keep the Edge Function and migration ready before merging the site integration.
No traffic from Nova Studio or the compiler is collected.

For reporting, read daily aggregates through the project's authorized database
connection. Do not expose the count table publicly. For organic impressions and
clicks, verify the URL-prefix property `https://jd4rider.github.io/nova/` in
Google Search Console and submit its `sitemap-index.xml`. Those are Google
Search metrics, not total website views.
