-- ============================================================
-- Retención: agregar "No lo encontré" además de "Contacté" — para
-- cuando el cliente no tiene número cargado, el número está mal, o
-- no hay forma de ubicarlo. Pedido real de A.
--
-- Resuelve el contacto igual (sale de la cola, no bloquea la próxima
-- tanda) pero queda marcado distinto, para diferenciarlo de un
-- contacto real.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

alter table retencion_contactos add column if not exists no_encontrado boolean not null default false;

-- session_retencion_list cambia su tabla de retorno (una columna más) —
-- hay que borrar la firma vieja antes de crear la nueva.
drop function if exists session_retencion_list(uuid);

create function session_retencion_list(input_token uuid)
returns table(
  id uuid, cliente text, numero text, motivo text,
  contactado boolean, contactado_por text, contactado_at timestamptz, no_encontrado boolean,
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
      r.id, r.cliente, r.numero, r.motivo, r.contactado, r.contactado_por, r.contactado_at, r.no_encontrado,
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

-- ---------- Marcar "no lo encontré" — segundo botón, al lado de "Contacté" ----------
create or replace function session_retencion_no_encontrado(input_token uuid, target_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_nombre text;
begin
  select e.nombre into v_nombre
  from sessions s join employees e on e.id = s.empleado_id
  where s.token = input_token and s.expires_at > now();
  if v_nombre is null then return false; end if;

  update retencion_contactos
  set contactado = true, contactado_por = v_nombre, contactado_at = now(), no_encontrado = true
  where id = target_id and contactado = false;

  return found;
end;
$function$;
