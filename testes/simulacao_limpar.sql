-- Apaga a simulação (unidade "S" e os escaladores fictícios simul.*).
delete from historico_lancamentos where escalador_id in (select id from escaladores where unidade_id = 'S');
delete from auth.users where email like 'simul.%@ubtescalada.com.br';
delete from escaladores where unidade_id = 'S';
delete from equipes where unidade_id = 'S';
delete from etapas where unidade_id = 'S';
delete from unidades where id = 'S';
