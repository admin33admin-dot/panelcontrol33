-- ============================================================
-- Retención: ligar cada contacto resuelto al turno que estaba abierto
-- en ese momento, para que se vea en la fila del turno (como ya pasa
-- con "mensajes de publicidad").
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

alter table retencion_contactos add column if not exists shift_id uuid references shifts(id);

create or replace function session_retencion_marcar(input_token uuid, target_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_nombre text; v_shift_id uuid;
begin
  select e.nombre into v_nombre
  from sessions s join employees e on e.id = s.empleado_id
  where s.token = input_token and s.expires_at > now();
  if v_nombre is null then return false; end if;

  select id into v_shift_id from shifts
  where responsable = v_nombre and status = 'abierto' and archivado = false
  limit 1;

  update retencion_contactos
  set contactado = true, contactado_por = v_nombre, contactado_at = now(), shift_id = v_shift_id
  where id = target_id and contactado = false;

  return found;
end;
$function$;

create or replace function session_retencion_no_encontrado(input_token uuid, target_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_nombre text; v_shift_id uuid;
begin
  select e.nombre into v_nombre
  from sessions s join employees e on e.id = s.empleado_id
  where s.token = input_token and s.expires_at > now();
  if v_nombre is null then return false; end if;

  select id into v_shift_id from shifts
  where responsable = v_nombre and status = 'abierto' and archivado = false
  limit 1;

  update retencion_contactos
  set contactado = true, contactado_por = v_nombre, contactado_at = now(), no_encontrado = true, shift_id = v_shift_id
  where id = target_id and contactado = false;

  return found;
end;
$function$;

-- ---------- Resumen por turno (para la fila del turno en Admin → Turnos) ----------
create or replace function admin_retencion_por_turno(input_admin_pin text)
returns table(shift_id uuid, contactados int, no_encontrados int)
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return; end if;

  return query
    select r.shift_id,
      count(*) filter (where r.no_encontrado = false)::int,
      count(*) filter (where r.no_encontrado = true)::int
    from retencion_contactos r
    where r.shift_id is not null
    group by r.shift_id;
end;
$function$;
