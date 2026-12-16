-- 008: edição de cadastro pelo escalador e pela organização
-- Rode uma vez no SQL Editor do Supabase (depois do 007).

-- 1) O escalador edita só os campos do cadastro. A equipe muda apenas pelas
--    funções de equipe (código), não por update direto.
revoke update on escaladores from authenticated;
grant update (nome, unidade_id, categoria, categoria_adulta, sexo, nascimento, codigo_ranking)
  on escaladores to authenticated;

-- 2) Depois do primeiro lançamento, só a organização muda unidade, categoria,
--    ranking adulto e sexo (o sexo entra no handicap da equipe).
create or replace function escaladores_trava() returns trigger language plpgsql
security definer set search_path = public as $$
begin
  if eh_admin(old.unidade_id) then return new; end if;
  if (new.unidade_id is distinct from old.unidade_id
      or new.categoria is distinct from old.categoria
      or new.categoria_adulta is distinct from old.categoria_adulta
      or new.sexo is distinct from old.sexo)
     and exists (select 1 from lancamentos where escalador_id = old.id) then
    raise exception 'Depois do primeiro lançamento, só a organização pode mudar unidade, categoria ou sexo.';
  end if;
  if new.unidade_id is distinct from old.unidade_id and old.equipe_id is not null then
    raise exception 'Saia da equipe antes de mudar de unidade.';
  end if;
  return new;
end $$;

-- 3) Organização: tirar alguém da equipe (antes era update direto)
create or replace function admin_tirar_da_equipe(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare u text;
begin
  select unidade_id into u from escaladores where id = p_id;
  if u is null or not eh_admin(u) then raise exception 'Sem permissão.'; end if;
  update escaladores set equipe_id = null where id = p_id;
end $$;

-- 4) Organização: ver o e-mail de login do escalador (para atendimento na recepção)
create or replace function admin_email_escalador(p_id uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare u text; e text;
begin
  select unidade_id into u from escaladores where id = p_id;
  if u is null or not eh_admin(u) then raise exception 'Sem permissão.'; end if;
  select email into e from auth.users where id = p_id;
  return e;
end $$;

revoke execute on function admin_tirar_da_equipe(uuid), admin_email_escalador(uuid) from public, anon;
grant execute on function admin_tirar_da_equipe(uuid), admin_email_escalador(uuid) to authenticated;
