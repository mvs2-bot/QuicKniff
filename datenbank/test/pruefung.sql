-- QuicKniff zusammen spielen: ohne Konto, jeder nur die eigene Spalte
\set ON_ERROR_STOP on

create or replace function pg_temp.login(p_user uuid) returns void language plpgsql as $$
begin
    perform set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), false);
    if p_user is null then execute 'set role anon'; else execute 'set role authenticated'; end if;
end $$;

create or replace function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
    if ok is not true then raise exception 'FEHLGESCHLAGEN: %', what; end if;
    raise notice 'ok: %', what;
end $$;

create temp table t (k text primary key, v jsonb);
grant all on t to anon, authenticated;
create function pg_temp.g(p text) returns jsonb language sql as $$ select v from t where k = p $$;
create function pg_temp.id(p text) returns uuid language sql as $$ select (v->>'id')::uuid from t where k = p $$;
create function pg_temp.me(p text) returns uuid language sql as $$ select (v->>'me')::uuid from t where k = p $$;
create function pg_temp.key(p text) returns text language sql as $$ select v->>'key' from t where k = p $$;
create function pg_temp.denied(q text) returns boolean language plpgsql as $$
begin execute q; return false; exception when insufficient_privilege then return true; end $$;
-- Der Grundschutz sperrt neue Funktionen, auch diese Helfer: für den Test freigeben
do $$ begin execute format('grant execute on all functions in schema %I to public', pg_my_temp_schema()::regnamespace); end $$;

select set_config('request.headers', '{"cf-connecting-ip":"203.0.113.1"}', false);
select pg_temp.login(null);

-- Kein direkter Zugriff, weder ohne noch mit Konto; Helfer nicht aufrufbar
select pg_temp.check(pg_temp.denied('select * from public.quickniff_games'), 'anon liest quickniff_games nicht');
select pg_temp.check(pg_temp.denied('select * from public.quickniff_players'), 'anon liest quickniff_players nicht');
select pg_temp.check(pg_temp.denied('insert into public.quickniff_tries (kind, ip) values (''x'', ''x'')'), 'anon schreibt quickniff_tries nicht');
select pg_temp.check(pg_temp.denied('select public.quickniff_json(gen_random_uuid())'), 'quickniff_json nicht aufrufbar');
select pg_temp.check(pg_temp.denied('select public.quickniff_cleanup()'), 'quickniff_cleanup nicht aufrufbar');
select pg_temp.login('00000000-0000-0000-0000-0000000000aa');
select pg_temp.check(pg_temp.denied('select * from public.quickniff_players'), 'auch ein Konto liest quickniff_players nicht');
select pg_temp.login(null);

-- Eröffnen und beitreten
insert into t values ('s', public.quickniff_create('  Stefan  '));
select pg_temp.check(pg_temp.g('s')->>'code' ~ '^[2-9A-HJKMNP-Z]{5}$', 'Code: fünf eindeutige Zeichen');
select pg_temp.check(pg_temp.g('s')->'players'->0->>'name' = 'Stefan' and length(pg_temp.key('s')) = 72, 'Eröffner mit Schlüssel');
insert into t values ('i', public.quickniff_join(lower(pg_temp.g('s')->>'code'), 'Ines'));
insert into t values ('i2', public.quickniff_join(pg_temp.g('s')->>'code', 'ines'));
select pg_temp.check(pg_temp.g('i2')->'players'->2->>'name' = 'ines 2', 'doppelter Name bekommt eine Zahl');
select pg_temp.check(pg_temp.g('i')::text not like '%secret%' and pg_temp.g('i')::text not like '%' || pg_temp.key('s') || '%', 'Stand ohne fremde Schlüssel');
select pg_temp.check(public.quickniff_join('00000', 'X')->>'error' = 'code', 'falscher Code abgelehnt');

