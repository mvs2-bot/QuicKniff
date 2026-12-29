-- Grundschutz für das ganze Supabase-Projekt „ohne-login“ (wie in „core“)
--
-- 1. Neue Tabellen, Zähler und Funktionen sind von außen zu, bis eine Migration sie ausdrücklich freigibt.
--    (Vorgabe von Supabase ist: alles offen.)
-- 2. Jede neue Tabelle bekommt automatisch Row Level Security. Klappt das nicht, wird sie gar nicht erst angelegt.
--
-- An den vorhandenen QuicKniff-Tabellen und -Funktionen ändert sich nichts.
begin;

alter default privileges for role postgres in schema public revoke all on tables    from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public revoke execute on functions from anon, authenticated;
alter default privileges for role postgres revoke execute on functions from public;

create or replace function public.rls_auto_enable() returns event_trigger
language plpgsql security definer set search_path to 'pg_catalog' as $$
declare c record;
begin
    for c in select * from pg_event_trigger_ddl_commands()
              where object_type in ('table', 'partitioned table') and schema_name = 'public' loop
        execute format('alter table %s enable row level security', c.objid::regclass);
    end loop;
end $$;
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;

drop event trigger if exists ensure_rls;
create event trigger ensure_rls on ddl_command_end
    when tag in ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO') execute function public.rls_auto_enable();

commit;
