-- ============================================================
-- Sacar la edición manual de cierre de turno (billeteras / fichas /
-- canal / notas) — a pedido explícito, nada de lo que carga el
-- empleado al cerrar su turno puede editarse después. Lo único que
-- sigue existiendo es Importar Ganamos, que solo AGREGA operaciones
-- (cargas/retiros), nunca toca lo que ya cargó el empleado.
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

drop function if exists admin_editar_cierre_turno(text, uuid, jsonb, jsonb, text, int);
