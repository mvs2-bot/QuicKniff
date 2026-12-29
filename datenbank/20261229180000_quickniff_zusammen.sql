-- QuicKniff: zusammen spielen auf mehreren Geräten, ohne Konto (QR-Code oder Code)
-- Gehört ins Supabase-Projekt „ohne-login“ (Apps ohne Konto), nicht nach „core“: dort liegen die privaten Daten der Apps mit Login.
--
-- 1. Tabellen quickniff_games (Partie), quickniff_players (Spalten) und quickniff_tries (Bremse gegen Ausprobieren).
--    Niemand darf sie direkt lesen oder schreiben, auch angemeldete Konten nicht: RLS an, keine Policy, keine Rechte.
-- 2. Zugriff nur über sieben Funktionen: eröffnen, beitreten, laden, eintragen, leiten, verlassen, umbenennen.
--    Jedes Gerät bekommt beim Eröffnen oder Beitreten einen geheimen Schlüssel (hier liegt nur der Hash).
--    Er gilt nur für die eigene Spalte, dazu beim Eröffner für Mitspieler ohne Gerät.
-- 3. Nach jeder Änderung geht „neuer Stand“ (nur eine Zahl) an einen nicht erratbaren Realtime-Kanal,
--    die Geräte laden den Stand dann selbst über quickniff_state.
-- 4. Aufräumen alle 10 Minuten: nicht gestartete Partien nach 2 Stunden, laufende nach 24 Stunden ohne Änderung.
--
-- Fehler kommen als { "error": … } zurück statt als Ausnahme, damit Fehlversuche gezählt bleiben.
begin;

do $$ begin
    if exists (select 1 from pg_catalog.pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron with schema pg_catalog;
    end if;
end $$;

create table if not exists public.quickniff_games (
    id          uuid primary key default gen_random_uuid(),
    code        text not null unique,
    channel     uuid not null default gen_random_uuid(),
    status      text not null default 'open' check (status in ('open', 'running')),
    host        uuid,
    start       uuid,
    round       int not null default 1,
    rev         int not null default 1,
    started_at  timestamptz,
    last        jsonb,                       -- vorige Partie (für die Bestenliste der Mitspieler nach einer Revanche)
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);
create table if not exists public.quickniff_players (
    id          uuid primary key default gen_random_uuid(),
    game_id     uuid not null references public.quickniff_games(id) on delete cascade,
    name        text not null check (char_length(name) between 1 and 24),
    secret      bytea,                       -- SHA-256 des Geräteschlüssels, null = Mitspieler ohne Gerät
    seat        int not null,
    scores      jsonb not null default '{}'::jsonb,
    extra       int not null default 0 check (extra between 0 and 9),
    away        boolean not null default false
);
create index if not exists quickniff_players_game on public.quickniff_players (game_id, seat);
create table if not exists public.quickniff_tries (
    kind        text not null,
    ip          bytea not null,              -- Hash der Internetadresse, nach einer Stunde gelöscht
    at          timestamptz not null default now()
);
create index if not exists quickniff_tries_ip on public.quickniff_tries (ip, kind, at);

alter table public.quickniff_games   enable row level security;
alter table public.quickniff_players enable row level security;
alter table public.quickniff_tries   enable row level security;
revoke all on public.quickniff_games, public.quickniff_players, public.quickniff_tries from public, anon, authenticated;

/* ---------- interne Helfer (von außen nicht aufrufbar) ---------- */
create or replace function public.quickniff_ip() returns bytea
language sql stable set search_path to '' as $$
    select sha256(convert_to(coalesce(h->>'cf-connecting-ip', split_part(h->>'x-forwarded-for', ',', 1), '') || 'quickniff', 'UTF8'))
      from (select nullif(current_setting('request.headers', true), '')::jsonb as h) x;
$$;

create or replace function public.quickniff_hash(p_key text) returns bytea
language sql immutable set search_path to '' as $$ select sha256(convert_to(p_key, 'UTF8')); $$;

-- Name säubern; gibt es ihn in der Partie schon, kommt eine Zahl dahinter
create or replace function public.quickniff_name(p_game uuid, p_name text, p_self uuid default null) returns text
language plpgsql stable set search_path to '' as $$
declare
    base text := btrim(left(btrim(regexp_replace(coalesce(p_name, ''), '[[:cntrl:][:space:]]+', ' ', 'g')), 24));
    v text;
    i int := 1;
begin
    if base = '' then base := 'Spieler'; end if;
    v := base;
    while exists (select 1 from public.quickniff_players p
                   where p.game_id = p_game and p.id is distinct from p_self and lower(p.name) = lower(v)) loop
        i := i + 1;
        v := btrim(left(base, 22)) || ' ' || i;
    end loop;
    return v;
end $$;

-- Erlaubte Punkte je Feld, wie validScore() in der App
create or replace function public.quickniff_valid(p_scores jsonb) returns boolean
language plpgsql immutable set search_path to '' as $$
declare
    k text;
    v jsonb;
    n int;
    face int;
begin
    if p_scores is null or jsonb_typeof(p_scores) <> 'object' then return false; end if;
    for k, v in select * from jsonb_each(p_scores) loop
        if jsonb_typeof(v) <> 'number' or v::text !~ '^[0-9]{1,2}$' then return false; end if;
        n := v::text::int;
        face := array_position(array['ones', 'twos', 'threes', 'fours', 'fives', 'sixes'], k);
        if face is not null then
            if n % face <> 0 or n > 5 * face then return false; end if;
        elsif k in ('threeKind', 'fourKind', 'chance') then
            if n <> 0 and n not between 5 and 30 then return false; end if;
        elsif k = 'fullHouse' then     if n not in (0, 25) then return false; end if;
        elsif k = 'smallStraight' then if n not in (0, 30) then return false; end if;
        elsif k = 'largeStraight' then if n not in (0, 40) then return false; end if;
        elsif k = 'kniff' then         if n not in (0, 50) then return false; end if;
        else return false;
        end if;
    end loop;
    return true;
end $$;

-- Stand der Partie für die Mitspieler; nie Schlüssel oder Hashes
create or replace function public.quickniff_json(p_game uuid) returns jsonb
language sql stable set search_path to '' as $$
    select jsonb_build_object('id', g.id, 'code', g.code, 'channel', g.channel, 'status', g.status, 'host', g.host,
        'start', g.start, 'round', g.round, 'rev', g.rev, 'started', g.started_at, 'last', g.last,
        'players', (select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'scores', p.scores, 'extra', p.extra,
                                                        'away', p.away, 'guest', p.secret is null) order by p.seat, p.id)
                      from public.quickniff_players p where p.game_id = g.id))
      from public.quickniff_games g where g.id = p_game;
