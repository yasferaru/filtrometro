-- ANNULLA il passo 3 (le sedi tornano unite per università). Non cancella righe. Usalo solo se serve.
-- Riporta le preferenze al backup di prima del passo 3 per chi non ha salvato nulla da allora (stesso "aggiornato");
-- per gli altri resta com'è (gli id vecchi vengono comunque uniti dalla mappa e dal proxy).
begin;
do $$ begin
  if to_regclass('public.risposte_prefs_prima_sedi3') is null then raise exception 'passo 3 non eseguito'; end if;
  if exists (select 1 from sedi_map where old_id = 'padova-treviso') then raise exception 'passo 3 già annullato'; end if;
end $$;
insert into sedi_map (old_id, new_id) values
  ('bari-taranto','bari'),
  ('campania-vanvitelli-caserta','campania-vanvitelli'),
  ('campania-vanvitelli-castel-volturno','campania-vanvitelli'),
  ('catanzaro-crotone','catanzaro'),
  ('messina-messina-biotecnologico-medbiotec','messina'),
  ('napoli-federico-ii-benevento-indirizzo-t','federico-ii'),
  ('napoli-federico-ii-napoli-indirizzo-tecn','federico-ii'),
  ('padova-treviso','padova'),
  ('palermo-caltanissetta-medicina','palermo'),
  ('palermo-caltanissetta-medit','palermo'),
  ('palermo-palermo-medit','palermo'),
  ('perugia-terni','perugia'),
  ('piemonte-orientale-alessandria','piemonte-orientale'),
  ('piemonte-orientale-novara','piemonte-orientale'),
  ('roma-la-sapienza-latina-e','roma-la-sapienza'),
  ('roma-la-sapienza-rieti-g','roma-la-sapienza'),
  ('roma-la-sapienza-roma-ht','roma-la-sapienza'),
  ('roma-la-sapienza-roma-riga-senza-lettera','roma-la-sapienza'),
  ('verona-verona-indirizzo-tecnologico','verona');
update risposte r set prefs = b.prefs from risposte_prefs_prima_sedi3 b
  where b.token_hash = r.token_hash and r.aggiornato = b.aggiornato and r.prefs <> b.prefs;
commit;
-- cancella() resta la versione del passo 3 (cancella anche dai backup): non va riportata indietro.
-- NB: la pagina di questa versione mostra le sedi separate: dopo l'annullo serve anche il deploy della pagina precedente.