-- Leitung
select pg_temp.check(public.quickniff_host(pg_temp.id('s'), pg_temp.key('i'), 'start')->>'error' = 'leitung', 'nur der Eröffner startet');
select pg_temp.check(public.quickniff_set(pg_temp.id('s'), pg_temp.key('s'), pg_temp.me('s'), 1, '{"ones":3}', 0)->'players'->0->'scores' = '{}', 'vor dem Start wird nichts eingetragen');
insert into t values ('add', public.quickniff_host(pg_temp.id('s'), pg_temp.key('s'), 'add', '{"name":"Opa Heinz"}'));
select pg_temp.check((pg_temp.g('add')->'players'->3->>'guest')::boolean, 'Mitspieler ohne Gerät');
select pg_temp.check(jsonb_array_length(public.quickniff_host(pg_temp.id('s'), pg_temp.key('s'), 'remove', jsonb_build_object('id', pg_temp.me('i2')))->'players') = 3, 'Entfernen vor dem Start');
select pg_temp.check(public.quickniff_state(pg_temp.id('s'), pg_temp.key('i2'))->>'error' = 'weg', 'Entfernter sieht nichts mehr');
insert into t values ('go', public.quickniff_host(pg_temp.id('s'), pg_temp.key('s'), 'start',
    jsonb_build_object('ids', jsonb_build_array(pg_temp.me('i'), pg_temp.me('s')), 'start', pg_temp.me('i'))));
select pg_temp.check(pg_temp.g('go')->>'status' = 'running' and pg_temp.g('go')->>'start' = pg_temp.me('i')::text
    and pg_temp.g('go')->'players'->0->>'name' = 'Ines', 'Start mit Reihenfolge und Startspieler');

-- Eintragen: nur eigene Spalte, nur gültige Punkte, nur in dieser Partie
insert into t values ('set', public.quickniff_set(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('i'), 1, '{"ones":3,"kniff":50,"chance":0}', 1));
select pg_temp.check(pg_temp.g('set')->'players'->0->'scores'->>'kniff' = '50' and pg_temp.g('set')->'players'->0->>'extra' = '1', 'eigene Spalte gespeichert');
select pg_temp.check(public.quickniff_set(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('s'), 1, '{"ones":3}', 0)->>'error' = 'spalte', 'fremde Spalte gesperrt');
select pg_temp.check(public.quickniff_set(pg_temp.id('s'), pg_temp.key('i'), (pg_temp.g('add')->'players'->3->>'id')::uuid, 1, '{"ones":3}', 0)->>'error' = 'spalte', 'ohne Gerät: andere dürfen nicht');
select pg_temp.check(public.quickniff_set(pg_temp.id('s'), pg_temp.key('s'), (pg_temp.g('add')->'players'->3->>'id')::uuid, 1, '{"ones":3}', 0)->>'error' is null, 'ohne Gerät: Eröffner trägt ein');
select pg_temp.check(bool_and(public.quickniff_set(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('i'), 1, x::jsonb, 0)->>'error' = 'punkte'), 'ungültige Punkte abgelehnt')
  from unnest(array['{"ones":7}', '{"twos":3}', '{"kniff":40}', '{"chance":31}', '{"chance":4}', '{"x":1}', '{"ones":"3"}', '{"ones":-1}', '{"ones":1.5}', '[]', 'null', '{"sixes":36}']) x;
select pg_temp.check(public.quickniff_state(pg_temp.id('s'), 'falsch')->>'error' = 'weg' and public.quickniff_state(pg_temp.id('s'), null)->>'error' = 'weg', 'falscher Schlüssel sieht nichts');
select pg_temp.check(public.quickniff_join(pg_temp.g('s')->>'code', 'Spät')->>'error' = 'laeuft', 'nach dem ersten Eintrag kein Beitritt');
insert into t values ('st', public.quickniff_state(pg_temp.id('s'), pg_temp.key('s')));
select pg_temp.check(public.quickniff_state(pg_temp.id('s'), pg_temp.key('s'), (pg_temp.g('st')->>'rev')::int) = jsonb_build_object('rev', pg_temp.g('st')->'rev'), 'nichts Neues: nur die Nummer');
select pg_temp.check(public.quickniff_rename(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('i'), 'Ines K.')->'players'->0->>'name' = 'Ines K.', 'eigenen Namen ändern');
select pg_temp.check(public.quickniff_rename(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('s'), 'Hack')->>'error' = 'spalte', 'fremden Namen nicht');

