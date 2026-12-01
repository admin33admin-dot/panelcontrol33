-- ============================================================
-- Admin: poder eliminar un movimiento (Compra/Recupero de bono) ya
-- cargado, no solo cambiarle el tipo. Correr en Supabase → SQL Editor → Run.
--
-- Caso real que lo motivó: un empleado anotó una carga de un cliente
-- como "Compra" por error (la plata era en realidad para otro turno) —
-- ese movimiento no corresponde a este turno en absoluto, hay que
-- sacarlo del todo, no solo corregirle el tipo.
-- ============================================================

create or replace function admin_eliminar_movimiento(
  input_admin_pin text, target_shift_id uuid, mov_index int
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_movs jsonb;
begin
  if not verify_admin_pin(input_admin_pin) then return false; end if;

  select movs into v_movs from shifts where id = target_shift_id;
  if v_movs is null or mov_index < 0 or mov_index >= jsonb_array_length(v_movs) then return false; end if;

  update shifts set
    movs = v_movs - mov_index,
    updated_at = now()
  where id = target_shift_id;

  return true;
end;
$function$;
