-- CardioReg 2.0 — operations helpers
-- ping(): tiny public call used by the daily keep-alive so the free Supabase project never pauses. Returns only the time.
create or replace function public.ping() returns timestamptz language sql stable security definer set search_path = public as $$ select now() $$;
revoke all on function public.ping() from public;
grant execute on function public.ping() to anon, authenticated;

-- registry_stats(): counts shown on the app's home screen (no patient details).
create or replace function public.registry_stats() returns jsonb language sql stable security definer set search_path = public as $$
  select case when public.my_role() is null then null else jsonb_build_object(
    'patients', (select count(*) from patients where deleted_at is null),
    'operations', (select count(*) from operations where deleted_at is null),
    'unverified', (select count(*) from operations where deleted_at is null and cardinality(ai_unverified) > 0),
    'last_change', (select max(changed_at) from audit_log)) end $$;
grant execute on function public.registry_stats() to authenticated;
