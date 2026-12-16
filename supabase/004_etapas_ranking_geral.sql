-- =====================================================================
-- Etapas e Ranking Geral (regulamento: colocação em cada etapa gera pontos;
-- o Ranking Geral soma esses pontos; desempate pela soma das pontuações das etapas).
-- Cada boulder pertence a uma etapa. A colocação é calculada por categoria.
-- Seguro rodar mais de uma vez.
-- =====================================================================

-- 1. Boulder pertence a uma etapa
alter table boulders add column if not exists etapa_id bigint references etapas(id) on delete cascade;
update boulders b set etapa_id = (
  select e.id from etapas e where e.unidade_id = b.unidade_id order by e.inicio desc limit 1)
where b.etapa_id is null;
create index if not exists boulders_etapa_idx on boulders(etapa_id);

-- A etapa do boulder tem de ser da mesma unidade
create or replace function boulders_etapa_check() returns trigger language plpgsql
security definer set search_path = public as $$
begin
  if new.etapa_id is not null and
     (select unidade_id from etapas where id = new.etapa_id) <> new.unidade_id then
    raise exception 'A etapa escolhida é de outra unidade.';
  end if;
  return new;
end $$;
drop trigger if exists boulders_etapa_check on boulders;
create trigger boulders_etapa_check before insert or update on boulders
  for each row execute function boulders_etapa_check();

-- 2. Tabela de pontos por colocação (editável pela organização)
create table if not exists pontos_colocacao (
  posicao int primary key check (posicao > 0),
  pontos  int not null check (pontos >= 0)
);
insert into pontos_colocacao (posicao, pontos) values
  (1,40),(2,37),(3,34),(4,31),(5,28),(6,25),(7,22),(8,19),(9,16),(10,14),
  (11,12),(12,10),(13,8),(14,7),(15,6),(16,5),(17,4),(18,3),(19,2),(20,1)
on conflict (posicao) do nothing;
alter table pontos_colocacao enable row level security;
drop policy if exists p_pc_ler on pontos_colocacao;
create policy p_pc_ler on pontos_colocacao for select using (true);
drop policy if exists p_pc_admin on pontos_colocacao;
create policy p_pc_admin on pontos_colocacao for all using (eh_admin(null)) with check (eh_admin(null));
grant select on pontos_colocacao to anon, authenticated;
grant insert, update, delete on pontos_colocacao to authenticated;

-- 3. Etapa aberta = a etapa do próprio boulder
create or replace function etapa_do_boulder_aberta(p_boulder bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from boulders b join etapas e on e.id = b.etapa_id
    where b.id = p_boulder and now() >= e.inicio and now() <= e.fim + e.prazo_correcao);
$$;
grant execute on function etapa_do_boulder_aberta(bigint) to anon, authenticated;

create or replace function lancar(p_codigo text, p_resultado text, p_agarras int default null)
returns lancamentos language plpgsql volatile security definer set search_path = public as $$
declare e escaladores; b boulders; r lancamentos;
begin
  select * into e from escaladores where id = auth.uid();
  if e.id is null then raise exception 'Complete seu cadastro primeiro.'; end if;
  select * into b from boulders where codigo = upper(trim(p_codigo)) and ativo;
  if b.id is null then raise exception 'Código não encontrado.'; end if;
  if b.unidade_id <> e.unidade_id then raise exception 'Este boulder é de outra unidade.'; end if;
  if b.tipo = 'kids' and not eh_kids(e.categoria) then
    raise exception 'Boulders Kids contam só para as categorias Semente e Broto.';
  end if;
  if not etapa_do_boulder_aberta(b.id) then
    raise exception 'A etapa deste boulder não está aberta para lançamentos agora.';
  end if;
  if b.disponivel_desde is not null and now() < b.disponivel_desde then
    raise exception 'Este boulder ainda não está liberado.';
  end if;
  if p_resultado not in ('top1','top2','parcial') then raise exception 'Resultado inválido.'; end if;
  if p_resultado = 'parcial' and (p_agarras is null or p_agarras < 0) then
    raise exception 'Informe quantas agarras você alcançou.';
  end if;
  if p_resultado = 'parcial' and p_agarras >= b.movimentos then
    raise exception 'Se alcançou todas as % agarras, marque TOP.', b.movimentos;
  end if;

  insert into lancamentos (escalador_id, boulder_id, resultado, agarras, pontos)
  values (e.id, b.id, p_resultado, case when p_resultado = 'parcial' then p_agarras end, 0)
  on conflict (escalador_id, boulder_id) do update
    set resultado = excluded.resultado, agarras = excluded.agarras
  returning * into r;
  return r;
