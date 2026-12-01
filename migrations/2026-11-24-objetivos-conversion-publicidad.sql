-- ============================================================
-- Objetivos — Parte 1: conversión de publicidad por empleado, automática.
--
-- No agrega ningún campo manual nuevo. Usa lo que YA existe:
-- publicidad_eventos (tipo 'mensaje' / 'carga'), que el empleado ya
-- carga hoy desde Turno con los contadores +/- de siempre. Cada fila
-- tiene shift_id, y cada turno tiene un único responsable — agrupar
-- por turno ya agrupa por empleado, sin cruzar nada nuevo.
--
-- Esto solo agrega 2 funciones de lectura (security definer, con el
-- mismo candado de siempre: token de empleado o PIN de admin). No
-- toca ninguna tabla ni cambia el comportamiento de Turno/Operaciones.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

-- ---------- Conversión propia del empleado logueado, por mes ----------
-- Para la futura pantalla "Mis objetivos" (Parte 4) — el empleado solo ve
-- lo suyo, nunca una fila de otro.
create or replace function session_mi_conversion_publicidad(input_token uuid, p_anio int default null, p_mes int default null)
returns table(mensajes int, cargas int)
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
    select
      count(*) filter (where pe.tipo = 'mensaje')::int as mensajes,
      count(*) filter (where pe.tipo = 'carga')::int as cargas
    from publicidad_eventos pe
    join shifts s on s.id = pe.shift_id
    where s.responsable = emp.nombre
      and extract(year from s.fecha)::int = v_anio
      and extract(month from s.fecha)::int = v_mes;
end;
$function$;

-- ---------- Conversión de TODOS los empleados, por mes — solo admin ----------
-- Para la futura pantalla "Objetivos" (Parte 5).
create or replace function admin_conversion_publicidad(input_admin_pin text, p_anio int default null, p_mes int default null)
returns table(empleado text, mensajes int, cargas int)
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
    select
      s.responsable as empleado,
      count(*) filter (where pe.tipo = 'mensaje')::int as mensajes,
      count(*) filter (where pe.tipo = 'carga')::int as cargas
    from publicidad_eventos pe
    join shifts s on s.id = pe.shift_id
    where extract(year from s.fecha)::int = v_anio
      and extract(month from s.fecha)::int = v_mes
    group by s.responsable;
end;
$function$;

-- Chequeo rápido una vez corrido (opcional, no hace falta ejecutarlo):
-- select * from admin_conversion_publicidad('TU_PIN_ADMIN', 2026, 11);
