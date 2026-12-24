-- PASSO 3 — Treviso torna una scelta separata da Padova (solo Medicina). DA ESEGUIRE A MANO dopo il deploy della nuova pagina.
-- Su Universitaly Padova e Treviso sono due scelte diverse (D.M. 1004/2026, tabelle posti UE ed extra UE).
-- Cosa fa:
--   1) copia le preferenze attuali in risposte_prefs_prima_treviso (non leggibile dall'API pubblica);
--   2) toglie padova-treviso da sedi_map, così da ora in poi Treviso non viene più unita a Padova;
--   3) ripristina Treviso SOLO per chi, nel backup del passo 2 (risposte_prefs_prima_sedi), aveva padova-treviso e da allora
--      non ha cambiato le preferenze (uguali al rimappato del passo 2). Si riparte dalle preferenze originali, con la mappa
--      nuova: stesso ordine, nessun doppione. Le altre unioni (Padova città, Roma, ecc.) restano.
--   4) cancella() toglie la persona anche da questo nuovo backup.
-- Non cancella e non aggiunge righe di risposte: cambia solo prefs, e solo delle righe del punto 3 (aggiornato non cambia).
-- Prima di eseguirlo puoi contare quante righe cambieranno con sql/03-treviso-conta.sql (sola lettura).
begin;

do $$ begin
  if to_regclass('public.risposte_prefs_prima_sedi') is null then raise exception 'manca risposte_prefs_prima_sedi: il passo 2 non è stato eseguito'; end if;
  if not exists (select 1 from sedi_map where old_id = 'padova-treviso') then raise exception 'padova-treviso non è in sedi_map: passo 3 già eseguito?'; end if;
end $$;

-- 1) backup
create table risposte_prefs_prima_treviso as select token_hash, prefs, aggiornato from risposte;
alter table risposte_prefs_prima_treviso enable row level security;
revoke all on table risposte_prefs_prima_treviso from public, anon, authenticated;

-- 2+3) chi ripristinare: calcolato con la mappa ATTUALE (Treviso ancora unita), poi si cambia la mappa e si rimappa l'originale
create temp table _treviso_da_ripristinare on commit drop as
  select r.token_hash
  from risposte r join risposte_prefs_prima_sedi p using (token_hash)
  where 'padova-treviso' = any (p.prefs) and r.prefs = mappa_sedi(p.prefs);

delete from sedi_map where old_id = 'padova-treviso';

update risposte r set prefs = mappa_sedi(p.prefs)
from risposte_prefs_prima_sedi p
where p.token_hash = r.token_hash and r.token_hash in (select token_hash from _treviso_da_ripristinare);

-- 4) cancella: ora anche dal nuovo backup (e, come prima, dagli altri due)
create or replace function public.cancella(p_token text) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare th text := encode(sha256(convert_to(p_token, 'UTF8')), 'hex'); t text;
begin
  delete from risposte where token_hash = th;
  foreach t in array array['risposte_backup_20261224', 'risposte_prefs_prima_sedi', 'risposte_prefs_prima_treviso'] loop
    if to_regclass('public.' || t) is not null then
      execute format('delete from public.%I where token_hash = $1', t) using th;
    end if;
  end loop;
end $$;

-- controlli: stesse righe, nessuna preferenza vuota o con doppioni, e sono cambiate solo le righe previste
do $$ declare previste int; cambiate int; begin
  if (select count(*) from risposte) <> (select count(*) from risposte_prefs_prima_treviso) then raise exception 'righe cambiate'; end if;
  if exists (select 1 from risposte where cardinality(prefs) < 1
             or (select count(distinct x) from unnest(prefs) x) <> cardinality(prefs)) then raise exception 'preferenze vuote o con doppioni'; end if;
  select count(*) into previste from _treviso_da_ripristinare;
  select count(*) into cambiate from risposte r join risposte_prefs_prima_treviso b using (token_hash) where r.prefs <> b.prefs;
  if cambiate <> previste then raise exception 'cambiate % righe invece di %', cambiate, previste; end if;
  raise notice 'Treviso ripristinata per % persone', cambiate;
end $$;
commit;

-- Verifiche (sola lettura):
--   select count(*) as cambiate from risposte r join risposte_prefs_prima_treviso b using (token_hash) where r.prefs <> b.prefs;
--   select count(*) as con_treviso from risposte where 'padova-treviso' = any (prefs);
