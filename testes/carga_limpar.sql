-- Apaga tudo o que o teste de carga criou.
delete from historico_lancamentos where escalador_id in (select id from escaladores where unidade_id = 'T');
delete from auth.users where email like 'carga.%@ubtescalada.com.br' or email like 'etapas.%@ubtescalada.com.br';
delete from escaladores where unidade_id = 'T';
delete from equipes where unidade_id = 'T';
delete from boulders where unidade_id = 'T';
delete from etapas where unidade_id = 'T';
delete from unidades where id = 'T';
