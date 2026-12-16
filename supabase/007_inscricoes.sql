-- =====================================================================
-- Inscrição por etapa.
-- O escalador se inscreve em cada etapa da sua unidade. Se a etapa exige inscrição
-- (padrão), só inscritos conseguem lançar boulders nela. Vagas são opcionais.
-- Seguro rodar mais de uma vez.
-- =====================================================================

alter table etapas add column if not exists exige_inscricao boolean not null default true;
alter table etapas add column if not exists vagas int check (vagas is null or vagas > 0);

create table if not exists inscricoes (
  etapa_id      bigint not null references etapas(id) on delete cascade,
  escalador_id  uuid   not null references escaladores(id) on delete cascade,
  criado_em     timestamptz not null default now(),
  primary key (etapa_id, escalador_id)
);
alter table inscricoes enable row level security;
drop policy if exists p_insc_ler on inscricoes;
create policy p_insc_ler on inscricoes for select using (
  escalador_id = auth.uid() or eh_admin((select unidade_id from etapas where id = inscricoes.etapa_id)));
drop policy if exists p_insc_admin on inscricoes;
create policy p_insc_admin on inscricoes for all
  using (eh_admin((select unidade_id from etapas where id = inscricoes.etapa_id)))
  with check (eh_admin((select unidade_id from etapas where id = inscricoes.etapa_id)));
grant select, insert, delete on inscricoes to authenticated;

-- Quem já lançou boulders numa etapa fica inscrito nela (dados anteriores a esta mudança)
insert into inscricoes (etapa_id, escalador_id)
select distinct b.etapa_id, l.escalador_id
from lancamentos l join boulders b on b.id = l.boulder_id
where b.etapa_id is not null
on conflict do nothing;

-- Etapas da unidade do escalador, com situação da inscrição
create or replace function minhas_etapas()
returns table (id bigint, nome text, inicio timestamptz, fim timestamptz, exige_inscricao boolean,
               vagas int, inscritos bigint, inscrito boolean)
language sql stable security definer set search_path = public as $$
  select e.id, e.nome, e.inicio, e.fim, e.exige_inscricao, e.vagas,
         (select count(*) from inscricoes i where i.etapa_id = e.id),
         exists (select 1 from inscricoes i where i.etapa_id = e.id and i.escalador_id = auth.uid())
  from etapas e
  where e.unidade_id = (select unidade_id from escaladores where escaladores.id = auth.uid())
  order by e.inicio;
$$;

create or replace function inscrever(p_etapa bigint)
returns void language plpgsql volatile security definer set search_path = public as $$
declare e escaladores; et etapas; n int;
begin
  select * into e from escaladores where id = auth.uid();
  if e.id is null then raise exception 'Complete seu cadastro primeiro.'; end if;
  select * into et from etapas where id = p_etapa for update;   -- evita passar do limite de vagas
  if et.id is null or et.unidade_id <> e.unidade_id then raise exception 'Etapa não encontrada na sua unidade.'; end if;
  if now() > et.fim then raise exception 'Esta etapa já terminou.'; end if;
  if exists (select 1 from inscricoes where etapa_id = p_etapa and escalador_id = e.id) then return; end if;
  if et.vagas is not null then
    select count(*) into n from inscricoes where etapa_id = p_etapa;
    if n >= et.vagas then raise exception 'As vagas desta etapa estão esgotadas.'; end if;
  end if;
  insert into inscricoes (etapa_id, escalador_id) values (p_etapa, e.id);
end $$;

create or replace function cancelar_inscricao(p_etapa bigint)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  if exists (select 1 from lancamentos l join boulders b on b.id = l.boulder_id
             where l.escalador_id = auth.uid() and b.etapa_id = p_etapa) then
    raise exception 'Você já lançou boulders nesta etapa. Apague os lançamentos antes de cancelar.';
  end if;
  delete from inscricoes where etapa_id = p_etapa and escalador_id = auth.uid();
end $$;

revoke execute on function minhas_etapas(), inscrever(bigint), cancelar_inscricao(bigint) from public, anon;
grant execute on function minhas_etapas(), inscrever(bigint), cancelar_inscricao(bigint) to authenticated;

-- Lançar exige inscrição quando a etapa pede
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
  if (select exige_inscricao from etapas where id = b.etapa_id)
     and not exists (select 1 from inscricoes where etapa_id = b.etapa_id and escalador_id = e.id) then
    raise exception 'Você não está inscrito nesta etapa. Inscreva-se na aba Etapas.';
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
