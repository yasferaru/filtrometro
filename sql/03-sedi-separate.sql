-- PASSO 3 — Medicina: le sedi che su Universitaly sono scelte separate tornano separate. DA ESEGUIRE A MANO dopo il deploy della nuova pagina.
-- Restano unite SOLO: Sapienza Policlinico (canali A-D), Padova città (MED 1-4), le sedi di Milano Statale (come prima: Torino e le altre non cambiano).
-- Tornano separate (19 id): Sapienza HT, Sant'Andrea (riga "ROMA" da 266 posti), Polo Pontino (Latina), Rieti; Treviso; Taranto; Crotone;
-- Messina MedBioTec; Palermo MedIT; Caltanissetta e Caltanissetta MedIT; Terni; Federico II MediTec Napoli e MediTec Benevento;
-- Caserta e Castel Volturno; Novara e Alessandria; Verona indirizzo tecnologico. Odontoiatria e Veterinaria non cambiano.
-- Cosa fa:
--   1) copia le preferenze attuali in risposte_prefs_prima_sedi3 (non leggibile dall'API pubblica);
--   2) toglie quei 19 id da sedi_map: da ora in poi non vengono più uniti;
--   3) ripristina le scelte originali SOLO per chi, rispetto al backup del passo 2 (risposte_prefs_prima_sedi), non ha cambiato le preferenze
--      da allora (uguali al rimappato del passo 2). Si riparte dalle preferenze originali con la mappa nuova: stesso ordine, nessun doppione.
--   4) cancella() toglie la persona anche da questo nuovo backup (e dagli altri due).
-- Non cancella e non aggiunge righe di risposte: cambia solo prefs, e solo delle righe del punto 3 (aggiornato non cambia).
-- Prima di eseguirlo puoi contare quante righe cambieranno con sql/03-sedi-separate-conta.sql (sola lettura).
begin;

do $$ begin
  if to_regclass('public.risposte_prefs_prima_sedi') is null then raise exception 'manca risposte_prefs_prima_sedi: il passo 2 non è stato eseguito'; end if;
  if to_regclass('public.risposte_prefs_prima_sedi3') is not null then raise exception 'risposte_prefs_prima_sedi3 esiste già: passo 3 già eseguito?'; end if;
  if not exists (select 1 from sedi_map where old_id = 'padova-treviso') then raise exception 'padova-treviso non è in sedi_map: passo 3 già eseguito?'; end if;
end $$;

-- 1) backup
create table risposte_prefs_prima_sedi3 as select token_hash, prefs, aggiornato from risposte;
alter table risposte_prefs_prima_sedi3 enable row level security;
revoke all on table risposte_prefs_prima_sedi3 from public, anon, authenticated;

-- 2+3) chi ripristinare: calcolato con la mappa ATTUALE (ancora tutto unito), poi si cambia la mappa e si rimappa l'originale
create temp table _da_ripristinare on commit drop as
  select r.token_hash
  from risposte r join risposte_prefs_prima_sedi p using (token_hash)
  where r.prefs = mappa_sedi(p.prefs);

delete from sedi_map where old_id in (
    'bari-taranto',
    'campania-vanvitelli-caserta',
    'campania-vanvitelli-castel-volturno',
    'catanzaro-crotone',
    'messina-messina-biotecnologico-medbiotec',
    'napoli-federico-ii-benevento-indirizzo-t',
    'napoli-federico-ii-napoli-indirizzo-tecn',
    'padova-treviso',
    'palermo-caltanissetta-medicina',
    'palermo-caltanissetta-medit',
    'palermo-palermo-medit',
    'perugia-terni',
    'piemonte-orientale-alessandria',
    'piemonte-orientale-novara',
    'roma-la-sapienza-latina-e',
    'roma-la-sapienza-rieti-g',
    'roma-la-sapienza-roma-ht',
    'roma-la-sapienza-roma-riga-senza-lettera',
    'verona-verona-indirizzo-tecnologico');

update risposte r set prefs = mappa_sedi(p.prefs)
from risposte_prefs_prima_sedi p
where p.token_hash = r.token_hash
  and r.token_hash in (select token_hash from _da_ripristinare)
  and r.prefs is distinct from mappa_sedi(p.prefs);

-- 4) cancella: ora anche dal nuovo backup (e, come prima, dagli altri due)
create or replace function public.cancella(p_token text) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare th text := encode(sha256(convert_to(p_token, 'UTF8')), 'hex'); t text;
begin
  delete from risposte where token_hash = th;
  foreach t in array array['risposte_backup_20261224', 'risposte_prefs_prima_sedi', 'risposte_prefs_prima_sedi3'] loop
    if to_regclass('public.' || t) is not null then
      execute format('delete from public.%I where token_hash = $1', t) using th;
    end if;
  end loop;
end $$;

-- controlli: stesse righe, nessuna preferenza vuota o con doppioni, id tutti noti alla mappa, e cambiate solo le righe previste
do $$ declare cambiate int; begin
  if (select count(*) from risposte) <> (select count(*) from risposte_prefs_prima_sedi3) then raise exception 'righe cambiate'; end if;
  if exists (select 1 from risposte where cardinality(prefs) < 1
             or (select count(distinct x) from unnest(prefs) x) <> cardinality(prefs)) then raise exception 'preferenze vuote o con doppioni'; end if;
  select count(*) into cambiate from risposte r join risposte_prefs_prima_sedi3 b using (token_hash) where r.prefs <> b.prefs;
  if exists (select 1 from risposte r join risposte_prefs_prima_sedi3 b using (token_hash)
             where r.prefs <> b.prefs and r.token_hash not in (select token_hash from _da_ripristinare)) then raise exception 'cambiata una riga non prevista'; end if;
  raise notice 'Scelte separate ripristinate per % persone', cambiate;
end $$;
commit;

-- Verifiche (sola lettura):
--   select count(*) as cambiate from risposte r join risposte_prefs_prima_sedi3 b using (token_hash) where r.prefs <> b.prefs;
--   select count(*) from sedi_map;   -- deve essere 28
