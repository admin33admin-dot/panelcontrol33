-- ============================================================
-- Sacar el Robot de cargas del todo — a pedido explícito de Diego
-- ("el robot de cargas lo quiero sacar para el y para mi"). No queda
-- como capacidad desactivada: se borra el código, las funciones y
-- las tablas (incluido el historial de lo que el robot anotó).
--
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

drop function if exists verify_robot_cargas_token(text);
drop function if exists robot_cargas_latido(text, jsonb);
drop function if exists robot_cargas_estado(text, text[]);
drop function if exists robot_cargas_anotar(text, jsonb);
drop function if exists robot_cargas_reservar(text, jsonb);
drop function if exists robot_cargas_resultado(text, text, text, text);
drop function if exists robot_cargas_cerrar(text, text[]);
drop function if exists admin_robot_cargas_ver(text, timestamptz);
drop function if exists admin_robot_cargas_config(text, text, numeric, int, int);
drop function if exists admin_robot_cargas_revisada(text, text);
drop function if exists admin_set_robot_cargas_token(text, text);

drop table if exists robot_cargas;
drop table if exists robot_cargas_config;

delete from app_settings where key = 'robot_cargas_token_hash';
