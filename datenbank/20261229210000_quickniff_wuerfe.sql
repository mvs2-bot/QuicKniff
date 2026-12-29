-- QuicKniff: digitale Würfel in der gemeinsamen Partie (Projekt „ohne-login“)
--
-- 1. quickniff_players.roll: laufender Zug, z. B. '51234/a6234': je Wurf fünf Zeichen, liegen gelassene Würfel als Buchstabe (a = 1 … f = 6).
-- 2. quickniff_players.turns: fertige Züge für die Statistik, z. B. 'kniff:51234/a6234'.
-- 3. Neue Funktion quickniff_roll: Der Server würfelt (Zufall aus dem Betriebssystem), kein Gerät kann das Ergebnis beeinflussen.
--    p_n = der wievielte Wurf es sein soll: ein zweiter Versuch nach Netzausfall würfelt nicht noch einmal.
-- 4. quickniff_set schließt den Zug ab, wenn ein Feld dazukommt, und öffnet den letzten wieder, wenn es zurückgenommen wird.
-- 5. quickniff_json liefert beides mit; bei der Revanche fängt alles leer an.
-- Laufende Partien und Einträge bleiben unverändert. Tabellen bleiben für alle gesperrt.
begin;

alter table public.quickniff_players add column if not exists roll text not null default '';
alter table public.quickniff_players add column if not exists turns text[] not null default '{}';

-- Ein Würfel: 252 ist das größte Vielfache von 6 unter 256, größere Werte werden verworfen, damit jede Zahl exakt gleich wahrscheinlich ist
create or replace function public.quickniff_die() returns int
language plpgsql volatile set search_path to '' as $$
declare b int;
begin
    loop
        b := get_byte(uuid_send(gen_random_uuid()), 0);
        exit when b < 252;
    end loop;
    return b % 6 + 1;
end $$;

-- Stand der Partie für die Mitspieler; nie Schlüssel oder Hashes
create or replace function public.quickniff_json(p_game uuid) returns jsonb
language sql stable set search_path to '' as $$
    select jsonb_build_object('id', g.id, 'code', g.code, 'channel', g.channel, 'status', g.status, 'host', g.host,
        'start', g.start, 'round', g.round, 'rev', g.rev, 'started', g.started_at, 'last', g.last, 'dice', g.dice,
        'players', (select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'scores', p.scores, 'extra', p.extra, 'color', p.color,
                                                        'roll', p.roll, 'turns', p.turns,
                                                        'away', p.away, 'guest', p.secret is null) order by p.seat, p.id)
                      from public.quickniff_players p where p.game_id = g.id))
      from public.quickniff_games g where g.id = p_game;
$$;

