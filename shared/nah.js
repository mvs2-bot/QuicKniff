/* Zusammen spielen ohne Internet (lädt erst bei Bedarf, liegt im Service-Worker-Cache).
   1. Direktverbindung zwischen zwei Geräten im selben WLAN oder Hotspot (WebRTC-Datenkanal, kein Server). Was sonst ein Server vermittelt,
      steckt in zwei kurzen Texten für QR-Codes: Angebot (QK1…, Eröffner) und Antwort (QA1…, Mitspieler).
   2. api(): die Regeln der Partie, wie sie online die Datenbank rechnet (datenbank/*.sql). Sie laufen auf dem Gerät des Eröffners.
      Änderungen immer an beiden Stellen, datenbank/test/gleich.cjs vergleicht sie. */
(function(root) {
'use strict';
const uuid = () => crypto.randomUUID ? crypto.randomUUID() : [...crypto.getRandomValues(new Uint8Array(16))].map(x=>x.toString(16).padStart(2,'0')).join('');
function die() { const b = new Uint8Array(1); do crypto.getRandomValues(b); while(b[0]>=252); return b[0]%6+1; }

/* ---------- Partie ---------- */
const COLORS = ['rot','orange','gold','gruen','petrol','blau','violett','pink','graphit'];
function cleanName(S, name, self) {
 const base = [...String(name ?? '').replace(/[\u0000-\u001f\u007f-\u009f\s]+/g,' ').trim()].slice(0,24).join('').trim() || 'Spieler';
 let v = base, i = 1;
 while(S.players.some(p=>p.id!==self && p.name.toLowerCase()===v.toLowerCase())) v = [...base].slice(0,22).join('').trim()+' '+(++i);
 return v;
}
const addPlayer = (S, name, key) => { const p = { id:uuid(), name:cleanName(S, name), scores:{}, extra:0, color:null, roll:'', turns:[], away:false, key }; S.players.push(p); return p; };
function create(name) {
 const S = { id:uuid(), status:'open', host:null, start:null, round:1, rev:1, started:null, last:null, dice:'echt', players:[] };
 const key = uuid()+uuid(), me = addPlayer(S, name, key);
 S.host = me.id;
 return { srv:S, me:me.id, key };
}
// Stand für die Geräte; die Schlüssel der anderen bleiben beim Eröffner
const json = S => JSON.parse(JSON.stringify({ ...S, players:S.players.map(({key, ...p})=>({ ...p, guest:!key })) }));
const some = S => S.players.some(p=>Object.keys(p.scores).length);

function api(S, fn, a, valid) {
 const ping = () => { S.rev++; return json(S); }, no = error => ({ error });
 if(fn==='join') {
  if(some(S)) return no('laeuft');
  if(S.players.length>=6) return no('voll');
  const key = uuid()+uuid(), p = addPlayer(S, a.p_name, key);
  return { ...ping(), me:p.id, key };
 }
 const me = a.p_game===S.id && typeof a.p_key==='string' && a.p_key ? S.players.find(p=>p.key===a.p_key && !p.away) : null, lead = me && me.id===S.host;
 if(fn==='leave') {
  if(!me) return { ok:true };
  if(S.status==='open') S.players = S.players.filter(p=>p!==me); else me.away = true;
  ping(); return { ok:true };
 }
 if(fn==='roll' && (!Number.isInteger(a.p_n) || a.p_n<1 || a.p_n>3 || typeof a.p_hold!=='string' || !/^[01]{5}$/.test(a.p_hold))) return no('wurf');
 if(fn==='color' && a.p_color!==null && !COLORS.includes(a.p_color)) return no('farbe');
 if(!me) return no('weg');
 if(fn==='state') return S.rev===a.p_rev ? { rev:S.rev } : json(S);
 const p = S.players.find(x=>x.id===a.p_player && (x===me || (!x.key && lead)));

 if(fn==='set') {
  if(S.status!=='running' || S.round!==a.p_round) return json(S);
  const s = a.p_scores;
  if(!s || typeof s!=='object' || Array.isArray(s) || !valid(s) || !Number.isInteger(a.p_extra) || a.p_extra<0 || a.p_extra>9) return no('punkte');
  if(!p) return no('spalte');
  Object.keys(p.scores).filter(k=>!(k in s)).forEach(k=>{ // Feld zurückgenommen: war es der letzte Zug, liegen seine Würfel wieder da
   const i = p.turns.findLastIndex ? p.turns.findLastIndex(t=>t.startsWith(k+':')) : p.turns.map(t=>t.startsWith(k+':')).lastIndexOf(true);
   if(i<0) return;
   if(i===p.turns.length-1 && !p.roll) p.roll = p.turns[i].split(':')[1];
   p.turns.splice(i,1);
  });
  Object.keys(s).filter(k=>!(k in p.scores)).forEach(k=>{ if(p.roll) { p.turns.push(k+':'+p.roll); p.roll = ''; } });
  p.scores = { ...s }; p.extra = a.p_extra;
  return ping();
 }
 if(fn==='roll') {
  if(!p) return no('spalte');
  const n = (p.roll.length+1)/6|0;
  if(S.status!=='running' || S.round!==a.p_round || S.dice!=='app' || p.away || a.p_n!==n+1 || (n && a.p_hold==='11111') || Object.keys(p.scores).length>=13) return json(S);
  const old = p.roll.slice(-5);
  const now = [0,1,2,3,4].map(i=>n && a.p_hold[i]==='1' ? (/[a-f]/.test(old[i]) ? old[i] : 'abcdef'[old[i]-1]) : die()).join('');
  p.roll = p.roll ? p.roll+'/'+now : now;
  return ping();
 }
 if(fn==='rename') { if(!p) return no('spalte'); p.name = cleanName(S, a.p_name, p.id); return ping(); }
 if(fn==='color') {
  if(!p) return no('spalte');
  p.color = a.p_color; return ping();
 }
 if(fn!=='host') return no('aktion');
 if(!lead) return no('leitung');
 const act = a.p_action, d = a.p_data || {};
 if(act==='add') {
  if(S.players.length>=6) return no('voll');
  if(some(S)) return no('laeuft');
  addPlayer(S, d.name, null);
 } else if(act==='remove') {
  if(d.id===me.id) return no('spalte');
  if(S.status==='open') S.players = S.players.filter(x=>x.id!==d.id); else S.players.forEach(x=>{ if(x.id===d.id) x.away = true; });
 } else if(act==='order' || act==='start' || act==='again') {
  if(Array.isArray(d.ids)) { const at = x => { const i = d.ids.indexOf(x.id); return i<0 ? 99 : i; }; S.players.sort((x,y)=>at(x)-at(y)); }
  if('start' in d) S.start = S.players.some(x=>x.id===d.start) ? d.start : null;
  if(d.dice==='echt' || d.dice==='app') S.dice = d.dice;
  if(act==='start' && S.status==='open') {
   if(S.players.length<2) return no('allein');
   S.status = 'running'; S.started = new Date().toISOString();
  } else if(act==='again' && S.status==='running') {
   const { last, ...old } = json(S);
   S.last = old; S.round++; S.started = new Date().toISOString();
   S.players = S.players.filter(x=>!x.away);
   S.players.forEach(x=>{ x.scores = {}; x.extra = 0; x.roll = ''; x.turns = []; });
  }
 } else if(act==='dice' && (d.dice==='echt' || d.dice==='app')) S.dice = d.dice;
 else return no('aktion');
 return ping();
}

// Stand vom Gerät eines anderen: Kennungen landen in Attributen, deshalb nur harmlose Zeichen annehmen
const okId = x => typeof x==='string' && /^[\w-]{8,64}$/.test(x);
const okStand = s => !!s && okId(s.id) && okId(s.host) && (s.start===null || okId(s.start)) && Number.isInteger(s.rev) && Number.isInteger(s.round) &&
 ['open','running'].includes(s.status) && ['echt','app'].includes(s.dice) && Array.isArray(s.players) && s.players.length>0 && s.players.length<=6 &&
 s.players.concat(s.last && Array.isArray(s.last.players) ? s.last.players : []).every(p=>p && okId(p.id) && typeof p.name==='string' && p.name.length<=60 && p.scores && typeof p.scores==='object') &&
 (!s.last || Array.isArray(s.last.players));

/* ---------- Verbindung ---------- */
const b64 = a => btoa(String.fromCharCode(...a)).replace(/\+/g,'-').replace(/\//g,'_').replace(/=+$/,'');
const un64 = s => [...atob(s.replace(/-/g,'+').replace(/_/g,'/'))].map(c=>c.charCodeAt(0));
function pack(sdp) { // aus rund 600 Zeichen SDP bleiben Kennung, Passwort, Fingerabdruck und Adressen
 const g = r => (sdp.match(r) || [])[1];
 let C = [...sdp.matchAll(/candidate:\S+ 1 udp \d+ (\S+) (\d+) typ host/gi)].map(m=>[m[1],m[2]]);
 const v4 = C.filter(c=>/^\d+(\.\d+){3}$/.test(c[0]) && !/^(127|169\.254)\./.test(c[0]));
 C = (v4.length ? v4 : C).slice(0,4);
 if(!C.length) throw Error('wlan');
 return [g(/ice-ufrag:(\S+)/), g(/ice-pwd:(\S+)/), b64(g(/sha-256 (\S+)/i).split(':').map(x=>parseInt(x,16))), C.map(c=>c.join(':')).join(',')].join('~');
}
const SHAPE = /^([\w+/-]{4,64})~([\w+/-]{22,128})~([\w-]{43})~((?:[\w.:-]+:\d{1,5})(?:,[\w.:-]+:\d{1,5}){0,3})$/;
function unpack(text, type) {
 const m = text.match(SHAPE); if(!m) throw Error('code');
 return { type, sdp:['v=0','o=- 1 2 IN IP4 127.0.0.1','s=-','t=0 0','a=group:BUNDLE 0','m=application 9 UDP/DTLS/SCTP webrtc-datachannel','c=IN IP4 0.0.0.0',
  ...m[4].split(',').map((x,i)=>{ const k = x.lastIndexOf(':'); return `a=candidate:${i+1} 1 udp ${2113937151-i} ${x.slice(0,k)} ${x.slice(k+1)} typ host`; }),
  'a=ice-ufrag:'+m[1], 'a=ice-pwd:'+m[2], 'a=fingerprint:sha-256 '+un64(m[3]).map(x=>x.toString(16).padStart(2,'0').toUpperCase()).join(':'),
  'a=setup:'+(type==='offer' ? 'actpass' : 'active'), 'a=mid:0', 'a=sctp-port:5000', 'a=max-message-size:262144', ''].join('\r\n') };
}
// Adressen sammeln: fertig, wenn der Browser es sagt oder kurz nach der letzten nichts mehr kommt
const gather = pc => new Promise(ok=>{
 let t = setTimeout(ok, 3000);
 pc.addEventListener('icecandidate', e=>{ clearTimeout(t); if(!e.candidate) ok(); else t = setTimeout(ok, 500); });
 pc.addEventListener('icegatheringstatechange', ()=>{ if(pc.iceGatheringState==='complete') ok(); });
});
const local = async (pc, d) => { const g = gather(pc); await pc.setLocalDescription(d); await g; return pack(pc.localDescription.sdp); };
async function offer() {
 const pc = new RTCPeerConnection({ iceServers:[] }), ch = pc.createDataChannel('quickniff');
 try { const text = await local(pc, await pc.createOffer()); return { pc, ch, tag:text.split('~')[0], text:'QK1'+text }; } catch(e) { pc.close(); throw e; }
}
// wire(ch) hängt sich an den Kanal, sobald er da ist
async function answer(text, wire) {
 const pc = new RTCPeerConnection({ iceServers:[] }), c = { pc, ch:null }, o = text.replace(/^QK1/,'');
 pc.ondatachannel = e => { c.ch = e.channel; wire(c); };
 try {
  await pc.setRemoteDescription(unpack(o, 'offer'));
  c.text = 'QA1'+o.split('~')[0]+'!'+await local(pc, await pc.createAnswer());
  return c;
 } catch(e) { pc.close(); throw e; }
}
// true = gehört zu diesem Angebot und ist eingetragen
async function accept(c, text) {
 const [tag, a] = text.replace(/^QA1/,'').split('!');
 if(tag!==c.tag || !a) return false;
 await c.pc.setRemoteDescription(unpack(a, 'answer'));
 return true;
}
const up = c => !!c && !!c.ch && c.ch.readyState==='open' && !['disconnected','failed','closed'].includes(c.pc.connectionState);
const isOffer = t => /^QK1/.test(t) && SHAPE.test(t.slice(3)), isAnswer = t => /^QA1[^!]+!/.test(t);

const QKNah = { create, json, api, okStand, offer, answer, accept, up, isOffer, isAnswer };
if(typeof module==='object' && module.exports) module.exports = QKNah; else root.QKNah = QKNah;
})(typeof self==='object' ? self : this);
