import React, { useState, useEffect } from "react";
import { MessageCircle, Sparkles, X } from "lucide-react";
import { Card, renderFicha } from "./ui";
import { supabase } from "./supabaseClient";

function money0(n) { return n == null ? "—" : String(n); }

export default function MisObjetivosView({ identity, onLogout }) {
  const [loading, setLoading] = useState(true);
  const [errMsg, setErrMsg] = useState("");
  const [canal, setCanal] = useState(null);
  const [miCanalMes, setMiCanalMes] = useState(null);
  const [conv, setConv] = useState(null);
  const [petic, setPetic] = useState(null);
  const [meta, setMeta] = useState(null);
  const [ficha, setFicha] = useState(null);
  const [verFichaCompleta, setVerFichaCompleta] = useState(false);
  const [objetivosActivo, setObjetivosActivo] = useState(true);

  useEffect(() => { load(); }, [identity]);

  async function load() {
    setLoading(true); setErrMsg("");

    const { data: cfg } = await supabase.from("app_config").select("value").eq("key", "objetivos_activo").maybeSingle();
    if (cfg && cfg.value === "false") {
      setObjetivosActivo(false); setLoading(false); return;
    }
    setObjetivosActivo(true);

    const [{ data: ct, error: e1 }, { data: mcm }, { data: cv }, { data: mt }, { data: fc }, { data: pt }] = await Promise.all([
      supabase.rpc("session_canal_total", { input_token: identity.token }),
      supabase.rpc("session_mi_canal_mes", { input_token: identity.token }),
      supabase.rpc("session_mi_conversion_publicidad", { input_token: identity.token }),
      supabase.rpc("session_mi_meta_mes", { input_token: identity.token }),
      supabase.rpc("session_mi_ficha", { input_token: identity.token }),
      supabase.rpc("session_mis_peticiones_mes", { input_token: identity.token }),
    ]);
    if (e1) { setErrMsg("Tu sesión venció, volvé a entrar con tu PIN."); setLoading(false); return; }
    setCanal((ct && ct[0]) || null);
    setMiCanalMes((mcm && mcm[0]) || null);
    setConv((cv && cv[0]) || null);
    setMeta((mt && mt[0]) || null);
    setPetic((pt && pt[0]) || null);
    const f = (fc && fc[0]) || null;
    setFicha(f);
    setLoading(false);
  }

  async function cerrarSesion() {
    const { error } = await supabase.rpc("session_logout", { input_token: identity.token });
    if (error) { alert("No se pudo cerrar la sesión: " + error.message); return; }
    onLogout();
  }

  if (loading) return <p className="text-slate-500 text-sm text-center mt-16">Cargando tus objetivos...</p>;

  if (errMsg) {
    return (
      <div className="pt-5">
        <Card icon={<Sparkles size={15} />} title="Sesión vencida">
          <p className="text-slate-500 text-xs">{errMsg} Salí y volvé a entrar con tu PIN.</p>
        </Card>
      </div>
    );
  }

  if (!objetivosActivo) {
    return (
      <div className="pt-5">
        <div className="flex items-center gap-2 mb-3">
          <MessageCircle size={16} className="text-indigo-300" />
          <h2 className="font-bold text-lg">Mis objetivos</h2>
        </div>
        <Card icon={<Sparkles size={15} />} title="Objetivos desactivado" subtitle="El admin lo apagó por ahora">
          <p className="text-slate-500 text-xs mb-3">No hay nada para ver en esta sección por el momento.</p>
          <button onClick={cerrarSesion} className="w-full bg-gradient-to-r from-indigo-500 to-violet-600 font-bold py-2 rounded-xl text-xs text-white">
            Cerrar sesión
          </button>
        </Card>
      </div>
    );
  }

  const pctConv = conv && conv.mensajes > 0 ? Math.round((conv.cargas / conv.mensajes) * 100) : null;
  const metaConv = meta ? Math.round(meta.conversion_objetivo) : 50;

  return (
    <div className="pt-5">
      <div className="flex items-center justify-between gap-2 mb-4">
        <div className="flex items-center gap-2">
          <MessageCircle size={16} className="text-indigo-300" />
          <h2 className="font-bold text-lg">Mis objetivos</h2>
        </div>
        <button onClick={cerrarSesion} className="flex items-center gap-1 bg-white/5 ring-1 ring-white/10 rounded-full px-2.5 py-1 text-[10px] font-bold text-slate-300">
          {identity.nombre} <X size={10} className="text-slate-500" />
        </button>
      </div>

      <div className="space-y-2.5 mb-4">
        <Card icon={<Sparkles size={15} />} title="Canal del equipo" subtitle="La meta es de todos">
          <p className="text-xl font-black tabular-nums">{money0(canal?.total)}<span className="text-xs font-bold text-slate-500"> / {money0(meta?.canal_total)}</span></p>
          {canal && canal.delta_ultimo_turno < 0 && (
            <p className="text-rose-400 text-[10px] font-bold mt-1">⚠ El último turno cerró con menos gente que el anterior</p>
          )}
        </Card>
        <Card icon={<Sparkles size={15} />} title="Mi parte del canal — este mes">
          <p className="text-xl font-black tabular-nums">{money0(miCanalMes?.acumulado)}<span className="text-xs font-bold text-slate-500"> / {money0(meta?.mi_cuota)} (mi cuota)</span></p>
        </Card>
        <Card icon={<Sparkles size={15} />} title="Mi conversión de publicidad">
          <p className="text-xl font-black tabular-nums">{pctConv == null ? "—" : `${pctConv}%`}<span className="text-xs font-bold text-slate-500"> · meta {metaConv}%</span></p>
          {conv && <p className="text-[10px] text-slate-500 mt-1">{conv.cargas} cargas de {conv.mensajes} mensajes este mes</p>}
        </Card>
        <Card icon={<Sparkles size={15} />} title="Mis peticiones">
          {!petic || petic.peticiones === 0 ? (
            <>
              <p className="text-sm font-bold text-slate-500">Sin datos todavía</p>
              <p className="text-[10px] text-slate-600 mt-1">Se activa cuando el robot de cargas esté conectado</p>
            </>
          ) : (
            <>
              <p className={`text-xl font-black tabular-nums ${petic.tiempo_prom_seg <= meta?.peticion_objetivo_seg ? "text-emerald-400" : "text-rose-400"}`}>
                {Math.floor(petic.tiempo_prom_seg / 60)}m {Math.round(petic.tiempo_prom_seg % 60)}s
                <span className="text-xs font-bold text-slate-500"> · meta {Math.round((meta?.peticion_objetivo_seg || 120) / 60)} min</span>
              </p>
              <p className="text-[10px] text-slate-500 mt-1">
                {petic.total_cargas > 0 ? Math.round((petic.peticiones / petic.total_cargas) * 100) : 0}% de tus cargas entraron por petición
              </p>
            </>
          )}
        </Card>
      </div>

      {ficha && ficha.publicada && (
        <Card icon={<Sparkles size={15} />} title="Mi ficha">
          {!verFichaCompleta ? (
            <>
              <p className="text-slate-500 text-xs mb-2">
                {ficha.ya_leida
                  ? `Leída el ${new Date(ficha.leida_at).toLocaleString("es-AR", { day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit" })}`
                  : "La vas a ver completa al iniciar tu próxima sesión."}
              </p>
              <button onClick={() => setVerFichaCompleta(true)} className="text-xs font-bold text-indigo-300 underline">Ver ficha completa</button>
            </>
          ) : (
            <>
              <div className="max-h-96 overflow-y-auto -mx-1 px-1">{renderFicha(ficha.texto)}</div>
              <button onClick={() => setVerFichaCompleta(false)} className="text-xs font-bold text-indigo-300 underline mt-2">Cerrar</button>
            </>
          )}
        </Card>
      )}
    </div>
  );
}
