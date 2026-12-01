-- ============================================================
-- Objetivos — Parte 5: funciones de admin para la pantalla "Objetivos"
-- (editar metas por mes, y editar/publicar "Mi ficha" por empleado).
-- Todas con el mismo candado de siempre: verify_admin_pin. No toca
-- ninguna tabla ni función existente.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

-- ---------- Leer las metas de un mes (para precargar el formulario) ----------
create or replace function admin_get_meta_mes(input_admin_pin text, p_anio int, p_mes int)
returns table(anio int, mes int, canal_total int, cuota_o int, cuota_p int, cuota_a int, conversion_objetivo numeric, peticion_objetivo_seg int)
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return; end if;
  return query select m.anio, m.mes, m.canal_total, m.cuota_o, m.cuota_p, m.cuota_a, m.conversion_objetivo, m.peticion_objetivo_seg
    from metas_mensuales m where m.anio = p_anio and m.mes = p_mes;
end;
$function$;

-- ---------- Guardar (crear o actualizar) las metas de un mes ----------
create or replace function admin_set_meta_mes(
  input_admin_pin text, p_anio int, p_mes int, p_canal_total int,
  p_cuota_o int, p_cuota_p int, p_cuota_a int, p_conversion_objetivo numeric, p_peticion_objetivo_seg int
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return false; end if;

  insert into metas_mensuales (anio, mes, canal_total, cuota_o, cuota_p, cuota_a, conversion_objetivo, peticion_objetivo_seg, updated_at)
  values (p_anio, p_mes, p_canal_total, p_cuota_o, p_cuota_p, p_cuota_a, p_conversion_objetivo, p_peticion_objetivo_seg, now())
  on conflict (anio, mes) do update set
    canal_total = excluded.canal_total, cuota_o = excluded.cuota_o, cuota_p = excluded.cuota_p, cuota_a = excluded.cuota_a,
    conversion_objetivo = excluded.conversion_objetivo, peticion_objetivo_seg = excluded.peticion_objetivo_seg, updated_at = now();
  return true;
end;
$function$;

-- ---------- Listar las 3 fichas con su estado de lectura ----------
create or replace function admin_list_fichas(input_admin_pin text)
returns table(empleado text, texto text, version int, publicada boolean, leida_at timestamptz)
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return; end if;
  return query
    select f.empleado, f.texto, f.version, f.publicada,
      (select fl.leida_at from fichas_leidas fl where fl.empleado = f.empleado and fl.version = f.version)
    from fichas_empleado f
    order by f.empleado;
end;
$function$;

-- ---------- Guardar el texto de una ficha (nueva versión — vuelve a pedir "Leído") ----------
create or replace function admin_set_ficha(input_admin_pin text, p_empleado text, p_texto text)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return false; end if;

  insert into fichas_empleado (empleado, texto, version, publicada, updated_at)
  values (p_empleado, p_texto, 1, false, now())
  on conflict (empleado) do update set
    texto = excluded.texto, version = fichas_empleado.version + 1, updated_at = now();
  return true;
end;
$function$;

-- ---------- Publicar/despublicar una ficha ----------
create or replace function admin_toggle_ficha_publicada(input_admin_pin text, p_empleado text, p_publicada boolean)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return false; end if;
  update fichas_empleado set publicada = p_publicada, updated_at = now() where empleado = p_empleado;
  return found;
end;
$function$;
