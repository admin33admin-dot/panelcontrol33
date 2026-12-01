-- ============================================================
-- Admin: poder cargar/corregir a mano billeteras, fichas (GANA),
-- canal y notas de un turno YA CERRADO — para cuando un turno cerró
-- casi vacío (por el reloj mal configurado del dispositivo, u otro
-- motivo) y hay que completarlo después.
--
-- Esto NO carga operaciones (cargas/retiros) — eso sigue siendo
-- Importar Ganamos, que ya reparte por horario a turnos cerrados.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

create or replace function admin_editar_cierre_turno(
  input_admin_pin text, target_shift_id uuid,
  nuevo_bill_cierre jsonb default null,
  nuevo_stock_cierre jsonb default null,
  nuevas_notas text default null,
  nuevo_canal_cierre int default null
)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not verify_admin_pin(input_admin_pin) then return false; end if;

  update shifts set
    bill_cierre = coalesce(nuevo_bill_cierre, bill_cierre),
    stock_cierre = coalesce(nuevo_stock_cierre, stock_cierre),
    notas = coalesce(nuevas_notas, notas),
    canal_cierre = coalesce(nuevo_canal_cierre, canal_cierre),
    updated_at = now()
  where id = target_shift_id;

  return found;
end;
$function$;
