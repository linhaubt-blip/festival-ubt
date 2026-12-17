-- Ajusta o sexo dos escaladores da simulação para combinar com o primeiro nome
-- (na primeira versão o sexo foi sorteado). Os rankings se recalculam sozinhos.
update escaladores set sexo = case when split_part(nome, ' ', 1) in
  ('Ana','Carla','Eduarda','Gabriela','Isabela','Karina','Mariana','Olivia','Rafaela','Tatiana','Yasmin','Beatriz',
   'Daniela','Fernanda','Helena','Júlia','Laura','Natália','Paula','Sofia','Valentina','Alice','Lívia')
  then 'F' else 'M' end
where unidade_id = 'S';
select sexo, count(*) from escaladores where unidade_id = 'S' group by sexo;
