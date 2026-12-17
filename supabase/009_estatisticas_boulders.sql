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
