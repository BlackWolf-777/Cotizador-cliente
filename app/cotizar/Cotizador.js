'use client';
import { useEffect, useMemo, useState } from 'react';
import { useSearchParams } from 'next/navigation';
import Link from 'next/link';
import { avisoActiva } from '@/lib/aviso';
import { usd, money, montos, fecha as fmtFecha, r2 } from '@/lib/format';

const IGV = 0.18;
const manana = () => { const d = new Date(); d.setDate(d.getDate() + 1); return d.toISOString().slice(0, 10); };
// Entradas: contenedores (4 letras + 7 dígitos, con o sin espacio) y BL (cualquier código alfanumérico de 6+ caracteres)
const extraer = (t) => {
  const txt = t.toUpperCase().replace(/\b([A-Z]{4})\s(\d{7})\b/g, '$1$2');
  return [...new Set(txt.split(/[\s,;|\t]+/).map((x) => x.replace(/[^A-Z0-9-]/g, '')).filter((x) => x.length >= 6 && /\d/.test(x)))];
};
const esCnt = (x) => /^[A-Z]{4}\d{7}$/.test(x);

const hoy = () => new Date().toISOString().slice(0, 10);

// modo IMPO: se elige la fecha de retiro. modo EXPO: la fecha la pone la data del DT (salida del DT al puerto).
// tarifarios: para "simular con otro tarifario" (ver cómo quedaría; no se puede emitir).
export default function Cotizador({ modo = 'IMPO', tarifarios = [], sugerencias = [] }) {
  const sp = useSearchParams();
  const expoModo = modo === 'EXPO';
  const [fecha, setFecha] = useState(expoModo ? hoy() : (sp.get('fecha') || manana()));
  const [simular, setSimular] = useState('');
  const [texto, setTexto] = useState(sp.get('bl') || '');
  const [usuario, setUsuario] = useState('');
  const [res, setRes] = useState([]);
  const [sel, setSel] = useState({});        // { cnt: { item: bool } }
  const [cant, setCant] = useState({});      // { cnt: { item: n } }
  const [mto, setMto] = useState({});        // { cnt: { item: monto } } adicionales manuales sin monto en el acuerdo (recargo domingo/feriado)
  const [estado, setEstado] = useState({});  // { cnt: {ok,msg,id} }
  const [cargando, setCargando] = useState(false);
  const [aviso, setAviso] = useState(null);
  const [iSug, setISug] = useState(0);

  useEffect(() => { try { setUsuario(localStorage.getItem('usuario') || ''); } catch {} }, []);
  useEffect(() => { try { localStorage.setItem('usuario', usuario); } catch {} }, [usuario]);

  const lista = useMemo(() => extraer(texto), [texto]);
  const partes = useMemo(() => [...new Map(tarifarios.map((t) => [t.cliente_id, { id: t.cliente_id, nombre: t.cliente }])).values()], [tarifarios]);
  const nCnt = lista.filter(esCnt).length;

  // Deja la pantalla lista para otro contenedor: borra el texto, el resultado y lo elegido (la fecha y el nombre se mantienen)
  function limpiar() {
    setTexto(''); setRes([]); setSel({}); setCant({}); setMto({}); setEstado({}); setAviso(null); setSimular('');
    try { if (window.location.search) window.history.replaceState(null, '', window.location.pathname); } catch {}
  }

  async function cotizar() {
    if (!lista.length) return setAviso({ nivel: 'alto', mensaje: 'No se encontró ningún contenedor ni BL en el texto.' });
    setCargando(true); setAviso(null); setEstado({});
    try {
      const r = await fetch('/api/cotizar', { method: 'POST', headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ entradas: lista, fecha, modo, simular: simular || null }) }).then((x) => x.json());
      if (r.error) throw new Error(r.error);
      setRes(r.resultados);
      if (r.aviso) setAviso({ nivel: 'info', mensaje: r.aviso });
      const s = {}, c = {};
      for (const x of r.resultados) if (x.ok) {
        s[x.contenedor] = Object.fromEntries(x.lineas.map((l) => [l.item, l.incluido]));
        c[x.contenedor] = Object.fromEntries(x.lineas.map((l) => [l.item, Number(l.cantidad)]));
      }
      setSel(s); setCant(c); setMto({});
    } catch (e) { setAviso({ nivel: 'alto', mensaje: e.message }); }
    setCargando(false);
  }

  // El ejecutivo marca como IMO una carga que la data del DT registró como seca (o deshace su cambio) y se vuelve a cotizar
  async function cambiarImo(x, imo) {
    const s = x.json.servicio;
    const txt = imo ? `¿Marcar ${s.contenedor} como carga peligrosa (IMO)? Queda registrado a tu nombre y se vuelve a cotizar.`
      : `¿Deshacer el cambio y volver al tipo de carga de la data del DT (${s.tipo_carga_origen || 'DRY'}) en ${s.contenedor}?`;
    if (!window.confirm(txt)) return;
    const r = await fetch('/api/contenedor/carga-imo', { method: 'PUT', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ tipo_servicio: s.tipo_servicio, bl: s.bl, contenedor: s.contenedor, imo }) }).then((y) => y.json());
    if (r.error) return setAviso({ nivel: 'alto', mensaje: r.error });
    await cotizar();
  }

  function calc(x) {
    const base = x.lineas.map((l) => {
      const va = sel[x.contenedor]?.[l.item] ?? l.incluido;
      const q = l.opcional ? Number(cant[x.contenedor]?.[l.item] ?? l.cantidad) : Number(l.cantidad);
      const sinMonto = l.origen === 'MANUAL' && Number(l.tarifa) === 0;   // el ejecutivo indica el monto
      const tarifa = sinMonto ? Number(mto[x.contenedor]?.[l.item] || 0) : Number(l.tarifa);
      return { ...l, sinMonto, tarifa, va: va && q > 0, q, neto: r2(tarifa * q) };
    });
    // Porcentaje del total (ej. gastos administrativos 5%): sobre el neto USD de las demás líneas de su unidad de negocio
    const ls = base.map((l) => {
      let neto = l.neto, pct = null;
      if (l.unidad === 'PORCENTAJE') {
        pct = Number(l.tarifa);
        neto = r2(base.filter((o) => o.va && o.unidad !== 'PORCENTAJE' && (o.moneda || 'USD') === 'USD' && o.unidad_negocio === l.unidad_negocio)
          .reduce((a, o) => a + o.neto, 0) * pct / 100);
      } else if (l.unidad === 'PCT_REFACT') {
        // % de lo refacturado (ej. 8% de costo financiero): solo sobre los sobrecostos del puerto en USD
        pct = Number(l.tarifa);
        neto = r2(base.filter((o) => o.va && o.origen === 'SERV_ADICIONAL' && (o.moneda || 'USD') === 'USD')
          .reduce((a, o) => a + o.neto, 0) * pct / 100);
      }
      const igv = r2(neto * IGV);
      return { ...l, pct, neto, igv, total: r2(neto + igv) };
    });
    // Totales por moneda: los sobrecostos del puerto en soles van en su propia prefactura
    const por = {};
    for (const l of ls.filter((y) => y.va)) {
      const m = l.moneda || 'USD', a = por[m] || { neto: 0, igv: 0, total: 0 };
      por[m] = { neto: r2(a.neto + l.neto), igv: r2(a.igv + l.igv), total: r2(a.total + l.total) };
    }
    const t = por.USD || { neto: 0, igv: 0, total: 0 };
    return { ls, t, por, monedas: Object.keys(por).sort().reverse() };
  }

  function ajustes(x) {
    const a = { incluir: [], excluir: [], cantidades: {}, tarifas: {} };
    for (const l of x.lineas) {
      const v = sel[x.contenedor]?.[l.item];
      if (l.opcional && v !== undefined && v !== l.incluido) (v ? a.incluir : a.excluir).push(l.item);
      const q = cant[x.contenedor]?.[l.item];
      if (l.opcional && q !== undefined && Number(q) !== Number(l.cantidad)) a.cantidades[l.item] = Number(q);
      const m = mto[x.contenedor]?.[l.item];
      if (l.origen === 'MANUAL' && Number(l.tarifa) === 0 && Number(m) > 0) a.tarifas[l.item] = Number(m);
    }
    return a;
  }

  async function emitir(x) {
    setEstado((e) => ({ ...e, [x.contenedor]: { cargando: true } }));
    const r = await fetch('/api/emitir', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ contenedor: x.contenedor, fecha, bl: x.json.servicio.bl, ajustes: ajustes(x), usuario: usuario || null }) })
      .then((y) => y.json());
    setEstado((e) => ({ ...e, [x.contenedor]: r.error ? { ok: false, msg: r.error } : { ok: true, id: r.liquidacion_id, version: r.version } }));
  }
  // Pre-liquidación PDF: la emitida (si existe) o la cotización en pantalla (sin emitir)
  async function descargarPdf(lista) {
    const ids = lista.map((x) => estado[x.contenedor]?.id || x.activa?.id);
    if (ids.every(Boolean)) { window.location.href = `/api/liquidacion/pdf?ids=${[...new Set(ids.map(String))].join(',')}&usuario=${encodeURIComponent(usuario || '')}`; return; }
    const r = await fetch('/api/liquidacion/pdf', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ fecha, simular: simular || null, usuario: usuario || null,
        items: lista.map((x) => ({ contenedor: x.contenedor, bl: x.json.servicio.bl, ajustes: ajustes(x) })) }) });
    if (!r.ok) return setAviso({ nivel: 'alto', mensaje: await r.text() });
    const url = URL.createObjectURL(await r.blob()), a = document.createElement('a');
    a.href = url; a.download = `PreLiquidacion_${lista.length > 1 ? 'BL_' + lista[0].json.servicio.bl : lista[0].contenedor}.pdf`; a.click();
    setTimeout(() => URL.revokeObjectURL(url), 5000);
  }
  // Booking completo en una sola liquidación (conceptos agrupados)
  async function emitirBooking(bl, lista) {
    setAviso(null);
    const aj = Object.fromEntries(lista.map((x) => [x.contenedor, ajustes(x)]));
    const r = await fetch('/api/emitir-bk', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ bl, contenedores: lista.map((x) => x.contenedor), fecha, ajustes: aj, usuario: usuario || null }) }).then((y) => y.json());
    if (r.error) return setAviso({ nivel: 'alto', mensaje: r.error });
    setEstado((e) => ({ ...e, ...Object.fromEntries(lista.map((x) => [x.contenedor, { ok: true, id: r.liquidacion_id, version: r.version, bk: true }])) }));
    setAviso({ nivel: 'ok', mensaje: `Emitida la liquidación del booking ${bl}: LQ-${String(r.liquidacion_id).padStart(6, '0')} (${lista.length} contenedores)` });
  }
  async function emitirTodo() {
    for (const x of res) if (x.ok && !x.simulacion && !x.json.servicio.en_dt && !['FACTURADA', 'EN_REVISION', 'EMITIDA'].includes(x.activa?.estado) && !estado[x.contenedor]?.ok) await emitir(x);
  }

  const grupos = useMemo(() => {
    const g = new Map();
    for (const x of res) {
      const k = x.ok ? x.json.servicio.bl : x.directa ? x.directa.bl : (x.dt?.bk || '');
      if (!g.has(k)) g.set(k, []);
      g.get(k).push(x);
    }
    return [...g.entries()];
  }, [res]);
  const totalLote = res.filter((x) => x.ok).reduce((a, x) => a + calc(x).t.total, 0);
  const totalLotePen = res.filter((x) => x.ok).reduce((a, x) => a + (calc(x).por.PEN?.total || 0), 0);
  const listos = res.filter((x) => x.ok).length;

  const sug = sugerencias.length ? sugerencias[iSug % sugerencias.length] : null;
  function usarEjemplo() {
    setTexto(sug.contenedores.join('\n'));
    if (!expoModo && sug.fecha) setFecha(String(sug.fecha).slice(0, 10));
    setRes([]); setAviso(null);
  }

  return (
    <>
      {sug && (
        <div className="card demo-sug">
          <div className="row" style={{ justifyContent: 'space-between', alignItems: 'center' }}>
            <div>
              <b>Prueba con un ejemplo</b> <span className="muted">(datos ficticios, hasta 3 contenedores por consulta)</span>
              <div style={{ marginTop: 4 }}>BL <b>{sug.bl}</b> · {sug.contenedores.join(', ')}</div>
              <div className="muted">{sug.cliente}{sug.agencia ? ` · agencia ${sug.agencia}` : ''}{!expoModo && sug.fecha ? ` · retiro sugerido ${fmtFecha(sug.fecha)}` : ''}</div>
            </div>
            <div className="row">
              <button className="btn" onClick={() => setISug((i) => i + 1)}>Otro ejemplo</button>
              <button className="btn p" onClick={usarEjemplo}>Usar este ejemplo</button>
            </div>
          </div>
        </div>
      )}
      <div className="card">
        <div className="row" style={{ marginBottom: 10 }}>
          {!expoModo && <label className="f">Fecha de retiro<input type="date" value={fecha} onChange={(e) => setFecha(e.target.value)} /></label>}
          {expoModo && <div className="f muted" style={{ fontSize: 13, maxWidth: 360 }}>Sin fecha: se usan el <b>ingreso al DT</b> y la <b>salida al puerto</b> de la data del DT.
            Si el contenedor sigue en el DT, el almacenaje se proyecta al día de hoy.</div>}
          {tarifarios.length > 0 && <label className="f">Simular con otro tarifario (opcional)
            <select value={simular} onChange={(e) => setSimular(e.target.value)}>
              <option value="">— el del acuerdo del cliente —</option>
              {tarifarios.map((t) => <option key={t.codigo} value={t.codigo}>{t.cliente} · {t.codigo}</option>)}
            </select></label>}
          <label className="f" style={{ marginLeft: 'auto' }}>Tu nombre (queda en la liquidación)
            <input value={usuario} onChange={(e) => setUsuario(e.target.value)} placeholder="Ej. Ana Torres" /></label>
        </div>
        <textarea value={texto} onChange={(e) => setTexto(e.target.value)}
          placeholder={'Pega contenedores o BL (uno por línea, o la tabla del correo tal cual).\nEj.: MSKU1234565   MEDUAB123456'} />
        <div className="row" style={{ marginTop: 10, justifyContent: 'space-between' }}>
          <span className="muted">{nCnt} contenedor(es) y {lista.length - nCnt} BL detectado(s){lista.length ? ': ' + lista.slice(0, 6).join(', ') + (lista.length > 6 ? '…' : '') : ''}</span>
          <div className="row">
            <button className="btn" onClick={limpiar} disabled={cargando || (!texto && !res.length)}
              title="Borra los contenedores y el resultado para cotizar otros (la fecha y tu nombre se mantienen)">Limpiar</button>
            <button className="btn p" onClick={cotizar} disabled={cargando || !lista.length}>{cargando ? 'Cotizando…' : 'Cotizar'}</button>
          </div>
        </div>
        {aviso && <div className={`alert ${aviso.nivel}`}>{aviso.mensaje}</div>}
      </div>

      {res.length > 0 && (
        <div className="card row" style={{ justifyContent: 'space-between', alignItems: 'center' }}>
          <div><b>{listos}</b> de {res.length} contenedores listos{expoModo ? ' · fechas según la data del DT' : ` · retiro ${fmtFecha(fecha)}`}{simular ? ' · SIMULACIÓN' : ''}</div>
          <div className="row" style={{ alignItems: 'center' }}>
            <span className="tot">{montos(totalLote, r2(totalLotePen))}</span><span className="muted">total con IGV</span>
            <button className="btn p" onClick={emitirTodo} disabled={!listos || !!simular}>Emitir todo a facturación</button>
          </div>
        </div>
      )}

      {grupos.map(([bl, items]) => (
        <div className="card bl" key={bl}>
          <div className="blhead">
            <h2 style={{ margin: 0 }}>{bl ? 'BL ' + bl : 'Sin datos en el DT'}</h2>
            {bl && (() => { const ls = items.filter((x) => x.ok && !x.simulacion && !x.activa && !estado[x.contenedor]?.ok && !x.json.servicio.en_dt);
              return ls.length > 1 && <button className="btn p" onClick={() => emitirBooking(bl, ls)}
                title="Una sola liquidación: cada concepto por la cantidad de contenedores y, debajo, los contenedores">
                Emitir el booking en una liquidación ({ls.length} contenedores · {money(r2(ls.reduce((a, x) => a + (calc(x).por.USD?.total || 0), 0)))})</button>; })()}
            {bl && items.filter((x) => x.ok).length > 1 && <button className="btn" onClick={() => descargarPdf(items.filter((x) => x.ok))}>
              Pre-liquidación del BL (PDF, {items.filter((x) => x.ok).length} contenedores)</button>}
            {bl && items[0]?.entrada && items[0].entrada !== bl && !esCnt(items[0].entrada) && <span className="muted">buscado como {items[0].entrada}</span>}
            <span className="muted">{items.length} contenedor(es)</span>
          </div>
          {bl && !items.every((x) => x.directa) && <SolicitadoPor bl={bl} items={items} partes={partes} usuario={usuario} onCambio={cotizar} />}
          {items.map((x) => x.directa ? <Directa key={x.contenedor + x.directa.bl} x={x} /> : x.ok ? <Contenedor key={x.contenedor} x={x} c={calc(x)} sel={sel} setSel={setSel} cant={cant} setCant={setCant} mto={mto} setMto={setMto}
            st={estado[x.contenedor]} onEmitir={() => emitir(x)} onPdf={() => descargarPdf([x])} onImo={(imo) => cambiarImo(x, imo)} /> : (
            <div className="cnt" key={x.contenedor}>
              <b className="mono">{x.contenedor}</b>{' '}
              {x.dt?.tipo_servicio && <span className={`pill ${x.dt.tipo_servicio === 'EXPO' ? 'expo' : 'tag'}`}>{x.dt.tipo_servicio === 'EXPO' ? 'EXPORTACIÓN' : 'IMPORTACIÓN'}</span>}{' '}
              {x.dt?.tamano_cnt && <span className="pill tag">{x.dt.tamano_cnt}' {x.dt.clase_cnt}</span>}{' '}
              {x.dt?.operador_portuario && <span className="pill tag">{x.dt.operador_portuario}</span>}
              {x.dt?.fecha_ingreso_balanza && <div className="meta">
                <span>Cliente <b>{x.dt.cliente}</b></span><span>Agencia <b>{x.dt.agencia_aduana || '—'}</b></span>
                {x.dt.bl_padre && <span>BL padre <b>{x.dt.bl_padre}</b></span>}
                <span>Ingreso al DT <b>{fmtFecha(x.dt.fecha_ingreso_balanza)}</b></span>
                <span>{x.dt.tipo_servicio === 'EXPO' ? 'Salida al puerto' : 'Salida'} <b>{x.dt.fecha_salida_balanza ? fmtFecha(x.dt.fecha_salida_balanza) : 'sigue en el DT'}</b></span></div>}
              <div className="alert alto">{x.sinAcuerdo ? 'Sin tarifa: ' : ''}{x.error}</div>
              {x.sinAcuerdo && <div className="alert info">{x.dt?.operador_portuario === 'CHANCAY'
                ? 'Llegó o sale vía Chancay y ni el cliente ni su agencia tienen tarifa de Chancay cargada (la de Callao no aplica).'
                : 'Está en la data del DT pero ni el cliente ni su agencia tienen tarifario cargado.'} Para ver cómo quedaría, elige un tarifario en "Simular con otro tarifario".</div>}
              {x.isoValido === false && esCnt(x.contenedor) && <div className="alert medio">El número no pasa el dígito de control ISO 6346: revisa si está mal tipeado.</div>}
            </div>
          ))}
        </div>
      ))}
    </>
  );
}

