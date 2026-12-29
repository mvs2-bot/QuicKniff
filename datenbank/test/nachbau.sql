-- Kleiner Nachbau der Supabase-Umgebung für den lokalen Test (Rollen, pg_cron, Realtime). Nie gegen Supabase ausführen.
create role anon nologin;
create role authenticated nologin;
grant usage on schema public to anon, authenticated;
-- wie bei Supabase: neue Tabellen und Funktionen wären ohne eigene Rechte-Zeilen von außen erreichbar
alter default privileges in schema public grant all on tables to anon, authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;

create schema cron;
create table cron.job (jobid bigserial primary key, jobname text unique, schedule text, command text);
create function cron.schedule(job_name text, schedule text, command text) returns bigint language sql as $$
    insert into cron.job (jobname, schedule, command) values (job_name, schedule, command)
    on conflict (jobname) do update set schedule = excluded.schedule, command = excluded.command returning jobid;
$$;

create schema realtime;
create table realtime.messages (id bigserial primary key, payload jsonb, event text, topic text, private boolean);
create function realtime.send(payload jsonb, event text, topic text, private boolean default true) returns void language sql as $$
    insert into realtime.messages (payload, event, topic, private) values (payload, event, topic, private);
$$;
