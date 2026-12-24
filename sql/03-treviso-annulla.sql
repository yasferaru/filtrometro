-- ANNULLA il passo 3 (Treviso di nuovo unita a Padova). Non cancella righe. Usalo solo se serve.
-- Riporta le preferenze al backup di prima del passo 3 per chi non ha salvato nulla da allora (stesso "aggiornato");
-- per gli altri resta com'è (l'id padova-treviso viene comunque unito a padova dalla mappa e dal proxy).
begin;
do $$ begin
  if to_regclass('public.risposte_prefs_prima_treviso') is null then raise exception 'passo 3 non eseguito'; end if;
  if exists (select 1 from sedi_map where old_id = 'padova-treviso') then raise exception 'passo 3 già annullato'; end if;
end $$;
insert into sedi_map (old_id, new_id) values ('padova-treviso', 'padova');
update risposte r set prefs = b.prefs from risposte_prefs_prima_treviso b
  where b.token_hash = r.token_hash and r.aggiornato = b.aggiornato and r.prefs <> b.prefs;
commit;
-- cancella() resta la versione del passo 3 (cancella anche dai backup): non va riportata indietro.