-- Farben und Würfel
insert into t values ('fa', public.quickniff_color(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('i'), 'blau'));
select pg_temp.check(pg_temp.g('fa')->'players'->0->>'color' = 'blau' and pg_temp.g('fa')->'players'->0->'scores'->>'kniff' = '50', 'eigene Farbe, Einträge bleiben');
select pg_temp.check(public.quickniff_color(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('s'), 'rot')->>'error' = 'spalte', 'fremde Farbe nicht');
select pg_temp.check(public.quickniff_color(pg_temp.id('s'), pg_temp.key('s'), (pg_temp.g('add')->'players'->3->>'id')::uuid, 'gold')->>'error' is null, 'ohne Gerät: Eröffner wählt die Farbe');
select pg_temp.check(public.quickniff_color(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('i'), 'x"><b>')->>'error' = 'farbe', 'unbekannte Farbe abgelehnt');
select pg_temp.check(public.quickniff_color(pg_temp.id('s'), 'falsch', pg_temp.me('i'), 'rot')->>'error' = 'weg', 'Farbe nur mit Schlüssel');
select pg_temp.check(pg_temp.g('fa')->>'dice' = 'echt' and public.quickniff_host(pg_temp.id('s'), pg_temp.key('s'), 'dice', '{"dice":"app"}')->>'dice' = 'app', 'Eröffner stellt auf digitale Würfel um');
select pg_temp.check(public.quickniff_host(pg_temp.id('s'), pg_temp.key('i'), 'dice', '{"dice":"echt"}')->>'error' = 'leitung', 'andere stellen die Würfel nicht um');
select pg_temp.check(public.quickniff_host(pg_temp.id('s'), pg_temp.key('s'), 'dice', '{"dice":"x"}')->>'error' = 'aktion', 'unbekannte Würfel abgelehnt');

-- Realtime: öffentlicher Kanal mit nicht erratbarem Namen, nur die Nummer
reset role;
select pg_temp.check((select bool_and(private = false and event = 'neu' and topic = 'quickniff:' || (pg_temp.g('s')->>'channel')
    and payload = jsonb_build_object('rev', payload->'rev')) and count(*) > 5 from realtime.messages), 'Realtime schickt nur die Nummer');
select pg_temp.login(null);

-- Revanche: neue Runde, alte Partie in last, verspäteter Eintrag verfällt
insert into t values ('re', public.quickniff_host(pg_temp.id('s'), pg_temp.key('s'), 'again', '{}'));
select pg_temp.check((pg_temp.g('re')->>'round')::int = 2 and pg_temp.g('re')->'players'->0->'scores' = '{}'
    and pg_temp.g('re')->'last'->'players'->0->'scores'->>'kniff' = '50', 'Revanche mit voriger Partie');
select pg_temp.check(pg_temp.g('re')->>'dice' = 'app' and pg_temp.g('re')->'players'->0->>'color' = 'blau', 'Farben und Würfel bleiben bei der Revanche');
select pg_temp.check(public.quickniff_set(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('i'), 1, '{"ones":3}', 0)->'players'->0->'scores' = '{}', 'Eintrag der alten Partie verfällt');
insert into t values ('n', public.quickniff_join(pg_temp.g('s')->>'code', 'Anna'));
select pg_temp.check(pg_temp.g('n')->>'error' is null, 'nach der Revanche kann jemand dazukommen');

-- Würfel vom Server: i = Mitspielerin, s = Eröffner; Runde 2 läuft, Würfel stehen auf „app“
create function pg_temp.roll(who text, whom text, n int, hold text, r int default 2) returns jsonb language sql as $$
    select public.quickniff_roll(pg_temp.id('s'), pg_temp.key(who), pg_temp.me(whom), r, n, hold) $$;
