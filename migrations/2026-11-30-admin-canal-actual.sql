-- ============================================================
-- Objetivos — Canal: agrega una función para ver el TOTAL actual de
-- la comunidad (lo que cargó el empleado al cerrar el último turno),
-- que hasta ahora no se veía en ningún lado de Admin (solo existía el
-- acumulado por empleado contra su cuota, no el número total real).
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

create or replace function admin_canal_actual(input_admin_pin text)
returns table(canal_cierre int, responsable text, fecha date, cerrado_at timestamptz)
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return; end if;

  return query
    select canal_cierre, responsable, fecha, cerrado_at
    from shifts
    where canal_cierre is not null and status = 'cerrado'
    order by cerrado_at desc
    limit 1;
end;
$function$;
