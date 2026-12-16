-- =====================================================================
-- Escolher quais etapas contam para o Ranking Geral (caixinha na aba Etapas do admin).
-- Seguro rodar mais de uma vez.
-- =====================================================================
alter table etapas add column if not exists conta_geral boolean not null default true;

drop view if exists ranking_equipes;
drop view if exists ranking_geral;

create view ranking_geral as
select r.id, r.nome, r.unidade_id, r.ranking, r.equipe_id,
       sum(r.pontos_ranking)::int as pontos_ranking,
       sum(r.pontos)              as pontos,
       count(*)::int              as etapas
from ranking_etapa r join etapas e on e.id = r.etapa_id
where e.conta_geral
group by r.id, r.nome, r.unidade_id, r.ranking, r.equipe_id;

create view ranking_equipes as
select q.id, q.nome, q.unidade_id, sum(q.pontos) as pontos, max(q.integrantes) as integrantes, count(*)::int as etapas
from ranking_equipes_etapa q join etapas e on e.id = q.etapa_id
where e.conta_geral
group by q.id, q.nome, q.unidade_id;

revoke all on ranking_geral, ranking_equipes from anon, authenticated;
grant select on ranking_geral, ranking_equipes to anon, authenticated;
