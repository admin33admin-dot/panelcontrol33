import React, { useState, useEffect, useMemo } from "react";
import { Upload, AlertTriangle, CheckCircle2, RotateCcw } from "lucide-react";
import { Card } from "./ui";
import { supabase } from "./supabaseClient";
import { money, parseBetTabla, formatMiles } from "./lib";

const TIPO_LABEL = { carga: "Depósito", retiro: "Retiro" };

// Calcado de shiftWindow/matchShift/turnosAdyacentes de GanamosImportTab.jsx — se
// duplica a propósito en vez de compartirlo, para no tocar ese archivo (que ya
// funciona y tiene mucho cruce fino con Ganamos) solo para ahorrarse 20 líneas.
function shiftWindow(shift) {
  const [y, m, d] = shift.fecha.split("-").map(Number);
  const [hi, mi] = shift.hora_inicio.split(":").map(Number);
  const start = new Date(y, m - 1, d, hi, mi);
  const [hf, mf] = (shift.hora_fin || "23:59").split(":").map(Number);
  const end = new Date(y, m - 1, d, hf, mf);
  if (end <= start) end.setDate(end.getDate() + 1);
  return { start, end };
}
function matchShift(fecha, shiftsCerrados) {
  return shiftsCerrados.find((s) => {
    const { start, end } = shiftWindow(s);
    return fecha >= start && fecha <= end;
  }) || null;
}
function turnosAdyacentes(fecha, shiftsCerrados) {
  let anterior = null, anteriorFin = null;
  let siguiente = null, siguienteInicio = null;
  shiftsCerrados.forEach((s) => {
    const { start, end } = shiftWindow(s);
    if (end <= fecha && (!anteriorFin || end > anteriorFin)) { anterior = s; anteriorFin = end; }
    if (start >= fecha && (!siguienteInicio || start < siguienteInicio)) { siguiente = s; siguienteInicio = start; }
  });
  return { anterior, siguiente };
}

