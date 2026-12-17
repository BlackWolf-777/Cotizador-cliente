// Lectura y validación de la Ficha de acuerdo comercial (Excel).
// Se usa en el navegador (vista previa) y en el servidor (antes de cargar).
import CAT from './ficha_catalogo.json';

const sinTildes = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '');
const norm = (s) => sinTildes(s).toUpperCase().replace(/\s+/g, ' ').trim();
const vacio = (v) => v === undefined || v === null || String(v).trim() === '';

// Acepta el código o la etiqueta de la lista (lo que muestra el desplegable)
function codigoDe(lista, v) {
  if (vacio(v)) return null;
  const n = norm(v);
  for (const x of CAT[lista]) {
    if (typeof x === 'string') { if (norm(x) === n) return x; continue; }
    if (norm(x.codigo) === n || norm(x.etiqueta) === n) return x.codigo;
  }
  return undefined; // no reconocido
}

function numero(v) {
  if (vacio(v)) return null;
  if (typeof v === 'number') return v;
  const s = String(v).replace(/US\$|\$|USD/gi, '').replace(/\s/g, '');
  const t = /,\d{1,2}$/.test(s) && !/\.\d/.test(s) ? s.replace(/\./g, '').replace(',', '.') : s.replace(/,/g, '');
  const n = Number(t);
  return Number.isFinite(n) ? n : NaN;
}

function fechaISO(v) {
  if (vacio(v)) return null;
  if (v instanceof Date && !isNaN(v)) {
    const d = new Date(v.getTime() - v.getTimezoneOffset() * 60000);
    return d.toISOString().slice(0, 10);
  }
  if (typeof v === 'number') { // número de serie de Excel
    const d = new Date(Date.UTC(1899, 11, 30) + Math.round(v) * 86400000);
    return d.toISOString().slice(0, 10);
  }
  const s = String(v).trim();
  let m = s.match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$/);
  if (m) return `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`;
  m = s.match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (m) return `${m[1]}-${m[2]}-${m[3]}`;
  return undefined;
}

const OPCIONALES = ['linea', 'rango_tipo', 'rango_desde', 'rango_hasta', 'escenario'];
const hoja = (wb, clave) => wb.SheetNames.find((n) => norm(n).includes(clave));

