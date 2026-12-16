-- Prepara o teste de 2 etapas na unidade fictícia "T" (rode DEPOIS do 004_etapas_ranking_geral.sql).
-- As duas etapas ficam abertas ao mesmo tempo por 3 horas, só para o teste.
insert into unidades (id, nome) values ('T', 'Teste de carga') on conflict (id) do nothing;
with e as (
  insert into etapas (unidade_id, nome, inicio, fim) values
    ('T', 'Etapa 1 (teste)', now() - interval '10 minutes', now() + interval '3 hours'),
    ('T', 'Etapa 2 (teste)', now() - interval '5 minutes',  now() + interval '3 hours')
  returning id, nome)
insert into boulders (codigo, unidade_id, etapa_id, cor, pontos_top, movimentos)
select 'T-' || case when e.nome like 'Etapa 1%' then '1' else '2' end || c.n, 'T', e.id, c.cor, c.pts, 10
from e, (values (1,'verde',25),(2,'azul',30),(3,'vermelho',35),(4,'preto',40)) c(n, cor, pts);
select codigo, etapa_id from boulders where codigo like 'T-1_' or codigo like 'T-2_' order by codigo;
