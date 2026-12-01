-- ============================================================
-- Sacar de nuevo la corrección de hora de inicio/cierre — era por
-- un turno puntual con la hora de inicio mal tomada, ya resuelto.
-- Vuelve a quedar sin esta capacidad de forma permanente.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

drop function if exists admin_editar_horario_turno(text, uuid, time, time);
