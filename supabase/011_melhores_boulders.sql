-- 011: opção "contam só os X melhores boulders" em cada etapa
-- Rode uma vez no SQL Editor do Supabase (depois do 010; se ainda não rodou o 010, este já inclui tudo dele).
-- etapas.melhores: vazio = valem todos os boulders; X = só os X boulders de maior pontuação de cada escalador.
-- Desempates (TOPs na 1ª, TOPs, movimentos sem TOP) também consideram só os boulders que contam.

alter table etapas add column if not exists melhores int check (melhores is null or melhores > 0);

drop view if exists ranking_equipes;
drop view if exists ranking_equipes_etapa;
drop view if exists ranking_geral;
drop view if exists ranking_etapa;

create view ranking_etapa as
with base as (
  select e.id, e.nome, e.unidade_id, e.categoria, e.categoria_adulta, e.sexo, e.equipe_id,
         b.etapa_id, b.tipo, l.pontos, l.resultado, l.agarras, et.melhores
  from lancamentos l
  join escaladores e on e.id = l.escalador_id
  join boulders b on b.id = l.boulder_id
  join etapas et on et.id = b.etapa_id
),
todas as (
  -- ranking da própria categoria (boulders Kids só contam para Semente e Broto)
  select etapa_id, id, nome, unidade_id, categoria as ranking, sexo, equipe_id, pontos, resultado, agarras, melhores
  from base where eh_kids(categoria) or tipo <> 'kids'
  union all
  -- crianças que também participam do ranking adulto (sem boulders Kids)
  select etapa_id, id, nome, unidade_id, categoria_adulta, sexo, equipe_id, pontos, resultado, agarras, melhores
  from base where eh_kids(categoria) and categoria_adulta is not null and tipo <> 'kids'
),
linhas as (
  -- só os X melhores boulders de cada escalador, quando a etapa limita
  select * from (
    select todas.*, row_number() over (partition by etapa_id, id, ranking
             order by pontos desc, case resultado when 'top1' then 1 when 'top2' then 2 else 3 end) as ordem
    from todas) t
  where melhores is null or ordem <= melhores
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