end $$;

create or replace function apagar_lancamento(p_id bigint)
returns void language plpgsql volatile security definer set search_path = public as $$
declare l lancamentos;
begin
  select * into l from lancamentos where id = p_id and escalador_id = auth.uid();
  if l.id is null then return; end if;
  if not etapa_do_boulder_aberta(l.boulder_id) then
    raise exception 'O prazo de correção desta etapa terminou. Procure a recepção.';
  end if;
  delete from lancamentos where id = p_id;
end $$;

-- 4. Rankings
drop view if exists ranking_equipes;
drop view if exists ranking_equipes_etapa;
drop view if exists ranking_geral;
drop view if exists ranking_individual;
drop view if exists ranking_etapa;

-- Pontuação de cada escalador em cada etapa, colocação na categoria e pontos de ranking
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
         coalesce(sum(pontos), 0)                              as pontos,
         count(*) filter (where resultado = 'top1')            as tops_1a,
         count(*) filter (where resultado in ('top1','top2'))  as tops,
         coalesce(sum(agarras), 0)                             as movimentos_sem_top
  from linhas
  group by etapa_id, id, nome, unidade_id, ranking, sexo, equipe_id
  having count(resultado) > 0
),
pos as (
  select agg.*, rank() over (partition by etapa_id, ranking
           order by pontos desc, tops_1a desc, tops desc, movimentos_sem_top desc)::int as posicao
  from agg
)
select pos.*, coalesce(pc.pontos, 0) as pontos_ranking
from pos left join pontos_colocacao pc on pc.posicao = pos.posicao;

-- Ranking Geral: soma dos pontos de ranking das etapas; desempate pela soma das pontuações
create view ranking_geral as
select id, nome, unidade_id, ranking, equipe_id,
       sum(pontos_ranking)::int as pontos_ranking,
       sum(pontos)              as pontos,
       count(*)::int            as etapas
from ranking_etapa
group by id, nome, unidade_id, ranking, equipe_id;

-- Equipes por etapa (pontuação adulta de cada integrante com handicap)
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

-- Equipes no geral: soma das etapas
create view ranking_equipes as
select id, nome, unidade_id, sum(pontos) as pontos, max(integrantes) as integrantes, count(*)::int as etapas
from ranking_equipes_etapa
group by id, nome, unidade_id;

revoke all on ranking_etapa, ranking_geral, ranking_equipes_etapa, ranking_equipes from anon, authenticated;
grant select (etapa_id, id, nome, unidade_id, ranking, equipe_id, pontos, tops_1a, tops, movimentos_sem_top, posicao, pontos_ranking)
  on ranking_etapa to anon, authenticated;   -- sem a coluna sexo
grant select on ranking_geral, ranking_equipes_etapa, ranking_equipes to anon, authenticated;

-- 5. Detalhes (agora com a etapa)
drop function if exists detalhes_escalador(uuid);
create function detalhes_escalador(p_id uuid)
returns table (etapa_id bigint, etapa text, codigo text, cor text, tipo text, movimentos int, resultado text,
               agarras int, pontos numeric, lancado_em timestamptz, alterado_em timestamptz, correcoes bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Entre com sua conta para ver os detalhes.';
  end if;
  return query
    select b.etapa_id, et.nome, b.codigo, b.cor, b.tipo, b.movimentos, l.resultado, l.agarras, l.pontos,
           l.criado_em, l.atualizado_em,
           (select count(*) from historico_lancamentos h
             where h.lancamento_id = l.id and h.acao = 'UPDATE' and h.feito_por = p_id)
    from lancamentos l join boulders b on b.id = l.boulder_id
    left join etapas et on et.id = b.etapa_id
    where l.escalador_id = p_id
    order by et.inicio, b.codigo;
end $$;
revoke execute on function detalhes_escalador(uuid) from public, anon;
grant execute on function detalhes_escalador(uuid) to authenticated;
