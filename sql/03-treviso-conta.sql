-- Sola lettura. Da eseguire PRIMA di sql/03-treviso.sql: quante righe cambieranno e quante no. Non modifica nulla.
-- (Funziona solo dopo i passi 1 e 2. Chi ha cancellato la risposta non compare: cancella() lo toglie anche dai backup.)
with b as (
  select r.token_hash, r.prefs as ora, r.aggiornato as agg_ora, p.prefs as originali, p.aggiornato as agg_prima_sedi,
         ('padova-treviso' = any (p.prefs)) as aveva_treviso
  from risposte r join risposte_prefs_prima_sedi p using (token_hash))
select json_build_object(
  'righe_totali', (select count(*) from risposte),
  'righe_nel_backup_del_passo_2', (select count(*) from b),
  'righe_create_dopo_il_passo_2', (select count(*) from risposte) - (select count(*) from b),
  'avevano_treviso_nelle_preferenze_originali', (select count(*) from b where aveva_treviso),
  'CAMBIERANNO (preferenze invariate dal passo 2)', (select count(*) from b where aveva_treviso and ora = mappa_sedi(originali)),
  '  di cui mai toccate da allora', (select count(*) from b where aveva_treviso and ora = mappa_sedi(originali) and agg_ora = agg_prima_sedi),
  '  di cui risalvate (stesse preferenze, ma aggiornate: es. data di nascita o voti ufficiali)', (select count(*) from b where aveva_treviso and ora = mappa_sedi(originali) and agg_ora <> agg_prima_sedi),
  'NON RIPRISTINABILI (avevano Treviso ma hanno cambiato le preferenze: restano come sono)', (select count(*) from b where aveva_treviso and ora <> mappa_sedi(originali)),
  'create dopo il passo 2 con "padova": non si sa se intendessero Padova o Treviso, restano come sono', (select count(*) from risposte r where 'padova' = any (r.prefs) and not exists (select 1 from risposte_prefs_prima_sedi p where p.token_hash = r.token_hash))
) as conteggi;
