-- =====================================================================
-- Festival UBT Escalada - esquema do banco (Supabase / Postgres)
-- Rode este arquivo inteiro no SQL Editor do Supabase, uma única vez.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- Tabelas
-- ---------------------------------------------------------------------

create table if not exists unidades (
  id      text primary key,            -- ex.: 'B' (Brasília), 'C' (Curitiba)
  nome    text not null
);

insert into unidades (id, nome) values ('B', 'UBT Brasília'), ('C', 'UBT Curitiba')
on conflict (id) do nothing;

-- Cada etapa do festival em uma unidade. Lançamentos e correções valem
-- de inicio até fim + prazo_correcao.
create table if not exists etapas (
  id              bigint generated always as identity primary key,
  unidade_id      text not null references unidades(id),
  nome            text not null,
  inicio          timestamptz not null,
  fim             timestamptz not null,
  prazo_correcao  interval not null default interval '15 minutes',
  check (fim > inicio)
);

create table if not exists equipes (
  id          bigint generated always as identity primary key,
  unidade_id  text not null references unidades(id),
  nome        text not null,
  codigo      text not null unique,   -- código para entrar na equipe
  criada_em   timestamptz not null default now()
);

-- Perfil do escalador (1:1 com auth.users)
create table if not exists escaladores (
  id               uuid primary key references auth.users(id) on delete cascade,
  nome             text not null check (length(trim(nome)) >= 3),
  unidade_id       text not null references unidades(id),
  categoria        text not null check (categoria in
                     ('comecei_ontem','ja_sou_da_galera','sapatilha_de_ouro','semente','broto')),
  sexo             text not null check (sexo in ('M','F')),
  nascimento       date not null,
  categoria_adulta text check (categoria_adulta in
                     ('comecei_ontem','ja_sou_da_galera','sapatilha_de_ouro')), -- criança que também entra no ranking adulto
  equipe_id        bigint references equipes(id) on delete set null,
  codigo_ranking   integer,                         -- código antigo do ranking semanal (opcional)
  criado_em        timestamptz not null default now()
);

create table if not exists boulders (
  id                bigint generated always as identity primary key,
  codigo            text not null unique,           -- ex.: B-472
  unidade_id        text not null references unidades(id),
  tipo              text not null default 'normal' check (tipo in
                      ('normal','kids','monte','slab','bote','fit','modulo_no_chao')),
  cor               text not null check (cor in
                      ('branco','amarelo','verde','azul','vermelho','preto','dourado','desafio')),
  pontos_top        numeric not null check (pontos_top > 0),
  movimentos        integer not null check (movimentos > 0),
  disponivel_desde  timestamptz,                    -- null = desde o início da etapa
  ativo             boolean not null default true,
  criado_em         timestamptz not null default now()
);

create table if not exists lancamentos (
  id            bigint generated always as identity primary key,
  escalador_id  uuid not null references escaladores(id) on delete cascade,
  boulder_id    bigint not null references boulders(id) on delete cascade,
  resultado     text not null check (resultado in ('top1','top2','parcial')),
  agarras       integer,                            -- só para 'parcial'
  pontos        numeric not null,                   -- precisão completa (desempate)
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  unique (escalador_id, boulder_id),
  check ((resultado = 'parcial' and agarras is not null and agarras >= 0)
      or (resultado <> 'parcial' and agarras is null))
);

-- Histórico de toda alteração em lançamentos
create table if not exists historico_lancamentos (
  id            bigint generated always as identity primary key,
  lancamento_id bigint,
  escalador_id  uuid,
  boulder_id    bigint,
  acao          text not null,                      -- INSERT / UPDATE / DELETE
  antes         jsonb,
  depois        jsonb,
  feito_por     uuid,                               -- auth.uid() de quem alterou
  feito_em      timestamptz not null default now()
);

-- Organização: recepção (uma unidade) ou gerência (unidade_id null = todas)
create table if not exists administradores (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  unidade_id  text references unidades(id),
  papel       text not null check (papel in ('recepcao','gerencia'))
);

create index if not exists lanc_escalador_idx on lancamentos(escalador_id);
create index if not exists lanc_boulder_idx on lancamentos(boulder_id);
create index if not exists esc_unidade_idx on escaladores(unidade_id);

