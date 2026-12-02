-- ============================================================
-- Generaliza el supuesto de que mañana/tarde/noche son siempre los
-- empleados 'O'/'P'/'A' (nombres fijos de una oficina puntual) —
-- hardcodeado en session_mi_meta_mes (Objetivos). Ahora cada empleado
-- tiene un campo "turno" (mañana/tarde/noche, opcional) que se carga
-- desde Admin → Empleados, y Objetivos se guía por ESO en vez del
-- nombre literal del empleado. (La lista de retención de noche no
-- necesitaba este cambio — ver nota al final del archivo.)
--
-- También renombra cuota_o/cuota_p/cuota_a a cuota_manana/cuota_tarde/
-- cuota_noche en metas_mensuales, para que el nombre de columna no quede
-- pegado a las letras de una oficina que ya no aplican acá.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

-- ---------- Empleados: a qué turno fijo pertenecen (si corresponde) ----------
alter table employees add column if not exists turno text check (turno in ('manana', 'tarde', 'noche'));

create or replace function admin_add_employee(
  input_admin_pin text, new_nombre text, new_pin text, new_recibe_leads boolean,
  new_cupo_leads integer default null, new_turno text default null
)
returns boolean
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
begin
  if verify_admin_pin(input_admin_pin) is not true then return false; end if;
  if empleado_pin_en_uso(new_pin) then return false; end if;
  insert into employees (nombre, pin_hash, recibe_leads, cupo_leads, turno)
  values (new_nombre, extensions.crypt(new_pin, extensions.gen_salt('bf')), new_recibe_leads, new_cupo_leads, nullif(new_turno, ''));
  return true;
end;
$function$;

create or replace function admin_update_employee(
  input_admin_pin text, target_id uuid, new_nombre text, new_pin text, new_recibe_leads boolean,
  new_cupo_leads integer default null, new_turno text default null
)
returns boolean
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
begin
  if verify_admin_pin(input_admin_pin) is not true then return false; end if;
  if new_pin is not null and new_pin <> '' and empleado_pin_en_uso(new_pin, target_id) then return false; end if;

  update employees set
    nombre = new_nombre,
    pin_hash = case when new_pin is not null and new_pin <> '' then extensions.crypt(new_pin, extensions.gen_salt('bf')) else pin_hash end,
    recibe_leads = new_recibe_leads,
    cupo_leads = new_cupo_leads,
    turno = nullif(new_turno, '')
  where id = target_id;
  return true;
end;
$function$;

-- admin_list_employees también tiene que devolver el turno — si no, la
-- pantalla de Admin nunca se entera de lo que se cargó.
drop function if exists admin_list_employees(text);
create function admin_list_employees(input_admin_pin text)
returns table(id uuid, nombre text, activo boolean, recibe_leads boolean, cupo_leads integer, turno text)
language sql
security definer
set search_path to 'public'
as $function$
  select e.id, e.nombre, e.activo, e.recibe_leads, e.cupo_leads, e.turno from employees e
  where verify_admin_pin(input_admin_pin) = true
  order by e.created_at;
$function$;

-- session_employee ahora también informa el turno del empleado logueado
-- (agrega una columna al final — todos sus llamadores usan "select * into
-- emp" con una variable record, así que no rompe a ninguno).
drop function if exists session_employee(uuid);
create function session_employee(input_token uuid)
returns table(id uuid, nombre text, recibe_leads boolean, cupo_leads integer, turno text)
language sql
security definer
set search_path to 'public'
as $function$
  select e.id, e.nombre, e.recibe_leads, e.cupo_leads, e.turno from sessions s
  join employees e on e.id = s.empleado_id
  where s.token = input_token and s.expires_at > now() and e.activo = true;
$function$;

-- ---------- metas_mensuales: cuota_o/p/a -> cuota_manana/tarde/noche ----------
alter table metas_mensuales rename column cuota_o to cuota_manana;
alter table metas_mensuales rename column cuota_p to cuota_tarde;
alter table metas_mensuales rename column cuota_a to cuota_noche;

-- session_mi_meta_mes: ya no compara emp.nombre contra 'O'/'P'/'A' a mano,
-- sino contra el turno asignado al empleado en Admin → Empleados.
create or replace function session_mi_meta_mes(input_token uuid, p_anio int default null, p_mes int default null)
returns table(canal_total int, mi_cuota int, conversion_objetivo numeric, peticion_objetivo_seg int)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare emp record; v_anio int; v_mes int; m record;
begin
  select * into emp from session_employee(input_token);
  if emp.id is null then return; end if;

  v_anio := coalesce(p_anio, extract(year from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);
  v_mes := coalesce(p_mes, extract(month from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);

  select * into m from metas_mensuales where anio = v_anio and mes = v_mes;
  if m.anio is null then return; end if;

  return query select m.canal_total,
    case emp.turno when 'manana' then m.cuota_manana when 'tarde' then m.cuota_tarde when 'noche' then m.cuota_noche else null end,
    m.conversion_objetivo, m.peticion_objetivo_seg;
end;
$function$;

-- admin_get_meta_mes: cambia de nombre de columnas devueltas (cuota_o/p/a ->
-- cuota_manana/tarde/noche) — hace falta borrarla antes de recrearla.
drop function if exists admin_get_meta_mes(text, int, int);
create function admin_get_meta_mes(input_admin_pin text, p_anio int, p_mes int)
returns table(anio int, mes int, canal_total int, cuota_manana int, cuota_tarde int, cuota_noche int, conversion_objetivo numeric, peticion_objetivo_seg int)
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return; end if;
  return query select m.anio, m.mes, m.canal_total, m.cuota_manana, m.cuota_tarde, m.cuota_noche, m.conversion_objetivo, m.peticion_objetivo_seg
    from metas_mensuales m where m.anio = p_anio and m.mes = p_mes;
end;
$function$;

-- admin_set_meta_mes: mismos tipos de parámetro (función no cambia de
-- identidad), solo nombres — no hace falta DROP para esto.
create or replace function admin_set_meta_mes(
  input_admin_pin text, p_anio int, p_mes int, p_canal_total int,
  p_cuota_manana int, p_cuota_tarde int, p_cuota_noche int, p_conversion_objetivo numeric, p_peticion_objetivo_seg int
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return false; end if;

  insert into metas_mensuales (anio, mes, canal_total, cuota_manana, cuota_tarde, cuota_noche, conversion_objetivo, peticion_objetivo_seg, updated_at)
  values (p_anio, p_mes, p_canal_total, p_cuota_manana, p_cuota_tarde, p_cuota_noche, p_conversion_objetivo, p_peticion_objetivo_seg, now())
  on conflict (anio, mes) do update set
    canal_total = excluded.canal_total, cuota_manana = excluded.cuota_manana, cuota_tarde = excluded.cuota_tarde, cuota_noche = excluded.cuota_noche,
    conversion_objetivo = excluded.conversion_objetivo, peticion_objetivo_seg = excluded.peticion_objetivo_seg, updated_at = now();
  return true;
end;
$function$;

-- Nota: session_retencion_list (la lista de noche) NO se toca acá — una
-- migración posterior (2026-11-25-retencion-noche-por-turno.sql) ya la
-- corrigió para que mire el turno_label del turno abierto en vez del
-- nombre del empleado, cosa que además funciona bien para suplentes. No
-- hacía falta ningún cambio ahí.