$$;

-- Änderung zählen und alle Geräte anstoßen. Fällt Realtime aus, fragen die Geräte von selbst nach.
create or replace function public.quickniff_ping(p_game uuid) returns jsonb
language plpgsql set search_path to '' as $$
declare g public.quickniff_games;
begin
    update public.quickniff_games set rev = rev + 1, updated_at = now() where id = p_game returning * into g;
    begin
        perform realtime.send(jsonb_build_object('rev', g.rev), 'neu', 'quickniff:' || g.channel, false);
    exception when others then null;
    end;
    return public.quickniff_json(p_game);
end $$;

-- Wer fragt? Leer, wenn Schlüssel, Partie oder Platz nicht (mehr) gelten
create or replace function public.quickniff_me(p_game uuid, p_key text) returns public.quickniff_players
language sql stable set search_path to '' as $$
    select p from public.quickniff_players p
     where p.game_id = p_game and p.secret = public.quickniff_hash(p_key) and not p.away;
$$;

create or replace function public.quickniff_cleanup() returns void
language sql security definer set search_path to '' as $$
    delete from public.quickniff_games
     where updated_at < now() - case when status = 'open' then interval '2 hours' else interval '24 hours' end;
    delete from public.quickniff_tries where at < now() - interval '1 hour';
$$;