-- ---------------------------------------------------------------------
-- Funções auxiliares
-- ---------------------------------------------------------------------

create or replace function eh_admin(p_unidade text default null)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from administradores a
    where a.user_id = auth.uid()
      and (a.papel = 'gerencia' or p_unidade is null or a.unidade_id = p_unidade)
  );
$$;

create or replace function eh_kids(p_categoria text)
returns boolean language sql immutable as $$
  select p_categoria in ('semente','broto');
$$;

-- Regulamento: TOP 1ª = +10%; TOP 2ª = -1; parcial = agarras x (top / movimentos)
create or replace function calcular_pontos(p_resultado text, p_agarras int, p_top numeric, p_movs int)
returns numeric language sql immutable as $$
  select case p_resultado
    when 'top1' then p_top * 1.1
    when 'top2' then p_top - 1
    else p_agarras::numeric * p_top / p_movs
  end;
$$;

-- Etapa aberta agora para a unidade (lançar/corrigir), considerando o prazo de correção
create or replace function etapa_aberta(p_unidade text)
returns bigint language sql stable security definer set search_path = public as $$
  select id from etapas
  where unidade_id = p_unidade
    and now() >= inicio
    and now() <= fim + prazo_correcao
  order by inicio desc limit 1;
$$;

create or replace function gerar_codigo_boulder(p_unidade text)
returns text language plpgsql volatile as $$
declare c text;
begin
  loop
    c := p_unidade || '-' || (100 + floor(random() * 900))::int;
    exit when not exists (select 1 from boulders where codigo = c);
  end loop;
  return c;
end $$;

-- ---------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------

-- Código do boulder gerado automaticamente; pontos do TOP pela cor se não informados
create or replace function boulders_before() returns trigger language plpgsql
security definer set search_path = public as $$
begin
  if new.codigo is null or new.codigo = '' then
    new.codigo := gerar_codigo_boulder(new.unidade_id);
  end if;
  new.codigo := upper(new.codigo);
  return new;
end $$;
drop trigger if exists boulders_before on boulders;
create trigger boulders_before before insert or update on boulders
  for each row execute function boulders_before();

-- Recalcula pontos sempre que o lançamento muda
create or replace function lancamentos_before() returns trigger language plpgsql
security definer set search_path = public as $$
declare b boulders;
begin
  select * into b from boulders where id = new.boulder_id;
  if new.resultado = 'parcial' then
    if new.agarras > b.movimentos then
      raise exception 'O boulder tem só % movimentos.', b.movimentos;
    end if;
  end if;
  new.pontos := calcular_pontos(new.resultado, new.agarras, b.pontos_top, b.movimentos);
  new.atualizado_em := now();
  return new;
end $$;
drop trigger if exists lancamentos_before on lancamentos;
create trigger lancamentos_before before insert or update on lancamentos
  for each row execute function lancamentos_before();

-- Se o admin muda pontos_top ou movimentos do boulder, recalcula os lançamentos dele
create or replace function boulders_after_update() returns trigger language plpgsql
security definer set search_path = public as $$
begin
  if new.pontos_top <> old.pontos_top or new.movimentos <> old.movimentos then
    update lancamentos set pontos = pontos where boulder_id = new.id;  -- dispara o recálculo
  end if;
  return new;
end $$;
drop trigger if exists boulders_after_update on boulders;
create trigger boulders_after_update after update on boulders
  for each row execute function boulders_after_update();

-- Histórico
create or replace function lancamentos_historico() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into historico_lancamentos (lancamento_id, escalador_id, boulder_id, acao, antes, depois, feito_por)
  values (
    coalesce(new.id, old.id),
    coalesce(new.escalador_id, old.escalador_id),
    coalesce(new.boulder_id, old.boulder_id),
    tg_op,
    case when tg_op <> 'INSERT' then to_jsonb(old) end,
    case when tg_op <> 'DELETE' then to_jsonb(new) end,
    auth.uid()
  );
  return coalesce(new, old);
end $$;
drop trigger if exists lancamentos_historico on lancamentos;
create trigger lancamentos_historico after insert or update or delete on lancamentos
  for each row execute function lancamentos_historico();

