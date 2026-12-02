import React, { useState, useEffect, useMemo } from "react";
import { Target, Users, FileText, Save, Check } from "lucide-react";
import { Card } from "./ui";
import { supabase } from "./supabaseClient";

const TURNOS_ORDEN = [["manana", "Mañana"], ["tarde", "Tarde"], ["noche", "Noche"]];
const MESES = ["", "Enero", "Febrero", "Marzo", "Abril", "Mayo", "Junio", "Julio", "Agosto", "Septiembre", "Octubre", "Noviembre", "Diciembre"];
// Primer mes real de la campaña — el historial nunca empieza antes de esto,
// pero no tiene fin: sigue sumando meses para siempre.
const INICIO = { anio: 2026, mes: 12 };

function listaMeses(hasta) {
  const out = [];
  let a = INICIO.anio, m = INICIO.mes;
  while (a < hasta.anio || (a === hasta.anio && m <= hasta.mes)) {
    out.push({ anio: a, mes: m });
    m++; if (m > 12) { m = 1; a++; }
  }
  return out;
}

export default function ObjetivosAdmin({ adminPin, employees }) {
  const [vista, setVista] = useState({ ...INICIO });
  const [metaForm, setMetaForm] = useState(null);
  const [metaSaved, setMetaSaved] = useState(false);
  const [tabla, setTabla] = useState({}); // { "2026-12": { canal: {...}, conv: {...}, meta: {...} } }
  const [fichas, setFichas] = useState([]);
  const [fichaDrafts, setFichaDrafts] = useState({});
  const [loading, setLoading] = useState(true);
  const [objetivosActivo, setObjetivosActivo] = useState(true);
  const [fichaSaved, setFichaSaved] = useState(null);
  const [fichaError, setFichaError] = useState(null);
  const [canalActual, setCanalActual] = useState(null);
  const [canalHist, setCanalHist] = useState([]);

  // Los 3 roles fijos (mañana/tarde/noche) los define el admin en Empleados
  // asignándole un turno a cada uno — acá solo se lee esa asignación.
  const turnoEmpleados = useMemo(() => (
    TURNOS_ORDEN
      .map(([turno, label]) => ({ turno, label, empleado: (employees || []).find((e) => e.activo && e.turno === turno) }))
      .filter((t) => t.empleado)
  ), [employees]);

  // Una ficha por empleado activo (no solo los 3 de turno fijo) — si todavía
  // no se guardó ninguna, se arranca en blanco (admin_set_ficha la crea sola
  // al guardar la primera vez).
  const fichasPorEmpleado = useMemo(() => (
    (employees || []).filter((e) => e.activo).map((e) => (
      fichas.find((f) => f.empleado === e.nombre) || { empleado: e.nombre, texto: "", version: 0, publicada: false, leida_at: null }
    ))
  ), [employees, fichas]);

  useEffect(() => { loadMeta(vista); }, [vista.anio, vista.mes]);
  useEffect(() => { loadTabla(); loadFichas(); loadInterruptor(); loadCanalActual(); }, []);
  useEffect(() => { loadTabla(); loadCanalHistorial(); }, [vista.anio, vista.mes]);

  async function loadCanalActual() {
    const { data } = await supabase.rpc("admin_canal_actual", { input_admin_pin: adminPin });
    setCanalActual((data && data[0]) || null);
  }
  async function loadCanalHistorial() {
    const { data } = await supabase.rpc("admin_canal_historial", { input_admin_pin: adminPin, p_anio: vista.anio, p_mes: vista.mes });
    setCanalHist(data || []);
  }

  async function loadInterruptor() {
    const { data } = await supabase.from("app_config").select("value").eq("key", "objetivos_activo").maybeSingle();
    setObjetivosActivo(!data || data.value !== "false");
  }
  async function toggleObjetivosActivo() {
    const nuevo = !objetivosActivo;
    await supabase.rpc("admin_set_config", { input_admin_pin: adminPin, config_key: "objetivos_activo", config_value: nuevo ? "true" : "false" });
    setObjetivosActivo(nuevo);
  }

  async function loadMeta({ anio, mes }) {
    const { data } = await supabase.rpc("admin_get_meta_mes", { input_admin_pin: adminPin, p_anio: anio, p_mes: mes });
    const m = (data && data[0]) || null;
    setMetaForm(m || { anio, mes, canal_total: "", cuota_manana: "", cuota_tarde: "", cuota_noche: "", conversion_objetivo: 50, peticion_objetivo_seg: 120 });
  }

  async function guardarMeta() {
    const m = metaForm;
    const { data: ok } = await supabase.rpc("admin_set_meta_mes", {
      input_admin_pin: adminPin, p_anio: vista.anio, p_mes: vista.mes,
      p_canal_total: parseInt(m.canal_total, 10) || 0,
      p_cuota_manana: parseInt(m.cuota_manana, 10) || 0, p_cuota_tarde: parseInt(m.cuota_tarde, 10) || 0, p_cuota_noche: parseInt(m.cuota_noche, 10) || 0,
      p_conversion_objetivo: parseFloat(m.conversion_objetivo) || 0,
      p_peticion_objetivo_seg: Math.round((parseFloat(m.peticion_objetivo_seg) || 0)),
    });
    if (ok) { setMetaSaved(true); setTimeout(() => setMetaSaved(false), 1500); loadTabla(); }
  }

  async function loadTabla() {
    setLoading(true);
    const meses = listaMeses(vista);
    const nueva = {};
    // Los meses son independientes entre sí — antes se pedían uno por uno
    // (cada mes nuevo sumaba una espera más), ahora todos en paralelo.
    const porMes = await Promise.all(meses.map((mm) => Promise.all([
      supabase.rpc("admin_canal_por_empleado", { input_admin_pin: adminPin, p_anio: mm.anio, p_mes: mm.mes }),
      supabase.rpc("admin_conversion_publicidad", { input_admin_pin: adminPin, p_anio: mm.anio, p_mes: mm.mes }),
      supabase.rpc("admin_get_meta_mes", { input_admin_pin: adminPin, p_anio: mm.anio, p_mes: mm.mes }),
      supabase.rpc("admin_peticiones_turno", { input_admin_pin: adminPin, p_anio: mm.anio, p_mes: mm.mes }),
    ])));
    meses.forEach((mm, i) => {
      const key = `${mm.anio}-${mm.mes}`;
      const [{ data: canal }, { data: conv }, { data: meta }, { data: petic }] = porMes[i];
      // Agrupa el detalle turno a turno en un resumen por empleado del mes.
      const peticPorEmpleado = {};
      (petic || []).forEach((row) => {
        const p = peticPorEmpleado[row.responsable] || (peticPorEmpleado[row.responsable] = { total_cargas: 0, peticiones: 0, sumaTiempo: 0, conTiempo: 0 });
        p.total_cargas += row.total_cargas || 0;
        p.peticiones += row.peticiones || 0;
        if (row.tiempo_prom_seg != null) { p.sumaTiempo += row.tiempo_prom_seg * row.peticiones; p.conTiempo += row.peticiones; }
      });
      nueva[key] = { canal: canal || [], conv: conv || [], meta: (meta && meta[0]) || null, petic: peticPorEmpleado };
    });
    setTabla(nueva);
    setLoading(false);
  }

  async function loadFichas() {
    const { data } = await supabase.rpc("admin_list_fichas", { input_admin_pin: adminPin });
    setFichas(data || []);
    const drafts = {};
    (data || []).forEach((f) => { drafts[f.empleado] = f.texto; });
    setFichaDrafts(drafts);
  }

  async function guardarFicha(empleado) {
    setFichaSaved(null); setFichaError(null);
    const { data: ok, error } = await supabase.rpc("admin_set_ficha", { input_admin_pin: adminPin, p_empleado: empleado, p_texto: fichaDrafts[empleado] || "" });
    if (error || ok !== true) {
      setFichaError(empleado);
      return;
    }
    await loadFichas();
    setFichaSaved(empleado);
    setTimeout(() => setFichaSaved((cur) => (cur === empleado ? null : cur)), 2500);
  }
  async function togglePublicada(f) {
    await supabase.rpc("admin_toggle_ficha_publicada", { input_admin_pin: adminPin, p_empleado: f.empleado, p_publicada: !f.publicada });
    loadFichas();
  }

  const meses = useMemo(() => listaMeses(vista), [vista.anio, vista.mes]);

  function cambiarMes(delta) {
    let { anio, mes } = vista;
    mes += delta;
    if (mes > 12) { mes = 1; anio++; }
    if (mes < 1) { mes = 12; anio--; }
    setVista({ anio, mes });
  }

  function cuotaDe(turno, m) {
    if (!m) return null;
    return turno === "manana" ? m.cuota_manana : turno === "tarde" ? m.cuota_tarde : m.cuota_noche;
  }

  return (
    <div className="space-y-3">
      <div className="mb-1">
        <p className="text-[10px] font-bold uppercase tracking-wider text-slate-500">Historial mes a mes, sin fecha de fin · solo vos lo ves acá</p>
        <h2 className="text-base font-bold flex items-center gap-2"><Target size={16} className="text-indigo-300" /> Objetivos</h2>
      </div>

      <Card icon={<Target size={15} />} title="Objetivos — encendido general" subtitle={objetivosActivo ? "Activo: los empleados ven su pestaña de Objetivos" : "Apagado: los empleados ven Objetivos desactivado"}>
        <button
          onClick={toggleObjetivosActivo}
          className={`w-full rounded-xl py-2.5 text-sm font-bold ${objetivosActivo ? "bg-rose-500/15 text-rose-400 ring-1 ring-rose-500/30" : "bg-emerald-500/15 text-emerald-400 ring-1 ring-emerald-500/30"}`}
        >
          {objetivosActivo ? "Desactivar Objetivos" : "Activar Objetivos"}
        </button>
      </Card>

      <Card icon={<Users size={15} />} title="Canal de la comunidad — total actual" subtitle={canalActual ? `Cargado por ${canalActual.responsable} al cerrar el turno del ${new Date(canalActual.fecha + "T00:00:00").toLocaleDateString("es-AR", { day: "2-digit", month: "short", year: "numeric" })}` : "Todavía ningún turno cerró con este dato cargado"}>
        <p className="text-3xl font-bold text-indigo-300">{canalActual ? canalActual.canal_cierre.toLocaleString("es-AR") : "—"}</p>
        <p className="text-[10px] text-slate-500 mt-1">Personas en la comunidad ahora mismo, según lo último que cargó el empleado al cerrar turno.</p>
      </Card>

      <Card icon={<Target size={15} />} title="Metas de este mes">
        <div className="flex items-center justify-between mb-3">
          <button onClick={() => cambiarMes(-1)} className="text-xs font-bold px-2.5 py-1 rounded-lg bg-white/5">◀</button>
          <p className="text-sm font-bold">{MESES[vista.mes]} {vista.anio}</p>
          <button onClick={() => cambiarMes(1)} className="text-xs font-bold px-2.5 py-1 rounded-lg bg-white/5">▶</button>
        </div>
        {metaForm && (
          <>
            <div className="grid grid-cols-2 gap-2.5 mb-2.5">
              <div>
                <p className="text-[9px] font-bold text-slate-500 mb-1">Meta canal (total)</p>
                <input className="input" value={metaForm.canal_total} onChange={(e) => setMetaForm({ ...metaForm, canal_total: e.target.value.replace(/\D/g, "") })} />
              </div>
              <div>
                <p className="text-[9px] font-bold text-slate-500 mb-1">Conversión objetivo (%)</p>
                <input className="input" value={metaForm.conversion_objetivo} onChange={(e) => setMetaForm({ ...metaForm, conversion_objetivo: e.target.value.replace(/[^\d.]/g, "") })} />
              </div>
            </div>
            <p className="text-[9px] font-bold text-slate-500 mb-1">Cuota de canal por empleado</p>
            {turnoEmpleados.length === 0 ? (
              <p className="text-[10px] text-slate-600 mb-2.5">Todavía no asignaste turno (mañana/tarde/noche) a ningún empleado — hacelo en Empleados para poder cargar cuotas.</p>
            ) : (
              <div className="grid gap-2 mb-2.5" style={{ gridTemplateColumns: `repeat(${turnoEmpleados.length}, 1fr)` }}>
                {turnoEmpleados.map((t) => (
                  <div key={t.turno}>
                    <p className="text-[9px] text-slate-500 mb-1">{t.label} · {t.empleado.nombre}</p>
                    <input className="input" value={metaForm[`cuota_${t.turno}`]} onChange={(ev) => setMetaForm({ ...metaForm, [`cuota_${t.turno}`]: ev.target.value.replace(/\D/g, "") })} />
                  </div>
                ))}
              </div>
            )}
            <p className="text-[9px] font-bold text-slate-500 mb-1">Tiempo objetivo de aprobación de peticiones (segundos)</p>
            <input className="input mb-3" value={metaForm.peticion_objetivo_seg} onChange={(e) => setMetaForm({ ...metaForm, peticion_objetivo_seg: e.target.value.replace(/\D/g, "") })} />
            <button onClick={guardarMeta} className="w-full bg-gradient-to-r from-indigo-500 to-violet-600 rounded-xl py-2 text-xs font-bold text-white flex items-center justify-center gap-1.5">
              {metaSaved ? <Check size={13} /> : <Save size={13} />} {metaSaved ? "Guardado" : "Guardar metas de este mes"}
            </button>
            <p className="text-[9px] text-slate-500 mt-2">Meses pasados quedan fijos como quedaron cargados — esto solo edita el mes que estés mirando.</p>
          </>
        )}
      </Card>

      <Card icon={<Users size={15} />} title="Canal — detalle turno a turno" subtitle={`${MESES[vista.mes]} ${vista.anio} · mismo mes que arriba`}>
        {canalHist.length === 0 ? (
          <p className="text-[10px] text-slate-600">Ningún turno de este mes cargó este dato todavía.</p>
        ) : (
          <div className="space-y-1 max-h-72 overflow-y-auto">
            {canalHist.map((h) => (
              <div key={h.shift_id} className="flex items-center justify-between bg-white/5 rounded-lg px-2.5 py-1.5 text-[10px]">
                <span className="text-slate-400">{h.fecha} · {h.responsable}</span>
                <span className="font-bold text-slate-200">{h.canal_cierre.toLocaleString("es-AR")}</span>
                <span className={`font-bold ${h.delta == null ? "text-slate-600" : h.delta >= 0 ? "text-emerald-400" : "text-rose-400"}`}>
                  {h.delta == null ? "—" : `${h.delta >= 0 ? "+" : ""}${h.delta}`}
                </span>
              </div>
            ))}
          </div>
        )}
      </Card>

      <Card icon={<Users size={15} />} title="Cumplimiento por empleado">
        {loading ? (
          <p className="text-slate-500 text-xs">Cargando...</p>
        ) : (
          <div className="overflow-x-auto -mx-1 px-1">
            <table className="w-full text-[10px]" style={{ minWidth: meses.length * 150 + 70 }}>
              <thead>
                <tr className="text-slate-500">
                  <th className="text-left font-bold pb-2">Empleado</th>
                  {meses.map((mm) => (
                    <th key={`${mm.anio}-${mm.mes}`} className="text-center font-bold pb-2" colSpan={3}>{MESES[mm.mes]} {mm.anio}</th>
                  ))}
                </tr>
                <tr className="text-slate-500">
                  <th></th>
                  {meses.map((mm) => (
                    <React.Fragment key={`${mm.anio}-${mm.mes}-sub`}>
                      <th className="font-semibold pb-2">Canal</th><th className="font-semibold pb-2">Public.</th><th className="font-semibold pb-2">Petic.</th>
                    </React.Fragment>
                  ))}
                </tr>
              </thead>
              <tbody>
                {turnoEmpleados.map(({ turno, empleado }) => (
                  <tr key={turno} className="border-t border-white/10">
                    <td className="py-1.5 font-bold">{empleado.nombre}</td>
                    {meses.map((mm) => {
                      const key = `${mm.anio}-${mm.mes}`;
                      const d = tabla[key];
                      const canalRow = d?.canal.find((c) => c.empleado === empleado.nombre);
                      const convRow = d?.conv.find((c) => c.empleado === empleado.nombre);
                      const m = d?.meta;
                      const cuota = cuotaDe(turno, m);
                      const canalOk = cuota ? (canalRow?.acumulado || 0) >= cuota : null;
                      const pct = convRow && convRow.mensajes > 0 ? Math.round((convRow.cargas / convRow.mensajes) * 100) : null;
                      const convOk = m && pct != null ? pct >= m.conversion_objetivo : null;
                      const peticRow = d?.petic?.[empleado.nombre];
                      const tiempoProm = peticRow && peticRow.conTiempo > 0 ? peticRow.sumaTiempo / peticRow.conTiempo : null;
                      const peticOk = m && tiempoProm != null ? tiempoProm <= m.peticion_objetivo_seg : null;
                      return (
                        <React.Fragment key={key}>
                          <td className="text-center py-1.5">
                            {canalOk === null ? <span className="text-slate-600">—</span> : <span className={canalOk ? "text-emerald-400 font-bold" : "text-rose-400 font-bold"}>{canalOk ? "✓" : "✗"}</span>}
                            <div className="text-[8px] text-slate-500">{canalRow?.acumulado ?? 0}{cuota ? `/${cuota}` : ""}</div>
                          </td>
                          <td className="text-center py-1.5">
                            {convOk === null ? <span className="text-slate-600">—</span> : <span className={convOk ? "text-emerald-400 font-bold" : "text-rose-400 font-bold"}>{convOk ? "✓" : "✗"}</span>}
                            <div className="text-[8px] text-slate-500">{pct == null ? "—" : `${pct}%`}</div>
                          </td>
                          <td className="text-center py-1.5">
                            {peticOk === null ? <span className="text-slate-600">—</span> : <span className={peticOk ? "text-emerald-400 font-bold" : "text-rose-400 font-bold"}>{peticOk ? "✓" : "✗"}</span>}
                            <div className="text-[8px] text-slate-500">{tiempoProm == null ? "sin robot" : `${Math.round(tiempoProm)}s`}</div>
                          </td>
                        </React.Fragment>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
            <p className="text-[9px] text-slate-500 mt-2">"sin robot" en Petic. = todavía no hay peticiones registradas en ese turno (normal hasta que se conecte la cuenta del robot).</p>
          </div>
        )}
      </Card>

      <div className="mb-1">
        <p className="text-xs font-bold">Mi ficha de cada empleado</p>
        <p className="text-[10px] text-slate-500">Vos escribís el texto. Si lo cambiás, al empleado se le muestra en pantalla completa la próxima vez que entra.</p>
      </div>
      <div className="space-y-3">
        {fichasPorEmpleado.map((f) => (
          <Card key={f.empleado} icon={<FileText size={15} />} title={f.empleado} subtitle={f.version > 0 ? `Versión ${f.version} guardada` : "Todavía sin guardar"}>
            <div className="flex items-center justify-between mb-2">
              <p className="text-[9px] text-slate-500">Hasta que esto esté activo, {f.empleado} no ve nada de esta sección.</p>
              <button
                onClick={() => togglePublicada(f)}
                className={`flex-none w-9 h-5 rounded-full relative transition ${f.publicada ? "bg-emerald-500" : "bg-white/10"}`}
              >
                <span className={`absolute top-0.5 w-4 h-4 rounded-full bg-white transition ${f.publicada ? "left-[18px]" : "left-0.5"}`} />
              </button>
            </div>
            <textarea
              rows={6} className="input font-mono text-[10px]"
              value={fichaDrafts[f.empleado] ?? f.texto}
              onChange={(e) => setFichaDrafts({ ...fichaDrafts, [f.empleado]: e.target.value })}
            />
            <div className="flex items-center justify-between mt-2">
              <p className={`text-[9px] ${f.leida_at ? "text-slate-500" : "text-rose-400"}`}>
                {f.leida_at ? `Leída: ${new Date(f.leida_at).toLocaleString("es-AR", { day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit" })} (versión ${f.version})` : "Todavía no la leyó esta versión"}
              </p>
              <button
                onClick={() => guardarFicha(f.empleado)}
                className="bg-gradient-to-r from-indigo-500 to-violet-600 text-[10px] font-bold px-2.5 py-1.5 rounded-lg text-white flex items-center gap-1"
              >
                {fichaSaved === f.empleado ? (<><Check size={11} /> Guardado — ahora es versión {f.version}</>) : "Guardar (nueva versión)"}
              </button>
            </div>
            {fichaError === f.empleado && (
              <p className="text-[9px] text-rose-400 font-bold mt-1.5">No se pudo guardar — probá de nuevo.</p>
            )}
          </Card>
        ))}
      </div>
    </div>
  );
}
