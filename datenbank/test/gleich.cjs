// Vergleicht die Regeln der Offline-Partie (shared/nah.js, api) mit denen der Datenbank: gleiche zufällige Aufrufe, gleicher Stand.
//   node gleich.cjs <socket-ordner> <port> [aufrufe]   (ruft test.sh auf)
const { spawn } = require('child_process'), N = require('../../shared/nah.js');
const [dir, port, calls = 1500] = process.argv.slice(2);
const db = spawn(process.env.PSQL || 'psql', ['-h',dir,'-p',port,'-U','postgres','-d','postgres','-qAt','-v','ON_ERROR_STOP=1'], { stdio:['pipe','pipe','inherit'] });
let buf = '', next = null;
db.stdout.on('data', d=>{ buf += d; let i; while((i = buf.indexOf('\n'))>=0) { const l = buf.slice(0,i); buf = buf.slice(i+1); if(l && next) { const f = next; next = null; f(JSON.parse(l)); } } });
db.on('exit', c=>{ if(c) process.exit(1); });
const lit = v => v===null || v===undefined ? 'null' : "'"+(typeof v==='object' ? JSON.stringify(v) : String(v)).replace(/'/g,"''")+"'";
const sql = (fn, a) => new Promise(ok=>{ next = ok; db.stdin.write(`select coalesce(public.quickniff_${fn}(${Object.entries(a).map(([k,v])=>k+' => '+lit(v)).join(', ')}), 'null'::jsonb);\n`); });
const R = n => Math.floor(Math.random()*n), one = a => a[R(a.length)];
const FIELDS = { ones:[0,1,3,5,6], twos:[0,2,10,3], threeKind:[0,5,30,4], fullHouse:[0,25,24], smallStraight:[30], largeStraight:[40], kniff:[0,50], chance:[17,31], quatsch:[1] };
const FACE = { ones:1, twos:2, threes:3, fours:4, fives:5, sixes:6 }, FIX = { fullHouse:25, smallStraight:30, largeStraight:40, kniff:50 };
const valid = s => Object.entries(s).every(([k,v])=>Number.isInteger(v) && (FACE[k] ? v%FACE[k]===0 && v>=0 && v<=5*FACE[k] : FIX[k] ? v===0 || v===FIX[k] : ['threeKind','fourKind','chance'].includes(k) && (v===0 || (v>=5 && v<=30))));
const held = r => r.replace(/[1-6]/g,'#'); // gewürfelte Zahlen sind Zufall, liegen gelassene nicht

(async()=>{
 let done = 0, tally = {};
 while(done<calls) {
  await new Promise(ok=>{ next = ok; db.stdin.write("delete from public.quickniff_games; delete from public.quickniff_tries; select '1';\n"); });
  const s = await sql('create', { p_name:' Anna\n ' }), o = N.create(' Anna\n '), S = o.srv;
  const ids = new Map([[s.me,o.me]]), D = [{ sql:s, js:o }]; // gleiche Spieler, andere Kennungen
  const swap = x => JSON.parse([...ids].reduce((t,[a,b])=>t.split(b).join(a), JSON.stringify(x)));
  const strip = x => { if(!x || !x.players) return x; const f = y => ({ ...y, id:0, started:!!y.started, code:undefined, channel:undefined, key:undefined }); return JSON.stringify(sort({ ...f(x), last:x.last ? f(x.last) : null })); };
  const sort = x => Array.isArray(x) ? x.map(sort) : x && typeof x==='object' ? Object.fromEntries(Object.keys(x).sort().map(k=>[k,sort(x[k])])) : x;
  let st = s;
  for(let i=0; i<60 && done<calls; i++, done++) {
   const d = one(D), pick = R(12) ? one(st.players) : { id:crypto.randomUUID(), scores:{}, roll:'' }, back = id => ids.get(id) || id;
   const fn = one(['join','set','set','set','set','roll','roll','roll','roll','host','host','rename','color','state','leave'].slice(0, R(6) ? 14 : 15));
   if(fn==='join' && R(3) && st.status==='running') continue;
   if(fn==='leave' && d.sql.me===s.me) continue; // geht der Eröffner, endet die Offline-Partie (online übernimmt der Nächste)
   let a, b;
   if(fn==='join') { a = { p_code:s.code, p_name:one(['Anna','anna','Ben','','x'.repeat(40)]) }; b = a; }
   else {
    const P = pick.id, own = R(4) ? d.sql.me : P, me = st.players.find(p=>p.id===own) || pick;
    const more = { set:()=>{ const sc = { ...me.scores }; if(R(4)) { const k = one(Object.keys(FIELDS)); sc[k] = one(FIELDS[k]); } else delete sc[one(Object.keys(sc))]; return { p_player:own, p_round:R(15) ? st.round : st.round+1, p_scores:sc, p_extra:R(12) }; },
     roll:()=>({ p_player:own, p_round:st.round, p_n:R(5) ? (me.roll.length+1)/6+1|0 : R(5), p_hold:one(['00000','01001','11111','11100','1']) }),
     host:()=>{ const act = one(['add','remove','order','start','start','again','dice','dice','nix']); return { p_action:act, p_data:{ name:one(['Gast','Anna']), id:P, ids:[...st.players].sort(()=>Math.random()-.5).map(p=>p.id), ...(R(2) ? { start:P } : {}), dice:one(['app','app','echt','quer']) } }; },
     rename:()=>({ p_player:own, p_name:one(['Anna','Zoe','  ']) }), color:()=>({ p_player:own, p_color:one(['rot','blau',null,'neon']) }), state:()=>({ p_rev:R(2) ? st.rev : 0 }), leave:()=>({}) }[fn]();
    a = { p_game:s.id, p_key:d.sql.key, ...more }; if(!R(25)) a.p_key = 'falsch';
    b = JSON.parse([...ids].reduce((t,[x,y])=>t.split(x).join(y), JSON.stringify(a))); b.p_game = S.id; if(a.p_key!=='falsch') b.p_key = d.js.key;
   }
   const x = await sql(fn, a), y = N.api(S, fn, b, valid);
   tally[fn+(x.error ? ':'+x.error : '')] = (tally[fn+(x.error ? ':'+x.error : '')] || 0)+1;
   if(x.me) { ids.set(x.me, y.me); D.push({ sql:x, js:y }); }
   let now = await sql('json', { p_game:s.id });
   if(!now) break;
   now.players.forEach((p,j)=>{ if(S.players[j] && !ids.has(p.id)) ids.set(p.id, S.players[j].id); });
   if(!N.okStand(N.json(S))) throw Error('okStand lehnt den eigenen Stand ab: '+JSON.stringify(N.json(S)));
   now.players.forEach((p,j)=>{ const q = S.players[j]; if(!q || held(p.roll)!==held(q.roll)) throw Error('Würfel verschieden nach '+fn+' '+JSON.stringify(a)+'\n'+p.roll+'\n'+(q && q.roll)); q.roll = p.roll; }); // Zufall angleichen
   const A = strip(now), B = strip(swap(N.json(S)));
   if(A!==B || (x.error || null)!==(y.error || null) || !!x.players!==!!y.players) throw Error('Verschieden nach '+fn+' '+JSON.stringify(a)+'\nDatenbank '+(x.error||'')+' '+A+'\nGerät     '+(y.error||'')+' '+B);
   st = now;
  }
 }
 if(process.env.LAUT) console.log(tally);
 console.log('Offline-Regeln gleich wie in der Datenbank ('+done+' Aufrufe)');
 db.stdin.end();
})().catch(e=>{ console.error(e.message); process.exit(1); });