-- Equipe: no máximo 5 integrantes, todos da mesma unidade
create or replace function escaladores_equipe_check() returns trigger language plpgsql
security definer set search_path = public as $$
declare n int; u text;
begin
  if new.equipe_id is not null and new.equipe_id is distinct from old.equipe_id then
    select unidade_id into u from equipes where id = new.equipe_id;
    if u <> new.unidade_id then
      raise exception 'A equipe é de outra unidade.';
    end if;
    select count(*) into n from escaladores where equipe_id = new.equipe_id and id <> new.id;
    if n >= 5 then
      raise exception 'Esta equipe já tem 5 integrantes.';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists escaladores_equipe_check on escaladores;
create trigger escaladores_equipe_check before insert or update on escaladores
  for each row execute function escaladores_equipe_check();

-- O escalador não muda unidade/categoria depois do primeiro lançamento (só a organização)
create or replace function escaladores_trava() returns trigger language plpgsql
security definer set search_path = public as $$
begin
  if eh_admin(old.unidade_id) then return new; end if;
  if (new.unidade_id <> old.unidade_id or new.categoria <> old.categoria)
     and exists (select 1 from lancamentos where escalador_id = old.id) then
    raise exception 'Depois do primeiro lançamento, só a organização pode mudar unidade ou categoria.';
  end if;
  return new;
end $$;
drop trigger if exists escaladores_trava on escaladores;
create trigger escaladores_trava before update on escaladores
  for each row execute function escaladores_trava();

-- ---------------------------------------------------------------------
-- Funções chamadas pelo site (RPC)
-- ---------------------------------------------------------------------

-- Busca um boulder pelo código, para o escalador logado confirmar
create or replace function buscar_boulder(p_codigo text)
returns table (id bigint, codigo text, tipo text, cor text, pontos_top numeric, movimentos int,
               ja_lancado boolean, resultado text, agarras int)
language plpgsql stable security definer set search_path = public as $$
declare e escaladores; b boulders;
begin
  select * into e from escaladores where escaladores.id = auth.uid();
  if e.id is null then raise exception 'Complete seu cadastro primeiro.'; end if;
  select * into b from boulders where boulders.codigo = upper(trim(p_codigo)) and ativo;
  if b.id is null then raise exception 'Código não encontrado. Confira o adesivo do boulder.'; end if;
  if b.unidade_id <> e.unidade_id then raise exception 'Este boulder é de outra unidade.'; end if;
  if b.tipo = 'kids' and not eh_kids(e.categoria) then
    raise exception 'Boulders Kids contam só para as categorias Semente e Broto.';
  end if;
  return query
    select b.id, b.codigo, b.tipo, b.cor, b.pontos_top, b.movimentos,
           l.id is not null, l.resultado, l.agarras
    from (select 1) x
    left join lancamentos l on l.boulder_id = b.id and l.escalador_id = e.id;
end $$;

-- Lança ou corrige a pontuação de um boulder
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
  if etapa_aberta(e.unidade_id) is null then
    raise exception 'Os lançamentos estão fechados agora.';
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
declare e escaladores;
begin
  select * into e from escaladores where id = auth.uid();
  if etapa_aberta(e.unidade_id) is null then
    raise exception 'O prazo de correção terminou. Procure a recepção.';
  end if;
  delete from lancamentos where id = p_id and escalador_id = auth.uid();
end $$;

-- Equipes: criar e entrar com código
create or replace function criar_equipe(p_nome text)
returns equipes language plpgsql volatile security definer set search_path = public as $$
declare e escaladores; t equipes;
begin
  select * into e from escaladores where id = auth.uid();
  if e.id is null then raise exception 'Complete seu cadastro primeiro.'; end if;
  insert into equipes (unidade_id, nome, codigo)
  values (e.unidade_id, trim(p_nome), upper(substr(md5(random()::text), 1, 6)))
  returning * into t;
  update escaladores set equipe_id = t.id where id = e.id;
  return t;
end $$;

