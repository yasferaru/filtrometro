// Cookie di recupero per il codice personale (token) di Filtrometro, impostato dal server.
// Il token resta l'unica prova di possesso di una risposta: niente nomi, email o login.
//
// GET    /api/sessione  -> { token } se il browser ha il cookie, altrimenti { token: null }
// POST   /api/sessione  { token }  -> imposta il cookie, ma solo se esiste davvero una risposta
//                                     con quel token (404 altrimenti)
// DELETE /api/sessione  -> cancella il cookie
// Mai in cache. La RPC `salva` non passa di qui, così il limite anti-spam per rete
// continua a vedere l'IP dell'utente e non quello di Vercel.

const DB = process.env.SUPABASE_URL || 'https://yegsofygrjfahtuxeqjg.supabase.co';
const KEY = process.env.SUPABASE_KEY || 'sb_publishable_hj7oKkm_yHqaT7dAnJUeVA_AKnRtQhD';
const TOKEN = /^[a-f0-9]{48}$/;
const NOME = 'fm_t';
const DURATA = 400 * 24 * 3600; // 400 giorni: il massimo che Chrome accetta

function cookie(valore, maxAge, req) {
  const locale = /^(localhost|127\.0\.0\.1)(:|$)/.test(req.headers.host || '');
  return `${NOME}=${valore}; Max-Age=${maxAge}; Path=/; HttpOnly; SameSite=Lax${locale ? '' : '; Secure'}`;
}

function invia(res, status, body, setCookie) {
  const h = { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'private, no-store' };
  if (setCookie) h['Set-Cookie'] = setCookie;
  res.writeHead(status, h);
  res.end(JSON.stringify(body));
}

function dalCookie(req) {
  for (const p of (req.headers.cookie || '').split(';')) {
    const i = p.indexOf('=');
    if (i > 0 && p.slice(0, i).trim() === NOME) { const v = p.slice(i + 1).trim(); return TOKEN.test(v) ? v : null }
  }
  return null;
}

async function leggiBody(req) {
  if (req.body !== undefined) return typeof req.body === 'string' ? JSON.parse(req.body) : req.body; // Vercel
  let s = ''; for await (const c of req) { s += c; if (s.length > 1000) throw new Error('troppo grande') }
  return JSON.parse(s);
}

module.exports = async function handler(req, res) {
  if (req.method === 'GET') return invia(res, 200, { token: dalCookie(req) });
  if (req.method === 'DELETE') return invia(res, 200, { ok: true }, cookie('', 0, req));
  if (req.method !== 'POST') { res.setHeader('Allow', 'GET, POST, DELETE'); return invia(res, 405, { error: 'method not allowed' }) }

  // scrive solo richieste dalla nostra pagina
  if (req.headers['sec-fetch-site'] === 'cross-site' || !/^application\/json/.test(req.headers['content-type'] || ''))
    return invia(res, 400, { error: 'richiesta non valida' });

  let token;
  try { token = (await leggiBody(req)).token } catch (e) { return invia(res, 400, { error: 'richiesta non valida' }) }
  if (typeof token !== 'string' || !TOKEN.test(token)) return invia(res, 400, { error: 'codice non valido' });

  let r;
  try {
    const x = await fetch(DB + '/rest/v1/rpc/mia', {
      method: 'POST',
      headers: { apikey: KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_token: token }),
      signal: AbortSignal.timeout(8000),
    });
    if (!x.ok) throw new Error('upstream ' + x.status);
    r = await x.json();
  } catch (e) {
    console.error('sessione:', e.message);
    return invia(res, 502, { error: 'database non raggiungibile' });
  }
  if (!r) return invia(res, 404, { error: 'nessuna risposta con questo codice' });
  invia(res, 200, { ok: true }, cookie(token, DURATA, req));
};
