-- ============================================================
-- ROBOT DE CARGAS
-- Aprueba solo las peticiones de carga de Ganamos que coinciden con una
-- transferencia que entró a Smartcobro. Los retiros NO los toca.
--
-- Correr en Supabase → SQL Editor → Run (una sola vez).
--
-- Seguridad, igual que la importación de Ganamos:
--   * El robot NO tiene la clave maestra de la base. Usa un código propio
--     (robot_cargas_token) que SOLO sirve para las funciones robot_cargas_*.
--   * Con ese código no se puede leer ni tocar nada más del panel.
--   * El código se genera desde Panel Admin → Robot de cargas (con el PIN de admin).
--   * Cada transferencia de Smartcobro se puede usar UNA sola vez: la base
--     lo garantiza (índice único), aunque el robot falle o se duplique.
-- ============================================================

-- ---------- Tablas ----------
create table if not exists robot_cargas (
  peticion_id     text primary key,          -- ID de la petición en Ganamos
  usuario         text,
  monto           numeric,
  titular         text,                      -- lo que escribió el cliente
  pedida_at       timestamptz,
  estado          text not null,             -- esperando | empleado | aprobaria | aprobando | aprobada | error
  motivo          text,
  transaccion_id  text,                      -- ID de la transferencia en Smartcobro
  transf_nombre   text,
  transf_cuit     text,
  transf_monto    numeric,
  transf_at       timestamptz,
  modo            text,                      -- sombra | activo (cómo estaba el robot al decidir)
  creado_at       timestamptz not null default now(),
  actualizado_at  timestamptz not null default now()
);

-- Una transferencia nunca puede quedar asignada a dos peticiones.
create unique index if not exists robot_cargas_transaccion_unica
  on robot_cargas (transaccion_id)
  where transaccion_id is not null and estado in ('aprobaria', 'aprobando', 'aprobada', 'error');

create index if not exists robot_cargas_creado_idx on robot_cargas (creado_at desc);

alter table robot_cargas enable row level security;  -- sin políticas: nadie lee directo

-- Configuración (una sola fila)
create table if not exists robot_cargas_config (
  id              int primary key default 1 check (id = 1),
  modo            text not null default 'sombra' check (modo in ('apagado', 'sombra', 'activo')),
  tope            numeric not null default 50000,   -- más que esto, lo ve el empleado
  ventana_min     int not null default 30,          -- minutos entre transferencia y petición
  cargas_guiadas  int not null default 2,           -- primeras N cargas de un cliente: las ve el empleado
  latido_at       timestamptz,
  latido_info     jsonb
);
insert into robot_cargas_config (id) values (1) on conflict (id) do nothing;
alter table robot_cargas_config enable row level security;

-- Código del robot (guardado hasheado, igual que el PIN de admin)
insert into app_settings (key, value) values ('robot_cargas_token_hash', '')
  on conflict (key) do nothing;

create or replace function verify_robot_cargas_token(input_token text)
returns boolean
language sql
security definer
set search_path to 'public', 'extensions'
as $function$
  select coalesce(length(input_token) >= 24, false) and exists (
    select 1 from app_settings
    where key = 'robot_cargas_token_hash' and value <> ''
      and value = extensions.crypt(input_token, value)
  );
$function$;
revoke execute on function verify_robot_cargas_token(text) from anon, authenticated;

-- ============================================================
-- Funciones que usa el ROBOT (solo con su código)
-- ============================================================

-- Lee la configuración y deja el latido ("estoy prendido").
create or replace function robot_cargas_latido(input_token text, info jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v robot_cargas_config;
begin
  if not verify_robot_cargas_token(input_token) then
    raise exception 'codigo_invalido';
  end if;
  update robot_cargas_config set latido_at = now(), latido_info = info where id = 1
    returning * into v;
  return jsonb_build_object('modo', v.modo, 'tope', v.tope, 'ventana_min', v.ventana_min,
                            'cargas_guiadas', v.cargas_guiadas, 'ahora', now());
end;
$function$;

-- Peticiones que el robot ya decidió (para no repetir) y transferencias ya usadas.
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
                          and estado in ('aprobaria', 'aprobando', 'aprobada', 'error')
                          and creado_at > now() - interval '3 days'), '[]'::jsonb)
  );
