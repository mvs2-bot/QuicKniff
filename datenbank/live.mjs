// Spielt eine kurze Probepartie gegen die echte Datenbank und löscht sie wieder (Node ≥ 22, ohne Pakete):
//   node datenbank/live.mjs
// Prüft Eröffnen, Beitreten, Eintragen, Live-Kanal und dass die Tabellen gesperrt sind.
// Läuft täglich (datenbank-wach.yml), das hält das kostenlose Supabase-Projekt zugleich wach.
import { readFileSync } from 'node:fs';
const m = readFileSync(new URL('../index.html', import.meta.url), 'utf8').match(/const API = \{ url:'([^']+)', key:'([^']+)' \}/);
if(!m) throw Error('const API in index.html nicht gefunden');
const [, url, key] = m, H = { apikey:key, 'Content-Type':'application/json' };
const ok = (c, t) => { if(!c) throw Error('FEHLT: '+t); console.log('ok: '+t); };
const wait = ms => new Promise(r=>setTimeout(r, ms));
async function call(fn, args) {
 for(let i=0; ; i++) {
  try {
   const r = await fetch(url+'/rest/v1/rpc/quickniff_'+fn, { method:'POST', headers:H, body:JSON.stringify(args), signal:AbortSignal.timeout(15000) });
   if(r.ok) return await r.json();
   throw Error(fn+': HTTP '+r.status+' '+await r.text());
  } catch(e) { if(i>=3 || fn!=='create') throw e; await wait(10000); }
 }
}
const a = await call('create', { p_name:'Probe A' });
ok(/^[2-9A-HJKMNP-Z]{5}$/.test(a.code || ''), 'Partie eröffnet');
const A = { p_game:a.id, p_key:a.key };
let B = null, ws = null;
try {
 for(const t of ['quickniff_games', 'quickniff_players', 'quickniff_tries']) {
  const r = await fetch(url+'/rest/v1/'+t+'?limit=1', { headers:H });
  ok(r.status>=400, t+' von außen gesperrt (HTTP '+r.status+')');
 }
 const b = await call('join', { p_code:a.code, p_name:'Probe B' });
 ok(b.me, 'beigetreten');
 B = { p_game:b.id, p_key:b.key };
 const got = [];
 ws = new WebSocket(url.replace('https', 'wss')+'/realtime/v1/websocket?vsn=1.0.0&apikey='+key);
 const topic = 'realtime:quickniff:'+a.channel;
 const joined = new Promise((yes, no)=>{
  ws.onopen = ()=>ws.send(JSON.stringify({ topic, event:'phx_join', ref:'1', join_ref:'1', payload:{ config:{ broadcast:{ self:false, ack:false }, presence:{ key:'' }, postgres_changes:[], private:false } } }));
  ws.onmessage = e=>{
   const x = JSON.parse(e.data);
   if(x.event==='phx_reply' && x.ref==='1') x.payload.status==='ok' ? yes() : no(Error('Live-Kanal abgelehnt: '+JSON.stringify(x.payload)));
   if(x.event==='broadcast') got.push(x.payload);
  };
  ws.onerror = ()=>no(Error('Live-Kanal nicht erreichbar'));
  setTimeout(()=>no(Error('Live-Kanal antwortet nicht')), 20000).unref();
 });
 await joined;
 ok(true, 'Live-Kanal verbunden');
 const s = await call('host', { ...A, p_action:'start' });
 ok(s.status==='running', 'gestartet');
 const t0 = Date.now();
 const set = await call('set', { ...B, p_player:b.me, p_round:s.round, p_scores:{ twos:6 }, p_extra:0 });
 ok(set.players[1].scores.twos===6, 'eingetragen');
 if('dice' in set) { // ab Migration 20261229190000
  const c = await call('color', { ...B, p_player:b.me, p_color:'blau' });
  ok(c.players[1].color==='blau', 'Farbe gesetzt');
  ok((await call('host', { ...A, p_action:'dice', p_data:{ dice:'app' } })).dice==='app', 'Würfel umgestellt');
  if('turns' in set.players[1]) { // ab Migration 20261229210000
   const roll = (n, hold) => call('roll', { ...B, p_player:b.me, p_round:s.round, p_n:n, p_hold:hold });
   const one = (await roll(1, '00000')).players[1].roll, two = (await roll(2, '01000')).players[1].roll;
   ok(/^[1-6]{5}$/.test(one) && two.startsWith(one+'/') && two[7]==='abcdef'[one[1]-1], 'Server würfelt, gehaltener Würfel bleibt liegen');
   const e = (await call('set', { ...B, p_player:b.me, p_round:s.round, p_scores:{ twos:6, chance:20 }, p_extra:0 })).players[1];
   ok(e.roll==='' && e.turns.length===1 && e.turns[0]==='chance:'+two, 'Zug für die Statistik gemerkt');
  } else console.log('Hinweis: Würfe vom Server fehlen noch in der Datenbank');
 } else console.log('Hinweis: Farben und Würfel fehlen noch in der Datenbank');
 ok((await call('set', { ...B, p_player:a.me, p_round:s.round, p_scores:{ twos:6 }, p_extra:0 })).error==='spalte', 'fremde Spalte gesperrt');
 while(!got.some(p=>p.payload && p.payload.rev===set.rev) && Date.now()-t0<15000) await wait(50);
 ok(got.some(p=>p.payload && p.payload.rev===set.rev), 'Live-Meldung angekommen nach '+(Date.now()-t0)+' ms');
} finally {
 if(ws) ws.close();
 if(B) await call('leave', B);
 await call('leave', A);
}
ok((await call('state', { ...A, p_rev:0 })).error==='weg', 'Probepartie gelöscht');
