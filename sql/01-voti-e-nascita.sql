-- PASSO 1 di 2 — voti stimati/ufficiali, secondo appello, data di nascita, backup. DA ESEGUIRE A MANO in Supabase.
-- È ADDITIVO: la pagina attuale (online adesso) continua a funzionare, e anche la nuova pagina.
--   * salva, mia, classifica restano chiamabili con la stessa firma; classifica ora tiene conto di stimati/ufficiali/secondo
--     appello e restituisce un campo in più (in_bilico) che la vecchia pagina ignora.
--   * la tabella sedi_map è VUOTA: nessuna sede viene ancora unita (lo fa il passo 2, dopo il deploy della nuova pagina).
-- Voti: stimati e ufficiali separati per appello; l'ufficiale non sovrascrive lo stimato e, se c'è, vale al suo posto;
--   per ogni esame vale il voto più alto tra i due appelli (D.M. 941/2026, art. 8, c. 4), solo se >= 18.
--   Date controllate anche qui (Europe/Rome): ufficiali 1° appello dal 23/12/2026, stimati 2° appello dal 12/1/2027,
--   ufficiali 2° appello dal 22/1/2027.
-- Parità (D.M. 941/2026, art. 10, c. 3): disabilità (non raccolta) > più giovane > media più alta (nostra interpretazione:
--   media su tutti i voti inseriti, anche sotto 18). La data di nascita non esce dal database: classifica() ordina qui.
-- Nessuna riga viene cancellata o duplicata. bio/chi/fis/ufficiale restano come storico. Backup: risposte_backup_20261224.
begin;

-- 0) BACKUP e controllo
create table risposte_backup_20261224 as table risposte;
alter table risposte_backup_20261224 enable row level security;
revoke all on table risposte_backup_20261224 from public, anon, authenticated;
do $$ begin
  if (select count(*) from risposte) <> (select count(*) from risposte_backup_20261224) then
    raise exception 'backup incompleto'; end if;
end $$;

-- 1) colonne
alter table risposte
  add column e1_bio numeric check (e1_bio between 0 and 31), add column e1_chi numeric check (e1_chi between 0 and 31), add column e1_fis numeric check (e1_fis between 0 and 31),
  add column o1_bio numeric check (o1_bio between 0 and 31), add column o1_chi numeric check (o1_chi between 0 and 31), add column o1_fis numeric check (o1_fis between 0 and 31),
  add column e2_bio numeric check (e2_bio between 0 and 31), add column e2_chi numeric check (e2_chi between 0 and 31), add column e2_fis numeric check (e2_fis between 0 and 31),
  add column o2_bio numeric check (o2_bio between 0 and 31), add column o2_chi numeric check (o2_chi between 0 and 31), add column o2_fis numeric check (o2_fis between 0 and 31),
  add column nascita date check (nascita >= date '1940-01-01' and nascita <= date '2010-12-31');

-- i voti attuali sono del primo appello: ufficiali se la riga era marcata ufficiale, altrimenti stimati
update risposte set
  e1_bio = case when not ufficiale then bio end, e1_chi = case when not ufficiale then chi end, e1_fis = case when not ufficiale then fis end,
  o1_bio = case when ufficiale then bio end,     o1_chi = case when ufficiale then chi end,     o1_fis = case when ufficiale then fis end;

-- orologio: in produzione è now(); nei test lo si sostituisce per simulare le date. Non esposto all'API.
create or replace function public.adesso() returns timestamptz language sql stable set search_path to 'public' as $$ select now() $$;
revoke execute on function public.adesso() from public, anon, authenticated;

-- sedi: mappa vecchio id -> id dell'università (VUOTA in questo passo; la riempie il passo 2)
create table sedi_map (old_id text primary key, new_id text not null);
alter table sedi_map enable row level security;
revoke all on table sedi_map from public, anon, authenticated;

-- rimappa una lista di preferenze: stesso ordine, senza doppioni (vale la prima occorrenza)
create or replace function public.mappa_sedi(p text[]) returns text[]
  language sql stable set search_path to 'public' as $$
  select coalesce(array_agg(id order by ord), '{}'::text[])
  from (select coalesce(m.new_id, u.x) as id, min(u.o) as ord
        from unnest(p) with ordinality as u(x, o) left join sedi_map m on m.old_id = u.x group by 1) t
$$;
revoke execute on function public.mappa_sedi(text[]) from public, anon, authenticated;

