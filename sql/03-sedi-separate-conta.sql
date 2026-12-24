-- Sola lettura. Da eseguire PRIMA di sql/03-sedi-separate.sql: quante righe cambieranno e quante no. Non modifica nulla.
-- (Funziona solo dopo i passi 1 e 2. Chi ha cancellato la risposta non compare: cancella() lo toglie anche dai backup.)
-- "separati" = i 19 id che tornano separati; "ambigui" = gli id unificati che ora coprono più scelte (valgono solo per Medicina).
with sep(id) as (values ('bari-taranto'),('campania-vanvitelli-caserta'),('campania-vanvitelli-castel-volturno'),('catanzaro-crotone'),('messina-messina-biotecnologico-medbiotec'),('napoli-federico-ii-benevento-indirizzo-t'),('napoli-federico-ii-napoli-indirizzo-tecn'),('padova-treviso'),('palermo-caltanissetta-medicina'),('palermo-caltanissetta-medit'),('palermo-palermo-medit'),('perugia-terni'),('piemonte-orientale-alessandria'),('piemonte-orientale-novara'),('roma-la-sapienza-latina-e'),('roma-la-sapienza-rieti-g'),('roma-la-sapienza-roma-ht'),('roma-la-sapienza-roma-riga-senza-lettera'),('verona-verona-indirizzo-tecnologico')),
amb(id) as (values ('bari'),('campania-vanvitelli'),('catanzaro'),('federico-ii'),('messina'),('padova'),('palermo'),('perugia'),('roma-la-sapienza'),('verona')),
b as (
  select r.token_hash, r.corso, r.prefs as ora, r.aggiornato as agg_ora, p.prefs as originali, p.aggiornato as agg_prima_sedi,
         exists (select 1 from unnest(p.prefs) x join sep on sep.id = x) as aveva_separati,
         (r.prefs = mappa_sedi(p.prefs)) as invariate
  from risposte r join risposte_prefs_prima_sedi p using (token_hash))
select json_build_object(
  'righe_totali', (select count(*) from risposte),
  'righe_nel_backup_del_passo_2', (select count(*) from b),
  'righe_create_dopo_il_passo_2', (select count(*) from risposte) - (select count(*) from b),
  'avevano_almeno_una_sede_da_separare_nelle_preferenze_originali', (select count(*) from b where aveva_separati),
  'CAMBIERANNO (preferenze invariate dal passo 2)', (select count(*) from b where aveva_separati and invariate),
  '  di cui mai toccate da allora', (select count(*) from b where aveva_separati and invariate and agg_ora = agg_prima_sedi),
  '  di cui risalvate (stesse preferenze, ma aggiornate: es. data di nascita o voti ufficiali)', (select count(*) from b where aveva_separati and invariate and agg_ora <> agg_prima_sedi),
  'NON RIPRISTINABILI (avevano una sede da separare ma hanno cambiato le preferenze: restano come sono)', (select count(*) from b where aveva_separati and not invariate),
  'create dopo il passo 2 con una sede unificata ambigua (Medicina): non si sa quale intendessero, restano come sono', (select count(*) from risposte r where r.corso = 'med' and not exists (select 1 from risposte_prefs_prima_sedi p where p.token_hash = r.token_hash) and exists (select 1 from unnest(r.prefs) x join amb on amb.id = x)),
  'con "piemonte-orientale" (id che non esiste più: Novara e Alessandria sono separate) e non ripristinabili: dovranno riscegliere', (select count(*) from risposte r where 'piemonte-orientale' = any (r.prefs) and not exists (select 1 from b where b.token_hash = r.token_hash and b.invariate))
) as conteggi;
