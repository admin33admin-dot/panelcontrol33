-- ============================================================
-- ROBOT DE CARGAS · parte 2 (correr después de 2026-11-11-robot-cargas.sql)
-- Supabase → SQL Editor → Run. Se puede correr más de una vez sin problema.
--
-- 1) Cuando una petición deja de estar pendiente en Ganamos y el robot no la
--    aprobó, queda como "resuelta" (la resolvió el empleado). Así el panel no
--    muestra "esperando" para siempre.
-- 2) Para los casos marcados "Revisar", el admin puede tocar "Ya la revisé".
--    La transferencia sigue bloqueada para el robot (por si el empleado la usó).
-- ============================================================

alter table robot_cargas add column if not exists cerrada_at timestamptz;

-- La transferencia queda bloqueada también cuando el caso se dio por revisado.
drop index if exists robot_cargas_transaccion_unica;
create unique index robot_cargas_transaccion_unica
  on robot_cargas (transaccion_id)
  where transaccion_id is not null and estado in ('aprobaria', 'aprobando', 'aprobada', 'error', 'revisada');

create or replace function robot_cargas_estado(input_token text, ids text[])
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_robot_cargas_token(input_token) then
    raise exception 'codigo_invalido';
  end if;
  return jsonb_build_object(
    'peticiones', coalesce((select jsonb_object_agg(peticion_id, estado)
                            from robot_cargas where peticion_id = any(ids)), '{}'::jsonb),
    'usadas', coalesce((select jsonb_agg(transaccion_id) from robot_cargas
                        where transaccion_id is not null
                          and estado in ('aprobaria', 'aprobando', 'aprobada', 'error', 'revisada')
                          and creado_at > now() - interval '3 days'), '[]'::jsonb)
  );
end;
$function$;

-- El robot avisa cuáles siguen pendientes; las demás se cierran.
-- Solo mira los últimos 3 días y nunca toca las que aprobó el robot.
create or replace function robot_cargas_cerrar(input_token text, pendientes text[])
returns int
language plpgsql
security definer
set search_path to 'public'
as $function$
declare n int;
begin
  if not verify_robot_cargas_token(input_token) then
    raise exception 'codigo_invalido';
  end if;
  update robot_cargas
     set estado = case when estado in ('esperando', 'empleado') then 'resuelta' else estado end,
         cerrada_at = now(), actualizado_at = now()
   where cerrada_at is null
     and creado_at > now() - interval '3 days'
     and estado in ('esperando', 'empleado', 'aprobaria')
     and not (peticion_id = any(coalesce(pendientes, '{}')));
  get diagnostics n = row_count;
  return n;
end;
$function$;

create or replace function admin_robot_cargas_revisada(input_admin_pin text, pid text)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then
    return false;
  end if;
  update robot_cargas set estado = 'revisada', actualizado_at = now()
   where peticion_id = pid and estado in ('error', 'aprobando');
  return found;
end;
$function$;

-- Seguridad: por esta vía el robot solo puede anotar "esperando" o "empleado".
-- Las aprobaciones pasan SIEMPRE por robot_cargas_reservar (que bloquea la transferencia).
create or replace function robot_cargas_anotar(input_token text, p jsonb)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_robot_cargas_token(input_token) then
    raise exception 'codigo_invalido';
  end if;
  if coalesce(p->>'estado', '') not in ('esperando', 'empleado') then
    raise exception 'estado_invalido';
  end if;
  insert into robot_cargas (peticion_id, usuario, monto, titular, pedida_at, estado, motivo, modo,
                            transf_nombre, transf_monto, transf_at)
  values (p->>'peticion_id', p->>'usuario', (p->>'monto')::numeric, p->>'titular',
          (p->>'pedida_at')::timestamptz, p->>'estado', p->>'motivo', p->>'modo',
          p->>'transf_nombre', nullif(p->>'transf_monto', '')::numeric, nullif(p->>'transf_at', '')::timestamptz)
  on conflict (peticion_id) do update
    set estado = excluded.estado, motivo = excluded.motivo, modo = excluded.modo,
        transf_nombre = excluded.transf_nombre, transf_monto = excluded.transf_monto,
        transf_at = excluded.transf_at, actualizado_at = now()
    where robot_cargas.estado in ('esperando', 'empleado');
  return true;
end;
$function$;
