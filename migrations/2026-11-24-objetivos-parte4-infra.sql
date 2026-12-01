-- ============================================================
-- Objetivos — Parte 4: infraestructura para la pantalla del empleado
-- ("Mis objetivos"): metas mensuales (editables desde Admin en la
-- Parte 5, acá solo se crea la tabla y se siembran dic/ene/feb con los
-- números que ya diste) y "Mi ficha" por empleado, con las 3 fichas
-- reales cargadas tal cual las pasaste, APAGADAS (publicada = false)
-- hasta que las actives vos por empleado desde Admin.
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

insert into metas_mensuales (anio, mes, canal_total, cuota_o, cuota_p, cuota_a, conversion_objetivo, peticion_objetivo_seg) values
  (2026, 12, 550, 60, 90, 60, 50, 120),
  (2027, 1, 675, 35, 55, 35, 50, 120),
  (2027, 2, 800, 35, 55, 35, 50, 120)
on conflict (anio, mes) do nothing;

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

insert into fichas_empleado (empleado, texto, version, publicada) values
('O', $ficha_o$# Tus objetivos — O (mañana, 06 a 14)

Sos el organizador del equipo. Tenés el turno más tranquilo, así que ordenás el día, controlás lo que yo no puedo ver y no dejás de vender. Tus metas se miden todos los meses, y la idea es sumar cada vez más.

## Tu día

1. **06 a 10:** siempre atendés y vendés, pero como es el horario más tranquilo, lo aprovechás para completar Panel Control, revisar las conversaciones de los celulares y chequear todo. Por ejemplo, si un bono por recomendado o de bienvenida estuvo bien dado y si la tarde y la noche subieron sus estados.
2. **10 a 14:** arrancás subiendo el bono diario de la comunidad al canal.
3. **Después, cuando no hay mensajes:** buscás venta. Le escribís al listado de retención que arma el sistema, a los de la lista "Sin canal" y a todos los de publicidad que no respondieron ayer.
4. **Control:** lo que encuentres mal en los celulares o en Panel Control me lo avisás en el momento.
5. **Antes de irte:** dejás el día listo para que la tarde sea más fácil y la noche esté controlada.

## Tus metas

| Meta | Cómo se mide |
| --- | --- |
| Panel Control completo y control de celulares hecho antes de las 10 | Mensaje a Diego con lo que encontraste (o "todo bien") |
| Bono diario subido a las 10:00 todos los días | Hora de la publicación en el canal |
| Listado de retención y no respondidos de publicidad contactados antes de las 13 | Retención: lo registra solo Panel Control. No respondidos de publicidad: reporte del turno |
| Clientes nuevos al canal: 60 en diciembre, 35 en enero y 35 en febrero | Lo calcula Panel Control con el número de la comunidad que cargás al cerrar |
| Panel Control al día | Sin pendientes al cerrar |

**Estas metas son parte de tu trabajo y son obligatorias desde el 1 de diciembre.**

## Las metas del equipo

- **Canal:** 550 personas a fin de diciembre y 800 a fin de febrero (hoy 339). Tu parte son 60 en diciembre y 35 por mes después.
- **Publicidad:** la mitad de los que escriben por publicidad tienen que hacer su primera carga.
- **Peticiones:** cada cliente nuevo aprende a cargar por petición.
- **Macros:** proponé al menos 3 hasta el 10/12.

## Reglas de siempre

- Conectarte a horario. Cambios de franco con 48 horas de aviso y con el OK de Martín Gold.
- No se carga nada sin ver la transferencia en la billetera.
- En los retiros se mira el historial: si la última carga fue con bono, se descuenta.
- Los clientes, las líneas y los datos son del negocio. No se copian ni se comparten.

## Qué me reportás al cerrar

Por el grupo del equipo: caídas de línea, problemas con la plataforma o la billetera, errores, clientes conflictivos, bonos mal dados, pedidos fuera de regla e ideas. Lo urgente, en el momento.

Sos el gerente de tu turno y el que opera. Todo lo que quieras entender, consultámelo.$ficha_o$, 1, false),

