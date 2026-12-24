// Proxy per la RPC `classifica` di Supabase, con cache condivisa sulla CDN di Vercel.
// Così il download di tutte le righe avviene al massimo una volta al minuto per
// (corso, contingente), invece che a ogni visita.
//
// GET /api/classifica?corso=med|odo|vet&cont=ue|extra[&fresh=1]
//   -> { ids: [idSede...], r: [[punteggio, ufficiale(0|1), [indice in ids...], in_bilico(0|1)], ...] }
// Le righe arrivano GIÀ ORDINATE dal database (punteggio, poi età, poi media) e l'ordine va conservato.
// Nessuna data di nascita passa di qui: il database restituisce solo "in bilico" (senza data e a pari punteggio).
// Le prefs sono indici in `ids` e i tre voti sono già sommati in `punteggio`
// (stessa formula di punteggio() in index.html): ~5 volte meno byte del risultato grezzo.
//
// `fresh=1` salta la cache (Cache-Control: no-store): lo usa chi ha appena salvato o cancellato.
// Le risposte di errore non vengono mai messe in cache.

const DB = process.env.SUPABASE_URL || 'https://yegsofygrjfahtuxeqjg.supabase.co';
// chiave "publishable": è già pubblica in index.html
const KEY = process.env.SUPABASE_KEY || 'sb_publishable_hj7oKkm_yHqaT7dAnJUeVA_AKnRtQhD';

const CORSI = new Set(['med', 'odo', 'vet']);
const CONT = new Set(['ue', 'extra']);

function punteggio(v) {
  const ok = v.filter(x => x !== null && x >= 18);
  return ok.length ? Math.round((ok.length * 100 + ok.reduce((a, b) => a + b, 0)) * 10) / 10 : 0;
}

// Sedi unite per università. Finché il passo 2 della migrazione non ha rimappato le risposte già salvate,
// nel database ci sono ancora gli id vecchi: li uniamo qui (stesso ordine, senza doppioni). Dopo il passo 2 non cambia nulla.
const SEDI_UNITE = {"bari-bari":"bari","bari-taranto":"bari","campania-vanvitelli-caserta":"campania-vanvitelli","campania-vanvitelli-castel-volturno":"campania-vanvitelli","campania-vanvitelli-napoli":"campania-vanvitelli","catanzaro-catanzaro":"catanzaro","catanzaro-crotone":"catanzaro","messina-messina":"messina","messina-messina-biotecnologico-medbiotec":"messina","messina-messina-medicina":"messina","milano-statale-lodi":"milano-statale","milano-statale-milano":"milano-statale","milano-statale-polo-centrale":"milano-statale","milano-statale-polo-san-paolo":"milano-statale","milano-statale-polo-vialba":"milano-statale","napoli-federico-ii-benevento-indirizzo-t":"federico-ii","napoli-federico-ii-napoli":"federico-ii","napoli-federico-ii-napoli-indirizzo-tecn":"federico-ii","napoli-federico-ii-napoli-medicina":"federico-ii","padova-legnaro":"padova","padova-padova":"padova","padova-padova-med-2":"padova","padova-padova-med-3":"padova","padova-padova-med-4":"padova","padova-treviso":"padova","palermo-caltanissetta-medicina":"palermo","palermo-caltanissetta-medit":"palermo","palermo-palermo":"palermo","palermo-palermo-medicina":"palermo","palermo-palermo-medit":"palermo","perugia-perugia":"perugia","perugia-terni":"perugia","piemonte-orientale-alessandria":"piemonte-orientale","piemonte-orientale-novara":"piemonte-orientale","roma-la-sapienza-latina-e":"roma-la-sapienza","roma-la-sapienza-rieti-g":"roma-la-sapienza","roma-la-sapienza-roma":"roma-la-sapienza","roma-la-sapienza-roma-a":"roma-la-sapienza","roma-la-sapienza-roma-b":"roma-la-sapienza","roma-la-sapienza-roma-c":"roma-la-sapienza","roma-la-sapienza-roma-d":"roma-la-sapienza","roma-la-sapienza-roma-ht":"roma-la-sapienza","roma-la-sapienza-roma-riga-senza-lettera":"roma-la-sapienza","torino-grugliasco":"torino","torino-torino":"torino","verona-verona":"verona","verona-verona-indirizzo-tecnologico":"verona"};
const unisci = prefs => { const v = [], visti = new Set(); for (const id of prefs) { const n = SEDI_UNITE[id] || id; if (!visti.has(n)) { visti.add(n); v.push(n) } } return v };

function compatta(righe) {
  const ids = [], ix = new Map();
  const idx = s => { let i = ix.get(s); if (i === undefined) { i = ids.length; ix.set(s, i); ids.push(s) } return i };
  const r = righe.map(x => [
    punteggio([x[0], x[1], x[2]].map(v => (v === null ? null : +v))),
    x[3] ? 1 : 0,
    unisci(x[4]).map(idx),
    x[5] ? 1 : 0,
  ]);
  return { ids, r };
}

function invia(res, status, cache, body) {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': cache });
  res.end(JSON.stringify(body));
}

module.exports = async function handler(req, res) {
  const NO = 'no-store';
  if (req.method !== 'GET') { res.setHeader('Allow', 'GET'); return invia(res, 405, NO, { error: 'method not allowed' }) }

  const q = new URL(req.url, 'http://localhost').searchParams;
  const corso = q.get('corso'), cont = q.get('cont');
  if (!CORSI.has(corso) || !CONT.has(cont)) return invia(res, 400, NO, { error: 'corso o cont non validi' });
  const fresh = q.has('fresh');

  let righe;
  try {
    const r = await fetch(DB + '/rest/v1/rpc/classifica', {
      method: 'POST',
      headers: { apikey: KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_corso: corso, p_contingente: cont }),
      signal: AbortSignal.timeout(8000),
    });
    if (!r.ok) throw new Error('upstream ' + r.status);
    righe = await r.json();
    if (!Array.isArray(righe)) throw new Error('risposta inattesa');
  } catch (e) {
    console.error('classifica:', e.message);
    return invia(res, 502, NO, { error: 'database non raggiungibile' });
  }

  // max-age=0: il browser rivalida sempre, è la CDN a tenere la copia per 60 s
  invia(res, 200, fresh ? NO : 'public, max-age=0, s-maxage=60', compatta(righe));
};
