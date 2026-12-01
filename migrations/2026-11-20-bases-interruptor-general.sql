-- ============================================================
-- Interruptor general para apagar/encender Bases del todo, desde Admin.
-- Hasta ahora, desactivar las bases una por una no sacaba los contactos
-- ya asignados que le quedaban a cada empleado — con esto el admin apaga
-- TODO de una, y si un empleado entra a Bases ve "Bases desactivadas" en
-- vez de cualquier contacto viejo.
--
-- No hace falta ninguna función nueva: ya existe admin_set_config (la
-- misma que usa el cupo de leads) para prender/apagar el valor desde el
-- botón nuevo en Admin. Esto solo siembra el valor inicial.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

insert into app_config (key, value) values
  ('bases_activas', 'true')
on conflict (key) do nothing;
