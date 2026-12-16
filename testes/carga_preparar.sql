-- Prepara o teste de carga: unidade fictícia "T", etapa aberta por 3 horas e 30 boulders.
-- Não mexe nas unidades reais.
insert into unidades (id, nome) values ('T', 'Teste de carga') on conflict (id) do nothing;
insert into etapas (unidade_id, nome, inicio, fim)
values ('T', 'Teste de carga', now() - interval '10 minutes', now() + interval '3 hours');
insert into boulders (unidade_id, cor, pontos_top, movimentos)
select 'T', c.cor, c.pts, 6 + (random() * 14)::int
from generate_series(1, 5) g,
     (values ('branco',15),('amarelo',20),('verde',25),('azul',30),('vermelho',35),('preto',40)) c(cor, pts);
select codigo from boulders where unidade_id = 'T' order by codigo;
