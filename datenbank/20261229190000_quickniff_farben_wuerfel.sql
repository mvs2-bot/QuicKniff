-- QuicKniff: Spielerfarben und Art der Würfel in der gemeinsamen Partie (Projekt „ohne-login“)
--
-- 1. quickniff_games.dice: 'echt' (Würfel auf dem Tisch) oder 'app' (Würfel in QuicKniff). Der Eröffner legt es fest.
-- 2. quickniff_players.color: Farbe der Spalte, freiwillig (null = keine), nur aus der festen Liste der App.
-- 3. quickniff_json liefert beides mit, quickniff_host kennt zusätzlich die Aktion „dice“.
-- 4. Neue Funktion quickniff_color: nur die eigene Spalte, beim Eröffner auch Mitspieler ohne Gerät.
-- Laufende Partien und Einträge bleiben unverändert. Tabellen bleiben für alle gesperrt.
begin;

alter table public.quickniff_games add column if not exists dice text not null default 'echt';
alter table public.quickniff_games drop constraint if exists quickniff_games_dice;
alter table public.quickniff_games add constraint quickniff_games_dice check (dice in ('echt', 'app'));
alter table public.quickniff_players add column if not exists color text;
alter table public.quickniff_players drop constraint if exists quickniff_players_color;
alter table public.quickniff_players add constraint quickniff_players_color
    check (color in ('rot', 'orange', 'gold', 'gruen', 'petrol', 'blau', 'violett', 'pink', 'graphit'));

-- Stand der Partie für die Mitspieler; nie Schlüssel oder Hashes
create or replace function public.quickniff_json(p_game uuid) returns jsonb
language sql stable set search_path to '' as $$
    select jsonb_build_object('id', g.id, 'code', g.code, 'channel', g.channel, 'status', g.status, 'host', g.host,
        'start', g.start, 'round', g.round, 'rev', g.rev, 'started', g.started_at, 'last', g.last, 'dice', g.dice,
        'players', (select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'scores', p.scores, 'extra', p.extra, 'color', p.color,
                                                        'away', p.away, 'guest', p.secret is null) order by p.seat, p.id)
                      from public.quickniff_players p where p.game_id = g.id))
      from public.quickniff_games g where g.id = p_game;
$$;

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
            update public.quickniff_players set scores = '{}'::jsonb, extra = 0 where game_id = p_game;
        end if;
    elsif p_action = 'dice' and p_data->>'dice' in ('echt', 'app') then
        update public.quickniff_games set dice = p_data->>'dice' where id = p_game;
    else
        return jsonb_build_object('error', 'aktion');
    end if;
    return public.quickniff_ping(p_game);
end $$;

-- Farbe der eigenen Spalte (beim Eröffner auch für Mitspieler ohne Gerät); leer = keine Farbe
create or replace function public.quickniff_color(p_game uuid, p_key text, p_player uuid, p_color text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
    g public.quickniff_games;
    me public.quickniff_players;
begin
    if p_color is not null and p_color not in ('rot', 'orange', 'gold', 'gruen', 'petrol', 'blau', 'violett', 'pink', 'graphit') then
        return jsonb_build_object('error', 'farbe');
    end if;
    select * into g from public.quickniff_games where id = p_game for update;
    me := public.quickniff_me(p_game, p_key);
    if me.id is null then return jsonb_build_object('error', 'weg'); end if;
    update public.quickniff_players p set color = p_color
     where p.id = p_player and p.game_id = p_game and (p.id = me.id or (p.secret is null and me.id = g.host));
    if not found then return jsonb_build_object('error', 'spalte'); end if;
    return public.quickniff_ping(p_game);
end $$;
revoke execute on function public.quickniff_color(uuid, text, uuid, text) from public;
grant execute on function public.quickniff_color(uuid, text, uuid, text) to anon, authenticated;

commit;
