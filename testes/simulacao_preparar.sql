-- Simulação completa: unidade fictícia "S" com 2 etapas que contam para o ranking geral.
-- ~190 escaladores (30 a 50 por categoria), equipes, 20 boulders por etapa, 5 a 15 boulders por escalador.
-- Os escaladores são fictícios (não conseguem entrar no app). Para apagar tudo: simulacao_limpar.sql
-- Rode no SQL Editor do Supabase. Pode rodar de novo: ele apaga a simulação anterior antes.

-- limpa uma simulação anterior
delete from historico_lancamentos where escalador_id in (select id from escaladores where unidade_id = 'S');
delete from auth.users where email like 'simul.%@ubtescalada.com.br';
delete from escaladores where unidade_id = 'S';
delete from equipes where unidade_id = 'S';
delete from etapas where unidade_id = 'S';
delete from unidades where id = 'S';

do $$
declare
  nomes text[] := array['Ana','Bruno','Carla','Diego','Eduarda','Felipe','Gabriela','Heitor','Isabela','João',
    'Karina','Lucas','Mariana','Nicolas','Olivia','Pedro','Rafaela','Samuel','Tatiana','Vinícius','Yasmin','Arthur',
    'Beatriz','Caio','Daniela','Enzo','Fernanda','Gustavo','Helena','Igor','Júlia','Leonardo','Laura','Matheus',
    'Natália','Otávio','Paula','Rodrigo','Sofia','Thiago','Valentina','Miguel','Alice','Davi','Lívia','Bernardo'];
  sobrenomes text[] := array['Silva','Santos','Oliveira','Souza','Lima','Pereira','Costa','Rodrigues','Almeida',
    'Nascimento','Carvalho','Araújo','Ribeiro','Gomes','Martins','Rocha','Barbosa','Moura','Dias','Teixeira',
    'Freitas','Cardoso','Mendes','Ramos','Batista','Campos','Vieira','Monteiro','Pinto','Correia'];
  -- categoria, quantidade, habilidade média (0 a 1)
  cats text[] := array['comecei_ontem','ja_sou_da_galera','sapatilha_de_ouro','semente','broto'];
  qtds int[] := array[45, 40, 32, 30, 42];
  hab numeric[] := array[0.30, 0.50, 0.72, 0.25, 0.40];
  -- boulders de cada etapa: cor, tipo, pontos do TOP, dificuldade (0 a 1)
  bcor text[]  := array['branco','branco','amarelo','amarelo','amarelo','verde','verde','verde','azul','azul',
                        'azul','vermelho','vermelho','vermelho','preto','preto','dourado','branco','desafio','desafio'];
  btipo text[] := array['normal','normal','normal','normal','normal','normal','normal','normal','normal','normal',
                        'normal','normal','normal','normal','normal','normal','normal','kids','monte','slab'];
  bpts int[]   := array[15,15,20,20,20,25,25,25,30,30,30,35,35,35,40,40,45,15,40,40];
  bdif numeric[] := array[0.05,0.10,0.15,0.20,0.22,0.30,0.33,0.36,0.45,0.48,0.50,0.60,0.63,0.66,0.75,0.80,0.90,0.05,0.70,0.65];
  et1 bigint; et2 bigint; etapa_ids bigint[];
  esc record; b record; eid bigint;
  uid uuid; i int; k int; c int; n int; h numeric; sx text; p numeric; r numeric; res text; ag int;
  nome text; usados text[] := '{}';
