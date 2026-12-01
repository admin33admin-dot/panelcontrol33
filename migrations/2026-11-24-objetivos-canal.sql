-- ============================================================
-- Objetivos — Parte 2: Canal. Un solo campo manual (personas en la
-- comunidad al cierre), todo lo demás sale solo.
--
-- Agrega una columna nueva a shifts (nullable, no rompe filas viejas
-- ni ninguna consulta existente) y recrea session_close_turno con UN
-- parámetro más al final, con default null — mismo patrón ya usado en
-- esta base para no dejar dos firmas de la misma función conviviendo
-- (ver nota de "funciones duplicadas" en schema.sql): se borra la firma
-- vieja de 12 parámetros y se crea la de 13, no quedan las dos.
--
-- "Obligatorio" se hace cumplir en dos lugares: en la pantalla (no deja
-- apretar Cerrar turno sin completarlo) Y en esta función (si llega en
-- null, no cierra el turno) — así no alcanza con saltearse la pantalla.
-- OJO: hasta que el frontend nuevo esté desplegado, una pestaña vieja
-- abierta va a fallar al cerrar turno con este mensaje; nada se corrompe,
-- pero avisale al equipo que recargue la página antes del próximo cierre.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

alter table shifts add column if not exists canal_cierre int;

drop function if exists session_close_turno(uuid, uuid, time, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, text);
drop function if exists session_close_turno(uuid, uuid, time, text, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, jsonb, text, int);

create function session_close_turno(
  input_token uuid, target_id uuid, nueva_hora_fin time without time zone, nuevo_turno_label text,
  nuevo_bill_inicio jsonb, nuevo_bill_cierre jsonb, nuevo_stock_inicio jsonb, nuevo_stock_cierre jsonb,
  nuevos_ops jsonb, nuevas_bajadas jsonb, nuevos_movs jsonb, nuevas_notas text,
  nuevo_canal_cierre int default null
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare emp record; v_updated int; v_ops jsonb;
begin
  select * into emp from session_employee(input_token);
  if emp.id is null then
    return false;
  end if;

  if nuevo_canal_cierre is null then
    return false;
  end if;

  -- Mismo vínculo que en session_autosave_turno, se corre también al cerrar
  -- por si se cargó alguna operación justo antes de cerrar.
  select coalesce(jsonb_agg(
    case
      when (elem->>'origen') = 'lista'
        and (elem->>'origen_base_id') is null
        and coalesce(elem->>'cliente', '') <> ''
      then elem || coalesce(
        (select jsonb_build_object('origen_base_id', c.base_id, 'origen_contact_id', c.id)
         from contacts c
         where c.estado = 'cargado' and c.numero <> ''
           and c.numero like '%' || (elem->>'cliente')
         order by c.estado_actualizado_at desc nulls last
         limit 1),
        '{}'::jsonb
      )
      else elem
    end
  ), '[]'::jsonb)
  into v_ops
  from jsonb_array_elements(nuevos_ops) elem;

  update shifts set
    status = 'cerrado',
    hora_fin = nueva_hora_fin,
    turno_label = nuevo_turno_label,
    bill_inicio = nuevo_bill_inicio, bill_cierre = nuevo_bill_cierre,
    stock_inicio = nuevo_stock_inicio, stock_cierre = nuevo_stock_cierre,
    ops = v_ops, bajadas = nuevas_bajadas, movs = nuevos_movs, notas = nuevas_notas,
    canal_cierre = nuevo_canal_cierre,
    updated_at = now(), cerrado_at = now()
  where id = target_id and responsable = emp.nombre and status = 'abierto';

  get diagnostics v_updated = row_count;
  return v_updated > 0;
end;
$function$;

-- ---------- Total del canal — lo ve cualquier empleado logueado ----------
-- Es la meta de TODOS, no el desglose por persona — por eso no pide ni
-- filtra por empleado, solo valida que la sesión sea válida.
create or replace function session_canal_total(input_token uuid)
returns table(total int, delta_ultimo_turno int)
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not exists (select 1 from sessions where token = input_token and expires_at > now()) then
    return;
  end if;

  return query
    with serie as (
      select canal_cierre, cerrado_at,
        canal_cierre - lag(canal_cierre) over (order by cerrado_at) as delta
      from shifts
      where canal_cierre is not null and status = 'cerrado'
    )
    select canal_cierre, delta from serie order by cerrado_at desc limit 1;
end;
$function$;

-- ---------- Lo que YO sumé/resté al canal este mes — solo lo propio ----------
create or replace function session_mi_canal_mes(input_token uuid, p_anio int default null, p_mes int default null)
returns table(acumulado int)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare emp record; v_anio int; v_mes int;
begin
  select * into emp from session_employee(input_token);
  if emp.id is null then return; end if;

  v_anio := coalesce(p_anio, extract(year from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);
  v_mes := coalesce(p_mes, extract(month from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);

  return query
    with serie as (
      select responsable, fecha, canal_cierre,
        canal_cierre - lag(canal_cierre) over (order by cerrado_at) as delta
      from shifts
      where canal_cierre is not null and status = 'cerrado'
    )
    select coalesce(sum(delta), 0)::int
    from serie
    where responsable = emp.nombre
      and extract(year from fecha)::int = v_anio
      and extract(month from fecha)::int = v_mes;
end;
$function$;

-- ---------- Detalle turno a turno del mes — solo admin ----------
create or replace function admin_canal_historial(input_admin_pin text, p_anio int default null, p_mes int default null)
returns table(shift_id uuid, responsable text, fecha date, canal_cierre int, delta int)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_anio int; v_mes int;
begin
  if not verify_admin_pin(input_admin_pin) then return; end if;

  v_anio := coalesce(p_anio, extract(year from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);
  v_mes := coalesce(p_mes, extract(month from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);

  return query
    with serie as (
      select id, responsable, fecha, cerrado_at, canal_cierre,
        canal_cierre - lag(canal_cierre) over (order by cerrado_at) as delta
      from shifts
      where canal_cierre is not null and status = 'cerrado'
    )
    select id, responsable, fecha, canal_cierre, delta
    from serie
    where extract(year from fecha)::int = v_anio and extract(month from fecha)::int = v_mes
    order by fecha, cerrado_at;
end;
$function$;

-- ---------- Acumulado por empleado del mes — solo admin ----------
create or replace function admin_canal_por_empleado(input_admin_pin text, p_anio int default null, p_mes int default null)
returns table(empleado text, acumulado int)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_anio int; v_mes int;
begin
  if not verify_admin_pin(input_admin_pin) then return; end if;

  v_anio := coalesce(p_anio, extract(year from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);
  v_mes := coalesce(p_mes, extract(month from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);

  return query
    with serie as (
      select responsable, fecha,
        canal_cierre - lag(canal_cierre) over (order by cerrado_at) as delta
      from shifts
      where canal_cierre is not null and status = 'cerrado'
    )
    select responsable, coalesce(sum(delta), 0)::int
    from serie
    where extract(year from fecha)::int = v_anio and extract(month from fecha)::int = v_mes
    group by responsable;
end;
$function$;
