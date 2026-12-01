-- ============================================================
-- Corrección: la lista nocturna no es "para A" por nombre, es para
-- quien esté TRABAJANDO el turno de Noche en este momento — así el
-- franquero (J) también la ve cuando cubre la noche, y vería la
-- general si cubre mañana o tarde.
--
-- Se fija en el turno ABIERTO de la sesión (turno_label), no en el
-- nombre del empleado. Si no hay turno abierto, cae en la lista
-- general (default seguro).
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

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
declare emp record; v_turno text;
begin
  select * into emp from session_employee(input_token);
  if emp.id is null then return; end if;

  select turno_label into v_turno from shifts
  where responsable = emp.nombre and status = 'abierto' and archivado = false
  limit 1;

  if v_turno = 'Noche' then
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
        (v_turno = 'Noche' and r.motivo = 'noche_bajo')
        or (v_turno is distinct from 'Noche' and r.motivo in ('nuevo', 'bajo_consumo'))
      )
    order by r.contactado, r.created_at;
end;
$function$;
