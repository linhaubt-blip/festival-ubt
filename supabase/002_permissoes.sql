-- =====================================================================
-- Permissões explícitas para o site (Data API).
-- Projetos novos do Supabase não liberam tabelas novas automaticamente.
-- O acesso linha a linha continua controlado pelas regras (RLS) do schema.sql.
-- Seguro rodar mais de uma vez.
-- =====================================================================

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