create function pg_temp.pl(j jsonb, whom text) returns jsonb language sql as $$
    select x from jsonb_array_elements(j->'players') x where x->>'id' = pg_temp.me(whom)::text $$;
select pg_temp.check(pg_temp.roll('i', 's', 1, '00000')->>'error' = 'spalte', 'niemand würfelt für andere');
select pg_temp.check(pg_temp.roll('i', 'i', 4, '00000')->>'error' = 'wurf' and pg_temp.roll('i', 'i', 1, 'x')->>'error' = 'wurf', 'ungültiger Wurf abgelehnt');
select pg_temp.check(pg_temp.pl(pg_temp.roll('i', 'i', 1, '00000', 1), 'i')->>'roll' = '', 'Wurf der alten Partie verfällt');
insert into t values ('w1', pg_temp.roll('i', 'i', 1, '11111'));
select pg_temp.check(pg_temp.pl(pg_temp.g('w1'), 'i')->>'roll' ~ '^[1-6]{5}$', 'erster Wurf: fünf neue Würfel');
select pg_temp.check(pg_temp.pl(pg_temp.roll('i', 'i', 1, '00000'), 'i') = pg_temp.pl(pg_temp.g('w1'), 'i'), 'zweiter Versuch würfelt nicht neu');
insert into t values ('w2', pg_temp.roll('i', 'i', 2, '11000'));
select pg_temp.check(pg_temp.pl(pg_temp.g('w2'), 'i')->>'roll' ~ '^[1-6]{5}/[a-f]{2}[1-6]{3}$'
    and translate(substr(pg_temp.pl(pg_temp.g('w2'), 'i')->>'roll', 7, 2), 'abcdef', '123456') = left(pg_temp.pl(pg_temp.g('w1'), 'i')->>'roll', 2), 'gehaltene Würfel bleiben liegen');
insert into t values ('w3', pg_temp.roll('i', 'i', 3, '00000'));
select pg_temp.check(length(pg_temp.pl(pg_temp.g('w3'), 'i')->>'roll') = 17 and pg_temp.roll('i', 'i', 3, '00000') = pg_temp.g('w3'), 'nach drei Würfen ist Schluss');
insert into t values ('w4', public.quickniff_set(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('i'), 2, '{"chance":12}', 0));
select pg_temp.check(pg_temp.pl(pg_temp.g('w4'), 'i')->>'roll' = '' and pg_temp.pl(pg_temp.g('w4'), 'i')->'turns'->>0 = 'chance:' || (pg_temp.pl(pg_temp.g('w3'), 'i')->>'roll'), 'Eintrag schließt den Zug ab');
insert into t values ('w5', public.quickniff_set(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('i'), 2, '{}', 0));
select pg_temp.check(pg_temp.pl(pg_temp.g('w5'), 'i')->>'roll' = pg_temp.pl(pg_temp.g('w3'), 'i')->>'roll' and pg_temp.pl(pg_temp.g('w5'), 'i')->'turns' = '[]', 'Rückgängig: Würfel liegen wieder da');
insert into t values ('w6', public.quickniff_set(pg_temp.id('s'), pg_temp.key('i'), pg_temp.me('i'), 2, '{"ones":3}', 0));
select pg_temp.check(pg_temp.pl(pg_temp.g('w6'), 'i')->'turns'->>0 like 'ones:%', 'danach zählt das neue Feld');
select public.quickniff_host(pg_temp.id('s'), pg_temp.key('s'), 'dice', '{"dice":"echt"}');
select pg_temp.check(pg_temp.pl(pg_temp.roll('i', 'i', 1, '00000'), 'i')->>'roll' = '', 'mit echten Würfeln würfelt der Server nicht');
select pg_temp.check(pg_temp.denied('select public.quickniff_die()'), 'Würfel-Helfer von außen gesperrt');
reset role;
-- Gleichverteilung: 60.000 Würfel, Chi-Quadrat mit 5 Freiheitsgraden unter 30 (Zufallstreffer darüber: 1 zu 60.000)
select pg_temp.check((select count(*) = 6 and sum((c - 10000.0) ^ 2 / 10000) < 30
    from (select count(*) c from (select public.quickniff_die() d from generate_series(1, 60000)) x group by d) y), 'Würfel sind fair verteilt');
