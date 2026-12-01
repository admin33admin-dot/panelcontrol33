import React, { useState, useEffect } from "react";
import { MessageCircle, Sparkles, Check, Pencil, X, UserX } from "lucide-react";
import { Card } from "./ui";
import { supabase } from "./supabaseClient";

const MOTIVO_LABEL = { nuevo: "Nuevo", bajo_consumo: "Bajó consumo", noche_bajo: "Bajó de noche" };
const MOTIVO_CLASSES = { nuevo: "bg-emerald-500/15 text-emerald-400", bajo_consumo: "bg-amber-500/15 text-amber-400", noche_bajo: "bg-indigo-500/15 text-indigo-400" };

export default function RetencionView({ identity, onLogout }) {
  const [contactos, setContactos] = useState([]);
  const [loading, setLoading] = useState(true);
  const [errMsg, setErrMsg] = useState("");
  const [editandoId, setEditandoId] = useState(null);
  const [numeroDraft, setNumeroDraft] = useState("");

  useEffect(() => { load(); }, [identity]);

  async function load() {
    setLoading(true); setErrMsg("");
    const { data, error } = await supabase.rpc("session_retencion_list", { input_token: identity.token });
    if (error) { setErrMsg("Tu sesión venció, volvé a entrar con tu PIN."); setLoading(false); return; }
    setContactos(data || []);
    setLoading(false);
  }

  async function marcarContactado(c) {
    const { data: ok, error } = await supabase.rpc("session_retencion_marcar", { input_token: identity.token, target_id: c.id });
    if (error || ok === false) { load(); return; }
    setContactos(contactos.map((x) => (x.id === c.id ? { ...x, contactado: true, contactado_por: identity.nombre, contactado_at: new Date().toISOString() } : x)));
  }

  async function marcarNoEncontrado(c) {
    const { data: ok, error } = await supabase.rpc("session_retencion_no_encontrado", { input_token: identity.token, target_id: c.id });
    if (error || ok === false) { load(); return; }
    setContactos(contactos.map((x) => (x.id === c.id ? { ...x, contactado: true, no_encontrado: true, contactado_por: identity.nombre, contactado_at: new Date().toISOString() } : x)));
  }

  async function guardarNumero(c) {
    const { error } = await supabase.rpc("session_retencion_set_numero", { input_token: identity.token, target_id: c.id, nuevo_numero: numeroDraft.trim() });
    setEditandoId(null);
    if (error) return;
    setContactos(contactos.map((x) => (x.id === c.id ? { ...x, numero: numeroDraft.trim() } : x)));
  }

  async function cerrarSesion() {
    const { error } = await supabase.rpc("session_logout", { input_token: identity.token });
    if (error) { alert("No se pudo cerrar la sesión: " + error.message); return; }
    onLogout();
  }

  if (loading) return <p className="text-slate-500 text-sm text-center mt-16">Cargando la lista de hoy...</p>;

  if (errMsg) {
    return (
      <div className="pt-5">
        <Card icon={<Sparkles size={15} />} title="Sesión vencida">
          <p className="text-slate-500 text-xs">{errMsg} Salí y volvé a entrar con tu PIN.</p>
        </Card>
      </div>
    );
  }

  const pendientes = contactos.filter((c) => !c.contactado);
  const contactados = contactos.filter((c) => c.contactado);
  const volvieron = contactos.filter((c) => c.volvio_a_cargar).length;
  const porEmpleado = {};
  contactados.forEach((c) => { porEmpleado[c.contactado_por] = (porEmpleado[c.contactado_por] || 0) + 1; });

  return (
    <div className="pt-5">
      <div className="flex items-center justify-between gap-2 mb-3">
        <div className="flex items-center gap-2">
          <MessageCircle size={16} className="text-indigo-300" />
          <h2 className="font-bold text-lg">Retención — WhatsApp</h2>
        </div>
        <button onClick={cerrarSesion} className="flex items-center gap-1 bg-white/5 ring-1 ring-white/10 rounded-full px-2.5 py-1 text-[10px] font-bold text-slate-300">
          {identity.nombre} <X size={10} className="text-slate-500" />
        </button>
      </div>

      <div className="bg-indigo-500/10 ring-1 ring-indigo-500/30 rounded-xl px-3.5 py-3 mb-4">
        <p className="text-xs text-slate-300 mb-2.5">
          <span className="font-bold text-indigo-300">{contactados.length}/{contactos.length} contactados hoy</span>
          {volvieron > 0 && <span className="text-emerald-400 font-bold"> · {volvieron} volvieron a cargar</span>}
        </p>
        {Object.keys(porEmpleado).length > 0 && (
          <div className="flex gap-1.5 flex-wrap">
            {Object.entries(porEmpleado).map(([nombre, n]) => (
              <span key={nombre} className="bg-black/20 rounded-full px-2.5 py-1 text-[10px] font-bold text-slate-300">{nombre}: {n}</span>
            ))}
          </div>
        )}
      </div>

      {contactos.length === 0 ? (
        <Card icon={<Sparkles size={15} />} title="No hay candidatos por ahora" subtitle="No hubo nuevos ni bajas de consumo para armar una tanda">
          <p className="text-slate-500 text-xs">Probá de nuevo más tarde.</p>
        </Card>
      ) : pendientes.length === 0 ? (
        <Card icon={<Check size={15} />} title="¡Lista completa!" subtitle="Se contactó a todos — la próxima tanda sale cuando se genere">
          <p className="text-slate-500 text-xs">Buen trabajo. Volvé más tarde o mañana para la próxima.</p>
        </Card>
      ) : null}

      {contactos.length > 0 && (
        <Card icon={<Sparkles size={15} />} title="Para escribir" subtitle={`${pendientes.length} pendientes`}>
          <div className="space-y-2">
            {[...pendientes, ...contactados].map((c) => (
              <div key={c.id} className={`bg-white/[0.02] ring-1 ring-white/5 rounded-xl px-3 py-2.5 ${c.contactado ? "opacity-60" : ""}`}>
                <div className="flex items-center justify-between gap-2 mb-1.5">
                  <div className="min-w-0">
                    <p className="font-semibold text-xs truncate">{c.cliente}</p>
                    {editandoId === c.id ? (
                      <div className="flex gap-1 mt-1">
                        <input
                          value={numeroDraft} onChange={(e) => setNumeroDraft(e.target.value)} placeholder="Número de WhatsApp"
                          className="input !py-1 text-[10px]" autoFocus
                        />
                        <button onClick={() => guardarNumero(c)} className="text-[10px] font-bold px-2 rounded-lg bg-indigo-500 text-white flex-none">OK</button>
                      </div>
                    ) : (
                      <button onClick={() => { setEditandoId(c.id); setNumeroDraft(c.numero || ""); }} className="text-slate-500 text-[10px] flex items-center gap-1">
                        {c.numero || "sin número"} <Pencil size={9} />
                      </button>
                    )}
                  </div>
                  <span className={`text-[9px] font-bold px-2 py-0.5 rounded-full flex-none ${MOTIVO_CLASSES[c.motivo]}`}>{MOTIVO_LABEL[c.motivo] || c.motivo}</span>
                </div>
                {c.volvio_a_cargar && (
                  <p className="text-emerald-400 text-[10px] font-bold mb-1.5">✓ Volvió a cargar</p>
                )}
                {c.contactado ? (
                  <p className="text-[10px] text-slate-500">
                    {c.no_encontrado ? "No se encontró" : "Contactado"} por <span className="font-bold text-slate-300">{c.contactado_por}</span>
                  </p>
                ) : (
                  <div className="flex gap-1.5">
                    <button onClick={() => marcarContactado(c)} className="text-[10px] font-bold px-2.5 py-1 rounded-lg bg-indigo-500 text-white">
                      Contacté
                    </button>
                    <button onClick={() => marcarNoEncontrado(c)} className="text-[10px] font-bold px-2.5 py-1 rounded-lg bg-white/5 text-slate-300 flex items-center gap-1">
                      <UserX size={11} /> No lo encontré
                    </button>
                  </div>
                )}
              </div>
            ))}
          </div>
        </Card>
      )}
    </div>
  );
}