function Contenedor({ x, c, sel, setSel, cant, setCant, mto, setMto, st, onEmitir, onPdf, onImo }) {
  const s = x.json.servicio;
  const expo = s.operacion === 'EXPO';
  const facturada = ['FACTURADA', 'EN_REVISION'].includes(x.activa?.estado);
  const bloqueada = ['FACTURADA', 'EN_REVISION', 'EMITIDA'].includes(x.activa?.estado);   // solo se re-emite si fue OBSERVADA o se anuló
  const elegido = (l) => sel[x.contenedor]?.[l.item] ?? l.incluido;
  const visibles = c.ls.filter((l) => !l.opcional || elegido(l));
  // Carga IMO sin clase en la data del DT: el ejecutivo elige la clase (obligatorio para emitir)
  // Elecciones obligatorias (clase IMO sin dato, rango de peso del bulto): una opción por grupo, requisito para emitir
  const ETQ = { CUADRILLA: 'cuadrilla', MONTACARGA: 'montacargas', MANIPULEO: 'movilización' };
  const etiquetaEleccion = (g) => (g === 'IMO' ? 'Clase IMO según la DAM' : g === 'ESCENARIO' ? 'Escenario de precio del acuerdo' : `Peso del bulto (${ETQ[g.split(':')[1]] || g})`);
  const textoOpcion = (l) => (l.eleccion === 'IMO' ? l.concepto.replace(/^.* - /, '').replace(/ \(grupo .\)$/, '')
    : l.eleccion === 'ESCENARIO' ? l.concepto
    : (l.concepto.match(/\(([^()]*)\)$/)?.[1] ?? l.concepto));
  const elecciones = [...new Set(c.ls.filter((l) => l.eleccion).map((l) => l.eleccion))].map((g) => {
    const ops = c.ls.filter((l) => l.eleccion === g).sort((a, b) => (a.eleccion === 'IMO' ? a.concepto.slice(-2).localeCompare(b.concepto.slice(-2)) : a.item - b.item));
    return { g, ops, elegidas: ops.filter((l) => elegido(l)) };
  });
  const faltaEleccion = elecciones.some((e) => e.elegidas.length !== 1);
  const faltaMonto = visibles.filter((l) => l.sinMonto && !(l.tarifa > 0)).map((l) => l.concepto);
  const elegirEn = (e, item) => setSel((o) => ({ ...o, [x.contenedor]: { ...o[x.contenedor],
    ...Object.fromEntries(e.ops.map((l) => [l.item, l.item === item])) } }));
  const ocultas = c.ls.filter((l) => l.opcional && !elegido(l) && !l.eleccion);
  const poner = (item, v) => setSel((o) => ({ ...o, [x.contenedor]: { ...o[x.contenedor], [item]: v } }));
  return (
    <div className="cnt">
      <div className="blhead">
        <div><b className="mono" style={{ fontSize: 15 }}>{s.contenedor}</b>{' '}
          <span className={`pill ${expo ? 'expo' : 'tag'}`}>{expo ? 'EXPORTACIÓN' : 'IMPORTACIÓN'}</span>{' '}
          <span className="pill tag">{s.tamano}' {s.clase}</span>{' '}
          <span className="pill tag" title={s.tipo_carga_ejecutivo ? `Marcada como IMO por ${s.tipo_carga_cambiado_por || 'el ejecutivo'} (en la data del DT: ${s.tipo_carga_origen || 'DRY'})` : 'Según la data del DT'}>
            {s.tipo_carga}{s.clase_imo ? ' · ' + s.clase_imo : ''}{s.tipo_carga_ejecutivo ? ' (marcada por el ejecutivo)' : ''}</span>{' '}
          {!st?.ok && !x.simulacion && (s.tipo_carga_ejecutivo
            ? <button className="btn" style={{ padding: '2px 8px', fontSize: 12 }} onClick={() => onImo(false)}>Volver a {s.tipo_carga_origen || 'DRY'}</button>
            : s.tipo_carga !== 'IMO' && <button className="btn" style={{ padding: '2px 8px', fontSize: 12 }} title="Si la DAM u hoja de seguridad indica carga peligrosa aunque la data del DT la registre como seca" onClick={() => onImo(true)}>Es carga IMO</button>)}{' '}
          <span className="pill tag">{s.operador_portuario}</span></div>
        <div className="tot">{montos(c.por.USD?.total, c.por.PEN?.total)}</div>
      </div>
      <div className="meta">
        <span>Ingreso al DT <b>{fmtFecha(s.fecha_ingreso)}</b></span>
        {!expo ? <span>Retiro <b>{fmtFecha(s.fecha_retiro)}</b></span>
          : s.en_dt ? <span>Salida al puerto <b>sigue en el DT</b> (proyectado al {fmtFecha(s.fecha_retiro)})</span>
          : <span>Salida al puerto <b>{fmtFecha(s.fecha_retiro)}</b></span>}
        <span>Días <b>{s.dias_en_deposito}</b></span>
        <span>Línea <b>{s.linea_naviera || '—'}</b></span><span>Agencia <b>{s.agencia_aduana || '—'}</b></span>
        {x.json.acuerdo && <span>Acuerdo <b>{x.json.acuerdo.nombre}</b>{x.json.acuerdo.tipo === 'AGENCIA' ? ' (agencia)' : ''}</span>}
        <span>Factura a <b>{x.json.cliente.razon_social}</b>{x.json.cliente.ruc ? ' · RUC ' + x.json.cliente.ruc : ''}</span>
        {x.json.movilizaciones.length > 0 && <span>Movilizaciones <b>{x.json.movilizaciones.map((m) => m.operacion).join(', ')}</b></span>}
      </div>
      {elecciones.length > 0 && <div className={`alert ${faltaEleccion ? 'alto' : 'ok'}`}>
        {elecciones.map((e) => <div key={e.g} style={{ margin: '4px 0' }}><label style={{ fontWeight: 600 }}>{etiquetaEleccion(e.g)}:{' '}
          <select value={e.elegidas.length === 1 ? e.elegidas[0].item : ''} onChange={(ev) => ev.target.value && elegirEn(e, Number(ev.target.value))} style={{ maxWidth: '100%' }}>
            <option value="">— elige —</option>
            {e.ops.map((l) => <option key={l.item} value={l.item}>{textoOpcion(l)} — {money(l.tarifa)}{Number(l.cantidad) > 1 ? ` × ${Number(l.cantidad)}` : ''}</option>)}
          </select></label></div>)}
        {faltaEleccion && <div style={{ fontSize: 12 }}>Elegir es obligatorio para emitir.</div>}</div>}
      {x.json.alertas.map((a, i) => <div key={i} className={`alert ${a.nivel}`}>{a.mensaje}
</div>)}
      {x.activa && <div className={`alert ${facturada ? 'alto' : 'medio'}`}>
        {avisoActiva(x.activa)}
        {' '}<Link href={`/liquidacion/${x.activa.id}`}>Ver</Link></div>}
      <div className="tw"><table>
        <thead><tr><th></th><th>Rubro</th><th>Concepto</th><th className="n">Tarifa</th><th className="n">Cant.</th><th className="n">Neto</th><th className="n">IGV</th><th className="n">Total</th></tr></thead>
        <tbody>{visibles.map((l) => (
          <tr key={l.item}>
            <td>{l.opcional
              ? <button className="quitar" title="Quitar" onClick={() => poner(l.item, false)}>✕</button>
              : <span title="Automático según tarifario" style={{ color: 'var(--brand)' }}>✓</span>}</td>
            <td className="mono">{l.codigo_rubro ?? '—'}</td>
            <td className="c">{l.concepto}{l.origen !== 'TARIFARIO' && <> <span className="pill tag">{l.origen === 'MANUAL' ? 'adicional' : 'puerto'}</span></>}
              {l.nota && (l.origen === 'SERV_ADICIONAL' || l.sinMonto) && <div className="muted" style={{ fontSize: 12 }}>{l.nota}</div>}</td>
            <td className="n">{l.sinMonto ? <input className="qty" type="number" min="0" step="0.01" placeholder="Monto" style={{ width: 90 }}
                title="Monto según el acuerdo (USD sin IGV)" value={mto[x.contenedor]?.[l.item] ?? ''}
                onChange={(e) => setMto((o) => ({ ...o, [x.contenedor]: { ...o[x.contenedor], [l.item]: e.target.value } }))} />
              : l.pct != null ? `${l.pct}%` : money(l.tarifa, l.moneda)}</td>
            <td className="n">{l.origen === 'MANUAL' ? <input className="qty" type="number" min="1" step="1" value={cant[x.contenedor]?.[l.item] ?? l.cantidad}
              onChange={(e) => setCant((o) => ({ ...o, [x.contenedor]: { ...o[x.contenedor], [l.item]: e.target.value } }))} /> : Number(l.cantidad)}</td>
            <td className="n">{money(l.neto, l.moneda)}</td><td className="n">{money(l.igv, l.moneda)}</td><td className="n">{money(l.total, l.moneda)}</td>
          </tr>))}</tbody>
        <tfoot>{(c.monedas.length ? c.monedas : ['USD']).map((m) => { const t = c.por[m] || c.t; return (
          <tr key={m}><td colSpan={5}>{c.monedas.length > 1 ? (m === 'PEN' ? 'Total S/ · prefactura en soles' : 'Total USD · prefactura en dólares') : 'Total'}</td>
            <td className="n">{money(t.neto, m)}</td><td className="n">{money(t.igv, m)}</td><td className="n">{money(t.total, m)}</td></tr>); })}</tfoot>
      </table></div>
      {ocultas.length > 0 && <div className="agregar">
        <select value="" onChange={(e) => e.target.value && poner(Number(e.target.value), true)}>
          <option value="">+ Agregar adicional…</option>
          {ocultas.map((l) => <option key={l.item} value={l.item}>{l.concepto} — {l.sinMonto ? 'monto a indicar' : l.unidad === 'PCT_REFACT' ? `${Number(l.tarifa)}% de lo refacturado` : l.unidad === 'PORCENTAJE' ? `${Number(l.tarifa)}% del total` : usd(l.tarifa)}{l.unidad === 'HORA' ? ' / hora' : l.unidad === 'NOCHE' ? ' / noche' : ''}</option>)}
        </select>
      </div>}
      <div className="row" style={{ justifyContent: 'flex-end', marginTop: 8 }}>
        {st?.ok && <span className="alert ok" style={{ margin: 0 }}>{st.bk ? 'En la liquidación del booking' : 'Emitida'} <Link href={`/liquidacion/${st.id}`}>LQ-{String(st.id).padStart(6, '0')}</Link> (v{st.version})</span>}
        <button className="btn" onClick={onPdf} title={st?.ok || x.activa ? 'Liquidación emitida' : 'Cotización en pantalla, sin emitir'}>
          {st?.ok || x.activa ? 'Descargar liquidación (PDF)' : 'Descargar pre-liquidación (PDF)'}</button>
        {st?.ok === false && <span className="alert alto" style={{ margin: 0 }}>{st.msg}</span>}
        {x.simulacion && <span className="alert alto" style={{ margin: 0 }}>Simulación: no se puede emitir</span>}
        {s.en_dt && !st?.ok && <span className="alert medio" style={{ margin: 0 }}>Exportación: se emite cuando la data del DT registre la salida al puerto</span>}
        {faltaEleccion && !st?.ok && <span className="alert alto" style={{ margin: 0 }}>Falta elegir {elecciones.filter((e) => e.elegidas.length !== 1).map((e) => etiquetaEleccion(e.g).toLowerCase()).join(' y ')} para poder emitir</span>}
        {faltaMonto.length > 0 && !st?.ok && <span className="alert alto" style={{ margin: 0 }}>Indica el monto de {faltaMonto.join(', ').toLowerCase()} para poder emitir</span>}
        <button className="btn p" onClick={onEmitir} disabled={bloqueada || st?.cargando || st?.ok || faltaEleccion || faltaMonto.length > 0 || s.en_dt || x.simulacion}>
          {st?.cargando ? 'Emitiendo…' : st?.ok || x.activa?.estado === 'EMITIDA' ? 'Emitida' : x.activa?.estado === 'OBSERVADA' ? 'Emitir corrección' : 'Emitir a facturación'}</button>
      </div>
    </div>
  );
}

