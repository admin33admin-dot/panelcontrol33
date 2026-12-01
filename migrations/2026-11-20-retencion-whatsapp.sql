-- ============================================================
-- Lista diaria de retención para WhatsApp: clientes nuevos + clientes que
-- bajaron su ritmo de juego, repartidos entre los empleados logueados
-- para que les vayan escribiendo. Pensada para ser MUY simple de usar:
-- un solo botón ("Contacté"), sin estados manuales — el sistema arma la
-- lista sola y detecta solo si el cliente volvió a cargar después.
--
-- No toca nada de Bases (contacts/databases/etc.) — queda 100% aparte e
-- independiente, para que Bases se pueda reactivar el día de mañana sin
-- que esto interfiera.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

insert into app_config (key, value) values
  ('cupo_diario_retencion', '30') -- cuántos clientes entran en la tanda del día (entre nuevos y bajaron consumo)
on conflict (key) do nothing;

create table retencion_contactos (
  id uuid primary key default gen_random_uuid(),
  cliente text not null,
  numero text default '',
  motivo text not null, -- 'nuevo' | 'bajo_consumo'
  fecha_asignado date not null default current_date,
  contactado boolean not null default false,
  contactado_por text,
  contactado_at timestamptz,
  created_at timestamptz not null default now()
);
create index retencion_contactos_fecha_idx on retencion_contactos (fecha_asignado);
create index retencion_contactos_cliente_idx on retencion_contactos (cliente);

alter table retencion_contactos enable row level security;
-- Sin policies públicas a propósito: todo el acceso pasa por las funciones
-- security definer de abajo, validando el token de sesión del empleado.

-- ---------- Suma ya mismo a los clientes recién nuevos (de hoy/ayer) ----------
-- Se llama SIEMPRE, haya o no una tanda en curso — para que un cliente nuevo
-- de ayer no tenga que esperar a que el equipo termine el backlog de días
-- anteriores antes de que alguien le escriba. No cuenta contra el cupo
-- diario (en la práctica son pocos por día).
create or replace function retencion_top_up_nuevos()
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  with ops_cliente as (
    select s.fecha, op->>'cliente' as cliente
    from shifts s
    cross join lateral jsonb_array_elements(s.ops) as op
    where s.status = 'cerrado' and s.archivado = false
      and op->>'tipo' = 'carga'
      and coalesce(op->>'cliente', '') <> ''
  ),
  primeras as (
    select cliente, min(fecha) as primera_fecha
    from ops_cliente
    group by cliente
  )
  insert into retencion_contactos (cliente, motivo, fecha_asignado)
  select p.cliente, 'nuevo', current_date
  from primeras p
  where p.primera_fecha >= current_date - 2 -- de hoy y de ayer, para contactarlos ya mismo
    and not exists (
      select 1 from retencion_contactos rc
      where rc.cliente = p.cliente and rc.created_at >= now() - interval '14 days'
    );
end;
$function$;

-- ---------- Arma la tanda del día si no hay ningún pendiente ----------
-- Se llama sola desde session_retencion_list en cada carga de la pantalla —
-- nadie tiene que apretar nada para que se genere. Los nuevos de hoy/ayer
-- ya habrán entrado por retencion_top_up_nuevos antes de llegar acá, así
-- que esto cubre el resto: nuevos un poco más viejos (hasta 30 días) y los
-- que bajaron consumo.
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
  select count(*) into v_pendientes from retencion_contactos where contactado = false;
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
        -- Nuevo: su primera carga de siempre fue en los últimos 30 días.
        when primera_fecha >= current_date - 30 then 'nuevo'
        -- Bajó consumo: venía jugando regular (3+ veces en el mes anterior)
        -- y en el último mes cayó a la mitad o menos (incluye dejar de jugar del todo).
        when cargas_anteriores >= 3 and cargas_recientes <= cargas_anteriores * 0.5 then 'bajo_consumo'
        else null
      end as motivo
    from agregado
  )
  insert into retencion_contactos (cliente, motivo, fecha_asignado)
  select c.cliente, c.motivo, current_date
  from candidatos c
  where c.motivo is not null
    -- no se repite a nadie que ya haya estado en alguna tanda en los últimos 14 días
    and not exists (
      select 1 from retencion_contactos rc
      where rc.cliente = c.cliente and rc.created_at >= now() - interval '14 days'
    )
  order by (c.motivo = 'nuevo') desc, c.primera_fecha desc nulls last, (c.cargas_anteriores - c.cargas_recientes) desc
  limit v_cupo;
end;
$function$;

-- ---------- Lista vigente: todo lo pendiente + lo resuelto hoy ----------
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
begin
  if not exists (select 1 from sessions where token = input_token and expires_at > now()) then
    return;
  end if;

  perform retencion_top_up_nuevos();
  perform retencion_generar_si_vacio();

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
    -- todo lo pendiente (sin importar de qué tanda sea) + lo ya resuelto HOY
    -- (para el resumen del día) — así un top-up de hoy nunca tapa el backlog
    -- de una tanda anterior que todavía no se terminó.
    where r.contactado = false or r.contactado_at::date = current_date
    order by r.contactado, r.created_at;
end;
$function$;

-- ---------- Marcar "ya le escribí" — un solo botón, sin estados ----------
create or replace function session_retencion_marcar(input_token uuid, target_id uuid)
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
  set contactado = true, contactado_por = v_nombre, contactado_at = now()
  where id = target_id and contactado = false;

  return found;
end;
$function$;

-- ---------- Completar/editar el número de un contacto ----------
create or replace function session_retencion_set_numero(input_token uuid, target_id uuid, nuevo_numero text)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not exists (select 1 from sessions where token = input_token and expires_at > now()) then
    return false;
  end if;

  update retencion_contactos set numero = nuevo_numero where id = target_id;
  return found;
end;
$function$;
