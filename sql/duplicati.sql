-- Solo lettura. Aiuta a individuare risposte che sono PROBABILMENTE della stessa persona
-- (chi ha perso il codice e ha risposto di nuovo). Non cancella né modifica nulla, e non decide niente:
-- due persone diverse possono avere gli stessi voti e le stesse sedi. Da usare DOPO il passo 1.
-- (Prima del passo 1: sostituisci i tre voti con bio, chi, fis.)
with r as (
  select token_hash, corso, contingente, prefs, creato, aggiornato,
         coalesce(o1_bio, e1_bio) b1, coalesce(o1_chi, e1_chi) c1, coalesce(o1_fis, e1_fis) f1,
         coalesce(o2_bio, e2_bio) b2, coalesce(o2_chi, e2_chi) c2, coalesce(o2_fis, e2_fis) f2
  from risposte),
g as (
  select corso, contingente, b1, c1, f1, b2, c2, f2, prefs,
         count(*) as righe, min(creato) as prima, max(creato) as ultima,
         max(creato) - min(creato) as distanza
  from r group by corso, contingente, b1, c1, f1, b2, c2, f2, prefs having count(*) > 1)
select corso, contingente, b1, c1, f1, b2, c2, f2,
       cardinality(prefs) as n_sedi, prefs[1] as prima_sede, righe, prima, ultima, distanza,
       -- più sedi in comune e più tempo tra le due risposte = più probabile che sia la stessa persona che ha rifatto la risposta
       case when cardinality(prefs) >= 3 and distanza > interval '10 minutes' then 'molto probabile'
            when cardinality(prefs) >= 2 then 'probabile' else 'poco informativo' end as sospetto
from g
order by (cardinality(prefs) >= 3 and distanza > interval '10 minutes') desc, righe desc, prima;
-- Riepilogo (esegui a parte): quante righe sono in gruppi sospetti
--   select count(*) as righe_in_gruppi_sospetti from risposte r where exists (
--     select 1 from risposte q where q.token_hash <> r.token_hash and q.corso=r.corso and q.contingente=r.contingente and q.prefs=r.prefs
--       and coalesce(q.o1_bio,q.e1_bio) is not distinct from coalesce(r.o1_bio,r.e1_bio)
--       and coalesce(q.o1_chi,q.e1_chi) is not distinct from coalesce(r.o1_chi,r.e1_chi)
--       and coalesce(q.o1_fis,q.e1_fis) is not distinct from coalesce(r.o1_fis,r.e1_fis));
