-- ============================================================
-- Interruptor general para la pestaña "Objetivos" del empleado —
-- mismo patrón que ya usamos con Bases (app_config + admin_set_config,
-- que ya existe). Por defecto 'true' para no cambiar el comportamiento
-- actual (ya está visible hoy); lo apagás vos desde Admin cuando
-- quieras.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

insert into app_config (key, value) values
  ('objetivos_activo', 'true')
on conflict (key) do nothing;