create or replace function entrar_equipe(p_codigo text)
returns equipes language plpgsql volatile security definer set search_path = public as $$
declare t equipes;
begin
  select * into t from equipes where codigo = upper(trim(p_codigo));
  if t.id is null then raise exception 'Código de equipe não encontrado.'; end if;
  update escaladores set equipe_id = t.id where id = auth.uid();
  return t;
end $$;

create or replace function sair_equipe()
returns void language sql volatile security definer set search_path = public as $$
  update escaladores set equipe_id = null where id = auth.uid();
$$;

-- ---------------------------------------------------------------------
-- Rankings (públicos, só com nome e pontos)
-- ---------------------------------------------------------------------

-- Pontuação individual. Ranking adulto ignora boulders Kids;
-- ranking Kids soma todos os boulders da criança.
create or replace view ranking_individual as
with base as (
  select e.id, e.nome, e.unidade_id, e.categoria, e.sexo, e.equipe_id, e.categoria_adulta,
         l.pontos, l.resultado, l.agarras, b.tipo
  from escaladores e
  left join lancamentos l on l.escalador_id = e.id
  left join boulders b on b.id = l.boulder_id
),
linhas as (
  -- ranking da própria categoria
  select id, nome, unidade_id, categoria as ranking, sexo, equipe_id,
         case when eh_kids(categoria) or tipo is distinct from 'kids' then pontos end as pontos,
         case when eh_kids(categoria) or tipo is distinct from 'kids' then resultado end as resultado,
         case when eh_kids(categoria) or tipo is distinct from 'kids' then agarras end as agarras
  from base
  union all
  -- crianças que também participam do ranking adulto (sem boulders Kids)
  select id, nome, unidade_id, categoria_adulta, sexo, equipe_id,
         case when tipo is distinct from 'kids' then pontos end,
         case when tipo is distinct from 'kids' then resultado end,
         case when tipo is distinct from 'kids' then agarras end
  from base where eh_kids(categoria) and categoria_adulta is not null
)
select id, nome, unidade_id, ranking, sexo, equipe_id,
       coalesce(sum(pontos), 0)                                as pontos,
       count(*) filter (where resultado = 'top1')              as tops_1a,
       count(*) filter (where resultado in ('top1','top2'))    as tops,
       coalesce(sum(agarras), 0)                               as movimentos_sem_top
from linhas
group by id, nome, unidade_id, ranking, sexo, equipe_id;

-- Equipes: soma dos integrantes com handicap (ranking adulto de cada um)
create or replace view ranking_equipes as
select t.id, t.nome, t.unidade_id,
       coalesce(sum(r.pontos * (1 + case
         when r.ranking = 'comecei_ontem'     and r.sexo = 'M' then 1.20
         when r.ranking = 'comecei_ontem'     and r.sexo = 'F' then 1.50
         when r.ranking = 'ja_sou_da_galera'  and r.sexo = 'M' then 0.50
         when r.ranking = 'ja_sou_da_galera'  and r.sexo = 'F' then 1.00
         when r.ranking = 'sapatilha_de_ouro' and r.sexo = 'M' then 0.00
         when r.ranking = 'sapatilha_de_ouro' and r.sexo = 'F' then 0.80
         else 0 end)), 0) as pontos,
       count(r.id) as integrantes
from equipes t
left join ranking_individual r on r.equipe_id = t.id
  and r.ranking in ('comecei_ontem','ja_sou_da_galera','sapatilha_de_ouro')
group by t.id, t.nome, t.unidade_id;

-- Lançamentos fora do padrão, para a organização conferir
create or replace view lancamentos_suspeitos as
select e.id, e.nome, e.unidade_id, e.categoria,
       count(l.id)                                         as lancamentos,
       count(*) filter (where l.resultado = 'top1')        as tops_1a,
       min(l.criado_em) as primeiro, max(l.criado_em) as ultimo,
       round(count(l.id) / greatest(extract(epoch from max(l.criado_em) - min(l.criado_em)) / 3600, 0.25), 1)
                                                            as lancamentos_por_hora,
       (select count(*) from historico_lancamentos h where h.escalador_id = e.id and h.acao <> 'INSERT')
                                                            as correcoes