export default function BetImportTab({ adminPin, shifts, onImported }) {
  const [agentesPorUsuario, setAgentesPorUsuario] = useState({}); // usuario de Bet -> nombre del agente
  const [texto, setTexto] = useState("");
  const [parsed, setParsed] = useState(null);
  const [importando, setImportando] = useState(false);
  const [resultado, setResultado] = useState(null);
  const [asignacionManual, setAsignacionManual] = useState({});
  const [turnoADeshacer, setTurnoADeshacer] = useState("");
  const [deshaciendoLotePorTurno, setDeshaciendoLotePorTurno] = useState(false);
  const [resultadoDeshacerLote, setResultadoDeshacerLote] = useState(null);
  const [ultimoLote, setUltimoLote] = useState(null);
  const [deshaciendoLote, setDeshaciendoLote] = useState(false);

  const shiftsCerrados = useMemo(() => (shifts || []).filter((s) => s.status === "cerrado"), [shifts]);
  const shiftsCerradosPorId = useMemo(() => {
    const map = {};
    shiftsCerrados.forEach((s) => { map[s.id] = s; });
    return map;
  }, [shiftsCerrados]);

  useEffect(() => {
    supabase.rpc("admin_list_agentes", { input_admin_pin: adminPin }).then(({ data }) => {
      const map = {};
      (data || []).forEach((a) => { if (a.activo && a.usuario_bet) map[a.usuario_bet] = a.nombre; });
      setAgentesPorUsuario(map);
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  function procesar() {
    setResultado(null);
    setAsignacionManual({});
    const { filas, errores } = parseBetTabla(texto);
    const conTurno = filas.map((f) => ({ ...f, shift: matchShift(f.fecha, shiftsCerrados) }));
    setParsed({ filas: conTurno, errores });
  }

  const resumen = useMemo(() => {
    if (!parsed) return null;
    const resueltas = parsed.filas.map((f) => {
      if (f.shift) return f;
      const asignado = asignacionManual[f.tx];
      return asignado ? { ...f, shift: shiftsCerradosPorId[asignado] || null } : f;
    });
    const sinTurno = resueltas.filter((f) => !f.shift);
    const conTurno = resueltas.filter((f) => f.shift);
    return { sinTurno, conTurno };
  }, [parsed, asignacionManual, shiftsCerradosPorId]);

  function asignarTodasSinTurno(direccion) {
    if (!resumen) return;
    setAsignacionManual((prev) => {
      const next = { ...prev };
      resumen.sinTurno.forEach((f) => {
        if (direccion === null) { delete next[f.tx]; return; }
        const { anterior, siguiente } = turnosAdyacentes(f.fecha, shiftsCerrados);
        const elegido = direccion === "anterior" ? anterior : siguiente;
        if (elegido) next[f.tx] = elegido.id;
      });
      return next;
    });
  }

  async function confirmarImportacion() {
    if (!resumen || resumen.conTurno.length === 0) return;
    setImportando(true);
    try {
      const porTurno = {};
      resumen.conTurno.forEach((f) => { (porTurno[f.shift.id] ||= []).push(f); });

      const entradas = Object.entries(porTurno).map(([shiftId, filas]) => {
        const ops = filas.map((f) => {
          const agente = agentesPorUsuario[f.usuario];
          return {
            tipo: f.tipo, plataforma: "B", monto: formatMiles(String(Math.round(f.monto))), bono: "0",
            cliente: agente ? null : f.usuario, agente: agente || null,
            origen: null, ganamos_tx: f.tx, usuario: f.usuario,
          };
        });
        return [shiftId, ops];
      });

      const resultados = await Promise.all(entradas.map(([shiftId, ops]) =>
        supabase.rpc("admin_importar_ganamos_operaciones", { input_admin_pin: adminPin, target_shift_id: shiftId, nuevas_ops: ops })
          .then((r) => ({ shiftId, ops, ...r }))
      ));
      const fallidas = resultados.filter((r) => r.error || r.data == null);
      const ok = resultados.filter((r) => !fallidas.includes(r));
      const totalImportadas = ok.reduce((s, r) => s + r.data.length, 0);
      const totalIntentadas = ok.reduce((s, r) => s + r.ops.length, 0);

      setResultado({
        turnos: ok.length, importadas: totalImportadas, duplicadas: totalIntentadas - totalImportadas,
        fallidas: fallidas.length, errorDetalle: fallidas[0]?.error?.message,
      });
      setUltimoLote(ok.filter((r) => r.data.length > 0).map((r) => [r.shiftId, r.data]));
      setTexto(""); setParsed(null); setAsignacionManual({});
      onImported && onImported();
    } finally {
      setImportando(false);
    }
  }

  async function deshacerUltimoLote() {
    if (!ultimoLote || ultimoLote.length === 0) return;
    if (!window.confirm("¿Deshacer la última importación de Bet que confirmaste? Solo saca esas operaciones puntuales.")) return;
    setDeshaciendoLote(true);
    const resultados = await Promise.all(ultimoLote.map(([shiftId, txIds]) =>
      supabase.rpc("admin_quitar_operaciones_ganamos", { input_admin_pin: adminPin, target_shift_id: shiftId, tx_a_quitar: txIds })
    ));
    setDeshaciendoLote(false);
    const totalSacadas = resultados.reduce((s, r) => s + (r.data > 0 ? r.data : 0), 0);
    setResultado((prev) => ({ ...prev, deshecho: totalSacadas }));
    setUltimoLote(null);
    onImported && onImported();
  }

  async function deshacerUltimoLotePorTurno() {
    if (!turnoADeshacer) return;
    const shift = shiftsCerrados.find((s) => s.id === turnoADeshacer);
    if (!window.confirm(`¿Deshacer solo la última importación (de Bet o Ganamos, la que sea más reciente) que se hizo al turno ${shift?.fecha} ${shift?.turno_label || ""} (${shift?.responsable})?`)) return;
    setDeshaciendoLotePorTurno(true);
    setResultadoDeshacerLote(null);
    const { data, error } = await supabase.rpc("admin_deshacer_ultimo_lote_ganamos", { input_admin_pin: adminPin, target_shift_id: turnoADeshacer });
    setDeshaciendoLotePorTurno(false);
    if (error || data == null) {
      setResultadoDeshacerLote({ error: true, mensaje: error?.message || "No se pudo deshacer." });
    } else if (data.length === 0) {
      setResultadoDeshacerLote({ error: true, mensaje: "Ese turno no tiene operaciones importadas." });
    } else {
      setResultadoDeshacerLote({ error: false, cantidad: data.length });
      setTurnoADeshacer("");
      onImported && onImported();
    }
  }

  return (
    <div className="space-y-3">
      <Card icon={<Upload size={15} />} title="Importar operaciones de Bet" subtitle="Pegá la tabla de Fecha / Origen / Destino / Importe — se reparte sola por turno">
        <p className="text-[11px] text-slate-500 mb-2">
          Solo se puede importar a <b>turnos ya cerrados</b>. Pegá las columnas copiadas directo del Excel (o el texto que te haya pasado alguien a partir del PDF).
        </p>
        <textarea
          value={texto} onChange={(e) => setTexto(e.target.value)}
          placeholder={"Pegá acá el texto, una operación por línea:\nFECHA\tORIGEN\tDESTINO\tIMPORTE"}
          className="w-full h-32 bg-white/5 ring-1 ring-white/10 rounded-lg p-2.5 text-[11px] font-mono mb-2 focus:outline-none focus:ring-indigo-500"
        />
        <button onClick={procesar} disabled={!texto.trim()} className="bg-gradient-to-r from-indigo-500 to-violet-600 font-bold py-2 px-4 rounded-lg text-xs disabled:opacity-40">
          Procesar
        </button>
      </Card>

      {parsed && resumen && (
        <>
          {parsed.errores.length > 0 && (
            <Card icon={<AlertTriangle size={15} className="text-amber-400" />} title={`${parsed.errores.length} línea(s) no reconocida(s)`}>
              <div className="space-y-1 text-[10px] text-slate-500">
                {parsed.errores.map((e, i) => <p key={i}>Línea {e.linea}: {e.motivo} — <span className="font-mono">{e.texto.slice(0, 80)}</span></p>)}
              </div>
            </Card>
          )}

          {resumen.sinTurno.length > 0 && (
            <Card icon={<AlertTriangle size={15} className="text-amber-400" />} title={`${resumen.sinTurno.length} operación(es) sin turno cerrado que las cubra`} subtitle="Elegí a cuál turno entra cada una, o dejala afuera — por defecto no se importa ninguna">
              {resumen.sinTurno.length > 1 && (
                <div className="flex gap-1.5 flex-wrap mb-2.5 pb-2.5 border-b border-white/10">
                  <span className="text-[10px] text-slate-500 self-center mr-0.5">Asignar todas:</span>
                  <button onClick={() => asignarTodasSinTurno(null)} className="text-[10px] rounded-lg px-2 py-1 font-bold bg-white/10 text-slate-300">Ninguna (no importar)</button>
                  <button onClick={() => asignarTodasSinTurno("anterior")} className="text-[10px] rounded-lg px-2 py-1 font-bold bg-indigo-500/20 text-indigo-300">Todas a su turno anterior</button>
                  <button onClick={() => asignarTodasSinTurno("siguiente")} className="text-[10px] rounded-lg px-2 py-1 font-bold bg-indigo-500/20 text-indigo-300">Todas a su turno siguiente</button>
                </div>
              )}
              <div className="space-y-2">
                {resumen.sinTurno.slice(0, 20).map((f, i) => {
                  const { anterior, siguiente } = turnosAdyacentes(f.fecha, shiftsCerrados);
                  const elegido = asignacionManual[f.tx];
                  const btnClass = (activo) => `text-[10px] rounded-lg px-2 py-1 font-bold ${activo ? "bg-emerald-500 text-white" : "bg-white/10 text-slate-400"}`;
                  return (
                    <div key={i} className="bg-white/5 rounded-lg p-2.5">
                      <p className="text-[11px] text-slate-300 mb-1.5">
                        {f.fecha.toLocaleString("es-AR", { hour12: false })} · {TIPO_LABEL[f.tipo]} · {f.usuario} · {money(f.monto)}
                      </p>
                      <div className="flex gap-1.5 flex-wrap">
                        <button onClick={() => setAsignacionManual((p) => { const n = { ...p }; delete n[f.tx]; return n; })} className={btnClass(!elegido)}>
                          No importar
                        </button>
                        {anterior && (() => {
                          const minutos = Math.round((f.fecha - shiftWindow(anterior).end) / 60000);
                          return (
                            <button onClick={() => setAsignacionManual((p) => ({ ...p, [f.tx]: anterior.id }))} className={btnClass(elegido === anterior.id)}>
                              Turno anterior ({anterior.responsable}, {anterior.fecha} {anterior.turno_label || ""}) · cerró hace {minutos} min
                            </button>
                          );
                        })()}
                        {siguiente && (() => {
                          const minutos = Math.round((shiftWindow(siguiente).start - f.fecha) / 60000);
                          return (
                            <button onClick={() => setAsignacionManual((p) => ({ ...p, [f.tx]: siguiente.id }))} className={btnClass(elegido === siguiente.id)}>
                              Turno siguiente ({siguiente.responsable}, {siguiente.fecha} {siguiente.turno_label || ""}) · abre en {minutos} min
                            </button>
                          );
                        })()}
                        {!anterior && !siguiente && <p className="text-[10px] text-slate-600 self-center">No hay ningún turno cerrado cerca de esta fecha.</p>}
                      </div>
                    </div>
                  );
                })}
                {resumen.sinTurno.length > 20 && <p className="text-[10px] text-slate-500">...y {resumen.sinTurno.length - 20} más.</p>}
              </div>
            </Card>
          )}

          <Card icon={<CheckCircle2 size={15} className="text-emerald-400" />} title={`${resumen.conTurno.length} operación(es) listas para importar`} subtitle={`En ${new Set(resumen.conTurno.map((f) => f.shift.id)).size} turno(s)`}>
            <button
              onClick={confirmarImportacion}
              disabled={importando || resumen.conTurno.length === 0}
              className="w-full bg-gradient-to-r from-emerald-500 to-emerald-600 font-bold py-2.5 rounded-lg text-xs disabled:opacity-40"
            >
              {importando ? "Importando..." : "Confirmar importación"}
            </button>
          </Card>
        </>
      )}

      {resultado && (
        <Card icon={resultado.fallidas > 0 ? <AlertTriangle size={15} className="text-amber-400" /> : <CheckCircle2 size={15} className="text-emerald-400" />} title={resultado.fallidas > 0 ? "Importación con errores" : "Importación hecha"}>
          <p className="text-xs text-slate-400">
            {resultado.importadas} operación(es) agregada(s) en {resultado.turnos} turno(s).
            {resultado.duplicadas > 0 && ` ${resultado.duplicadas} ya estaban importadas (se saltearon solas).`}
          </p>
          {resultado.fallidas > 0 && (
            <p className="text-xs text-amber-400 mt-1.5">
              {resultado.fallidas} turno(s) no se pudieron actualizar{resultado.errorDetalle ? ` — ${resultado.errorDetalle}` : ""}. Probá de nuevo pegando la misma tabla; lo ya importado no se duplica.
            </p>
          )}
          {resultado.deshecho != null && (
            <p className="text-xs text-rose-400 mt-1.5">Deshecho: se sacaron {resultado.deshecho} operación(es) de esta importación.</p>
          )}
          {ultimoLote && ultimoLote.length > 0 && (
            <button
              onClick={deshacerUltimoLote}
              disabled={deshaciendoLote}
              className="w-full bg-rose-500/15 text-rose-300 font-bold py-2 rounded-lg text-xs mt-2 disabled:opacity-40"
            >
              {deshaciendoLote ? "Deshaciendo..." : "¿Te equivocaste? Deshacer esta importación"}
            </button>
          )}
        </Card>
      )}

      <Card icon={<RotateCcw size={15} className="text-rose-400" />} title="Deshacer la última importación de un turno" subtitle="Por si se cargó al turno equivocado — no toca el turno en sí ni lo que cargó el empleado a mano">
        <select value={turnoADeshacer} onChange={(e) => setTurnoADeshacer(e.target.value)} className="w-full bg-black/20 rounded-lg px-2.5 py-2 text-xs">
          <option value="">Elegí un turno...</option>
          {shiftsCerrados.map((s) => (
            <option key={s.id} value={s.id}>{s.fecha} · {s.turno_label || ""} · {s.responsable}</option>
          ))}
        </select>
        <button
          onClick={deshacerUltimoLotePorTurno}
          disabled={!turnoADeshacer || deshaciendoLotePorTurno}
          className="w-full bg-amber-500/20 text-amber-300 font-bold px-3 py-2 rounded-lg text-xs mt-2 disabled:opacity-40"
        >
          {deshaciendoLotePorTurno ? "Sacando..." : "Deshacer solo la última importación de ese turno"}
        </button>
        {resultadoDeshacerLote && (
          <p className={`text-xs mt-2 ${resultadoDeshacerLote.error ? "text-rose-400" : "text-emerald-400"}`}>
            {resultadoDeshacerLote.error ? resultadoDeshacerLote.mensaje : `Se sacaron ${resultadoDeshacerLote.cantidad} operación(es) de la última importación de ese turno.`}
          </p>
        )}
      </Card>
    </div>
  );
}
