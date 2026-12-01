-- ============================================================
-- Auditoría general (seguridad + limpieza) — noviembre 2026.
--
-- Correr en Supabase → SQL Editor → Run, de una sola vez.
-- ============================================================

-- ---------- 1) Código limitado de Ganamos: mismo freno que el PIN de admin ----------
-- Hoy este código (admin_set_ganamos_import_token / verify_ganamos_import_token)
-- no tenía freno de intentos, no estaba revocado de la clave pública (se podía
-- probar a fuerza bruta llamándolo directo por RPC) y no exigía un largo mínimo
-- al crearlo — a diferencia del PIN de admin y del código del robot de cargas,
-- que sí tienen las tres cosas. Esto lo empareja.
create or replace function verify_ganamos_import_token(input_token text)
returns boolean
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare intentos_recientes int; ok boolean;
begin
  delete from login_attempts where created_at < now() - interval '1 hour';

  select count(*) into intentos_recientes from login_attempts
  where tipo = 'ganamos_import' and created_at > now() - interval '5 minutes';

  if intentos_recientes >= 10 then
    perform pg_sleep(1);
    return false;
  end if;

  select exists (
    select 1 from app_settings
    where key = 'ganamos_import_token_hash' and value = extensions.crypt(input_token, value)
  ) into ok;

  if not ok then
    insert into login_attempts (tipo) values ('ganamos_import');
    perform pg_sleep(0.5);
  end if;

  return ok;
end;
$function$;

revoke execute on function verify_ganamos_import_token(text) from anon, authenticated;

create or replace function admin_set_ganamos_import_token(input_admin_pin text, nuevo_token text)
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
  where key = 'ganamos_import_token_hash';
  return true;
end;
$function$;

-- ---------- 2) Revocar funciones internas de Retención (mismo patrón ya aplicado en octubre) ----------
-- Son funciones sin parámetros, pensadas para llamarse solo desde adentro de
-- session_retencion_list — no deberían poder llamarse sueltas con la clave pública.
revoke execute on function retencion_top_up_nuevos() from anon, authenticated;
revoke execute on function retencion_generar_si_vacio() from anon, authenticated;
revoke execute on function retencion_generar_noche_si_vacio() from anon, authenticated;

-- ---------- 3) Retención: que cada quien solo pueda resolver lo que le corresponde ----------
-- session_retencion_marcar / session_retencion_no_encontrado validaban el token,
-- pero no chequeaban que el ítem fuera de la cola que le toca a ESE turno (igual
-- que ya hace session_retencion_list) — un id suelto conseguido por otra vía podía
-- resolver un ítem de la cola de otro turno. Ahora se exige el mismo filtro.
create or replace function session_retencion_marcar(input_token uuid, target_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_nombre text; v_shift_id uuid; v_turno text;
begin
  select e.nombre into v_nombre
  from sessions s join employees e on e.id = s.empleado_id
  where s.token = input_token and s.expires_at > now();
  if v_nombre is null then return false; end if;

  select id, turno_label into v_shift_id, v_turno from shifts
  where responsable = v_nombre and status = 'abierto' and archivado = false
  limit 1;

  update retencion_contactos
  set contactado = true, contactado_por = v_nombre, contactado_at = now(), shift_id = v_shift_id
  where id = target_id and contactado = false
    and (
      (v_turno = 'Noche' and motivo = 'noche_bajo')
      or (v_turno is distinct from 'Noche' and motivo in ('nuevo', 'bajo_consumo'))
    );

  return found;
end;
$function$;

create or replace function session_retencion_no_encontrado(input_token uuid, target_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_nombre text; v_shift_id uuid; v_turno text;
begin
  select e.nombre into v_nombre
  from sessions s join employees e on e.id = s.empleado_id
  where s.token = input_token and s.expires_at > now();
  if v_nombre is null then return false; end if;

  select id, turno_label into v_shift_id, v_turno from shifts
  where responsable = v_nombre and status = 'abierto' and archivado = false
  limit 1;

  update retencion_contactos
  set contactado = true, contactado_por = v_nombre, contactado_at = now(), no_encontrado = true, shift_id = v_shift_id
  where id = target_id and contactado = false
    and (
      (v_turno = 'Noche' and motivo = 'noche_bajo')
      or (v_turno is distinct from 'Noche' and motivo in ('nuevo', 'bajo_consumo'))
    );

  return found;
end;
$function$;

-- ---------- 4) Índice faltante ----------
-- shifts.responsable se filtra todo el tiempo (abrir turno, canal, retención,
-- objetivos) y no tenía índice propio.
create index if not exists idx_shifts_responsable on shifts(responsable);

-- ---------- 5) Limpieza: funciones que quedaron sin usar ----------
-- admin_retencion_resumen: quedó huérfana cuando se sacó la pestaña separada de
-- Retención en Admin (se integró en Análisis y Clientes con otras funciones).
drop function if exists admin_retencion_resumen(text, date, date);

-- ganamos_import_list_shifts_cerrados / ganamos_import_resolver_turno: eran la
-- base de la v1 del importador limitado, superadas por
-- admin_importar_ganamos_por_horario (que resuelve el turno internamente, sin
-- llamarlas — confirmado leyendo su cuerpo completo).
drop function if exists ganamos_import_list_shifts_cerrados(text);
drop function if exists ganamos_import_resolver_turno(text, date, time);

-- ============================================================
-- 6) CHEQUEO MANUAL — correr esto aparte y mirar el resultado:
--
--   select proname, pronargs from pg_proc where proname = 'admin_importar_ganamos_operaciones';
--
-- Tiene que devolver UNA sola fila (pronargs = 4). Si devuelve DOS filas (una
-- con pronargs = 3), quedó una versión vieja conviviendo desde antes de que
-- existiera esta función de 4 parámetros — corré esto para sacarla:
--
--   drop function if exists admin_importar_ganamos_operaciones(text, uuid, jsonb);
--
-- No lo incluyo arriba porque no hay forma de confirmar desde acá si hace
-- falta o no sin ver la base real — por eso te lo dejo aparte.
-- ============================================================