/* ---------- von der App aufrufbar ---------- */
create or replace function public.quickniff_create(p_name text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
    v_ip bytea := public.quickniff_ip();
    abc constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
    k text := gen_random_uuid()::text || gen_random_uuid()::text;
    c text;
    b bytea;
    g uuid;
    me uuid;
begin
    perform public.quickniff_cleanup();
    if (select count(*) from public.quickniff_tries t where t.ip = v_ip and t.kind = 'create') >= 20
       or (select count(*) from public.quickniff_games) >= 300 then
        return jsonb_build_object('error', 'zuviel');
    end if;
    insert into public.quickniff_tries (kind, ip) values ('create', v_ip);
    loop
        b := decode(replace(gen_random_uuid()::text, '-', ''), 'hex');
        select string_agg(substr(abc, get_byte(b, i) % 31 + 1, 1), '') into c from generate_series(0, 4) i;
        insert into public.quickniff_games (code) values (c) on conflict (code) do nothing returning id into g;
        exit when g is not null;
    end loop;
    insert into public.quickniff_players (game_id, name, secret, seat)
    values (g, public.quickniff_name(g, p_name), public.quickniff_hash(k), 1) returning id into me;
    update public.quickniff_games set host = me where id = g;
    return public.quickniff_json(g) || jsonb_build_object('me', me, 'key', k);
end $$;

-- Beitreten geht, solange in dieser Partie noch nichts eingetragen ist (auch gleich nach einer Revanche)
create or replace function public.quickniff_join(p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
    v_ip bytea := public.quickniff_ip();
    k text := gen_random_uuid()::text || gen_random_uuid()::text;
    g uuid;
    me uuid;
begin
    if (select count(*) from public.quickniff_tries t
         where t.ip = v_ip and t.kind = 'join' and t.at > now() - interval '10 minutes') >= 20 then
        return jsonb_build_object('error', 'zuviel');
    end if;
    select id into g from public.quickniff_games
     where code = upper(regexp_replace(coalesce(p_code, ''), '[^0-9A-Za-z]', '', 'g')) for update;
    if g is null then
        insert into public.quickniff_tries (kind, ip) values ('join', v_ip);
        return jsonb_build_object('error', 'code');
    end if;
    if exists (select 1 from public.quickniff_players where game_id = g and scores <> '{}'::jsonb) then
        return jsonb_build_object('error', 'laeuft');
    end if;
    if (select count(*) from public.quickniff_players where game_id = g) >= 6 then
        return jsonb_build_object('error', 'voll');
    end if;
    insert into public.quickniff_players (game_id, name, secret, seat)
    values (g, public.quickniff_name(g, p_name), public.quickniff_hash(k),
            (select max(seat) + 1 from public.quickniff_players where game_id = g)) returning id into me;
    return public.quickniff_ping(g) || jsonb_build_object('me', me, 'key', k);
end $$;

-- Stand laden; ist nichts neu, kommt nur { "rev": … } zurück
create or replace function public.quickniff_state(p_game uuid, p_key text, p_rev int default 0) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare r int;
begin
    if (public.quickniff_me(p_game, p_key)).id is null then return jsonb_build_object('error', 'weg'); end if;
    select rev into r from public.quickniff_games where id = p_game;
    if r = p_rev then return jsonb_build_object('rev', r); end if;
    return public.quickniff_json(p_game);
end $$;

-- Eigene Spalte speichern (immer die ganze, damit ein zweiter Versuch nach Netzausfall nichts doppelt).
-- p_round verhindert, dass ein verspäteter Eintrag in der nächsten Partie landet.
create or replace function public.quickniff_set(p_game uuid, p_key text, p_player uuid, p_round int, p_scores jsonb, p_extra int)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare
    g public.quickniff_games;
    me public.quickniff_players;
begin
    select * into g from public.quickniff_games where id = p_game for update;
    me := public.quickniff_me(p_game, p_key);
    if me.id is null then return jsonb_build_object('error', 'weg'); end if;
    if g.status <> 'running' or g.round <> p_round then return public.quickniff_json(p_game); end if;
    if not public.quickniff_valid(p_scores) or p_extra is null or p_extra not between 0 and 9 then
        return jsonb_build_object('error', 'punkte');
    end if;
    update public.quickniff_players p set scores = p_scores, extra = p_extra
     where p.id = p_player and p.game_id = p_game and (p.id = me.id or (p.secret is null and me.id = g.host));
    if not found then return jsonb_build_object('error', 'spalte'); end if;
    return public.quickniff_ping(p_game);
end $$;

-- Nur der Eröffner: add (Mitspieler ohne Gerät), remove, order, start, again (Revanche)
create or replace function public.quickniff_host(p_game uuid, p_key text, p_action text, p_data jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare
    g public.quickniff_games;
    me public.quickniff_players;
    n int;
begin
    select * into g from public.quickniff_games where id = p_game for update;
    me := public.quickniff_me(p_game, p_key);
    if me.id is null then return jsonb_build_object('error', 'weg'); end if;
    if me.id is distinct from g.host then return jsonb_build_object('error', 'leitung'); end if;
    select count(*) into n from public.quickniff_players where game_id = p_game;

    if p_action = 'add' then
        if n >= 6 then return jsonb_build_object('error', 'voll'); end if;
        if exists (select 1 from public.quickniff_players where game_id = p_game and scores <> '{}'::jsonb) then
            return jsonb_build_object('error', 'laeuft');
        end if;
        insert into public.quickniff_players (game_id, name, seat)
        values (p_game, public.quickniff_name(p_game, p_data->>'name'),
                (select max(seat) + 1 from public.quickniff_players where game_id = p_game));
    elsif p_action = 'remove' then
        if p_data->>'id' = me.id::text then return jsonb_build_object('error', 'spalte'); end if;
        if g.status = 'open' then
            delete from public.quickniff_players where game_id = p_game and id::text = p_data->>'id';
        else
            update public.quickniff_players set away = true where game_id = p_game and id::text = p_data->>'id';
        end if;
    elsif p_action in ('order', 'start', 'again') then
        if jsonb_typeof(p_data->'ids') = 'array' then
            update public.quickniff_players p set seat = x.i
              from jsonb_array_elements_text(p_data->'ids') with ordinality x(id, i)
             where p.game_id = p_game and p.id::text = x.id;
        end if;
        if p_data ? 'start' then
            update public.quickniff_games set start =
                (select id from public.quickniff_players where game_id = p_game and id::text = p_data->>'start') where id = p_game;
        end if;
        if p_action = 'start' and g.status = 'open' then
            if n < 2 then return jsonb_build_object('error', 'allein'); end if;
            update public.quickniff_games set status = 'running', started_at = now() where id = p_game;
        elsif p_action = 'again' and g.status = 'running' then
            update public.quickniff_games set round = round + 1, started_at = now(),
                   last = public.quickniff_json(p_game) - 'last' - 'code' - 'channel' where id = p_game;
            delete from public.quickniff_players where game_id = p_game and away;
            update public.quickniff_players set scores = '{}'::jsonb, extra = 0 where game_id = p_game;
        end if;
    else
        return jsonb_build_object('error', 'aktion');
    end if;
    return public.quickniff_ping(p_game);
end $$;

create or replace function public.quickniff_rename(p_game uuid, p_key text, p_player uuid, p_name text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
    g public.quickniff_games;
    me public.quickniff_players;
begin
    select * into g from public.quickniff_games where id = p_game for update;
    me := public.quickniff_me(p_game, p_key);
    if me.id is null then return jsonb_build_object('error', 'weg'); end if;
    update public.quickniff_players p set name = public.quickniff_name(p_game, p_name, p_player)
     where p.id = p_player and p.game_id = p_game and (p.id = me.id or (p.secret is null and me.id = g.host));
    if not found then return jsonb_build_object('error', 'spalte'); end if;
    return public.quickniff_ping(p_game);
end $$;

-- Verlassen: vor dem Start verschwindet der Platz, danach bleibt die Spalte stehen.
-- Geht der Eröffner, übernimmt der Nächste mit eigenem Gerät; ist keiner mehr da, wird die Partie gelöscht.
create or replace function public.quickniff_leave(p_game uuid, p_key text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
    g public.quickniff_games;
    me public.quickniff_players;
    nxt uuid;
begin
    select * into g from public.quickniff_games where id = p_game for update;
    me := public.quickniff_me(p_game, p_key);
    if me.id is null then return jsonb_build_object('ok', true); end if;
    if g.status = 'open' then delete from public.quickniff_players where id = me.id;
    else update public.quickniff_players set away = true where id = me.id; end if;
    select id into nxt from public.quickniff_players
     where game_id = p_game and secret is not null and not away order by (id = g.host) desc, seat limit 1;
    if nxt is null then delete from public.quickniff_games where id = p_game; return jsonb_build_object('ok', true); end if;
    update public.quickniff_games set host = nxt where id = p_game;
    perform public.quickniff_ping(p_game);
    return jsonb_build_object('ok', true);
end $$;

/* ---------- Rechte: Helfer für niemanden, die sieben Funktionen auch ohne Anmeldung ---------- */
revoke execute on function public.quickniff_ip(), public.quickniff_hash(text), public.quickniff_name(uuid, text, uuid),
    public.quickniff_valid(jsonb), public.quickniff_json(uuid), public.quickniff_ping(uuid), public.quickniff_me(uuid, text),
    public.quickniff_cleanup() from public, anon, authenticated;
revoke execute on function public.quickniff_create(text), public.quickniff_join(text, text), public.quickniff_state(uuid, text, int),
    public.quickniff_set(uuid, text, uuid, int, jsonb, int), public.quickniff_host(uuid, text, text, jsonb),
    public.quickniff_rename(uuid, text, uuid, text), public.quickniff_leave(uuid, text) from public;
grant execute on function public.quickniff_create(text), public.quickniff_join(text, text), public.quickniff_state(uuid, text, int),
    public.quickniff_set(uuid, text, uuid, int, jsonb, int), public.quickniff_host(uuid, text, text, jsonb),
    public.quickniff_rename(uuid, text, uuid, text), public.quickniff_leave(uuid, text) to anon, authenticated;

-- Abschalten: select cron.unschedule('quickniff-cleanup');
select cron.schedule('quickniff-cleanup', '*/10 * * * *', 'select public.quickniff_cleanup()');

commit;
