// Propuesta / acuerdo comercial en PDF, con el formato de la cotización comercial (COT - Nº ...).
// Se arma con los datos del tarifario: la misma fuente que usa el cotizador, así el PDF y el cobro nunca difieren.
import { PDFDocument, StandardFonts, rgb } from 'pdf-lib';
import { LOGO_PNG, LOGO_PROP } from './logo';

const VERDE = rgb(0.0, 0.55, 0.25), FONDO = rgb(0.93, 0.96, 0.94), LINEA = rgb(0.8, 0.8, 0.8), NEGRO = rgb(0, 0, 0), TENUE = rgb(0.35, 0.35, 0.35);
const MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
const OPERACION = { IMPO_FCL: 'Importación FCL (contenedores)', EXPO_FCL: 'Exportación FCL (contenedores)', CARGA_SUELTA: 'Carga suelta' };
const PUERTO = { APM: 'Vía APM Terminals Callao', DPW: 'Vía DPW Callao', CHANCAY: 'Vía Chancay' };
const UNIDAD = { DIA: 'por día', HORA: 'por hora o fracción', NOCHE: 'por noche', EVENTO: 'por evento', BL: 'por BL', VUELTA: 'por vuelta', PCT_REFACT: 'sobre los sobrecostos del puerto refacturados' };
const ROMANO = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII'];
const iso = (d) => (d instanceof Date ? d.toISOString() : String(d ?? '')).slice(0, 10);
const ddmm = (d) => { const s = iso(d); return s ? `${s.slice(8, 10)}/${s.slice(5, 7)}/${s.slice(0, 4)}` : ''; };
const usd = (n) => '$ ' + Number(n || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
// WinAnsi (fuentes estándar) no tiene algunos caracteres: se reemplazan
const limpio = (s) => String(s ?? '').replace(/[–—]/g, '-').replace(/[“”]/g, '"').replace(/[‘’]/g, "'").replace(/[^\x20-\x7E\xA0-\xFF•]/g, '');

// Grupos de conceptos en el orden de la cotización comercial
const GRUPOS = [
  { id: 'BASE', titulo: (op) => (op === 'EXPO_FCL' ? 'SERVICIOS AL EMBARQUE' : 'SERVICIOS A LA DESCARGA'), disp: ['SIEMPRE', 'DPW'] },
  { id: 'ADIC', titulo: () => 'ADICIONALES', disp: ['CUADRILLA', 'MONTACARGA', 'MANIPULEO', 'SINI', 'CONEXION', 'IQBF', 'MANUAL', 'RECUPERO_ADMIN', 'PORCENTAJE'] },
  { id: 'IMO', titulo: () => 'CARGA PELIGROSA (IMO)', disp: ['IMO'] },
  { id: 'ALM', titulo: () => 'ALMACENAMIENTO', disp: ['ALMACENAJE'] },
  { id: 'CS', titulo: () => 'SERVICIOS DE CARGA SUELTA', disp: ['CS_INGRESO', 'CS_TRANSPORTE', 'CS_MONTACARGA', 'CS_CUADRILLA'] },
];

// Detalle que distingue una fila de otra con el mismo concepto
function detalle(r, diasLibres) {
  const d = [];
  if (PUERTO[r.puerto]) d.push(PUERTO[r.puerto]);
  if (r.tipo_carga && r.tipo_carga !== 'TODOS') d.push({ RH: 'Carga refrigerada', IMO: 'Carga IMO', DRY: 'Carga seca' }[r.tipo_carga] || r.tipo_carga);
  if (r.clase_cnt === 'TK') d.push('Isotanque');
  else if (r.clase_cnt === 'NO_TK') d.push('Contenedor (no isotanque)');
  if (r.grupo_imo) d.push(`Grupo ${r.grupo_imo}`);
  if (r.linea && r.linea !== 'TODAS') d.push(`Naviera ${r.linea}`);
  if (r.escenario) d.push(r.escenario);
  if (r.rango_tipo === 'DIAS') d.push(r.rango_hasta != null ? `Del día ${r.rango_desde} al ${r.rango_hasta}` : `Desde el día ${r.rango_desde}`);
  else if (r.rango_tipo === 'PESO_BULTO_KG') d.push(r.rango_hasta != null ? `Bultos de ${r.rango_desde} a ${r.rango_hasta} kg` : `Bultos desde ${r.rango_desde} kg`);
  else if (r.disparador === 'ALMACENAJE') d.push(`Desde el día ${Number(diasLibres || 0) + 1}`);
  if (UNIDAD[r.unidad]) d.push(UNIDAD[r.unidad]);
  if (r.unidad_negocio === 'INLAND') d.push('Transporte');
  return d.join(' · ');
}

// Une las filas de 20' y 40' del mismo concepto en una sola línea con dos columnas
function filas(reglas, diasLibres) {
  const out = new Map();
  for (const r of reglas) {
    const k = [r.concepto, r.disparador, r.puerto, r.tipo_carga, r.clase_cnt, r.grupo_imo, r.linea, r.rango_tipo, r.rango_desde, r.rango_hasta, r.unidad, r.unidad_negocio, r.escenario].join('|');
    const f = out.get(k) || { concepto: r.concepto, detalle: detalle(r, diasLibres), m20: null, m40: null, pct: ['PORCENTAJE', 'PCT_REFACT'].includes(r.unidad) };
    if (r.tamano === '20' || r.tamano === 'TODOS') f.m20 = Number(r.monto);
    if (r.tamano === '40' || r.tamano === 'TODOS') f.m40 = Number(r.monto);
    out.set(k, f);
  }
  return [...out.values()];
}

export async function pdfPropuesta({ t, reglas, periodos, textos, usuario }) {
  const doc = await PDFDocument.create();
  const F = await doc.embedFont(StandardFonts.Helvetica), B = await doc.embedFont(StandardFonts.HelveticaBold), I = await doc.embedFont(StandardFonts.HelveticaOblique);
  const logo = await doc.embedPng(Buffer.from(LOGO_PNG, 'base64'));
  const W = 595.28, H = 841.89, M = 48, ANCHO = W - 2 * M, PIE = 60;
  // N.º de cotización: el que registró Comercial; si el campo guarda el nombre del archivo de origen (fichas cargadas desde PDF), el código del tarifario
  const docRef = String(t.documento || '').trim();
  const numero = docRef && docRef.length <= 40 && !/\.(pdf|xlsx?|docx?)\b/i.test(docRef) ? docRef : t.codigo;
  const cs = t.operacion === 'CARGA_SUELTA';
  let page, y;
  const paginas = [];

  const t_ = (txt, x, yy, { f = F, s = 9, c = NEGRO, align = 'left' } = {}) => {
    const tx = limpio(txt), tw = f.widthOfTextAtSize(tx, s);
    page.drawText(tx, { x: align === 'right' ? x - tw : align === 'center' ? x - tw / 2 : x, y: yy, size: s, font: f, color: c });
  };
  const envolver = (txt, f, s, w) => {
    const out = []; let cur = '';
    for (const p of limpio(txt).split(/\s+/)) { const n = cur ? cur + ' ' + p : p; if (f.widthOfTextAtSize(n, s) > w && cur) { out.push(cur); cur = p; } else cur = n; }
    if (cur) out.push(cur); return out;
  };
  function nuevaPagina() {
    page = doc.addPage([W, H]); paginas.push(page); y = H - 40;
    const lh = 30; page.drawImage(logo, { x: M, y: y - lh, width: lh * LOGO_PROP, height: lh });
    t_('Depósito Temporal Callao', W - M, y - 10, { f: B, s: 9, align: 'right', c: VERDE });
    t_(`COT - Nº ${numero}`, W - M, y - 22, { s: 8, align: 'right', c: TENUE });
    y -= lh + 22;
  }
  const espacio = (h) => { if (y - h < PIE) nuevaPagina(); };
  const parrafo = (txt, { f = F, s = 9.5, sangria = 0, c = NEGRO, gap = 4 } = {}) => {
    for (const l of envolver(txt, f, s, ANCHO - sangria)) { espacio(s + 3); t_(l, M + sangria, y, { f, s, c }); y -= s + 3; }
    y -= gap;
  };
  const vineta = (txt) => {
    const ls = envolver(txt, F, 9, ANCHO - 16);
    espacio(ls.length * 12);
    ls.forEach((l, i) => { if (i === 0) t_('•', M + 4, y, { s: 9, c: VERDE }); t_(l, M + 16, y, { s: 9 }); y -= 12; });
    y -= 2;
  };
  let seccion = 0;
  const titulo = (txt) => {
    espacio(40); y -= 6;
    page.drawRectangle({ x: M, y: y - 5, width: ANCHO, height: 18, color: VERDE });
    t_(`${ROMANO[seccion++]}. ${txt}`, M + 8, y, { f: B, s: 10, c: rgb(1, 1, 1) });
    y -= 24;
  };
  // Tabla con columnas de 20' y 40' (o una sola columna en carga suelta)
  const C20 = W - M - 90, C40 = W - M;
  function tabla(subtitulo, rows, unaColumna) {
    if (!rows.length) return;
    espacio(44);
    page.drawRectangle({ x: M, y: y - 5, width: ANCHO, height: 17, color: FONDO });
    t_(subtitulo, M + 6, y, { f: B, s: 9 });
    if (unaColumna) t_('TARIFA', C40 - 4, y, { f: B, s: 8.5, align: 'right' });
    else { t_("CNT 20'", C20 - 4, y, { f: B, s: 8.5, align: 'right' }); t_("CNT 40'", C40 - 4, y, { f: B, s: 8.5, align: 'right' }); }
    y -= 18;
    for (const r of rows) {
      const anchoTxt = C20 - 70 - M;
      const lc = envolver(r.concepto, F, 9, anchoTxt), ld = r.detalle ? envolver(r.detalle, I, 7.5, anchoTxt) : [];
      const h = lc.length * 11 + ld.length * 9 + 5;
      espacio(h);
      const y0 = y;
      lc.forEach((l) => { t_(l, M + 6, y, { s: 9 }); y -= 11; });
      ld.forEach((l) => { t_(l, M + 6, y + 1, { f: I, s: 7.5, c: TENUE }); y -= 9; });
      const val = (m) => (m == null ? '-' : r.pct ? `${Number(m)} %` : usd(m));
      if (unaColumna) t_(val(r.m40 ?? r.m20), C40 - 4, y0, { s: 9, align: 'right' });
      else { t_(val(r.m20), C20 - 4, y0, { s: 9, align: 'right' }); t_(val(r.m40), C40 - 4, y0, { s: 9, align: 'right' }); }
      page.drawLine({ start: { x: M, y: y + 6 }, end: { x: W - M, y: y + 6 }, thickness: 0.4, color: LINEA });
      y -= 6;
    }
    y -= 4;
  }

  // ---- Carta ----
  nuevaPagina();
  const hoy = new Date(new Date().toLocaleString('en-US', { timeZone: 'America/Lima' }));
  t_(`Callao, ${hoy.getDate()} de ${MESES[hoy.getMonth()]} de ${hoy.getFullYear()}`, M, y, { s: 9.5 }); y -= 22;
  t_(`COT - Nº ${numero}`, M, y, { f: B, s: 11 }); y -= 22;
  t_('Señores:', M, y, { s: 9.5 }); y -= 13;
  for (const l of envolver(t.razon_social, B, 10.5, ANCHO)) { t_(l, M, y, { f: B, s: 10.5 }); y -= 13; }
  if (t.ruc) { t_(`RUC ${t.ruc}`, M, y, { s: 9, c: TENUE }); y -= 13; }
  if (t.contacto) { t_(`Atención: ${t.contacto}`, M, y, { s: 9.5 }); y -= 13; }
  y -= 6;
  const ref = `REF: Acuerdo comercial - ${OPERACION[t.operacion] || t.operacion}${t.terminal === 'CHANCAY' ? ' vía Chancay' : ''}${t.mercaderia?.length ? ' - ' + t.mercaderia.join(', ') : ''}`;
  parrafo(ref, { f: B, s: 9.5, gap: 8 });
  parrafo('Estimados señores:', { gap: 2 });
  parrafo(`Mediante la presente nos es grato remitirles nuestra propuesta por el servicio de la referencia, con vigencia desde el ${ddmm(t.vigente_desde)}${t.vigente_hasta ? ' hasta el ' + ddmm(t.vigente_hasta) : ''}.${t.tipo_parte === 'AGENCIA' ? ' Las tarifas aplican a los clientes que despachen a través de su agencia; la factura se emite a cada cliente.' : ''}`, { gap: 10 });

  // ---- Tarifas ----
  const op = t.operacion;
  titulo(cs ? 'CARGA SUELTA' : `CONTENEDORES FULL - ${op === 'EXPO_FCL' ? 'EXPORTACIÓN' : 'IMPORTACIÓN'}`);
  for (const g of GRUPOS) {
    const rs = reglas.filter((r) => g.disp.includes(r.disparador));
    if (g.id === 'ALM' && !cs) {
      espacio(40);
      parrafo('ALMACENAMIENTO', { f: B, s: 9.5, gap: 2 });
      parrafo(`Se otorgan ${t.dias_libres} días libres de almacenaje, contados a partir del día siguiente del ingreso de la carga a nuestro depósito. No son retroactivos.`, { s: 9, gap: 4 });
      tabla('Almacenaje posterior', filas(rs, t.dias_libres), false);
      continue;
    }
    tabla(g.titulo(op), filas(rs, t.dias_libres), cs);
    if (g.id === 'BASE') {
      const inc = textos.filter((x) => x.seccion === 'INCLUYE');
      if (inc.length) { espacio(30); parrafo('Incluye:', { f: B, s: 9, gap: 1 }); inc.forEach((x) => vineta(x.texto)); y -= 6; }
    }
  }
  if (cs && periodos.length) {
    espacio(70);
    parrafo(`ALMACENAJE MENSUAL (umbral ${Number(t.umbral_kg || 1000).toLocaleString('es-PE')} kg; los periodos se reinician cada mes)`, { f: B, s: 9.5, gap: 4 });
    page.drawRectangle({ x: M, y: y - 5, width: ANCHO, height: 17, color: FONDO });
    t_('Periodo', M + 6, y, { f: B, s: 8.5 }); t_('Días del mes', M + 90, y, { f: B, s: 8.5 });
    t_('Bajo el umbral (por día)', C20 - 4, y, { f: B, s: 8.5, align: 'right' }); t_('Desde el umbral (día y TN)', C40 - 4, y, { f: B, s: 8.5, align: 'right' });
    y -= 18;
    for (const p of periodos) {
      espacio(14);
      t_(`Periodo ${p.periodo}`, M + 6, y); t_(`Del ${p.dia_desde} al ${p.dia_hasta ?? 'fin de mes'}`, M + 90, y);
      t_(usd(p.tarifa_menor), C20 - 4, y, { align: 'right' }); t_(usd(p.tarifa_mayor), C40 - 4, y, { align: 'right' });
      page.drawLine({ start: { x: M, y: y - 4 }, end: { x: W - M, y: y - 4 }, thickness: 0.4, color: LINEA }); y -= 15;
    }
    y -= 6;
    parrafo(`Carga terrestre en depósito simple: ${t.dias_libres} días libres.`, { s: 9 });
  }
  parrafo('Todas las tarifas están expresadas en dólares americanos y no incluyen IGV.', { f: I, s: 8.5, c: TENUE, gap: 8 });

  // ---- Beneficios y condiciones ----
  const ben = textos.filter((x) => x.seccion === 'BENEFICIOS');
  if (ben.length) { titulo('BENEFICIOS PARA EL CLIENTE'); ben.forEach((x) => vineta(x.texto)); }
  // Condiciones del servicio: las que Comercial escribió para este acuerdo (una por línea); si no tiene, los textos generales
  const escritas = String(t.condiciones || '').split(/\r?\n/).map((x) => x.replace(/^\s*[-•*]\s*/, '').trim()).filter(Boolean);
  const cond = escritas.length ? escritas : textos.filter((x) => x.seccion === 'CONDICIONES').map((x) => x.texto);
  if (cond.length) {
    titulo('CONDICIONES DEL SERVICIO');
    cond.forEach((x) => vineta(x));
  }

  // ---- Cierre ----
  const negociado = String(t.notas || '').match(/Negociado por\s+(.+)$/i)?.[1];
  espacio(70); y -= 14;
  t_('Atentamente,', M, y, { s: 9.5 }); y -= 34;
  page.drawLine({ start: { x: M, y: y + 10 }, end: { x: M + 170, y: y + 10 }, thickness: 0.6, color: NEGRO });
  t_(negociado || t.comercial || 'Área Comercial', M, y, { f: B, s: 9.5 }); y -= 12;
  t_('Depósito Temporal Callao', M, y, { s: 8.5, c: TENUE });

  // ---- Pie en cada página ----
  const generado = `Generado por el cotizador${usuario ? ' (' + usuario + ')' : ''} el ${ddmm(new Date(hoy.getTime() - hoy.getTimezoneOffset() * 60000))} · Tarifario ${t.codigo}`;
  paginas.forEach((p, i) => {
    page = p;
    p.drawLine({ start: { x: M, y: 44 }, end: { x: W - M, y: 44 }, thickness: 0.6, color: VERDE });
    t_('Av. Argentina 2833 / Av. Néstor Gambetta Km 3.6 - Callao', M, 32, { s: 7.5, c: TENUE });
    t_(`Página ${i + 1} de ${paginas.length}`, W - M, 32, { s: 7.5, c: TENUE, align: 'right' });
    t_(generado, M, 22, { s: 6.5, c: TENUE });
  });
  return Buffer.from(await doc.save());
}
