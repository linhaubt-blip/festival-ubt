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