// "Solicitado por": cuando el servicio lo pidió otro cliente/agencia que no figura en la data del DT (servicio tercerizado).
// Se aplica su tarifa y se le factura. Se guarda por BL y queda quién lo indicó.
function SolicitadoPor({ bl, items, partes, usuario, onCambio }) {
  const ok = items.find((x) => x.ok);
  const actual = ok?.json.acuerdo?.tipo === 'SOLICITANTE' ? ok.json.acuerdo : null;
  const sinAcuerdo = items.some((x) => x.sinAcuerdo);
  const [abierto, setAbierto] = useState(false);
  const [parte, setParte] = useState('');
  const [motivo, setMotivo] = useState('');
  const [msg, setMsg] = useState(null);
  async function guardar(parteId) {
    setMsg(null);
    const r = await fetch('/api/solicitante', { method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ bl, parte_id: parteId, motivo: motivo || null, usuario: usuario || null }) }).then((y) => y.json());
    if (r.error) return setMsg(r.error);
    setAbierto(false); onCambio();
  }
  if (actual) return (
    <div className="alert info" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
      <span>Solicitado por <b>{actual.nombre}</b>: se cotiza con su tarifa y se le factura.</span>
      <button className="btn" onClick={() => guardar(null)}>Quitar</button>
    </div>);
  if (!partes.length) return null;
  return (
    <div style={{ margin: '6px 0' }}>
      {!abierto ? <button className="btn" onClick={() => setAbierto(true)}>
          {sinAcuerdo ? '¿Lo solicitó otro cliente o agencia? Indicar "Solicitado por"' : 'Solicitado por otro cliente/agencia…'}</button>
        : <div className="row" style={{ alignItems: 'flex-end', gap: 8 }}>
          <label className="f">Solicitado por
            <select value={parte} onChange={(e) => setParte(e.target.value)}>
              <option value="">— elige —</option>
              {partes.map((p) => <option key={p.id} value={p.id}>{p.nombre}</option>)}
            </select></label>
          <label className="f" style={{ flex: 1 }}>Motivo (queda registrado)
            <input value={motivo} onChange={(e) => setMotivo(e.target.value)} placeholder="Ej. el cliente lo pidió; en la data figura otra empresa" /></label>
          <button className="btn p" disabled={!parte} onClick={() => guardar(Number(parte))}>Aplicar a todo el BL</button>
          <button className="btn" onClick={() => setAbierto(false)}>Cancelar</button>
        </div>}
      {msg && <div className="alert alto">{msg}</div>}
    </div>);
}

