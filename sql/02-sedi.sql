-- PASSO 2 di 2 — una scelta per università. DA ESEGUIRE DOPO il deploy della nuova pagina (e dopo il passo 1).
-- Riempie sedi_map e rimappa le preferenze già salvate: stesso ordine, senza doppioni. Non cancella righe.
-- Bologna, Forlì e Ravenna restano separate; Milano Statale e Bicocca sono università diverse.
-- Prima copia le preferenze attuali in risposte_prefs_prima_sedi (non leggibile dall'API pubblica).
begin;
create table risposte_prefs_prima_sedi as select token_hash, prefs, aggiornato from risposte;
alter table risposte_prefs_prima_sedi enable row level security;
revoke all on table risposte_prefs_prima_sedi from public, anon, authenticated;
do $$ begin
  if (select count(*) from risposte) <> (select count(*) from risposte_prefs_prima_sedi) then raise exception 'copia incompleta'; end if;
  if (select count(*) from sedi_map) <> 0 then raise exception 'sedi_map non è vuota: passo 2 già eseguito?'; end if;
end $$;

insert into sedi_map (old_id, new_id) values
  ('bari-bari','bari'),
  ('bari-taranto','bari'),
  ('campania-vanvitelli-caserta','campania-vanvitelli'),
  ('campania-vanvitelli-castel-volturno','campania-vanvitelli'),
  ('campania-vanvitelli-napoli','campania-vanvitelli'),
  ('catanzaro-catanzaro','catanzaro'),
  ('catanzaro-crotone','catanzaro'),
  ('napoli-federico-ii-benevento-indirizzo-t','federico-ii'),
  ('napoli-federico-ii-napoli','federico-ii'),
  ('napoli-federico-ii-napoli-indirizzo-tecn','federico-ii'),
  ('napoli-federico-ii-napoli-medicina','federico-ii'),
  ('messina-messina','messina'),
  ('messina-messina-biotecnologico-medbiotec','messina'),
  ('messina-messina-medicina','messina'),
  ('milano-statale-lodi','milano-statale'),
  ('milano-statale-milano','milano-statale'),
  ('milano-statale-polo-centrale','milano-statale'),
  ('milano-statale-polo-san-paolo','milano-statale'),
  ('milano-statale-polo-vialba','milano-statale'),
  ('padova-legnaro','padova'),
  ('padova-padova','padova'),
  ('padova-padova-med-2','padova'),
  ('padova-padova-med-3','padova'),
  ('padova-padova-med-4','padova'),
  ('padova-treviso','padova'),
  ('palermo-caltanissetta-medicina','palermo'),
  ('palermo-caltanissetta-medit','palermo'),
  ('palermo-palermo','palermo'),
  ('palermo-palermo-medicina','palermo'),
  ('palermo-palermo-medit','palermo'),
  ('perugia-perugia','perugia'),
  ('perugia-terni','perugia'),
  ('piemonte-orientale-alessandria','piemonte-orientale'),
  ('piemonte-orientale-novara','piemonte-orientale'),
  ('roma-la-sapienza-latina-e','roma-la-sapienza'),
  ('roma-la-sapienza-rieti-g','roma-la-sapienza'),
  ('roma-la-sapienza-roma','roma-la-sapienza'),
  ('roma-la-sapienza-roma-a','roma-la-sapienza'),
  ('roma-la-sapienza-roma-b','roma-la-sapienza'),
  ('roma-la-sapienza-roma-c','roma-la-sapienza'),
  ('roma-la-sapienza-roma-d','roma-la-sapienza'),
  ('roma-la-sapienza-roma-ht','roma-la-sapienza'),
  ('roma-la-sapienza-roma-riga-senza-lettera','roma-la-sapienza'),
  ('torino-grugliasco','torino'),
  ('torino-torino','torino'),
  ('verona-verona','verona'),
  ('verona-verona-indirizzo-tecnologico','verona');
update risposte set prefs = mappa_sedi(prefs) where prefs is distinct from mappa_sedi(prefs);


do $$ begin
  if (select count(*) from risposte) <> (select count(*) from risposte_prefs_prima_sedi) then raise exception 'righe cambiate'; end if;
  if exists (select 1 from risposte where cardinality(prefs) < 1) then raise exception 'preferenze vuote'; end if;
end $$;
commit;

-- Verifiche (solo lettura):
--   select count(*) filter (where r.prefs <> p.prefs) as rimappate, count(*) as totale from risposte r join risposte_prefs_prima_sedi p using (token_hash);