end;
$function$;

-- Anota una decisión que NO usa transferencia (esperando / empleado).
-- No pisa una petición que ya quedó aprobada o reservada.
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

-- Reserva la transferencia para la petición. Devuelve false si esa
-- transferencia (o esa petición) ya estaba tomada: en ese caso NO se aprueba.
create or replace function robot_cargas_reservar(input_token text, p jsonb)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_robot_cargas_token(input_token) then
    raise exception 'codigo_invalido';
  end if;
  if p->>'estado' not in ('aprobaria', 'aprobando') then
    raise exception 'estado_invalido';
  end if;
  begin
    insert into robot_cargas (peticion_id, usuario, monto, titular, pedida_at, estado, motivo, modo,
                              transaccion_id, transf_nombre, transf_cuit, transf_monto, transf_at)
    values (p->>'peticion_id', p->>'usuario', (p->>'monto')::numeric, p->>'titular',
            (p->>'pedida_at')::timestamptz, p->>'estado', p->>'motivo', p->>'modo',
            p->>'transaccion_id', p->>'transf_nombre', p->>'transf_cuit',
            (p->>'transf_monto')::numeric, (p->>'transf_at')::timestamptz)
    on conflict (peticion_id) do update
      set estado = excluded.estado, motivo = excluded.motivo, modo = excluded.modo,
          transaccion_id = excluded.transaccion_id, transf_nombre = excluded.transf_nombre,
          transf_cuit = excluded.transf_cuit, transf_monto = excluded.transf_monto,
          transf_at = excluded.transf_at, actualizado_at = now()
      where robot_cargas.estado in ('esperando', 'empleado');
    return found;
  exception when unique_violation then
    return false;
  end;
end;
$function$;

-- Resultado final de una aprobación (aprobada / error).
create or replace function robot_cargas_resultado(input_token text, pid text, nuevo_estado text, nuevo_motivo text)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_robot_cargas_token(input_token) then
    raise exception 'codigo_invalido';
  end if;
  if nuevo_estado not in ('aprobada', 'error') then
    raise exception 'estado_invalido';
  end if;
  update robot_cargas set estado = nuevo_estado, motivo = nuevo_motivo, actualizado_at = now()
    where peticion_id = pid and estado = 'aprobando';
  return found;
end;
$function$;

-- ============================================================
-- Funciones del PANEL ADMIN (con el PIN de admin)
-- ============================================================

create or replace function admin_robot_cargas_ver(input_admin_pin text, desde timestamptz)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v robot_cargas_config;
begin
  if not verify_admin_pin(input_admin_pin) then
    return null;
  end if;
  select * into v from robot_cargas_config where id = 1;
  return jsonb_build_object(
    'config', to_jsonb(v),
    'ahora', now(),
    'tiene_codigo', exists (select 1 from app_settings where key = 'robot_cargas_token_hash' and value <> ''),
    'filas', coalesce((select jsonb_agg(to_jsonb(r) order by r.creado_at desc)
                       from (select * from robot_cargas where creado_at >= desde
                             order by creado_at desc limit 500) r), '[]'::jsonb)
  );
end;
$function$;

create or replace function admin_robot_cargas_config(input_admin_pin text, nuevo_modo text,
  nuevo_tope numeric, nueva_ventana int, nuevas_guiadas int)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then
    return false;
  end if;
  update robot_cargas_config set
    modo = coalesce(nuevo_modo, modo),
    tope = greatest(0, coalesce(nuevo_tope, tope)),
    ventana_min = least(240, greatest(5, coalesce(nueva_ventana, ventana_min))),
    cargas_guiadas = least(20, greatest(0, coalesce(nuevas_guiadas, cargas_guiadas)))
  where id = 1;
  return true;
end;
$function$;

-- Genera (o cambia) el código del robot. El código viejo deja de andar al instante.
create or replace function admin_set_robot_cargas_token(input_admin_pin text, nuevo_token text)
returns boolean
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then
    return false;
  end if;
  if length(coalesce(nuevo_token, '')) < 24 then
    raise exception 'codigo_corto';
  end if;
  update app_settings
    set value = extensions.crypt(nuevo_token, extensions.gen_salt('bf'))
    where key = 'robot_cargas_token_hash';
  return true;
end;
$function$;