// Operación DIRECTA (descarga directa / embarque directo): no ingresó al DT, no hay almacenaje.
// Por ahora solo se identifica y se muestran los cobros del puerto; falta la tarifa del servicio directo.
function Directa({ x }) {
  const d = x.directa;
  const cargos = d.cargos || [];
  const tot = {};
  for (const c of cargos.filter((y) => y.tratamiento === 'SE TRASLADA')) tot[c.moneda] = r2((tot[c.moneda] || 0) + Number(c.monto));
  const COLOR = { 'SE TRASLADA': 'tag', 'ASUME DEPOSITO': 'REEMPLAZADA', 'STAND BY': 'EMITIDA', 'CUBIERTO POR TARIFA': 'REEMPLAZADA', 'POR DEFINIR': 'OBSERVADA' };
  return (
    <div className="cnt">
      <div className="blhead">
        <div><b className="mono" style={{ fontSize: 15 }}>{d.contenedor}</b>{' '}
          <span className="pill expo">{d.tipo_servicio === 'EXPO' ? 'EXPO DIRECTA' : 'IMPO DIRECTA'} · no ingresó al DT</span>{' '}
          <span className="pill tag">{d.fuente === 'DATA_DT' ? 'según la data del DT' : 'solo en facturas del puerto'}</span></div>
        <div className="tot">{Object.keys(tot).length ? montos(tot.USD || 0, tot.PEN || 0) : '—'}</div>
      </div>
      <div className="meta">
        <span>Cliente <b>{d.cliente || '—'}</b></span>
        <span>{d.tipo_servicio === 'EXPO' ? 'Embarque' : 'Descarga'} <b>{fmtFecha(d.fecha_desde)}{d.fecha_hasta && d.fecha_hasta !== d.fecha_desde ? ' – ' + fmtFecha(d.fecha_hasta) : ''}</b></span>
      </div>
      <div className="alert info">Operación directa: el DT no almacena. Se cobran los servicios del puerto (y el transporte si lo presta el depósito).
        Por ahora solo se identifica: falta definir la tarifa del servicio directo (cita, transporte) para liquidarla.</div>
      {cargos.length > 0 ? <div className="tw"><table>
        <thead><tr><th>Fecha</th><th>Concepto del puerto</th><th>Factura</th><th className="n">Monto</th><th>¿Se traslada?</th></tr></thead>
        <tbody>{cargos.map((c, i) => <tr key={i}><td>{fmtFecha(c.fecha)}</td>
          <td className="c">{c.concepto} - {c.proveedor}{c.descripcion && <div className="muted" style={{ fontSize: 12 }}>{c.descripcion}</div>}</td>
          <td className="mono">{c.factura || '—'}</td><td className="n">{money(c.monto, c.moneda)}</td>
          <td><span className={`pill ${COLOR[c.tratamiento] || 'tag'}`}>{c.tratamiento}</span></td></tr>)}</tbody>
      </table></div> : <div className="muted" style={{ fontSize: 13 }}>Sin cobros del puerto registrados en Servicios adicionales.</div>}
    </div>);
}
