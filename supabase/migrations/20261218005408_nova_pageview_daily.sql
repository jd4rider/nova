create table public.nova_pageview_daily (
  day date not null,
  area text not null check (area in ('site', 'docs', 'devlog')),
  views bigint not null check (views > 0),
  primary key (day, area)
);

alter table public.nova_pageview_daily enable row level security;
revoke all on public.nova_pageview_daily from public, anon, authenticated;
grant select, insert, update on public.nova_pageview_daily to service_role;

create function public.increment_nova_pageview(view_area text)
returns void language sql security invoker set search_path = ''
as $$
  insert into public.nova_pageview_daily (day, area, views)
  values ((pg_catalog.now() at time zone 'UTC')::date, view_area, 1)
  on conflict (day, area)
  do update set views = public.nova_pageview_daily.views + 1
  where public.nova_pageview_daily.views < 1000000;
$$;
revoke all on function public.increment_nova_pageview(text) from public, anon, authenticated;
grant execute on function public.increment_nova_pageview(text) to service_role;
