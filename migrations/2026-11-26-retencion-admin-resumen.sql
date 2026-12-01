-- ============================================================
-- Retención: visibilidad para admin de los resultados (contactados,
-- no encontrados, volvieron a cargar), por empleado y por período —
-- hoy no había ninguna pantalla de admin para esto.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

-- ---------- Resumen por empleado, para un rango de fechas ----------
create or replace function admin_retencion_resumen(input_admin_pin text, fecha_desde date default null, fecha_hasta date default null)
returns table(empleado text, contactados int, no_encontrados int, volvieron_a_cargar int)
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return; end if;

  return query
    select
      r.contactado_por,
      count(*) filter (where r.no_encontrado = false)::int,
      count(*) filter (where r.no_encontrado = true)::int,
      count(*) filter (where
        exists (
          select 1 from shifts s
          cross join lateral jsonb_array_elements(s.ops) as op
          where s.status = 'cerrado' and s.archivado = false
            and op->>'tipo' = 'carga' and op->>'cliente' = r.cliente
            and s.fecha > r.contactado_at::date
        )
      )::int
    from retencion_contactos r
    where r.contactado = true and r.contactado_por is not null
      and (fecha_desde is null or r.contactado_at::date >= fecha_desde)
      and (fecha_hasta is null or r.contactado_at::date <= fecha_hasta)
    group by r.contactado_por
    order by r.contactado_por;
end;
$function$;

-- ---------- Clientes marcados "no encontré" y todavía sin número ----------
-- Punto de partida para ir completando la base de teléfonos.
create or replace function admin_retencion_sin_numero(input_admin_pin text)
returns table(cliente text, motivo text, no_encontrado_at timestamptz)
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return; end if;

  return query
    select distinct on (r.cliente) r.cliente, r.motivo, r.contactado_at
    from retencion_contactos r
    where r.no_encontrado = true and coalesce(r.numero, '') = ''
    order by r.cliente, r.contactado_at desc
    limit 200;
end;
$function$;
