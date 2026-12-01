import React, { useState, useEffect, useRef, Suspense, lazy } from "react";
import { Lock, Sparkles, X, ArrowLeft, Flame, MessageCircle } from "lucide-react";
import { supabase } from "./supabaseClient";
import { useTurnoDraft } from "./useTurnoDraft";
import EmployeePinGate from "./EmployeePinGate";
import TurnoUnificado from "./TurnoUnificado";
import { renderFicha } from "./ui";
// Bases, Retención y Admin se cargan recién al entrar a esas pestañas — un
// empleado que solo usa Turno nunca descarga ese código.
const BasesView = lazy(() => import("./BasesView"));
const RetencionView = lazy(() => import("./RetencionView"));
const MisObjetivosView = lazy(() => import("./MisObjetivosView"));
const AdminDashboard = lazy(() => import("./AdminDashboard"));

function CargandoSeccion() {
  return <p className="text-center text-slate-500 text-xs pt-10">Cargando...</p>;
}

export default function App() {
  const [view, setView] = useState("turno"); // turno | operaciones | bases | adminGate | admin
  const [pinInput, setPinInput] = useState("");
  const [pinError, setPinError] = useState(false);
  const [pinChecking, setPinChecking] = useState(false);
  const [adminPin, setAdminPin] = useState(null); // se guarda solo en memoria mientras dura la sesión
  const [wallets, setWallets] = useState([]);
  const [identity, setIdentity] = useState(null);
  const [urgentCount, setUrgentCount] = useState(0);
  const [fichaGate, setFichaGate] = useState(null);
  const [leidoHabilitado, setLeidoHabilitado] = useState(false);
  const fichaScrollRef = useRef(null);

  useEffect(() => {
    (async () => {
      const { data: wal } = await supabase.from("wallets").select("*").order("orden");
      setWallets((wal || []).map((w) => w.nombre));
    })();
  }, []);

  // Se fija cada 45s si hay leads "urgentes" (contestaron y se están enfriando) —
  // así se ve la alerta desde cualquier pantalla, no solo entrando a Bases.
  useEffect(() => {
    if (!identity) { setUrgentCount(0); return; }
    let cancelled = false;
    async function checkUrgent() {
      const { data } = await supabase.rpc("session_urgent_queue", { input_token: identity.token });
      if (!cancelled) setUrgentCount((data || []).length);
    }
    checkUrgent();
    const interval = setInterval(checkUrgent, 45000);
    return () => { cancelled = true; clearInterval(interval); };
  }, [identity]);

  // Si alguien vuelve a entrar con el mismo PIN en otro lado, esta sesión queda
  // invalidada del lado del servidor — acá lo detectamos y sacamos a la persona
  // de todo el sistema (Turno, Operaciones y Bases), no solo de una pantalla.
  useEffect(() => {
    if (!identity) return;
    let cancelled = false;
    async function checkSession() {
      const { data } = await supabase.rpc("session_valid", { input_token: identity.token });
      if (!cancelled && data === false) {
        setIdentity(null); setView("turno"); // sale directo, sin cartel que bloquee la pantalla
      }
    }
    const interval = setInterval(checkSession, 20000);
    return () => { cancelled = true; clearInterval(interval); };
  }, [identity]);

  // Al iniciar sesión (entrar el código), se fija una sola vez si hay una
  // ficha nueva/cambiada sin leer — si la hay, bloquea TODO el sistema
  // (cualquier pestaña) hasta tocar "Leído", no solo la pestaña Objetivos.
  useEffect(() => {
    if (!identity) { setFichaGate(null); setLeidoHabilitado(false); return; }
    (async () => {
      const { data } = await supabase.rpc("session_mi_ficha", { input_token: identity.token });
      const f = (data && data[0]) || null;
      setFichaGate(f && f.publicada && !f.ya_leida ? f : null);
    })();
  }, [identity]);

  function onScrollFichaGate() {
    const el = fichaScrollRef.current;
    if (!el) return;
    if (el.scrollTop + el.clientHeight >= el.scrollHeight - 8) setLeidoHabilitado(true);
  }
  async function confirmarLeidoGate() {
    if (!leidoHabilitado || !fichaGate) return;
    const { error } = await supabase.rpc("session_marcar_ficha_leida", { input_token: identity.token, p_version: fichaGate.version });
    if (error) return;
    setFichaGate(null);
  }

  const draft = useTurnoDraft(identity);

  async function logout() {
    if (identity) {
      try { await supabase.rpc("session_end_login", { input_token: identity.token }); }
      catch (e) { console.error("No se pudo cerrar la sesión en el servidor:", e); }
    }
    setIdentity(null); setView("turno");
  }
  function exitAdmin() { setAdminPin(null); setView("turno"); }

  // Al cerrar el turno, se termina la sesión del empleado para que el próximo entre con su PIN.
  async function handleSubmit() {
    const ok = await draft.submitTurno();
    if (ok) {
      if (identity) {
        try { await supabase.rpc("session_end_login", { input_token: identity.token }); }
        catch (e) { console.error("No se pudo cerrar la sesión en el servidor:", e); }
      }
      setIdentity(null);
    }
    return ok;
  }

  async function submitAdminPin() {
    setPinChecking(true);
    const { data, error } = await supabase.rpc("admin_login", { input_pin: pinInput });
    setPinChecking(false);
    if (!error && data === true) {
      setAdminPin(pinInput); setView("admin"); setPinError(false); setPinInput("");
    } else {
      setPinError(true); setPinInput("");
    }
  }

  return (
    <div className="min-h-screen bg-slate-950 text-slate-100">
      <div className="pointer-events-none fixed inset-x-0 top-0 h-72 bg-gradient-to-b from-indigo-950/40 to-transparent" />
      <TopBar view={view} setView={(v) => (v === "adminGate" && adminPin ? setView("admin") : setView(v))} urgentCount={urgentCount} identity={identity} onLogout={logout} />
      <div className="max-w-5xl mx-auto px-4 pb-24 relative">
        {identity && urgentCount > 0 && view !== "bases" && (
          <button onClick={() => setView("bases")} className="w-full flex items-center gap-2 bg-rose-500/15 ring-1 ring-rose-500/40 rounded-xl px-3.5 py-2.5 mt-4 text-left animate-pulse">
            <Flame size={16} className="text-rose-400 flex-none" />
            <p className="text-xs text-rose-300 font-bold">
              {urgentCount} contacto{urgentCount !== 1 ? "s" : ""} se {urgentCount !== 1 ? "están" : "está"} enfriando — tocá para verlos en Bases
            </p>
          </button>
        )}
        {view === "turno" && (identity ? <TurnoUnificado wallets={wallets} draft={{ ...draft, submitTurno: handleSubmit }} identity={identity} /> : <EmployeePinGate onIdentify={setIdentity} />)}
        {view === "bases" && (identity ? (
          <Suspense fallback={<CargandoSeccion />}>
            <BasesView identity={identity} onLogout={logout} />
          </Suspense>
        ) : <EmployeePinGate onIdentify={setIdentity} />)}
        {view === "retencion" && (identity ? (
          <Suspense fallback={<CargandoSeccion />}>
            <RetencionView identity={identity} onLogout={logout} />
          </Suspense>
        ) : <EmployeePinGate onIdentify={setIdentity} />)}
        {view === "objetivos" && (identity ? (
          <Suspense fallback={<CargandoSeccion />}>
            <MisObjetivosView identity={identity} onLogout={logout} />
          </Suspense>
        ) : <EmployeePinGate onIdentify={setIdentity} />)}
        {view === "adminGate" && (
          <PinGate
            pinInput={pinInput} setPinInput={setPinInput} pinError={pinError} checking={pinChecking}
            onSubmit={submitAdminPin}
            onBack={() => setView("turno")}
          />
        )}
        {view === "admin" && (
          <Suspense fallback={<CargandoSeccion />}>
            <AdminDashboard adminPin={adminPin} onExit={exitAdmin} />
          </Suspense>
        )}
      </div>

      {fichaGate && (
        <div className="fixed inset-0 z-50 flex items-center justify-center p-5" style={{ background: "rgba(2,6,23,0.98)" }}>
          <div className="ficha-gate-full max-w-sm w-full flex-col" style={{ maxHeight: "90vh" }}>
            <p className="text-[10px] font-bold uppercase tracking-wider text-indigo-300 mb-2 flex-none">Admin actualizó tu ficha — no podés usar el sistema hasta leerla</p>
            <div ref={fichaScrollRef} onScroll={onScrollFichaGate} className="overflow-y-auto mb-3" style={{ maxHeight: "60vh" }}>
              {renderFicha(fichaGate.texto)}
            </div>
            <button
              onClick={confirmarLeidoGate} disabled={!leidoHabilitado}
              className="w-full bg-gradient-to-r from-indigo-500 to-violet-600 disabled:opacity-30 font-bold py-3 rounded-xl text-sm text-white flex-none"
            >
              {leidoHabilitado ? "Leído" : "Leído (llegá al final del texto)"}
            </button>
          </div>
          <div className="ficha-gate-mini flex-col items-center text-center gap-3 max-w-xs">
            <p className="text-3xl">↕️</p>
            <p className="text-base font-black">Tenés tu ficha nueva</p>
            <p className="text-sm text-slate-400">Agrandá la pantalla para leerla</p>
          </div>
        </div>
      )}
    </div>
  );
}

