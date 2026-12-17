// Pre-liquidación en PDF (una o varias liquidaciones del mismo BL). pdf-lib: sin archivos externos (funciona en Vercel).
import { PDFDocument, StandardFonts, rgb } from 'pdf-lib';
import { LOGO_PNG, LOGO_PROP } from './logo';
import { EMISOR } from './ubl';

const VERDE = rgb(0.0, 0.55, 0.25), GRIS = rgb(0.85, 0.85, 0.85), NEGRO = rgb(0, 0, 0), ROJO = rgb(0.85, 0.1, 0.1), TENUE = rgb(0.35, 0.35, 0.35);
const MOD = { CONTENEDOR: 'UNID', EVENTO: 'UNID', DIA: 'DIA', HORA: 'HORA', NOCHE: 'NOCHE', BL: 'BL', VUELTA: 'VUELTA', PORCENTAJE: '%', PCT_REFACT: '%' };
const num = (n) => Number(n || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const iso = (d) => (d instanceof Date ? d.toISOString() : String(d ?? ''));
const ddmm = (d) => { if (!d) return ''; const s = iso(d).slice(0, 10); return `${s.slice(8, 10)}/${s.slice(5, 7)}/${s.slice(0, 4)}`; };
// WinAnsi (fuentes estándar) no tiene algunos caracteres: se reemplazan
const limpio = (s) => String(s ?? '').replace(/[–—]/g, '-').replace(/[“”]/g, '"').replace(/[‘’]/g, "'").replace(/[^\x20-\x7E -ÿ]/g, '');

export async function pdfLiquidaciones(liqs, { usuario, extra = {} } = {}) {
  const doc = await PDFDocument.create();
  const F = await doc.embedFont(StandardFonts.Helvetica), B = await doc.embedFont(StandardFonts.HelveticaBold);
  const logo = await doc.embedPng(Buffer.from(LOGO_PNG, 'base64'));
  const W = 595.28, H = 841.89, M = 28;
  const l0 = liqs[0], j0 = l0.json, s0 = j0.servicio || {};
  const cod = (l) => `LQ-${String(l.id).padStart(6, '0')}`;
  const codigos = liqs.every((l) => !l.id) ? 'SIN EMITIR (cotización)' : liqs.length > 2 ? `${cod(liqs.reduce((a, b) => (Number(a.id) < Number(b.id) ? a : b)))} al ${cod(liqs.reduce((a, b) => (Number(a.id) > Number(b.id) ? a : b)))} (${liqs.length})` : liqs.map(cod).join(', ');
  const fechaServ = liqs.map((l) => iso(l.fecha_retiro).slice(0, 10)).sort().pop();
  const ahora = new Date().toLocaleString('en-GB', { timeZone: 'America/Lima', hour12: false });
  let page, y, nPag = 0;
  const paginas = [];
  const t = (txt, x, yy, { f = F, s = 8, c = NEGRO, w = null, align = 'left' } = {}) => {
    let tx = limpio(txt);
    if (w) while (tx && f.widthOfTextAtSize(tx, s) > w) tx = tx.slice(0, -1);
    const tw = f.widthOfTextAtSize(tx, s);
    page.drawText(tx, { x: align === 'right' ? x - tw : align === 'center' ? x - tw / 2 : x, y: yy, size: s, font: f, color: c });
  };
  const envolver = (txt, f, s, w) => {               // corta un texto en líneas que caben en w
    const out = []; let cur = '';
    for (const p of limpio(txt).split(' ')) { const n = cur ? cur + ' ' + p : p; if (f.widthOfTextAtSize(n, s) > w && cur) { out.push(cur); cur = p; } else cur = n; }
    if (cur) out.push(cur); return out;
  };
  function cabecera() {
    page = doc.addPage([W, H]); nPag++; paginas.push(page); y = H - M;
    const lh = 30; page.drawImage(logo, { x: M, y: y - lh - 2, width: lh * LOGO_PROP, height: lh });
    t('Depósito Temporal Callao', M, y - 46, { s: 7, c: TENUE });
    t(`PRE - LIQUIDACIÓN AL ${ddmm(fechaServ)}`, W / 2 - 25, y - 14, { f: B, s: 12, align: 'center' });
    t(`Nro : ${codigos}`, W / 2 - 25, y - 32, { f: B, s: 10, align: 'center', w: 230 });
    t('Usr Imp', W - 190, y - 12, { f: B, s: 7 }); t(':', W - 140, y - 12, { s: 7 }); t(usuario || '-', W - M, y - 12, { s: 7, align: 'right' });
    t('Fec. Imp', W - 190, y - 24, { f: B, s: 7 }); t(':', W - 140, y - 24, { s: 7 }); t(ahora, W - M, y - 24, { s: 7, align: 'right' });
    t('Av. del Puerto 100 - Callao', W - M, y - 38, { s: 7, align: 'right' });
    t(EMISOR.razon, M, y - 60, { f: B, s: 8 });
    y -= 72;
  }
  cabecera();

  // Datos del servicio
  const caja = 74;
  page.drawRectangle({ x: M, y: y - caja, width: W - 2 * M, height: caja, borderColor: NEGRO, borderWidth: 0.8 });
  const fila = (et, val, x, yy, w) => { t(et, x, yy, { f: B, s: 8 }); t(':', x + 62, yy, { f: B, s: 8 }); t(val, x + 70, yy, { s: 8, w }); };
  const xc = M + 10, xd = W / 2 + 10, wv = W / 2 - 100;
  fila('Cliente', `${l0.facturar_razon || j0.cliente?.razon_social || ''}${l0.facturar_ruc ? '  RUC ' + l0.facturar_ruc : ''}`, xc, y - 14, wv);
  fila('Ag. Aduana', s0.agencia_aduana || '-', xc, y - 28, wv);
  fila('Volante', extra.orden_servicio ? String(extra.orden_servicio) : '-', xc, y - 42, wv);
  fila('Nave / Viaje', [extra.nave, extra.numero_viaje].filter(Boolean).join(' / ') || '-', xc, y - 56, wv);
  fila('BL / BK', s0.bl || l0.bl, xd, y - 14, wv);
  fila('BL padre', extra.bl_padre || s0.bl || l0.bl, xd, y - 28, wv);
  fila('Contrato', j0.tarifario?.codigo || '-', xd, y - 42, wv);
  fila('Ejecutivo', l0.emitido_por || '-', xd, y - 56, wv);
  t(j0.acuerdo?.tipo === 'AGENCIA' ? `Acuerdo con la agencia ${j0.acuerdo.nombre}` : j0.acuerdo?.tipo === 'SOLICITANTE' ? `Solicitado por ${j0.acuerdo.nombre}` : '', xd, y - 69, { s: 7, c: TENUE });
  y -= caja + 12;

  // Detalle
  const cols = [['Servicio', 172], ['Mod.', 34], ['Cantidad', 40], ['Cond.', 30], ['Contenedor', 62], ['Tño', 22], ['F.Ingreso', 46], ['Mon.', 24], ['Precio', 36], ['Sub Total', 36], ['Total', 37]];
  const encabezado = () => {
    page.drawRectangle({ x: M, y: y - 16, width: W - 2 * M, height: 16, color: GRIS });
    let x = M; for (const [n, w] of cols) { t(n, x + w / 2, y - 11, { f: B, s: 7, align: 'center' }); x += w; }
    y -= 20;
  };
  encabezado();
  const tot = {};
  for (const l of liqs) {
    const s = l.json.servicio || {};
    for (const ln of l.json.lineas || []) {
      const mon = ln.moneda || 'USD';
      const sub = Number(ln.neto);
      const a = tot[mon] || { neto: 0, igv: 0, total: 0 }; tot[mon] = { neto: a.neto + sub, igv: a.igv + Number(ln.igv), total: a.total + Number(ln.total) };
      const lineas = envolver(ln.concepto, F, 7, cols[0][1] - 4);
      const alto = Math.max(1, lineas.length) * 9 + 3;
      if (y - alto < 190) { cabecera(); encabezado(); }
      const bk = l.tipo === 'FCL_BK';
      const vals = [null, MOD[ln.unidad] || ln.unidad || 'UNID', num(ln.cantidad).replace('.00', '.000'), (l.tipo === 'FCL' || bk) ? 'FCL' : '',
        bk ? `${(ln.contenedores || []).length || ''} CNT` : l.tipo === 'FCL' ? s.contenedor : (l.tipo === 'USO_AREA' ? (ln.concepto.match(/CNT (\S+)/)?.[1] || '') : ''),
        s.tamano ? String(s.tamano) : '', bk ? '' : ddmm(s.fecha_ingreso), mon === 'PEN' ? 'S/' : '$', num(ln.tarifa), num(sub), num(sub)];
      lineas.forEach((tx, i) => t(tx, M + 2, y - 7 - i * 9, { s: 7 }));
      let x = M + cols[0][1];
      vals.slice(1).forEach((v, i) => { const w = cols[i + 1][1]; const der = i >= 7 || i === 1; t(v, der ? x + w - 2 : x + 2, y - 7, { s: 7, align: der ? 'right' : 'left', w: w - 3 }); x += w; });
      y -= alto;
    }
  }
  page.drawLine({ start: { x: M, y: y + 1 }, end: { x: W - M, y: y + 1 }, thickness: 0.5, color: GRIS });

  // Liquidación del booking: contenedores incluidos
  const consol = liqs.filter((l) => l.tipo === 'FCL_BK').flatMap((l) => l.json.servicio?.contenedores || []);
  if (consol.length) {
    if (y - 30 - consol.length * 10 < 200) { cabecera(); }
    y -= 14; t(`CONTENEDORES INCLUIDOS (${consol.length})`, M + 2, y, { f: B, s: 7.5 }); y -= 11;
    const cc = [['Contenedor', 80], ['Tipo', 50], ['F.Ingreso', 60], ['F.Salida / Retiro', 80], ['Días', 30]];
    let x = M + 2; for (const [n, w] of cc) { t(n, x, y, { f: B, s: 7 }); x += w; } y -= 10;
    for (const c of consol) {
      const v = [c.contenedor, `${c.tamano || ''}' ${c.clase || ''}`, ddmm(c.fecha_ingreso), ddmm(c.fecha_retiro), String(c.dias ?? '')];
      x = M + 2; v.forEach((tx, i) => { t(tx, x, y, { s: 7 }); x += cc[i][1]; }); y -= 10;
    }
  }

  // Totales por moneda (cada moneda es una factura aparte)
  y -= 14;
  const monedas = Object.keys(tot).sort().reverse();
  const bx = W - M - 200, bh = 22 + monedas.length * 62;
  page.drawRectangle({ x: bx, y: y - bh, width: 200, height: bh, borderColor: NEGRO, borderWidth: 0.8 });
  let yy = y - 14;
  for (const m of monedas) {
    const sim = m === 'PEN' ? 'S/' : '$';
    t(m === 'PEN' ? 'EN SOLES (factura aparte)' : 'EN DÓLARES', bx + 8, yy, { f: B, s: 7, c: TENUE }); yy -= 12;
    t('VALOR DE VENTA', bx + 8, yy, { f: B, s: 7 }); t(sim, bx + 110, yy, { f: B, s: 7 }); t(num(tot[m].neto), bx + 192, yy, { f: B, s: 7, align: 'right' }); yy -= 11;
    t('DESCUENTO', bx + 8, yy, { f: B, s: 7 }); t(sim, bx + 110, yy, { f: B, s: 7 }); t('0.00', bx + 192, yy, { f: B, s: 7, align: 'right' }); yy -= 11;
    t('IGV', bx + 8, yy, { f: B, s: 7 }); t(sim, bx + 110, yy, { f: B, s: 7 }); t(num(tot[m].igv), bx + 192, yy, { f: B, s: 7, align: 'right' }); yy -= 15;
    page.drawRectangle({ x: bx + 6, y: yy - 4, width: 188, height: 14, color: GRIS });
    t('TOTAL', bx + 10, yy, { f: B, s: 10 }); t(sim, bx + 110, yy, { f: B, s: 10 }); t(num(tot[m].total), bx + 192, yy, { f: B, s: 10, align: 'right' }); yy -= 14;
  }

  // Cuentas bancarias del emisor (ficticias en la demo)
  const CTAS = {
    USD: [['BANCO DEMO', '000-0000000001', '000-000-000000000001-00'], ['BANCO EJEMPLO', '000-0000000002', '000-000-000000000002-00']],
    PEN: [['BANCO DEMO', '000-0000000003', '000-000-000000000003-00'], ['BANCO EJEMPLO', '000-0000000004', '000-000-000000000004-00']],
  };
  let cy = y - bh - 18;
  const ch = 16 + 12 + 4 * 10 + 20;
  if (cy - ch < 70) { cabecera(); cy = y - 10; }
  page.drawRectangle({ x: M, y: cy - ch, width: W - 2 * M, height: ch, borderColor: NEGRO, borderWidth: 0.8, borderDashArray: [4, 3] });
  const colW = (W - 2 * M) / 2;
  [['USD', 'CTA.CTE. EN DÓLARES (FICTICIA)'], ['PEN', 'CTA.CTE. EN SOLES (FICTICIA)']].forEach(([m, titulo], k) => {
    const x0 = M + 6 + k * colW;
    t(titulo, x0, cy - 12, { f: B, s: 7 });
    t('Banco', x0, cy - 24, { f: B, s: 6.5 }); t('Cta. Cte.', x0 + 58, cy - 24, { f: B, s: 6.5 }); t('CCI', x0 + 160, cy - 24, { f: B, s: 6.5 });
    CTAS[m].forEach(([b, c, cci], i) => {
      const yy = cy - 35 - i * 10;
      t(b, x0, yy, { s: 6.5 }); t(c, x0 + 58, yy, { s: 6.5 }); t(cci, x0 + 160, yy, { s: 6.5 });
    });
  });
  t('DEBE PRESENTAR EN VENTANILLA EL ORIGINAL DEL VOUCHER AL MOMENTO DEL RETIRO', M + 6, cy - ch + 7, { f: B, s: 7 });

  // Nota
  const ny = cy - ch - 22;
  ['Los montos considerados en la presente Pre-Liquidación son referenciales, y se encuentran sujetos a variación.',
   'Se adicionarán los costos por los servicios efectuados después de esta Pre-Liquidación.'].forEach((tx, i) =>
    t(tx, W / 2, ny - i * 14, { f: B, s: 10, c: ROJO, align: 'center' }));

  paginas.forEach((p, i) => { page = p; t(`${i + 1} de ${nPag}`, W - M, H - 18, { s: 7, align: 'right' }); });
  return doc.save();
}