select pg_temp.login(null);
select public.quickniff_host(pg_temp.id('s'), pg_temp.key('s'), 'dice', '{"dice":"app"}');
select pg_temp.check(pg_temp.pl(public.quickniff_host(pg_temp.id('s'), pg_temp.key('s'), 'again', '{}'), 'i')->'turns' = '[]', 'Revanche beginnt ohne alte Würfe');

-- Verlassen: Eröffner gibt die Leitung ab, der Letzte löscht die Partie
select public.quickniff_leave(pg_temp.id('s'), pg_temp.key('s'));
insert into t values ('nl', public.quickniff_state(pg_temp.id('s'), pg_temp.key('i')));
select pg_temp.check(pg_temp.g('nl')->>'host' = pg_temp.me('i')::text, 'Leitung geht an den Nächsten mit Gerät');
select public.quickniff_leave(pg_temp.id('s'), pg_temp.key('n'));
select public.quickniff_leave(pg_temp.id('s'), pg_temp.key('i'));
select pg_temp.check(public.quickniff_state(pg_temp.id('s'), pg_temp.key('i'))->>'error' = 'weg', 'nach dem Letzten ist die Partie weg');
reset role;
select pg_temp.check((select count(*) from public.quickniff_games) = 0 and (select count(*) from public.quickniff_players) = 0, 'nichts bleibt liegen');

-- Bremsen je Adresse
select pg_temp.login(null);
do $$ begin for i in 1..25 loop perform public.quickniff_join('AAAAA', 'x'); end loop; end $$;
select pg_temp.check(public.quickniff_join('AAAAA', 'x')->>'error' = 'zuviel', 'zu viele falsche Codes gebremst');
do $$ begin for i in 1..25 loop perform public.quickniff_create('x'); end loop; end $$;
select pg_temp.check(public.quickniff_create('x')->>'error' = 'zuviel', 'zu viele neue Partien gebremst');
select set_config('request.headers', '{"cf-connecting-ip":"203.0.113.2"}', false);
select pg_temp.check(public.quickniff_create('y')->>'error' is null, 'andere Adresse nicht betroffen');

-- Voll und Aufräumen
insert into t values ('v', public.quickniff_create('A'));
do $$ begin for i in 1..5 loop perform public.quickniff_join((select v->>'code' from t where k = 'v'), 'B'); end loop; end $$;
select pg_temp.check(public.quickniff_join(pg_temp.g('v')->>'code', 'C')->>'error' = 'voll', 'höchstens sechs Spieler');
reset role;
update public.quickniff_games set updated_at = now() - interval '3 hours';
update public.quickniff_games set status = 'running' where id = pg_temp.id('v');
select public.quickniff_cleanup();
select pg_temp.check((select array_agg(id) from public.quickniff_games) = array[pg_temp.id('v')], 'Aufräumen: offene nach 2 Stunden, laufende bleiben');
update public.quickniff_games set updated_at = now() - interval '25 hours';
select public.quickniff_cleanup();
select pg_temp.check((select count(*) from public.quickniff_games) = 0, 'Aufräumen: laufende nach 24 Stunden');
delete from public.quickniff_tries;
delete from realtime.messages;
select set_config('request.headers', '', false);

-- Grundschutz: Neues ist zu, bis es freigegeben wird
reset role;
create table public.probe (id int);
create table public.probe2 as select 1 as id;
create function public.probe_fn() returns int language sql as $$ select 1 $$;
select pg_temp.check((select bool_and(relrowsecurity) and count(*) = 2 from pg_class where relname in ('probe', 'probe2')), 'neue Tabellen haben RLS');
select pg_temp.login(null);
select pg_temp.check(pg_temp.denied('select * from public.probe') and pg_temp.denied('select * from public.probe2'), 'neue Tabellen sind zu');
select pg_temp.check(pg_temp.denied('select public.probe_fn()'), 'neue Funktionen sind zu');
