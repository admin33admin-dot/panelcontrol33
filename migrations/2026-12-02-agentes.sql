-- ============================================================
-- Agentes: vendedores con cartera propia a los que la oficina les provee
-- fichas (en Ganamos y/o Bet) — no son clientes finales, así que sus
-- cargas/retiros se tienen que poder ver aparte, no mezcladas con el
-- ranking de clientes.
--
-- Cómo funciona: el admin carga acá la lista de agentes con su usuario de
-- Ganamos y/o de Bet (el mismo agente puede operar en las dos). Al
-- importar (GanamosImportTab / BetImportTab), si el usuario de una fila
-- coincide con un agente, esa operación se guarda con "agente" en vez de
-- "cliente" — así no ensucia el ranking de clientes, y después se puede
-- armar un reporte filtrando por ese campo.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

create table if not exists agentes (
  id uuid primary key default gen_random_uuid(),
  nombre text not null,
  usuario_ganamos text,
  usuario_bet text,
  activo boolean not null default true,
  created_at timestamptz not null default now()
);
alter table agentes enable row level security;
-- Sin policies: cerrada a la clave pública, solo por las admin_* de abajo.

create or replace function admin_list_agentes(input_admin_pin text)
returns setof agentes
language sql
security definer
set search_path to 'public'
as $function$
  select * from agentes
  where verify_admin_pin(input_admin_pin) = true
  order by nombre;
$function$;

create or replace function admin_add_agente(input_admin_pin text, p_nombre text, p_usuario_ganamos text, p_usuario_bet text)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return false; end if;
  insert into agentes (nombre, usuario_ganamos, usuario_bet)
  values (p_nombre, nullif(p_usuario_ganamos, ''), nullif(p_usuario_bet, ''));
  return true;
end;
$function$;

create or replace function admin_update_agente(
  input_admin_pin text, target_id uuid, p_nombre text, p_usuario_ganamos text, p_usuario_bet text, p_activo boolean
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return false; end if;
  update agentes set
    nombre = p_nombre,
    usuario_ganamos = nullif(p_usuario_ganamos, ''),
    usuario_bet = nullif(p_usuario_bet, ''),
    activo = p_activo
  where id = target_id;
  return found;
end;
$function$;
