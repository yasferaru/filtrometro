-- ANNULLA i passi 1 e 2 (usalo solo se serve). Non cancella nessuna riga e nessun dato: le colonne e le tabelle di backup
-- restano (le elimini tu, a mano, quando sei sicuro). Può essere eseguito anche se è stato fatto solo il passo 1.
begin;

-- 1) riporto il primo appello nelle colonne storiche, così le vecchie funzioni vedono anche le risposte salvate dopo il passo 1.
--    (per le righe invariate il risultato è identico a prima; il secondo appello e i dati di nascita non hanno posto nel vecchio schema.)
update risposte set
  bio = coalesce(o1_bio, e1_bio), chi = coalesce(o1_chi, e1_chi), fis = coalesce(o1_fis, e1_fis),
  ufficiale = (o1_bio is not null or o1_chi is not null or o1_fis is not null);

-- 2) se è stato eseguito il passo 2: ripristino le preferenze vecchie, ma solo per chi non le ha cambiate dopo
--    (se la riga ha ancora esattamente le preferenze rimappate; le altre restano con gli id delle università).
do $$ begin
  if to_regclass('public.risposte_prefs_prima_sedi') is not null then
    update risposte r set prefs = p.prefs
    from risposte_prefs_prima_sedi p
    where p.token_hash = r.token_hash and r.prefs = mappa_sedi(p.prefs) and r.prefs <> p.prefs;
  end if;
end $$;

-- NB: la funzione cancella() NON viene riportata alla versione originale, volutamente: continua a togliere la persona anche
-- dalle copie di backup (risposte_backup_20261224, risposte_prefs_prima_sedi, risposte_prefs_prima_treviso), che il rollback lascia al loro posto.
-- Questo script non reinserisce mai righe dai backup (aggiorna solo righe esistenti), quindi chi ha cancellato non torna.

-- 3) funzioni originali (quelle in uso prima della migrazione)
create or replace function public.classifica(p_corso text, p_contingente text) returns json
  language sql stable security definer set search_path to 'public' as $function$
  select coalesce(json_agg(json_build_array(bio, chi, fis, ufficiale, prefs)), '[]'::json)
  from risposte where corso = p_corso and contingente = p_contingente
$function$;

create or replace function public.mia(p_token text) returns json
  language sql security definer set search_path to 'public' as $function$
  select json_build_object('corso', corso, 'contingente', contingente, 'bio', bio, 'chi', chi, 'fis', fis,
                           'ufficiale', ufficiale, 'prefs', prefs)
  from risposte where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex')
$function$;

create or replace function public.salva(p_token text, p_corso text, p_contingente text, p_bio numeric, p_chi numeric, p_fis numeric, p_ufficiale boolean, p_prefs text[])
 returns void language plpgsql security definer set search_path to 'public' as $function$
declare
  th text; ih text; ip text; sale text;
begin
  if p_token is null or length(p_token) < 24 or length(p_token) > 100 then raise exception 'token non valido'; end if;
  if p_prefs is null or exists (select 1 from unnest(p_prefs) x where x is null or x !~ '^[a-z0-9-]{1,40}$')
     or (select count(distinct x) from unnest(p_prefs) x) <> cardinality(p_prefs) then
    raise exception 'sedi non valide';
  end if;
  select s.sale into sale from segreti s where s.id = 1;
  th := encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  ip := coalesce(
    nullif(current_setting('request.headers', true), '')::json ->> 'cf-connecting-ip',
    split_part(nullif(current_setting('request.headers', true), '')::json ->> 'x-forwarded-for', ',', 1));
  ih := case when ip is null or ip = '' then null else encode(sha256(convert_to(sale || ip, 'UTF8')), 'hex') end;

  -- l'impronta dell'IP serve solo contro lo spam: dopo 24 ore viene cancellata
  update risposte set ip_hash = null where ip_hash is not null and creato < now() - interval '24 hours';

  if not exists (select 1 from risposte where token_hash = th)
     and (select count(*) from risposte where ip_hash = ih) >= 40 then
    raise exception 'troppe risposte da questa rete, riprova domani';
  end if;

  insert into risposte (token_hash, corso, contingente, bio, chi, fis, ufficiale, prefs, ip_hash)
  values (th, p_corso, p_contingente, p_bio, p_chi, p_fis, coalesce(p_ufficiale, false), p_prefs, ih)
  on conflict (token_hash) do update set
    corso = excluded.corso, contingente = excluded.contingente, bio = excluded.bio, chi = excluded.chi,
    fis = excluded.fis, ufficiale = excluded.ufficiale, prefs = excluded.prefs, aggiornato = now();
end $function$;

-- 4) tolgo le funzioni e la tabella nuove (nessun dato delle risposte)
drop function if exists public.salva3(text, text, text, numeric[], numeric[], numeric[], numeric[], date, text[]);
drop function if exists public.salva_ufficiali(text, numeric[], numeric[]);
drop function if exists public.salva_nascita(text, date);
drop function if exists public.mappa_sedi(text[]);
drop function if exists public.adesso();
drop table if exists public.sedi_map;
commit;

-- Restano (puoi tenerle o toglierle quando vuoi):
--   colonne e1_*, o1_*, e2_*, o2_*, nascita in risposte; tabelle risposte_backup_20261224 e risposte_prefs_prima_sedi.
--   Per togliere le colonne nuove (PERDI i voti del secondo appello, gli ufficiali separati e le date di nascita):
--   alter table risposte drop column e1_bio, drop column e1_chi, ... drop column nascita;
