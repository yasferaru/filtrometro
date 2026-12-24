-- PRIMA di eseguire il passo 1: controllo di sola lettura. Non modifica nulla.
-- Incolla tutto nel SQL editor e mandami il risultato (una sola riga JSON).
-- "pronto" è true solo se nessuna delle cose che i passi 1 e 2 creano esiste già (bozze precedenti incluse).
select json_build_object(
  'pronto', not exists (select 1 from information_schema.columns where table_schema='public' and table_name='risposte'
                         and column_name in ('e1_bio','o1_bio','e2_bio','o2_bio','nascita','bio2','chi2','fis2','ufficiale2'))
        and not exists (select 1 from pg_proc p where p.pronamespace='public'::regnamespace
                         and p.proname in ('salva2','salva3','salva_ufficiali','salva_nascita','adesso','mappa_sedi'))
        and to_regclass('public.risposte_backup_20261224') is null
        and to_regclass('public.sedi_map') is null
        and to_regclass('public.risposte_prefs_prima_sedi') is null,
  'colonne_di_risposte', (select json_agg(column_name order by ordinal_position) from information_schema.columns where table_schema='public' and table_name='risposte'),
  'funzioni_in_public', (select json_agg(proname order by proname) from pg_proc where pronamespace='public'::regnamespace),
  'tabelle_in_public', (select json_agg(table_name order by table_name) from information_schema.tables where table_schema='public'),
  'righe', (select count(*) from risposte),
  'righe_ufficiali', (select count(*) from risposte where ufficiale),
  'rls_risposte', (select relrowsecurity from pg_class where oid='public.risposte'::regclass),
  'anon_legge_risposte', has_table_privilege('anon','public.risposte','select')
) as controllo;
