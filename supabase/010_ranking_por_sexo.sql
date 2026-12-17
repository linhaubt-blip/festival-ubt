-- 010: ranking separado entre masculino e feminino (exceto Semente e Broto, que seguem únicos)
-- Rode uma vez no SQL Editor do Supabase (depois do 009).
-- Nova coluna "divisao" nos rankings: 'M', 'F' ou 'U' (único, para Semente e Broto).

drop view if exists ranking_equipes;
drop view if exists ranking_equipes_etapa;
drop view if exists ranking_geral;
drop view if exists ranking_etapa;

create view ranking_etapa as
with base as (
  select e.id, e.nome, e.unidade_id, e.categoria, e.categoria_adulta, e.sexo, e.equipe_id,
         b.etapa_id, b.tipo, l.pontos, l.resultado, l.agarras
  from lancamentos l
  join escaladores e on e.id = l.escalador_id
  join boulders b on b.id = l.boulder_id
  where b.etapa_id is not null
),
linhas as (
  -- ranking da própria categoria (adultos ignoram boulders Kids; Kids somam todos)
  select etapa_id, id, nome, unidade_id, categoria as ranking, sexo, equipe_id,
         case when eh_kids(categoria) or tipo <> 'kids' then pontos end as pontos,
         case when eh_kids(categoria) or tipo <> 'kids' then resultado end as resultado,
         case when eh_kids(categoria) or tipo <> 'kids' then agarras end as agarras
  from base
  union all
  -- crianças que também participam do ranking adulto (sem boulders Kids)
  select etapa_id, id, nome, unidade_id, categoria_adulta, sexo, equipe_id,
         case when tipo <> 'kids' then pontos end,
         case when tipo <> 'kids' then resultado end,
         case when tipo <> 'kids' then agarras end
  from base where eh_kids(categoria) and categoria_adulta is not null
),
agg as (
  select etapa_id, id, nome, unidade_id, ranking, sexo, equipe_id,
         case when eh_kids(ranking) then 'U' else sexo end     as divisao,
         coalesce(sum(pontos), 0)                              as pontos,
         count(*) filter (where resultado = 'top1')            as tops_1a,
         count(*) filter (where resultado in ('top1','top2'))  as tops,
         coalesce(sum(agarras), 0)                             as movimentos_sem_top
  from linhas
  group by etapa_id, id, nome, unidade_id, ranking, sexo, equipe_id
  having count(resultado) > 0
),
pos as (
  select agg.*, rank() over (partition by etapa_id, ranking, divisao
           order by pontos desc, tops_1a desc, tops desc, movimentos_sem_top desc)::int as posicao
  from agg
)
select pos.*, coalesce(pc.pontos, 0) as pontos_ranking
from pos left join pontos_colocacao pc on pc.posicao = pos.posicao;

create view ranking_geral as
select r.id, r.nome, r.unidade_id, r.ranking, r.divisao, r.equipe_id,
       sum(r.pontos_ranking)::int as pontos_ranking,
       sum(r.pontos)              as pontos,
       count(*)::int              as etapas
from ranking_etapa r join etapas e on e.id = r.etapa_id
where e.conta_geral
group by r.id, r.nome, r.unidade_id, r.ranking, r.divisao, r.equipe_id;

create view ranking_equipes_etapa as
select r.etapa_id, t.id, t.nome, t.unidade_id,
       sum(r.pontos * (1 + case
         when r.ranking = 'comecei_ontem'     and r.sexo = 'M' then 1.20
         when r.ranking = 'comecei_ontem'     and r.sexo = 'F' then 1.50
         when r.ranking = 'ja_sou_da_galera'  and r.sexo = 'M' then 0.50
         when r.ranking = 'ja_sou_da_galera'  and r.sexo = 'F' then 1.00
         when r.ranking = 'sapatilha_de_ouro' and r.sexo = 'M' then 0.00
         when r.ranking = 'sapatilha_de_ouro' and r.sexo = 'F' then 0.80
         else 0 end)) as pontos,
       count(distinct r.id)::int as integrantes
from ranking_etapa r join equipes t on t.id = r.equipe_id
where r.ranking in ('comecei_ontem','ja_sou_da_galera','sapatilha_de_ouro')
group by r.etapa_id, t.id, t.nome, t.unidade_id;

create view ranking_equipes as
select q.id, q.nome, q.unidade_id, sum(q.pontos) as pontos, max(q.integrantes) as integrantes, count(*)::int as etapas
from ranking_equipes_etapa q join etapas e on e.id = q.etapa_id
where e.conta_geral
group by q.id, q.nome, q.unidade_id;

revoke all on ranking_etapa, ranking_geral, ranking_equipes_etapa, ranking_equipes from anon, authenticated;
grant select (etapa_id, id, nome, unidade_id, ranking, divisao, equipe_id, pontos, tops_1a, tops, movimentos_sem_top, posicao, pontos_ranking)
  on ranking_etapa to anon, authenticated;
grant select on ranking_geral, ranking_equipes_etapa, ranking_equipes to anon, authenticated;