from escaladores e join lancamentos l on l.escalador_id = e.id
group by e.id
having count(l.id) / greatest(extract(epoch from max(l.criado_em) - min(l.criado_em)) / 3600, 0.25) > 15
    or (count(*) filter (where l.resultado = 'top1') >= 8
        and count(*) filter (where l.resultado = 'top1') >= 0.8 * count(l.id))
    or (select count(*) from historico_lancamentos h where h.escalador_id = e.id and h.acao <> 'INSERT') >= 10;

-- ---------------------------------------------------------------------
-- Segurança (Row Level Security)
-- ---------------------------------------------------------------------

alter table unidades               enable row level security;
alter table etapas                 enable row level security;
alter table equipes                enable row level security;
alter table escaladores            enable row level security;
alter table boulders               enable row level security;
alter table lancamentos            enable row level security;
alter table historico_lancamentos  enable row level security;
alter table administradores        enable row level security;

-- Leitura pública: unidades, etapas
drop policy if exists p_unidades_ler on unidades;
create policy p_unidades_ler on unidades for select using (true);
drop policy if exists p_etapas_ler on etapas;
create policy p_etapas_ler on etapas for select using (true);
drop policy if exists p_etapas_admin on etapas;
create policy p_etapas_admin on etapas for all using (eh_admin(unidade_id)) with check (eh_admin(unidade_id));

-- Equipes: nome público; código só para integrantes e organização
drop policy if exists p_equipes_ler on equipes;
create policy p_equipes_ler on equipes for select using (
  eh_admin(unidade_id) or id = (select equipe_id from escaladores where id = auth.uid()));
drop policy if exists p_equipes_admin on equipes;
create policy p_equipes_admin on equipes for all using (eh_admin(unidade_id)) with check (eh_admin(unidade_id));

-- Escaladores: cada um vê e edita o próprio cadastro; organização vê todos da unidade
drop policy if exists p_esc_proprio on escaladores;
create policy p_esc_proprio on escaladores for select using (id = auth.uid() or eh_admin(unidade_id));
drop policy if exists p_esc_criar on escaladores;
create policy p_esc_criar on escaladores for insert with check (id = auth.uid());
drop policy if exists p_esc_editar on escaladores;
create policy p_esc_editar on escaladores for update
  using (id = auth.uid() or eh_admin(unidade_id))
  with check (id = auth.uid() or eh_admin(unidade_id));
drop policy if exists p_esc_admin_apagar on escaladores;
create policy p_esc_admin_apagar on escaladores for delete using (eh_admin(unidade_id));

-- Boulders: só a organização lista; escaladores usam buscar_boulder()
drop policy if exists p_boulders_admin on boulders;
create policy p_boulders_admin on boulders for all using (eh_admin(unidade_id)) with check (eh_admin(unidade_id));
drop policy if exists p_boulders_lancados on boulders;
create policy p_boulders_lancados on boulders for select using (
  exists (select 1 from lancamentos l where l.boulder_id = boulders.id and l.escalador_id = auth.uid()));

-- Lançamentos: o escalador lê os próprios (escreve via lancar()); organização faz tudo
drop policy if exists p_lanc_proprio on lancamentos;
create policy p_lanc_proprio on lancamentos for select using (
  escalador_id = auth.uid()
  or eh_admin((select unidade_id from escaladores where id = lancamentos.escalador_id)));
drop policy if exists p_lanc_admin on lancamentos;
create policy p_lanc_admin on lancamentos for all
  using (eh_admin((select unidade_id from escaladores where id = lancamentos.escalador_id)))
  with check (eh_admin((select unidade_id from escaladores where id = lancamentos.escalador_id)));

drop policy if exists p_hist_admin on historico_lancamentos;
create policy p_hist_admin on historico_lancamentos for select using (
  eh_admin((select unidade_id from escaladores where id = historico_lancamentos.escalador_id)));

drop policy if exists p_admins_ler on administradores;
create policy p_admins_ler on administradores for select using (user_id = auth.uid() or eh_admin(null));

-- Views: rankings públicos; suspeitos só via função de admin
revoke all on ranking_individual, ranking_equipes, lancamentos_suspeitos from anon, authenticated;
grant select (id, nome, unidade_id, ranking, equipe_id, pontos, tops_1a, tops, movimentos_sem_top)
  on ranking_individual to anon, authenticated;   -- sem a coluna sexo