-- Würfeln: eigene Spalte, beim Eröffner auch Mitspieler ohne Gerät. p_hold = '01001' lässt den zweiten und fünften Würfel liegen.
create or replace function public.quickniff_roll(p_game uuid, p_key text, p_player uuid, p_round int, p_n int, p_hold text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare
    g public.quickniff_games;
    me public.quickniff_players;
    p public.quickniff_players;
    n int;
    old text;
    new text := '';
begin
    if p_n is null or p_n not between 1 and 3 or p_hold is null or p_hold !~ '^[01]{5}$' then
        return jsonb_build_object('error', 'wurf');
    end if;
    select * into g from public.quickniff_games where id = p_game for update;
    me := public.quickniff_me(p_game, p_key);
    if me.id is null then return jsonb_build_object('error', 'weg'); end if;
    select * into p from public.quickniff_players x
     where x.id = p_player and x.game_id = p_game and (x.id = me.id or (x.secret is null and me.id = g.host));
    if not found then return jsonb_build_object('error', 'spalte'); end if;
    n := (length(p.roll) + 1) / 6;
    if g.status <> 'running' or g.round <> p_round or g.dice <> 'app' or p.away or p_n <> n + 1
       or (n > 0 and p_hold = '11111') or (select count(*) from jsonb_object_keys(p.scores)) >= 13 then
        return public.quickniff_json(p_game);
    end if;
    old := translate(right(p.roll, 5), 'abcdef', '123456');
    for i in 1..5 loop
        new := new || case when n > 0 and substr(p_hold, i, 1) = '1' then translate(substr(old, i, 1), '123456', 'abcdef')
                           else public.quickniff_die()::text end;
    end loop;
    update public.quickniff_players set roll = concat_ws('/', nullif(p.roll, ''), new) where id = p.id;
    return public.quickniff_ping(p_game);
end $$;

-- Eigene Spalte speichern (immer die ganze, damit ein zweiter Versuch nach Netzausfall nichts doppelt).
-- p_round verhindert, dass ein verspäteter Eintrag in der nächsten Partie landet.
create or replace function public.quickniff_set(p_game uuid, p_key text, p_player uuid, p_round int, p_scores jsonb, p_extra int)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare
    g public.quickniff_games;
    me public.quickniff_players;
    p public.quickniff_players;
    k text;
    i int;
begin
    select * into g from public.quickniff_games where id = p_game for update;
    me := public.quickniff_me(p_game, p_key);
    if me.id is null then return jsonb_build_object('error', 'weg'); end if;
    if g.status <> 'running' or g.round <> p_round then return public.quickniff_json(p_game); end if;
    if not public.quickniff_valid(p_scores) or p_extra is null or p_extra not between 0 and 9 then
        return jsonb_build_object('error', 'punkte');
    end if;
    select * into p from public.quickniff_players x
     where x.id = p_player and x.game_id = p_game and (x.id = me.id or (x.secret is null and me.id = g.host));
    if not found then return jsonb_build_object('error', 'spalte'); end if;
    -- Feld zurückgenommen: Zug aus der Statistik nehmen; war es der letzte, liegen seine Würfel wieder da
    for k in select jsonb_object_keys(p.scores) except select jsonb_object_keys(p_scores) loop
        select max(x.n) into i from unnest(p.turns) with ordinality x(t, n) where split_part(x.t, ':', 1) = k;
        if i is null then continue; end if;
        if i = cardinality(p.turns) and p.roll = '' then p.roll := split_part(p.turns[i], ':', 2); end if;
        p.turns := p.turns[1:i - 1] || p.turns[i + 1:];
    end loop;
    -- Feld dazugekommen: Zug abschließen
    for k in select jsonb_object_keys(p_scores) except select jsonb_object_keys(p.scores) loop
        if p.roll <> '' then p.turns := p.turns || (k || ':' || p.roll); p.roll := ''; end if;
    end loop;
    update public.quickniff_players set scores = p_scores, extra = p_extra, roll = p.roll, turns = p.turns where id = p.id;
    return public.quickniff_ping(p_game);
end $$;

-- Nur der Eröffner: add (Mitspieler ohne Gerät), remove, order, start, again (Revanche), dice (echte Würfel oder App)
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
        if p_data->>'dice' in ('echt', 'app') then
            update public.quickniff_games set dice = p_data->>'dice' where id = p_game;
        end if;
        if p_action = 'start' and g.status = 'open' then
            if n < 2 then return jsonb_build_object('error', 'allein'); end if;
            update public.quickniff_games set status = 'running', started_at = now() where id = p_game;
        elsif p_action = 'again' and g.status = 'running' then
            update public.quickniff_games set round = round + 1, started_at = now(),
                   last = public.quickniff_json(p_game) - 'last' - 'code' - 'channel' where id = p_game;
            delete from public.quickniff_players where game_id = p_game and away;
            update public.quickniff_players set scores = '{}'::jsonb, extra = 0, roll = '', turns = '{}' where game_id = p_game;
        end if;
    elsif p_action = 'dice' and p_data->>'dice' in ('echt', 'app') then
        update public.quickniff_games set dice = p_data->>'dice' where id = p_game;
    else
        return jsonb_build_object('error', 'aktion');
    end if;
    return public.quickniff_ping(p_game);
end $$;

revoke execute on function public.quickniff_die() from public, anon, authenticated;
revoke execute on function public.quickniff_roll(uuid, text, uuid, int, int, text) from public;
grant execute on function public.quickniff_roll(uuid, text, uuid, int, int, text) to anon, authenticated;

commit;
