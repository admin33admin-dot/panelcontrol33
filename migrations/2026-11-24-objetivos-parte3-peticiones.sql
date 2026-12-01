-- ============================================================
-- Objetivos — Parte 3: Peticiones. % de cargas por petición vs
-- manual, y tiempo de aprobación, 100% automático a partir de la
-- tabla robot_cargas que ya existe (ninguna tabla ni campo nuevo).
--
-- Cómo se mide:
--   - "Peticiones" = filas de robot_cargas que llegaron a un estado
--     final (aprobada = la aprobó el robot solo, resuelta/revisada =
--     la resolvió un humano), repartidas a su turno por horario
--     (mismo criterio que ya usamos para importar Ganamos por turno).
--   - "Tiempo de aprobación" = actualizado_at - pedida_at, para esas
--     mismas filas — da igual si la cerró el robot o el empleado, la
--     meta es que a NADIE le quede esperando más de 2 minutos.
--   - "% por petición" = peticiones del turno / total de cargas del
--     turno (shift.ops con tipo='carga'). Es una aproximación: asume
--     que cada petición cerrada se convirtió en una carga real, no un
--     cruce exacto operación por operación — razonable para esta
--     medición y muchísimo más simple/robusto que intentar casar cada
--     fila una por una.
--
-- OJO: filtra por modo = 'activo' — mientras el robot esté en modo
-- "sombra" (prueba), sus decisiones no son aprobaciones reales. Y
-- hasta que conectes la cuenta, robot_cargas va a estar vacía: estas
-- funciones van a devolver 0/sin datos, no es un error.
--
-- No toca ninguna tabla ni función existente.
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

-- ---------- Detalle turno a turno del mes — solo admin ----------
create or replace function admin_peticiones_turno(input_admin_pin text, p_anio int default null, p_mes int default null)
returns table(shift_id uuid, responsable text, fecha date, total_cargas int, peticiones int, tiempo_prom_seg numeric)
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
    with turnos as (
      select
        s.id, s.responsable, s.fecha,
        (s.fecha + s.hora_inicio) as inicio,
        case when s.hora_fin is null then (s.fecha + s.hora_inicio + interval '12 hours')
             when s.hora_fin <= s.hora_inicio then (s.fecha + interval '1 day' + s.hora_fin)
             else (s.fecha + s.hora_fin) end as fin,
        (select count(*) from jsonb_array_elements(coalesce(s.ops, '[]'::jsonb)) op where op->>'tipo' = 'carga') as total_cargas
      from shifts s
      where s.status = 'cerrado' and s.archivado = false
        and extract(year from s.fecha)::int = v_anio and extract(month from s.fecha)::int = v_mes
    )
    select t.id, t.responsable, t.fecha, t.total_cargas::int,
      count(rc.peticion_id)::int,
      avg(extract(epoch from (rc.actualizado_at - rc.pedida_at)))
    from turnos t
    left join robot_cargas rc on rc.modo = 'activo'
      and rc.estado in ('aprobada', 'resuelta', 'revisada')
      and rc.pedida_at >= t.inicio and rc.pedida_at < t.fin
    group by t.id, t.responsable, t.fecha, t.total_cargas
    order by t.fecha;
end;
$function$;

-- ---------- Resumen del mes de UN empleado — solo lo propio ----------
create or replace function session_mis_peticiones_mes(input_token uuid, p_anio int default null, p_mes int default null)
returns table(total_cargas int, peticiones int, tiempo_prom_seg numeric)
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
    with turnos as (
      select
        s.id,
        (s.fecha + s.hora_inicio) as inicio,
        case when s.hora_fin is null then (s.fecha + s.hora_inicio + interval '12 hours')
             when s.hora_fin <= s.hora_inicio then (s.fecha + interval '1 day' + s.hora_fin)
             else (s.fecha + s.hora_fin) end as fin,
        (select count(*) from jsonb_array_elements(coalesce(s.ops, '[]'::jsonb)) op where op->>'tipo' = 'carga') as total_cargas
      from shifts s
      where s.status = 'cerrado' and s.archivado = false and s.responsable = emp.nombre
        and extract(year from s.fecha)::int = v_anio and extract(month from s.fecha)::int = v_mes
    )
    select coalesce(sum(t.total_cargas), 0)::int,
      count(rc.peticion_id)::int,
      avg(extract(epoch from (rc.actualizado_at - rc.pedida_at)))
    from turnos t
    left join robot_cargas rc on rc.modo = 'activo'
      and rc.estado in ('aprobada', 'resuelta', 'revisada')
      and rc.pedida_at >= t.inicio and rc.pedida_at < t.fin;
end;
$function$;
