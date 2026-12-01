-- ============================================================
-- Sacar la función de corregir hora de inicio/cierre — era una
-- herramienta puntual para un problema de reloj mal configurado, ya
-- usada y resuelta. A pedido explícito: no se quiere que quede como
-- capacidad permanente editar horarios de turnos.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

drop function if exists admin_editar_horario_turno(text, uuid, time, time);