// wb: libro leído con SheetJS (XLSX.read(..., { cellDates: true }))
export function leerFicha(XLSX, wb) {
  const errores = [], avisos = [];
  const err = (donde, msg) => errores.push({ donde, msg });
  const av = (donde, msg) => avisos.push({ donde, msg });

  const hA = hoja(wb, 'ACUERDO'), hC = hoja(wb, 'CONCEPTOS'), hP = hoja(wb, 'PERIODOS');
  if (!hA || !hC) {
    err('Archivo', 'No es una Ficha de acuerdo comercial: faltan las hojas "1. Acuerdo" y "2. Conceptos". Descarga la plantilla.');
    return { ficha: null, errores, avisos };
  }

  // 1. Acuerdo: se busca cada dato por su etiqueta en la columna A
  const filasA = XLSX.utils.sheet_to_json(wb.Sheets[hA], { header: 1, raw: true, defval: null });
  const porEtiqueta = new Map(filasA.filter((r) => r[0]).map((r) => [norm(String(r[0]).replace(/\*\s*$/, '')), r[1]]));
  const acuerdo = {};
  for (const c of CAT.campos_acuerdo) {
    const v = porEtiqueta.get(norm(c.etiqueta));
    const donde = `Acuerdo · ${c.etiqueta}`;
    if (vacio(v)) { if (c.obligatorio) err(donde, 'Es obligatorio.'); acuerdo[c.clave] = null; continue; }
    if (c.lista) {
      const cod = codigoDe(c.lista, v);
      if (cod === undefined) err(donde, `"${v}" no es una opción válida.`);
      acuerdo[c.clave] = cod ?? null;
    } else if (c.tipo === 'fecha') {
      const f = fechaISO(v);
      if (f === undefined) err(donde, `"${v}" no es una fecha (usa dd/mm/aaaa).`);
      acuerdo[c.clave] = f ?? null;
    } else if (c.tipo === 'entero' || c.tipo === 'numero') {
      const n = numero(v);
      if (Number.isNaN(n) || (c.tipo === 'entero' && !Number.isInteger(n)) || n < 0) err(donde, `"${v}" no es un número válido.`);
      acuerdo[c.clave] = Number.isNaN(n) ? null : n;
    } else acuerdo[c.clave] = String(v).trim();
  }
  if (acuerdo.ruc) {
    const r = String(acuerdo.ruc).replace(/\D/g, '');
    if (!/^(10|15|17|20)\d{9}$/.test(r)) err('Acuerdo · RUC', `"${acuerdo.ruc}" no parece un RUC (11 dígitos).`);
    acuerdo.ruc = r;
  } else av('Acuerdo · RUC', 'Sin RUC: se podrá cotizar, pero la liquidación saldrá con alerta hasta completarlo.');
  acuerdo.alias = vacio(acuerdo.alias) ? [] : String(acuerdo.alias).split(/[;\n]/).map((s) => s.trim()).filter(Boolean);
  acuerdo.mercaderia = vacio(acuerdo.mercaderia) ? null : String(acuerdo.mercaderia).split(/[;,\n]/).map((s) => s.trim().toUpperCase()).filter(Boolean);
  acuerdo.terminal = acuerdo.terminal || 'CALLAO';
  if (acuerdo.vigente_desde && acuerdo.vigente_hasta && acuerdo.vigente_hasta < acuerdo.vigente_desde)
    err('Acuerdo · Vigente hasta', 'Es anterior a "Vigente desde".');
  const op = acuerdo.operacion;
  if (op === 'EXPO_FCL') av('Acuerdo · Operación', 'El cotizador todavía no liquida exportación: el tarifario quedará cargado para cuando esté listo.');
  if (op === 'CARGA_SUELTA' && acuerdo.umbral_kg == null) { acuerdo.umbral_kg = 1000; av('Acuerdo · Umbral', 'Sin umbral de peso: se usa 1000 kg.'); }
  if (op !== 'CARGA_SUELTA' && acuerdo.umbral_kg != null) av('Acuerdo · Umbral', 'El umbral de peso solo se usa en carga suelta; se ignora.');

  // 2. Conceptos
  const conceptos = [];
  const filasC = XLSX.utils.sheet_to_json(wb.Sheets[hC], { header: 1, raw: true, defval: null });
  const cab = filasC[0] || [];
  const idx = {};
  for (const col of CAT.columnas_conceptos) {
    const i = cab.findIndex((h) => norm(h) === norm(col.etiqueta));
    // Las columnas de naviera y rango son nuevas: las fichas anteriores no las tienen y siguen siendo válidas
    if (i < 0 && !OPCIONALES.includes(col.clave)) err('Conceptos', `Falta la columna "${col.etiqueta}". No cambies los encabezados de la plantilla.`);
    idx[col.clave] = i;
  }
  const vistos = new Map();
  filasC.slice(1).forEach((r, k) => {
    const fila = k + 2;
    const g = (c) => (idx[c] >= 0 ? r[idx[c]] : null);
    if (CAT.columnas_conceptos.every((c) => vacio(g(c.clave)))) return;
    const donde = `Conceptos · fila ${fila}`;
    const x = { fila };
    x.concepto = vacio(g('concepto')) ? null : String(g('concepto')).trim();
    if (!x.concepto) err(donde, 'Falta el concepto.');
    const rub = numero(g('rubro'));
    if (Number.isNaN(rub) || (rub != null && !Number.isInteger(rub))) err(donde, `Rubro "${g('rubro')}" no válido.`);
    x.rubro = Number.isNaN(rub) ? null : rub;
    x.disparador = codigoDe('disparador', g('disparador'));
    if (!x.disparador) err(donde, vacio(g('disparador')) ? 'Indica cuándo se cobra.' : `"${g('disparador')}" no es una opción de "¿Cuándo se cobra?".`);
    else {
      const d = CAT.disparador.find((y) => y.codigo === x.disparador);
      if (op && !d.ops.includes(op)) err(donde, `"${d.etiqueta}" no aplica a ${op === 'CARGA_SUELTA' ? 'carga suelta' : 'contenedores'}.`);
    }
    x.monto = numero(g('monto'));
    if (x.monto == null || Number.isNaN(x.monto) || x.monto < 0) err(donde, 'Monto vacío o no válido.');
    else if (x.monto === 0 && x.disparador !== 'MANUAL') av(donde, 'Monto en 0: el concepto saldrá sin costo.');
    x.unidad = codigoDe('unidad', g('unidad')) ?? 'CONTENEDOR';
    if (codigoDe('unidad', g('unidad')) === undefined) err(donde, `Unidad "${g('unidad')}" no válida.`);
    if (x.disparador === 'PORCENTAJE' || x.unidad === 'PORCENTAJE') {
      if (x.disparador !== 'PORCENTAJE') err(donde, 'La unidad "% del total" solo se usa con "Porcentaje del total".');
      x.unidad = 'PORCENTAJE';
      if (x.monto > 100) err(donde, 'En un porcentaje el monto es el % (ej. 5 para 5%).');
    }
    if (x.unidad === 'PCT_REFACT') {
      if (!['MANUAL', 'RECUPERO_ADMIN'].includes(x.disparador))
        err(donde, 'La unidad "% de lo refacturado" se usa con "Opcional: lo agrega el ejecutivo" o "Si se refactura un sobrecosto del puerto".');
      if (x.monto > 100) err(donde, 'En un porcentaje el monto es el % (ej. 8 para 8%).');
    }
    for (const [c, def] of [['puerto', 'TODOS'], ['tipo_carga', 'TODOS'], ['tamano', 'TODOS'], ['clase_cnt', 'TODOS'], ['unidad_negocio', 'DT']]) {
      const v = codigoDe(c, g(c));
      if (v === undefined) err(donde, `${CAT.columnas_conceptos.find((y) => y.clave === c).etiqueta}: "${g(c)}" no válido.`);
      x[c] = v ?? def;
    }
    x.grupo_imo = codigoDe('grupo_imo', g('grupo_imo'));
    if (x.grupo_imo === undefined) { err(donde, `Grupo IMO "${g('grupo_imo')}" no válido (A, B o C).`); x.grupo_imo = null; }
    if (x.grupo_imo && x.disparador !== 'IMO') err(donde, 'El grupo IMO solo se usa con "Carga peligrosa IMO".');
    x.removible = codigoDe('si_no', g('removible')) === 'SI';
    // Naviera: TODAS si el precio no depende de la línea
    const lin = codigoDe('linea', g('linea'));
    if (lin === undefined) err(donde, `Línea naviera "${g('linea')}" no está en la lista.`);
    x.linea = lin || 'TODAS';
    // Rango: por días (automático) o por peso del bulto (lo elige el ejecutivo)
    x.rango_tipo = codigoDe('rango_tipo', g('rango_tipo'));
    if (x.rango_tipo === undefined) { err(donde, `"Rango por" no válido: "${g('rango_tipo')}".`); x.rango_tipo = null; }
    x.rango_desde = numero(g('rango_desde')); x.rango_hasta = numero(g('rango_hasta'));
    if (x.rango_tipo) {
      if (x.rango_desde == null || Number.isNaN(x.rango_desde)) err(donde, 'Con rango, indica "Rango desde".');
      if (Number.isNaN(x.rango_hasta) || (x.rango_hasta != null && x.rango_hasta < x.rango_desde)) err(donde, '"Rango hasta" no válido (vacío = sin tope).');
      if (x.rango_tipo === 'DIAS' && !(['CONEXION', 'ALMACENAJE'].includes(x.disparador) && x.unidad === 'DIA'))
        err(donde, 'El rango por días se usa con "Reefer conectado" o "Por día pasados los días libres", unidad Día.');
      if (x.rango_tipo === 'PESO_BULTO_KG' && !['CUADRILLA', 'MONTACARGA', 'MANIPULEO'].includes(x.disparador))
        err(donde, 'El rango por peso del bulto se usa con cuadrilla, montacargas o movilización.');
    } else {
      if (!vacio(g('rango_desde')) || !vacio(g('rango_hasta'))) err(donde, 'Indica "Rango por" (Días o Peso del bulto).');
      x.rango_desde = null; x.rango_hasta = null;
    }
    x.pendiente = vacio(g('pendiente')) ? null : String(g('pendiente')).trim();
    // Escenario de precio (043): lo elige el ejecutivo al cotizar
    x.escenario = vacio(g('escenario')) ? null : String(g('escenario')).trim().slice(0, 80);
    if (x.escenario && ['MANUAL', 'RECUPERO_ADMIN', 'PORCENTAJE'].includes(x.disparador))
      err(donde, 'El escenario de precio se usa con conceptos que se cobran solos (no con opcionales ni porcentajes).');
    if (x.escenario && x.rango_tipo === 'PESO_BULTO_KG') err(donde, 'Un concepto no puede tener escenario y rango por peso a la vez.');
    if (x.disparador === 'ALMACENAJE' && x.unidad !== 'DIA') err(donde, 'El almacenaje se cobra por Día.');
    if (['CS_MONTACARGA', 'CS_CUADRILLA'].includes(x.disparador) && x.unidad !== 'HORA') av(donde, 'Montacargas y cuadrilla de carga suelta suelen ir por Hora.');
    if (x.disparador === 'CS_TRANSPORTE' && x.unidad !== 'VUELTA') av(donde, 'El transporte de carga suelta suele ir por Vuelta.');
    if (x.rubro == null && x.concepto) av(donde, 'Sin rubro: facturación lo va a necesitar.');
    const clave = [x.concepto, x.disparador, x.puerto, x.tipo_carga, x.tamano, x.clase_cnt, x.grupo_imo, x.linea, x.rango_tipo, x.rango_desde, x.escenario].map(norm).join('|');
    if (vistos.has(clave)) err(donde, `Repite la fila ${vistos.get(clave)} (mismo concepto y mismas condiciones).`);
    else vistos.set(clave, fila);
    conceptos.push(x);
  });

  // 3. Periodos (carga suelta)
  const periodos = [];
  if (hP) {
    const filasP = XLSX.utils.sheet_to_json(wb.Sheets[hP], { header: 1, raw: true, defval: null });
    filasP.slice(1).forEach((r, k) => {
      if (r.every(vacio)) return;
      const fila = k + 2, donde = `Periodos CS · fila ${fila}`;
      const [periodo, desde, hasta, rubro, menor, mayor] = r.slice(0, 6).map(numero);
      const p = { fila, periodo, dia_desde: desde, dia_hasta: hasta, rubro: rubro ?? 801, tarifa_menor: menor, tarifa_mayor: mayor };
      for (const [k2, v] of Object.entries(p)) if (k2 !== 'dia_hasta' && k2 !== 'fila' && (v == null || Number.isNaN(v))) err(donde, `Falta o no es válido: ${k2.replace('_', ' ')}.`);
      periodos.push(p);
    });
  }
  if (op === 'CARGA_SUELTA') {
    periodos.sort((a, b) => a.periodo - b.periodo);
    periodos.forEach((p, i) => {
      const donde = `Periodos CS · fila ${p.fila}`;
      if (p.periodo !== i + 1) err(donde, 'Los periodos deben ser 1, 2, 3…');
      if (i === 0 && p.dia_desde !== 1) err(donde, 'El primer periodo empieza el día 1.');
      if (i > 0 && periodos[i - 1].dia_hasta != null && p.dia_desde !== periodos[i - 1].dia_hasta + 1) err(donde, `Debe empezar el día ${periodos[i - 1].dia_hasta + 1}.`);
      if (i < periodos.length - 1 && p.dia_hasta == null) err(donde, 'Solo el último periodo puede quedar abierto hasta fin de mes.');
    });
    if (!periodos.length && !conceptos.length) err('Periodos CS', 'Una ficha de carga suelta necesita periodos de almacenaje o conceptos.');
    if (!periodos.length) av('Periodos CS', 'Sin periodos: no habrá liquidación mensual de almacenaje.');
  } else if (periodos.length) av('Periodos CS', 'Hay periodos, pero la operación no es carga suelta: se ignoran.');

  if (op && op !== 'CARGA_SUELTA') {
    if (!conceptos.length) err('Conceptos', 'No hay conceptos.');
    if (!conceptos.some((c) => c.disparador === 'SIEMPRE')) av('Conceptos', 'Ningún concepto se cobra "Siempre": ¿falta la descarga o el servicio de terminal?');
    if (!conceptos.some((c) => c.disparador === 'ALMACENAJE')) av('Conceptos', `Sin almacenaje: pasados los ${acuerdo.dias_libres ?? '?'} días libres no se cobrará nada.`);
  }

  return {
    ficha: { acuerdo, conceptos, periodos: op === 'CARGA_SUELTA' ? periodos : [] },
    errores, avisos,
  };
}

export const etiquetaDisparador = (c) => CAT.disparador.find((x) => x.codigo === c)?.etiqueta ?? c;
export const etiquetaOperacion = (c) => CAT.operacion.find((x) => x.codigo === c)?.etiqueta ?? c;
export { CAT };
