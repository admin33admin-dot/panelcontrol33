-- ============================================================
-- Admin: poder corregir la hora de inicio/cierre de un turno (aunque
-- esté cerrado) — para cuando el reloj del dispositivo que lo cargó
-- estaba mal configurado. No toca ops/billeteras/canal, solo las
-- horas, así después se puede reimportar Ganamos con el horario
-- correcto sin que el cruce por franja horaria falle.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

create or replace function admin_editar_horario_turno(
  input_admin_pin text, target_shift_id uuid,
  nueva_hora_inicio time default null, nueva_hora_fin time default null
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return false; end if;

  update shifts set
    hora_inicio = coalesce(nueva_hora_inicio, hora_inicio),
    hora_fin = coalesce(nueva_hora_fin, hora_fin),
    updated_at = now()
  where id = target_shift_id;

  return found;
end;
$function$;
