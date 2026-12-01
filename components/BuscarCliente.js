'use client';
import { useEffect, useMemo, useRef, useState } from 'react';
import { useRouter, useSearchParams, usePathname } from 'next/navigation';

const norm = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase();

// Buscador con autocompletado: al escribir "SOL" despliega todos los clientes que lo contienen (por nombre o RUC)
export default function BuscarCliente({ clientes, param = 'cliente' }) {
  const router = useRouter(), path = usePathname(), sp = useSearchParams();
  const actual = sp.get(param) || '';
  const [texto, setTexto] = useState(actual);
  const [abierto, setAbierto] = useState(false);
  const [i, setI] = useState(0);
  const caja = useRef(null);
  useEffect(() => setTexto(actual), [actual]);
  useEffect(() => {
    const cerrar = (e) => { if (caja.current && !caja.current.contains(e.target)) setAbierto(false); };
    document.addEventListener('mousedown', cerrar);
    return () => document.removeEventListener('mousedown', cerrar);
  }, []);

  const opciones = useMemo(() => {
    const t = norm(texto).trim();
    return (t ? clientes.filter((c) => norm(c.nombre).includes(t) || String(c.ruc || '').includes(t)) : clientes).slice(0, 12);
  }, [texto, clientes]);

  function ir(valor) {
    const q = new URLSearchParams(sp.toString());
    if (valor) q.set(param, valor); else q.delete(param);
    setTexto(valor); setAbierto(false);
    router.push(`${path}?${q.toString()}`);
  }
  const resaltar = (nombre) => {
    const t = norm(texto).trim(); const k = norm(nombre).indexOf(t);
    if (!t || k < 0) return nombre;
    return <>{nombre.slice(0, k)}<mark>{nombre.slice(k, k + t.length)}</mark>{nombre.slice(k + t.length)}</>;
  };

  return (
    <div className="buscar-cli" ref={caja}>
      <label className="f">Cliente
        <input value={texto} placeholder="Escribe parte del nombre o RUC (ej. SOL)" autoComplete="off"
          onChange={(e) => { setTexto(e.target.value); setAbierto(true); setI(0); }}
          onFocus={() => setAbierto(true)}
          onKeyDown={(e) => {
            if (e.key === 'ArrowDown') { e.preventDefault(); setI((x) => Math.min(x + 1, opciones.length - 1)); }
            else if (e.key === 'ArrowUp') { e.preventDefault(); setI((x) => Math.max(x - 1, 0)); }
            else if (e.key === 'Enter') { e.preventDefault(); ir(abierto && opciones[i] ? opciones[i].nombre : texto.trim()); }
            else if (e.key === 'Escape') setAbierto(false);
          }} /></label>
      {actual && <button className="btn sm" onClick={() => ir('')}>Quitar filtro</button>}
      {abierto && opciones.length > 0 && <ul className="buscar-lista">
        {opciones.map((c, k) => <li key={c.nombre} className={k === i ? 'on' : ''} onMouseDown={() => ir(c.nombre)} onMouseEnter={() => setI(k)}>
          <span>{resaltar(c.nombre)}</span>
          <small>{c.ruc ? 'RUC ' + c.ruc : 'RUC pendiente'}{c.n > 0 ? ` · ${c.n} pendiente(s)` : ''}</small></li>)}
      </ul>}
    </div>
  );
}
