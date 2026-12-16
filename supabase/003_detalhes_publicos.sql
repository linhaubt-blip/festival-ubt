-- =====================================================================
-- Detalhes da pontuação de qualquer escalador, só para leitura.
-- Qualquer escalador logado pode conferir os boulders lançados pelos outros
-- (controle contra fraude). Ninguém altera nada por aqui.
-- Seguro rodar mais de uma vez.
-- =====================================================================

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