('P', $ficha_p$# Tus objetivos — P (tarde, 14 a 22)

Sos la venta del equipo. Tenés el horario más fuerte y el mejor para captar gente, así que tu foco es vender y estar siempre en movimiento. No tenés tareas de control. Tus metas se miden todos los meses, y la idea es sumar cada vez más.

## Tu día

1. **14 a 18 (pico):** respondés rápido la publicidad, los mensajes y las peticiones. Todo cliente nuevo sale invitado al canal y sabiendo hacer la petición.
2. **14, 17 y 20:** subís estados en todas las líneas.
3. **18 a 22:** cuando baja el movimiento, le escribís a los contactos de las líneas, a los leads del día que no cargaron y a los clientes sin canal.

## Tus metas

| Meta | Cómo se mide |
| --- | --- |
| La mitad de los leads de publicidad de la tarde hacen su primera carga | Leads que entraron de 14 a 22 vs. los que cargaron |
| Clientes nuevos al canal: 90 en diciembre, 55 en enero y 55 en febrero | Lo calcula Panel Control con el número de la comunidad que cargás al cerrar |
| Estados a las 14, 17 y 20 en todas las líneas | Control del turno mañana |
| Mensajes a contactos de 18 a 22 todos los días | Reporte del turno: a cuántos escribiste y cuántos cargaron |
| Panel Control bien anotado | Turno cerrado sin diferencias |

**Estas metas son parte de tu trabajo y son obligatorias desde el 1 de diciembre.**

## Las metas del equipo

- **Canal:** 550 personas a fin de diciembre y 800 a fin de febrero (hoy 339). Tu parte son 90 en diciembre y 55 por mes después.
- **Publicidad:** la mitad de los que escriben por publicidad tienen que hacer su primera carga.
- **Peticiones:** cada cliente nuevo aprende a cargar por petición.
- **Macros:** proponé al menos 3 hasta el 10/12.

## Reglas de siempre

- Conectarte a horario. Cambios de franco con 48 horas de aviso y con el OK de Martín Gold.
- No se carga nada sin ver la transferencia en la billetera.
- En los retiros se mira el historial: si la última carga fue con bono, se descuenta.
- Los clientes, las líneas y los datos son del negocio. No se copian ni se comparten.

## Qué me reportás al cerrar

Por el grupo del equipo: caídas de línea, problemas con la plataforma o la billetera, errores, clientes conflictivos, pedidos fuera de regla e ideas. Lo urgente, en el momento.

Sos la gerente de tu turno y la que opera. Todo lo que quieras entender, consultámelo.$ficha_p$, 1, false),

('A', $ficha_a$# Tus objetivos — A (noche, 22 a 06)

Tu turno arranca movido y después de las 3 se planta. Lo fuerte es una venta prolija y rápida de 22 a 3, y el resto del tiempo dejás preparado el día siguiente. Tus metas se miden todos los meses, y la idea es sumar cada vez más.

## Tu día

1. **22 a 03 (pico):** no mandás mensajes, porque los teléfonos explotan. Respondés mensajes y peticiones lo más rápido posible, subís estados, anotás bien en Panel Control y sumás al canal a los que no están.
2. **03 a 06:** cerrás todo lo pendiente y en cada línea ponés a cada cliente en su lista de WhatsApp: "En el canal" o "Sin canal". Chequeás que los que estaban en el canal no se hayan ido; si alguno se fue, lo pasás a "Sin canal". Y dejás listos los estados del día siguiente.
3. **06:00:** avisás en el grupo cuántos hay en "Sin canal" en cada línea y cuántos se fueron del canal, para que los inviten.

## Tus metas

| Meta | Cómo se mide |
| --- | --- |
| Ninguna petición esperando más de 2 minutos de 22 a 03 | Hora de la petición vs. hora de aprobación |
| Clientes nuevos al canal: 60 en diciembre, 35 en enero y 35 en febrero | Lo calcula Panel Control con el número de la comunidad que cargás al cerrar |
| Estados a las 22 y a la 01 en todas las líneas | Control del turno mañana |
| Cada cliente en su lista ("En el canal" o "Sin canal") y las bajas del canal chequeadas | Control del turno mañana sobre los celulares |
| Resumen de las listas y estados del día siguiente listos a las 06 | Mensaje en el grupo del equipo |
| Panel Control bien anotado | Turno cerrado sin diferencias |

**Estas metas son parte de tu trabajo y son obligatorias desde el 1 de diciembre.**

## Las metas del equipo

- **Canal:** 550 personas a fin de diciembre y 800 a fin de febrero (hoy 339). Tu parte son 60 en diciembre y 35 por mes después.
- **Publicidad:** la mitad de los que escriben por publicidad tienen que hacer su primera carga.
- **Peticiones:** cada cliente nuevo aprende a cargar por petición.
- **Macros:** proponé al menos 3 hasta el 10/12.

## Reglas de siempre

- Conectarte a horario. Cambios de franco con 48 horas de aviso y con el OK de Martín Gold.
- No se carga nada sin ver la transferencia en la billetera.
- En los retiros se mira el historial: si la última carga fue con bono, se descuenta.
- Los clientes, las líneas y los datos son del negocio. No se copian ni se comparten.

## Qué me reportás al cerrar

Por el grupo del equipo: caídas de línea, problemas con la plataforma o la billetera, errores, clientes conflictivos, pedidos fuera de regla, cuántos sumaste al canal e ideas. Lo urgente, en el momento.$ficha_a$, 1, false)
on conflict (empleado) do nothing;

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
