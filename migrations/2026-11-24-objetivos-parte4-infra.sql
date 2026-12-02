-- ============================================================
-- Objetivos — Parte 4: infraestructura para la pantalla del empleado
-- ("Mis objetivos"): metas mensuales y "Mi ficha" por empleado, ambas
-- editables desde Admin en la Parte 5 — acá solo se crean las tablas,
-- vacías. Cada oficina carga sus propios números y textos desde Admin.
--
-- (Esta migración originalmente también sembraba las metas y fichas
-- reales de una oficina puntual — se sacó de acá porque este repo se
-- reusa para levantar oficinas nuevas de cero, y esos datos eran
-- específicos de esa oficina, no genéricos.)
--
-- No toca ninguna tabla ni función existente — todo nuevo y aislado.
-- Correr en Supabase → SQL Editor → Run.
-- ============================================================

-- ---------- Metas por mes (editable desde Admin en la Parte 5) ----------
create table if not exists metas_mensuales (
  anio int not null,
  mes int not null,
  canal_total int not null,
  cuota_o int not null,
  cuota_p int not null,
  cuota_a int not null,
  conversion_objetivo numeric not null default 50,
  peticion_objetivo_seg int not null default 120,
  updated_at timestamptz not null default now(),
  primary key (anio, mes)
);
alter table metas_mensuales enable row level security;
-- Sin policies: cerrada a la clave pública, solo por session_*/admin_* de abajo.

-- Sin seed acá — cargá las metas de cada mes desde Admin → Objetivos.

-- ---------- Mi ficha por empleado ----------
create table if not exists fichas_empleado (
  empleado text primary key,
  texto text not null default '',
  version int not null default 1,
  publicada boolean not null default false,
  updated_at timestamptz not null default now()
);
create table if not exists fichas_leidas (
  empleado text not null,
  version int not null,
  leida_at timestamptz not null default now(),
  primary key (empleado, version)
);
alter table fichas_empleado enable row level security;
alter table fichas_leidas enable row level security;
-- Sin policies en ninguna de las dos — mismo motivo que arriba.

-- Sin seed acá — cada oficina escribe su propia ficha por empleado desde Admin → Objetivos.

-- ---------- Lectura: mi meta del mes (equipo + mi cuota) ----------
create or replace function session_mi_meta_mes(input_token uuid, p_anio int default null, p_mes int default null)
returns table(canal_total int, mi_cuota int, conversion_objetivo numeric, peticion_objetivo_seg int)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare emp record; v_anio int; v_mes int; m record;
begin
  select * into emp from session_employee(input_token);
  if emp.id is null then return; end if;

  v_anio := coalesce(p_anio, extract(year from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);
  v_mes := coalesce(p_mes, extract(month from (now() at time zone 'America/Argentina/Buenos_Aires'))::int);

  select * into m from metas_mensuales where anio = v_anio and mes = v_mes;
  if m.anio is null then return; end if;

  return query select m.canal_total,
    case emp.nombre when 'O' then m.cuota_o when 'P' then m.cuota_p when 'A' then m.cuota_a else null end,
    m.conversion_objetivo, m.peticion_objetivo_seg;
end;
$function$;

-- ---------- Lectura: mi ficha ----------
create or replace function session_mi_ficha(input_token uuid)
returns table(texto text, version int, publicada boolean, ya_leida boolean, leida_at timestamptz)
language plpgsql
security definer
set search_path to 'public'
as $function$
declare emp record; f record;
begin
  select * into emp from session_employee(input_token);
  if emp.id is null then return; end if;

  select * into f from fichas_empleado where empleado = emp.nombre;
  if f.empleado is null or f.publicada = false then
    return query select null::text, null::int, false, false, null::timestamptz;
    return;
  end if;

  return query
    select f.texto, f.version, true,
      exists(select 1 from fichas_leidas fl where fl.empleado = emp.nombre and fl.version = f.version),
      (select fl.leida_at from fichas_leidas fl where fl.empleado = emp.nombre and fl.version = f.version);
end;
$function$;

-- ---------- Marcar mi ficha como leída (una vez por versión) ----------
create or replace function session_marcar_ficha_leida(input_token uuid, p_version int)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $function$
declare emp record;
begin
  select * into emp from session_employee(input_token);
  if emp.id is null then return false; end if;

  insert into fichas_leidas (empleado, version) values (emp.nombre, p_version)
  on conflict (empleado, version) do nothing;
  return true;
end;
$function$;