begin
  perform setseed(0.2027);
  insert into unidades (id, nome) values ('S', 'Simulação');
  insert into etapas (unidade_id, nome, inicio, fim, conta_geral, exige_inscricao)
    values ('S', 'Etapa 1 (simulação)', '2026-11-07 09:00-03', '2026-11-07 18:00-03', true, true) returning id into et1;
  insert into etapas (unidade_id, nome, inicio, fim, conta_geral, exige_inscricao)
    values ('S', 'Etapa 2 (simulação)', '2026-11-21 09:00-03', '2026-11-21 18:00-03', true, true) returning id into et2;
  etapa_ids := array[et1, et2];

  -- 20 boulders por etapa (S-101..S-120 e S-201..S-220), movimentos entre 6 e 14
  for k in 1..2 loop
    for i in 1..20 loop
      insert into boulders (codigo, unidade_id, etapa_id, cor, tipo, pontos_top, movimentos)
      values ('S-' || k || lpad(i::text, 2, '0'), 'S', etapa_ids[k], bcor[i], btipo[i], bpts[i], 6 + floor(random() * 9)::int);
    end loop;
  end loop;

  -- 24 equipes (só adultos entram em equipe nesta simulação)
  for i in 1..24 loop
    insert into equipes (unidade_id, nome, codigo)
    values ('S', (array['Crimpers','Agarra Forte','Dino Team','Pé de Gato','Magnésio','Calcanhar','Regleta','Reglete',
                        'Bote Certo','Top ou Nada','Sem Pé','Tufa','Fissura','Teto','Negativo','Positivo','Aresta',
                        'Pinça','Abaulada','Monodedo','Dinâmica','Estática','Beta Flash','Projeto'])[i],
            'SIM' || lpad(i::text, 2, '0'));
  end loop;

  -- escaladores
  for c in 1..5 loop
    for i in 1..qtds[c] loop
      loop
        nome := nomes[1 + floor(random() * array_length(nomes, 1))::int] || ' '
             || sobrenomes[1 + floor(random() * array_length(sobrenomes, 1))::int];
        exit when not nome = any(usados);
      end loop;
      usados := usados || nome;
      uid := gen_random_uuid();
      perform random();  -- mantém a sequência do sorteio
      sx := case when split_part(nome, ' ', 1) in ('Ana','Carla','Eduarda','Gabriela','Isabela','Karina','Mariana',
              'Olivia','Rafaela','Tatiana','Yasmin','Beatriz','Daniela','Fernanda','Helena','Júlia','Laura','Natália',
              'Paula','Sofia','Valentina','Alice','Lívia') then 'F' else 'M' end;
      insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                              raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                              confirmation_token, recovery_token, email_change_token_new, email_change)
      values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated',
              'simul.' || cats[c] || '.' || i || '@ubtescalada.com.br', '', now(),
              '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '');
      insert into escaladores (id, nome, unidade_id, categoria, categoria_adulta, sexo, nascimento)
      values (uid, nome, 'S', cats[c],
              case when cats[c] in ('semente','broto') and random() < 0.2 then 'comecei_ontem' end,
              sx,
              case when cats[c] = 'semente' then date '2018-01-01' when cats[c] = 'broto' then date '2014-01-01'
                   else date '1995-01-01' end + floor(random() * 1500)::int);
    end loop;
  end loop;

  -- equipes: 3 a 5 adultos sorteados por equipe
  for i in 1..24 loop
    update escaladores set equipe_id = (select id from equipes where codigo = 'SIM' || lpad(i::text, 2, '0'))
    where id in (select id from escaladores
                 where unidade_id = 'S' and equipe_id is null and categoria not in ('semente','broto')
                 order by random() limit 3 + floor(random() * 3)::int);
  end loop;

  -- inscrições e lançamentos
  for esc in select e.*, (array[0.30, 0.50, 0.72, 0.25, 0.40])[array_position(cats, e.categoria)] as base
             from escaladores e where unidade_id = 'S' order by nome loop
    h := least(0.95, greatest(0.05, esc.base + (random() - 0.5) * 0.4));   -- habilidade individual
    for k in 1..2 loop
      continue when random() < (case k when 1 then 0.12 else 0.20 end);    -- quem faltou à etapa
      eid := etapa_ids[k];
      insert into inscricoes (etapa_id, escalador_id) values (eid, esc.id);
      n := 5 + floor(random() * 11)::int;                                    -- 5 a 15 boulders
      for b in select bo.*, bdif[(substr(bo.codigo, 4))::int] as dif
               from boulders bo
               where bo.etapa_id = eid and (bo.tipo <> 'kids' or esc.categoria in ('semente','broto'))
               order by random() limit n loop
        p := least(0.97, greatest(0.03, 0.5 + (h - b.dif) * 1.6));          -- chance de TOP
        r := random();
        if r < p then
          res := case when random() < 0.35 + h * 0.4 then 'top1' else 'top2' end; ag := null;
        else
          res := 'parcial'; ag := floor(random() * b.movimentos)::int;      -- 0 a movimentos-1
        end if;
        insert into lancamentos (escalador_id, boulder_id, resultado, agarras, pontos)
        values (esc.id, b.id, res, ag, 0);
      end loop;
    end loop;
  end loop;
end $$;

-- resumo
select c.categoria, count(*) as escaladores,
       count(*) filter (where e.equipe_id is not null) as em_equipe,
       count(*) filter (where e.categoria_adulta is not null) as tambem_adulto
from escaladores e cross join lateral (select e.categoria) c
where e.unidade_id = 'S' group by c.categoria order by 1;
select et.nome, count(distinct i.escalador_id) as inscritos,
       (select count(*) from lancamentos l join boulders b on b.id = l.boulder_id where b.etapa_id = et.id) as lancamentos
from etapas et left join inscricoes i on i.etapa_id = et.id where et.unidade_id = 'S' group by et.id, et.nome order by et.nome;