function TopBar({ view, setView, urgentCount, identity, onLogout }) {
  const tabs = [
    { key: "turno", label: "Turno" },
    { key: "retencion", label: "Retención", icon: <MessageCircle size={11} /> },
    { key: "objetivos", label: "Objetivos" },
    { key: "bases", label: "Bases", badge: urgentCount, badgeUrgent: true },
    { key: "admin", label: "Admin", icon: <Lock size={11} /> },
  ];
  return (
    <div className="sticky top-0 z-20 bg-slate-950/90 backdrop-blur-md border-b border-white/5">
      <div className="max-w-5xl mx-auto px-4 py-3 flex items-center justify-between gap-2">
        <div className="flex items-center gap-2 flex-none">
          <div className="w-8 h-8 rounded-xl bg-gradient-to-br from-indigo-500 to-violet-600 flex items-center justify-center shadow-lg shadow-indigo-950/50">
            <Sparkles size={15} className="text-white" />
          </div>
          {identity && (
            <button onClick={onLogout} className="hidden sm:flex items-center gap-1 bg-white/5 ring-1 ring-white/10 rounded-full px-2.5 py-1 text-[10px] font-bold text-slate-300">
              {identity.nombre} <X size={10} className="text-slate-500" />
            </button>
          )}
        </div>
        <div className="flex gap-1 bg-white/5 rounded-full p-1 text-xs font-bold ring-1 ring-white/5 overflow-x-auto">
          {tabs.map((t) => {
            const active = t.key === "admin" ? view === "admin" || view === "adminGate" : view === t.key;
            return (
              <button
                key={t.key}
                onClick={() => setView(t.key === "admin" ? (view === "admin" ? "admin" : "adminGate") : t.key)}
                className={`px-3 py-1.5 rounded-full transition flex items-center gap-1 flex-none ${active ? "bg-gradient-to-r from-indigo-500 to-violet-600 text-white shadow shadow-indigo-950/50" : "text-slate-400"}`}
              >
                {t.icon} {t.label}
                {t.badge > 0 && <span className={`rounded-full px-1.5 text-[9px] ${t.badgeUrgent ? "bg-rose-500 text-white animate-pulse" : "bg-black/30"}`}>{t.badge}</span>}
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}

function PinGate({ pinInput, setPinInput, pinError, checking, onSubmit, onBack }) {
  return (
    <div className="max-w-xs mx-auto mt-20 text-center pt-5">
      <div className="w-14 h-14 rounded-2xl bg-gradient-to-br from-indigo-500/20 to-violet-600/20 ring-1 ring-indigo-500/30 flex items-center justify-center mx-auto mb-4">
        <Lock size={20} className="text-indigo-300" />
      </div>
      <h2 className="font-bold text-lg mb-1">Acceso admin</h2>
      <p className="text-slate-500 text-xs mb-5">Ingresá el PIN para ver el panel de control</p>
      <input
        type="password" inputMode="numeric" value={pinInput}
        onChange={(e) => setPinInput(e.target.value)}
        onKeyDown={(e) => e.key === "Enter" && onSubmit()}
        className="w-full text-center tracking-[0.5em] text-xl bg-white/5 ring-1 ring-white/10 rounded-xl py-3 mb-3 focus:outline-none focus:ring-indigo-500"
        placeholder="••••" maxLength={4} autoFocus
      />
      {pinError && <p className="text-rose-400 text-xs mb-3">PIN incorrecto</p>}
      <button onClick={onSubmit} disabled={checking} className="w-full bg-gradient-to-r from-indigo-500 to-violet-600 font-bold py-2.5 rounded-xl text-sm mb-2 disabled:opacity-50">
        {checking ? "Verificando..." : "Entrar"}
      </button>
      <button onClick={onBack} className="text-slate-500 text-xs flex items-center gap-1 mx-auto mt-2"><ArrowLeft size={12} /> Volver</button>
    </div>
  );
}
