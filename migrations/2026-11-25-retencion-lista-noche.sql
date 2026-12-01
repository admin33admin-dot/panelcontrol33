-- ============================================================
-- Retención se separa por empleado:
--   - O y P siguen compartiendo la tanda de siempre (nuevos + bajaron
--     consumo, cupo_diario_retencion).
--   - A ya no entra a esa tanda — en cambio ve su propia lista chica
--     (máx. 15) de clientes que más recurren DE NOCHE y bajaron su
--     ritmo, calculado solo sobre cargas de turnos con turno_label =
--     'Noche'. Misma mecánica de siempre (un solo botón "Contacté",
--     se arma sola, no repite a nadie en 14 días).
--
-- Reutiliza la tabla retencion_contactos ya existente con un motivo
-- nuevo ('noche_bajo') — no se crea ninguna tabla nueva. No rompe nada
-- de lo que ya corre para O/P.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

insert into app_config (key, value) values
  ('cupo_diario_retencion_noche', '15')
on conflict (key) do nothing;

-- La tanda de O/P ahora se cuenta y se arma SOLO para sus dos motivos —
-- así no se bloquea ni se mezcla con la lista de A.
create or replace function retencion_generar_si_vacio()
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_pendientes int;
  v_cupo int;
begin
  select count(*) into v_pendientes from retencion_contactos
    where contactado = false and motivo in ('nuevo', 'bajo_consumo');
  if v_pendientes > 0 then return; end if;

  select coalesce((select value::int from app_config where key = 'cupo_diario_retencion'), 30) into v_cupo;

  with ops_cliente as (
    select s.fecha, op->>'cliente' as cliente
    from shifts s
    cross join lateral jsonb_array_elements(s.ops) as op
    where s.status = 'cerrado' and s.archivado = false
      and op->>'tipo' = 'carga'
      and coalesce(op->>'cliente', '') <> ''
  ),
  agregado as (
    select
      cliente,
      min(fecha) as primera_fecha,
      count(*) filter (where fecha >= current_date - 30) as cargas_recientes,
      count(*) filter (where fecha >= current_date - 60 and fecha < current_date - 30) as cargas_anteriores
    from ops_cliente
    group by cliente
  ),
  candidatos as (
    select
      cliente, primera_fecha, cargas_anteriores, cargas_recientes,
      case
        when primera_fecha >= current_date - 30 then 'nuevo'
        when cargas_anteriores >= 3 and cargas_recientes <= cargas_anteriores * 0.5 then 'bajo_consumo'
        else null
      end as motivo
    from agregado
  )
  insert into retencion_contactos (cliente, motivo, fecha_asignado)
  select c.cliente, c.motivo, current_date
  from candidatos c
  where c.motivo is not null
    and not exists (
      select 1 from retencion_contactos rc
      where rc.cliente = c.cliente and rc.created_at >= now() - interval '14 days'
    )
  order by (c.motivo = 'nuevo') desc, c.primera_fecha desc nulls last, (c.cargas_anteriores - c.cargas_recientes) desc
  limit v_cupo;
end;
$function$;

-- ---------- Lista chica de A: recurrentes de noche que bajaron el ritmo ----------
create or replace function retencion_generar_noche_si_vacio()
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_pendientes int;
  v_cupo int;
begin
  select count(*) into v_pendientes from retencion_contactos
    where contactado = false and motivo = 'noche_bajo';
  if v_pendientes > 0 then return; end if;

  select coalesce((select value::int from app_config where key = 'cupo_diario_retencion_noche'), 15) into v_cupo;

  with ops_cliente as (
    -- Solo cargas de turnos de Noche — a propósito: esta lista mide el
    -- patrón nocturno del cliente, no su actividad total.
    select s.fecha, op->>'cliente' as cliente
    from shifts s
    cross join lateral jsonb_array_elements(s.ops) as op
    where s.status = 'cerrado' and s.archivado = false and s.turno_label = 'Noche'
      and op->>'tipo' = 'carga'
      and coalesce(op->>'cliente', '') <> ''
  ),
  agregado as (
    select
      cliente,
      count(*) filter (where fecha >= current_date - 30) as cargas_recientes,
      count(*) filter (where fecha >= current_date - 60 and fecha < current_date - 30) as cargas_anteriores
    from ops_cliente
    group by cliente
  )
  insert into retencion_contactos (cliente, motivo, fecha_asignado)
  select a.cliente, 'noche_bajo', current_date
  from agregado a
  where a.cargas_anteriores >= 3 and a.cargas_recientes <= a.cargas_anteriores * 0.5
    and not exists (
      select 1 from retencion_contactos rc
      where rc.cliente = a.cliente and rc.created_at >= now() - interval '14 days'
    )
  order by (a.cargas_anteriores - a.cargas_recientes) desc
  limit v_cupo;
end;
$function$;

-- ---------- Lista vigente: ahora depende de quién está logueado ----------
create or replace function session_retencion_list(input_token uuid)
returns table(
  id uuid, cliente text, numero text, motivo text,
  contactado boolean, contactado_por text, contactado_at timestamptz,
  volvio_a_cargar boolean
)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare emp record;
begin
  select * into emp from session_employee(input_token);
  if emp.id is null then return; end if;

  if emp.nombre = 'A' then
    perform retencion_generar_noche_si_vacio();
  else
    perform retencion_top_up_nuevos();
    perform retencion_generar_si_vacio();
  end if;

  return query
    select
      r.id, r.cliente, r.numero, r.motivo, r.contactado, r.contactado_por, r.contactado_at,
      exists (
        select 1 from shifts s
        cross join lateral jsonb_array_elements(s.ops) as op
        where s.status = 'cerrado' and s.archivado = false
          and op->>'tipo' = 'carga' and op->>'cliente' = r.cliente
          and r.contactado_at is not null and s.fecha > r.contactado_at::date
      ) as volvio_a_cargar
    from retencion_contactos r
    where (r.contactado = false or r.contactado_at::date = current_date)
      and (
        (emp.nombre = 'A' and r.motivo = 'noche_bajo')
        or (emp.nombre <> 'A' and r.motivo in ('nuevo', 'bajo_consumo'))
      )
    order by r.contactado, r.created_at;
end;
$function$;
