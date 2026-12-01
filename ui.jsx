import React from "react";
import { CheckCircle2, AlertTriangle } from "lucide-react";

// Parser mínimo para el subconjunto de markdown que usan las fichas de
// empleado: # / ## títulos, **negrita**, listas numeradas, listas con "-"
// y tablas "| a | b |". No es un parser de markdown general — alcanza y
// sobra para este contenido puntual, sin traer ninguna librería nueva.
// Compartido entre App.jsx (bloqueo al iniciar sesión) y MisObjetivosView.jsx
// (reabrir la ficha ya leída).
function renderInline(text, key) {
  const parts = text.split(/(\*\*[^*]+\*\*)/g);
  return (
    <React.Fragment key={key}>
      {parts.map((p, i) => (p.startsWith("**") && p.endsWith("**")) ? <strong key={i}>{p.slice(2, -2)}</strong> : p)}
    </React.Fragment>
  );
}
export function renderFicha(texto) {
  const lines = (texto || "").split("\n");
  const blocks = [];
  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    if (!line.trim()) { i++; continue; }
    if (line.startsWith("## ")) { blocks.push({ t: "h2", v: line.slice(3) }); i++; continue; }
    if (line.startsWith("# ")) { blocks.push({ t: "h1", v: line.slice(2) }); i++; continue; }
    if (line.trim().startsWith("|")) {
      const rows = [];
      while (i < lines.length && lines[i].trim().startsWith("|")) {
        const cells = lines[i].trim().replace(/^\||\|$/g, "").split("|").map((c) => c.trim());
        if (!cells.every((c) => /^-+$/.test(c))) rows.push(cells);
        i++;
      }
      blocks.push({ t: "table", v: rows });
      continue;
    }
    if (/^\d+\.\s/.test(line.trim())) {
      const items = [];
      while (i < lines.length && /^\d+\.\s/.test(lines[i].trim())) { items.push(lines[i].trim().replace(/^\d+\.\s/, "")); i++; }
      blocks.push({ t: "ol", v: items });
      continue;
    }
    if (line.trim().startsWith("- ")) {
      const items = [];
      while (i < lines.length && lines[i].trim().startsWith("- ")) { items.push(lines[i].trim().slice(2)); i++; }
      blocks.push({ t: "ul", v: items });
      continue;
    }
    blocks.push({ t: "p", v: line.trim() });
    i++;
  }
  return blocks.map((b, bi) => {
    if (b.t === "h1") return <h1 key={bi} className="text-lg font-black mb-3">{b.v}</h1>;
    if (b.t === "h2") return <h2 key={bi} className="text-sm font-bold uppercase tracking-wide text-indigo-300 mt-5 mb-2">{b.v}</h2>;
    if (b.t === "p") return <p key={bi} className="text-sm leading-relaxed mb-2 text-slate-400">{renderInline(b.v, bi)}</p>;
    if (b.t === "ol") return (
      <ol key={bi} className="list-decimal list-outside pl-5 space-y-1.5 mb-3 text-sm text-slate-400">
        {b.v.map((it, ii) => <li key={ii}>{renderInline(it, ii)}</li>)}
      </ol>
    );
    if (b.t === "ul") return (
      <ul key={bi} className="list-disc list-outside pl-5 space-y-1.5 mb-3 text-sm text-slate-400">
        {b.v.map((it, ii) => <li key={ii}>{renderInline(it, ii)}</li>)}
      </ul>
    );
    if (b.t === "table") {
      const [head, ...body] = b.v;
      return (
        <div key={bi} className="overflow-x-auto mb-3 -mx-1 px-1">
          <table className="w-full text-xs border-collapse">
            <thead><tr>{head.map((c, ci) => <th key={ci} className="text-left font-bold text-slate-300 border-b border-white/10 py-1.5 pr-2">{c}</th>)}</tr></thead>
            <tbody>
              {body.map((row, ri) => (
                <tr key={ri} className="border-b border-white/5">
                  {row.map((c, ci) => <td key={ci} className="py-1.5 pr-2 align-top text-slate-400">{renderInline(c, ci)}</td>)}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      );
    }
    return null;
  });
}

export function Card({ icon, title, subtitle, children, right }) {
  return (
    <div className="bg-white/[0.03] ring-1 ring-white/5 rounded-2xl p-4 mb-3 backdrop-blur-sm">
      <div className="flex items-center justify-between mb-3">
        <div className="flex items-center gap-2.5">
          <span className="w-7 h-7 rounded-lg bg-white/5 flex items-center justify-center text-indigo-300 flex-none">{icon}</span>
          <div>
            <h3 className="font-bold text-sm">{title}</h3>
            {subtitle && <p className="text-slate-500 text-[11px]">{subtitle}</p>}
          </div>
        </div>
        {right}
      </div>
      {children}
    </div>
  );
}

export function Field({ label, children }) {
  return (
    <label className="block">
      <span className="block text-[10px] text-slate-500 mb-1 font-semibold uppercase tracking-wide">{label}</span>
      {children}
    </label>
  );
}

export function Pill({ active, children, onClick, tone = "indigo" }) {
  const tones = { indigo: "from-indigo-500 to-violet-600", emerald: "from-emerald-500 to-teal-500", rose: "from-rose-500 to-pink-600", amber: "from-amber-500 to-orange-500" };
  return (
    <button onClick={onClick} className={`px-3 py-1.5 rounded-lg text-xs font-bold transition ${active ? `bg-gradient-to-r ${tones[tone]} text-white shadow shadow-black/30` : "bg-white/5 text-slate-400 ring-1 ring-white/5"}`}>
      {children}
    </button>
  );
}

export function Badge({ ok, textBad, children }) {
  return (
    <span className={`inline-flex items-center gap-1 text-[10px] font-bold px-2 py-1 rounded-full ${ok ? "bg-emerald-500/15 text-emerald-400" : "bg-rose-500/15 text-rose-400"}`}>
      {ok ? <CheckCircle2 size={11} /> : <AlertTriangle size={11} />}
      {children || (ok ? "Coincide" : textBad)}
    </span>
  );
}

export function StatBox({ label, value, positive, negative, sub }) {
  return (
    <div className="bg-white/[0.03] ring-1 ring-white/5 rounded-2xl p-3">
      <p className="text-[10px] text-slate-500 mb-1">{label}</p>
      <p className={`font-black text-lg ${negative ? "text-rose-400" : positive ? "text-emerald-400" : "text-slate-100"}`}>{value}</p>
      {sub && <p className="text-[11px] text-slate-500 mt-0.5">{sub}</p>}
    </div>
  );
}

export function MiniStat({ label, value, pct }) {
  return (
    <div>
      <p className="text-xl font-black">{value}</p>
      <p className="text-[9px] text-slate-500">{label}</p>
      {pct !== undefined && <p className="text-[9px] text-indigo-300 font-bold">{pct}%</p>}
    </div>
  );
}