-- 2) mia: nuovi campi (+ i vecchi, calcolati, per le pagine ancora in cache). La data di nascita NON esce mai.
create or replace function public.mia(p_token text) returns json
  language sql security definer set search_path to 'public' as $$
  select json_build_object('corso', corso, 'contingente', contingente, 'prefs', prefs,
    'e1', json_build_array(e1_bio, e1_chi, e1_fis), 'o1', json_build_array(o1_bio, o1_chi, o1_fis),
    'e2', json_build_array(e2_bio, e2_chi, e2_fis), 'o2', json_build_array(o2_bio, o2_chi, o2_fis),
    'ha_nascita', nascita is not null,
    'bio', coalesce(o1_bio, e1_bio), 'chi', coalesce(o1_chi, e1_chi), 'fis', coalesce(o1_fis, e1_fis),
    'ufficiale', (o1_bio is not null or o1_chi is not null or o1_fis is not null))
  from risposte where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex')
$$;

-- classifica: righe GIÀ ORDINATE [bio, chi, fis, ufficiale, prefs, in_bilico].
--   voto per esame (D.M. 941/2026, art. 8, c. 4: prevale automaticamente la prova col punteggio più alto, purché >= 18):
--   dentro ogni appello l'ufficiale sostituisce lo stimato (lo stimato resta salvato); poi vale il più alto dei due appelli.
--   Un secondo appello più basso o insufficiente non può mai abbassare il punteggio; il punteggio conta solo i voti >= 18.
--   ufficiale = nessuno stimato in gioco (per ogni esame: stimato assente o già sostituito dall'ufficiale)
--   ordine: punteggio, poi più giovane, poi media più alta; senza data di nascita in fondo al proprio gruppo di pari
--   in_bilico = senza data di nascita e a pari punteggio con almeno un'altra risposta
create or replace function public.classifica(p_corso text, p_contingente text) returns json
  language sql stable security definer set search_path to 'public' as $$
  with v as (
    select prefs, nascita,
      greatest(coalesce(o1_bio, e1_bio), coalesce(o2_bio, e2_bio)) as bio,
      greatest(coalesce(o1_chi, e1_chi), coalesce(o2_chi, e2_chi)) as chi,
      greatest(coalesce(o1_fis, e1_fis), coalesce(o2_fis, e2_fis)) as fis,
      (e1_bio is null or o1_bio is not null) and (e2_bio is null or o2_bio is not null)
        and (e1_chi is null or o1_chi is not null) and (e2_chi is null or o2_chi is not null)
        and (e1_fis is null or o1_fis is not null) and (e2_fis is null or o2_fis is not null) as senza_stimati
    from risposte where corso = p_corso and contingente = p_contingente),
  p as (
    select *,
      (case when bio >= 18 then 100 + bio else 0 end + case when chi >= 18 then 100 + chi else 0 end
       + case when fis >= 18 then 100 + fis else 0 end) as score,
      (select avg(x) from unnest(array[bio, chi, fis]) x) as media,
      (senza_stimati and (bio is not null or chi is not null or fis is not null)) as uff
    from v),
  q as (select *, count(*) over (partition by score) as n_pari from p)
  select coalesce(json_agg(json_build_array(bio, chi, fis, uff, prefs, (nascita is null and n_pari > 1))
           order by score desc, (nascita is null), nascita desc, media desc nulls last), '[]'::json)
  from q
$$;

-- salva3: crea o aggiorna LA risposta di quel codice (mai due). Array interi NULL = "lascia com'è".
--   stimati: sostituiti con quanto inviato; ufficiali: un valore inviato sostituisce il precedente, NULL lo lascia.
create or replace function public.salva3(
  p_token text, p_corso text, p_contingente text,
  p_e1 numeric[], p_o1 numeric[], p_e2 numeric[], p_o2 numeric[], p_nascita date, p_prefs text[]) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare th text; ih text; ip text; sale text; pr text[];
begin
  if p_token is null or length(p_token) < 24 or length(p_token) > 100 then raise exception 'token non valido'; end if;
  if (p_e1 is not null and cardinality(p_e1) <> 3) or (p_o1 is not null and cardinality(p_o1) <> 3)
     or (p_e2 is not null and cardinality(p_e2) <> 3) or (p_o2 is not null and cardinality(p_o2) <> 3) then
    raise exception 'voti non validi'; end if;
  if exists (select 1 from unnest(coalesce(p_o1, '{}')) x where x is not null)
     and adesso() < (timestamp '2026-12-23 00:00' at time zone 'Europe/Rome') then
    raise exception 'i voti ufficiali del primo appello si inseriscono dal 23 dicembre'; end if;
  if exists (select 1 from unnest(coalesce(p_e2, '{}')) x where x is not null)
     and adesso() < (timestamp '2027-01-12 00:00' at time zone 'Europe/Rome') then
    raise exception 'il secondo appello si apre il 12 gennaio'; end if;
  if exists (select 1 from unnest(coalesce(p_o2, '{}')) x where x is not null)
     and adesso() < (timestamp '2027-01-22 00:00' at time zone 'Europe/Rome') then
    raise exception 'i voti ufficiali del secondo appello si inseriscono dal 22 gennaio'; end if;
  if p_prefs is null or exists (select 1 from unnest(p_prefs) x where x is null or x !~ '^[a-z0-9-]{1,40}$') then
    raise exception 'sedi non valide'; end if;
  pr := mappa_sedi(p_prefs);
  if cardinality(pr) < 1 then raise exception 'sedi non valide'; end if;

  select s.sale into sale from segreti s where s.id = 1;
  th := encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  ip := coalesce(
    nullif(current_setting('request.headers', true), '')::json ->> 'cf-connecting-ip',
    split_part(nullif(current_setting('request.headers', true), '')::json ->> 'x-forwarded-for', ',', 1));
  ih := case when ip is null or ip = '' then null else encode(sha256(convert_to(sale || ip, 'UTF8')), 'hex') end;
  update risposte set ip_hash = null where ip_hash is not null and creato < now() - interval '24 hours';
  if not exists (select 1 from risposte where token_hash = th)
     and (select count(*) from risposte where ip_hash = ih) >= 40 then
    raise exception 'troppe risposte da questa rete, riprova domani'; end if;

  insert into risposte (token_hash, corso, contingente, prefs, ip_hash, nascita,
      e1_bio, e1_chi, e1_fis, o1_bio, o1_chi, o1_fis, e2_bio, e2_chi, e2_fis, o2_bio, o2_chi, o2_fis)
  values (th, p_corso, p_contingente, pr, ih, p_nascita,
      p_e1[1], p_e1[2], p_e1[3], p_o1[1], p_o1[2], p_o1[3], p_e2[1], p_e2[2], p_e2[3], p_o2[1], p_o2[2], p_o2[3])
  on conflict (token_hash) do update set
    corso = excluded.corso, contingente = excluded.contingente, prefs = excluded.prefs, aggiornato = now(),
    nascita = coalesce(excluded.nascita, risposte.nascita),
    e1_bio = case when p_e1 is null then risposte.e1_bio else excluded.e1_bio end,
    e1_chi = case when p_e1 is null then risposte.e1_chi else excluded.e1_chi end,
    e1_fis = case when p_e1 is null then risposte.e1_fis else excluded.e1_fis end,
    e2_bio = case when p_e2 is null then risposte.e2_bio else excluded.e2_bio end,
    e2_chi = case when p_e2 is null then risposte.e2_chi else excluded.e2_chi end,
    e2_fis = case when p_e2 is null then risposte.e2_fis else excluded.e2_fis end,
    o1_bio = coalesce(excluded.o1_bio, risposte.o1_bio), o1_chi = coalesce(excluded.o1_chi, risposte.o1_chi), o1_fis = coalesce(excluded.o1_fis, risposte.o1_fis),
    o2_bio = coalesce(excluded.o2_bio, risposte.o2_bio), o2_chi = coalesce(excluded.o2_chi, risposte.o2_chi), o2_fis = coalesce(excluded.o2_fis, risposte.o2_fis);
end $$;

-- salva (firma di sempre, per le pagine ancora in cache): scrive solo il primo appello, come stimato o ufficiale
create or replace function public.salva(p_token text, p_corso text, p_contingente text, p_bio numeric, p_chi numeric, p_fis numeric, p_ufficiale boolean, p_prefs text[]) returns void
  language sql security definer set search_path to 'public' as $$
  select public.salva3(p_token, p_corso, p_contingente,
    case when coalesce(p_ufficiale, false) then null else array[p_bio, p_chi, p_fis] end,
    case when coalesce(p_ufficiale, false) then array[p_bio, p_chi, p_fis] else null end,
    null, null, null, p_prefs)
$$;

-- salva_ufficiali: la pagina del link personale. Aggiorna SOLO i voti ufficiali di una risposta esistente.
create or replace function public.salva_ufficiali(p_token text, p_o1 numeric[], p_o2 numeric[]) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare th text; n int;
begin
  if p_token is null or length(p_token) < 24 or length(p_token) > 100 then raise exception 'token non valido'; end if;
  if (p_o1 is not null and cardinality(p_o1) <> 3) or (p_o2 is not null and cardinality(p_o2) <> 3) then raise exception 'voti non validi'; end if;
  if exists (select 1 from unnest(coalesce(p_o1, '{}')) x where x is not null)
     and adesso() < (timestamp '2026-12-23 00:00' at time zone 'Europe/Rome') then
    raise exception 'i voti ufficiali del primo appello si inseriscono dal 23 dicembre'; end if;
  if exists (select 1 from unnest(coalesce(p_o2, '{}')) x where x is not null)
     and adesso() < (timestamp '2027-01-22 00:00' at time zone 'Europe/Rome') then
    raise exception 'i voti ufficiali del secondo appello si inseriscono dal 22 gennaio'; end if;
  th := encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  update risposte set
    o1_bio = coalesce(p_o1[1], o1_bio), o1_chi = coalesce(p_o1[2], o1_chi), o1_fis = coalesce(p_o1[3], o1_fis),
    o2_bio = coalesce(p_o2[1], o2_bio), o2_chi = coalesce(p_o2[2], o2_chi), o2_fis = coalesce(p_o2[3], o2_fis),
    aggiornato = now()
  where token_hash = th;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'nessuna risposta da aggiornare'; end if;
end $$;

-- salva_nascita: per chi ha già una risposta. Non crea righe; la data non viene mai restituita.
create or replace function public.salva_nascita(p_token text, p_nascita date) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare n int;
begin
  if p_token is null or length(p_token) < 24 or length(p_token) > 100 then raise exception 'token non valido'; end if;
  if p_nascita is null or p_nascita < date '1940-01-01' or p_nascita > date '2010-12-31' then raise exception 'data di nascita non valida'; end if;
  update risposte set nascita = p_nascita, aggiornato = now() where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex');
  get diagnostics n = row_count;
  if n = 0 then raise exception 'nessuna risposta da aggiornare'; end if;
end $$;

-- cancella: "Cancella la mia risposta" toglie la persona anche da OGNI copia di backup (se esiste), così non può tornare
-- né con un ripristino né dopo un rollback. Le copie sono: risposte_backup_20261224 (passo 1) e risposte_prefs_prima_sedi (passo 2).
-- ATTENZIONE: questa funzione NON va riportata alla versione originale nemmeno nel rollback (vedi 99-rollback.sql).
create or replace function public.cancella(p_token text) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare th text := encode(sha256(convert_to(p_token, 'UTF8')), 'hex'); t text;
begin
  delete from risposte where token_hash = th;
  foreach t in array array['risposte_backup_20261224', 'risposte_prefs_prima_sedi'] loop
    if to_regclass('public.' || t) is not null then
      execute format('delete from public.%I where token_hash = $1', t) using th;
    end if;
  end loop;
end $$;

-- controlli finali: stesso numero di righe del backup, nessuna preferenza vuota
do $$ begin
  if (select count(*) from risposte) <> (select count(*) from risposte_backup_20261224) then raise exception 'righe cambiate'; end if;
  if exists (select 1 from risposte where cardinality(prefs) < 1) then raise exception 'preferenze vuote'; end if;
end $$;
commit;

-- Verifiche dopo l'esecuzione (solo lettura):
--   select count(*) from risposte; select count(*) from risposte_backup_20261224;
--   select count(*) filter (where r.prefs <> b.prefs) as rimappate from risposte r join risposte_backup_20261224 b using (token_hash);
-- Ripristino (solo se serve): il backup contiene tutte le righe com'erano (ma, essendo una copia, senza chiave primaria
--   né permessi). Le colonne storiche bio/chi/fis/ufficiale non vengono toccate, quindi basta riportare le vecchie
--   funzioni salva/mia/classifica e ripristinare le preferenze:
--   update risposte r set prefs = b.prefs from risposte_backup_20261224 b where b.token_hash = r.token_hash;