grant select on ranking_equipes to anon, authenticated;

create or replace function ver_suspeitos(p_unidade text)
returns setof lancamentos_suspeitos language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_admin(p_unidade) then raise exception 'Acesso restrito à organização.'; end if;
  return query select * from lancamentos_suspeitos where unidade_id = p_unidade;
end $$;

-- Funções internas não devem ser chamadas direto pelo site
revoke execute on function gerar_codigo_boulder(text) from public, anon, authenticated;
revoke execute on function buscar_boulder(text), lancar(text, text, int), apagar_lancamento(bigint),
  criar_equipe(text), entrar_equipe(text), sair_equipe(), ver_suspeitos(text) from public, anon;
grant execute on function buscar_boulder(text), lancar(text, text, int), apagar_lancamento(bigint),
  criar_equipe(text), entrar_equipe(text), sair_equipe(), ver_suspeitos(text) to authenticated;

-- Permissões explícitas (ver também 002_permissoes.sql)
grant usage on schema public to anon, authenticated;

grant select on unidades, etapas to anon, authenticated;
grant select, insert, update, delete on etapas, equipes, escaladores, boulders, lancamentos to authenticated;
grant select on historico_lancamentos, administradores to authenticated;
grant usage, select on all sequences in schema public to authenticated;

grant select (id, nome, unidade_id, ranking, equipe_id, pontos, tops_1a, tops, movimentos_sem_top)
  on ranking_individual to anon, authenticated;
grant select on ranking_equipes to anon, authenticated;

-- funções usadas dentro das regras de acesso e dos rankings
grant execute on function eh_admin(text), eh_kids(text), calcular_pontos(text, int, numeric, int), etapa_aberta(text)
  to anon, authenticated;

-- funções chamadas pelo site
grant execute on function buscar_boulder(text), lancar(text, text, int), apagar_lancamento(bigint),
  criar_equipe(text), entrar_equipe(text), sair_equipe(), ver_suspeitos(text) to authenticated;


create or replace function detalhes_escalador(p_id uuid)
returns table (codigo text, cor text, tipo text, movimentos int, resultado text, agarras int,
               pontos numeric, lancado_em timestamptz, alterado_em timestamptz, correcoes bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Entre com sua conta para ver os detalhes.';
  end if;
  return query
    select b.codigo, b.cor, b.tipo, b.movimentos, l.resultado, l.agarras, l.pontos,
           l.criado_em, l.atualizado_em,
           (select count(*) from historico_lancamentos h
             where h.lancamento_id = l.id and h.acao = 'UPDATE' and h.feito_por = p_id)
    from lancamentos l join boulders b on b.id = l.boulder_id
    where l.escalador_id = p_id
    order by b.codigo;
end $$;

revoke execute on function detalhes_escalador(uuid) from public, anon;
grant execute on function detalhes_escalador(uuid) to authenticated;

-- ===== Etapas e Ranking Geral (ver também 004_etapas_ranking_geral.sql) =====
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

-- =====================================================================
-- Integrantes da minha equipe (nome e categoria), para o escalador ver.
-- Seguro rodar mais de uma vez.
-- =====================================================================
create or replace function minha_equipe()
returns table (id uuid, nome text, categoria text, sou_eu boolean)
language sql stable security definer set search_path = public as $$
  select e.id, e.nome, e.categoria, e.id = auth.uid()
  from escaladores e
  where e.equipe_id is not null
    and e.equipe_id = (select equipe_id from escaladores where id = auth.uid())
  order by e.nome;
$$;
revoke execute on function minha_equipe() from public, anon;
grant execute on function minha_equipe() to authenticated;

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

-- 008: edição de cadastro pelo escalador e pela organização
-- Rode uma vez no SQL Editor do Supabase (depois do 007).

-- 1) O escalador edita só os campos do cadastro. A equipe muda apenas pelas
--    funções de equipe (código), não por update direto.
revoke update on escaladores from authenticated;
grant update (nome, unidade_id, categoria, categoria_adulta, sexo, nascimento, codigo_ranking)
  on escaladores to authenticated;

-- 2) Depois do primeiro lançamento, só a organização muda unidade, categoria,
--    ranking adulto e sexo (o sexo entra no handicap da equipe).
create or replace function escaladores_trava() returns trigger language plpgsql
security definer set search_path = public as $$
begin
  if eh_admin(old.unidade_id) then return new; end if;
  if (new.unidade_id is distinct from old.unidade_id
      or new.categoria is distinct from old.categoria
      or new.categoria_adulta is distinct from old.categoria_adulta
      or new.sexo is distinct from old.sexo)
     and exists (select 1 from lancamentos where escalador_id = old.id) then
    raise exception 'Depois do primeiro lançamento, só a organização pode mudar unidade, categoria ou sexo.';
  end if;
  if new.unidade_id is distinct from old.unidade_id and old.equipe_id is not null then
    raise exception 'Saia da equipe antes de mudar de unidade.';
  end if;
  return new;
end $$;

-- 3) Organização: tirar alguém da equipe (antes era update direto)
create or replace function admin_tirar_da_equipe(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare u text;
begin
  select unidade_id into u from escaladores where id = p_id;
  if u is null or not eh_admin(u) then raise exception 'Sem permissão.'; end if;
  update escaladores set equipe_id = null where id = p_id;
end $$;

-- 4) Organização: ver o e-mail de login do escalador (para atendimento na recepção)
create or replace function admin_email_escalador(p_id uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare u text; e text;
begin
  select unidade_id into u from escaladores where id = p_id;
  if u is null or not eh_admin(u) then raise exception 'Sem permissão.'; end if;
  select email into e from auth.users where id = p_id;
  return e;
end $$;

revoke execute on function admin_tirar_da_equipe(uuid), admin_email_escalador(uuid) from public, anon;
grant execute on function admin_tirar_da_equipe(uuid), admin_email_escalador(uuid) to authenticated;

-- 009: estatísticas dos boulders na página de ranking
-- Rode uma vez no SQL Editor do Supabase (depois do 008).

-- Números de cada boulder (público, como o ranking). p_etapa null = todas as etapas da unidade.
create or replace function estatisticas_boulders(p_unidade text, p_etapa bigint default null)
returns table (id bigint, codigo text, cor text, tipo text, etapa_id bigint, etapa text,
               pontos_top numeric, movimentos int, ativo boolean,
               tops int, top1 int, top2 int, sem_top int, lancamentos int)
language sql stable security definer set search_path = public as $$
  select b.id, b.codigo, b.cor, b.tipo, b.etapa_id, e.nome, b.pontos_top, b.movimentos, b.ativo,
         count(l.id) filter (where l.resultado in ('top1','top2'))::int,
         count(l.id) filter (where l.resultado = 'top1')::int,
         count(l.id) filter (where l.resultado = 'top2')::int,
         count(l.id) filter (where l.resultado = 'parcial')::int,
         count(l.id)::int
  from boulders b
  left join etapas e on e.id = b.etapa_id
  left join lancamentos l on l.boulder_id = b.id
  where b.unidade_id = p_unidade and (p_etapa is null or b.etapa_id = p_etapa)
  group by b.id, e.nome
  order by b.codigo;
$$;

-- Quem lançou um boulder (só para quem está logado, como os detalhes do ranking)
create or replace function escaladores_do_boulder(p_boulder bigint)
returns table (escalador_id uuid, nome text, categoria text, resultado text, agarras int,
               movimentos int, pontos numeric, lancado_em timestamptz)
language sql stable security definer set search_path = public as $$
  select s.id, s.nome, s.categoria, l.resultado, l.agarras, b.movimentos, l.pontos, l.criado_em
  from lancamentos l
  join escaladores s on s.id = l.escalador_id
  join boulders b on b.id = l.boulder_id
  where l.boulder_id = p_boulder and auth.uid() is not null
  order by case l.resultado when 'top1' then 1 when 'top2' then 2 else 3 end, l.agarras desc nulls last, s.nome;
$$;

revoke execute on function estatisticas_boulders(text, bigint), escaladores_do_boulder(bigint) from public;
grant execute on function estatisticas_boulders(text, bigint) to anon, authenticated;
grant execute on function escaladores_do_boulder(bigint) to authenticated;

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
