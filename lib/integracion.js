// Motor de cotización expuesto para otros sistemas (ERP).
// Entrada: BL o contenedores + fecha de retiro. Salida: los servicios a cobrar ya calculados por reglas,
// con su código de facturación, categoría (para trazabilidad de transporte) y la evidencia que los originó.
import { q } from './db';

const ES_CNT = /^[A-Z]{4}\d{7}$/;
const EVIDENCIA = {
  SIEMPRE: () => 'Acuerdo comercial: se cobra a todo contenedor con estas características',
  CONEXION: (l) => (l.unidad === 'DIA' ? `Reefer conectado ${l.cantidad} día(s)` : 'Reefer conectado'),
  DPW: () => 'Operador portuario DPW',
  IMO: () => 'Carga peligrosa IMO',
  CUADRILLA: (l) => `${l.cantidad} movilización(es) con cuadrilla en el Control de Movilizaciones`,
  MONTACARGA: (l) => `${l.cantidad} movilización(es) con montacargas en el Control de Movilizaciones`,
  MANIPULEO: (l) => `${l.cantidad} posicionamiento(s) en el Control de Movilizaciones`,
  SINI: (l) => `${l.cantidad} traslado(s) a SINI facturados por el puerto`,
  ALMACENAJE: (l, s) => `${l.cantidad} día(s) después de los ${s.dias_libres ?? ''} días libres`.replace('  ', ' '),
  RECUPERO_ADMIN: () => 'Hay sobrecostos del puerto a refacturar',
  MANUAL: () => 'Opcional: lo elige el ejecutivo',
};
const subtipoDe = (s) => (s.tipo_carga === 'IMO' ? 'IMO' : s.clase === 'RH' || s.tipo_carga === 'RH' ? 'REEFER' : 'DRY');

export async function cotizarIntegracion({ bl, contenedores = [], fecha_retiro }) {
  const objetivos = [];
  for (const c of contenedores.map((x) => String(x).toUpperCase().trim()).filter(Boolean)) objetivos.push({ contenedor: c, bl: bl || null });
  if (bl && !objetivos.length) {
    const cnts = await q('SELECT contenedor FROM liq.contenedores_de_bl($1)', [String(bl).toUpperCase().trim()]);
    if (!cnts.length) return { ok: false, error: `No hay información del BL ${bl} en la data del DT` };
    cnts.forEach((c) => objetivos.push({ contenedor: c.contenedor, bl: String(bl).toUpperCase().trim() }));
  }
  if (!objetivos.length) return { ok: false, error: 'Indica un BL o al menos un contenedor' };

  const resultados = [];
  for (const o of objetivos) {
    if (!ES_CNT.test(o.contenedor)) { resultados.push({ contenedor: o.contenedor, ok: false, error: 'Número de contenedor no válido' }); continue; }
    try {
      const lineas = await q(`SELECT l.*, r.disparador, cf.codigo_material, coalesce(cf.categoria, CASE WHEN l.origen = 'SERV_ADICIONAL' THEN 'PUERTO' WHEN l.concepto ILIKE 'TRANSPORTE%' THEN 'TRANSPORTE'
          WHEN r.disparador = 'ALMACENAJE' THEN 'ALMACENAJE' WHEN r.disparador IN ('CUADRILLA','MONTACARGA','MANIPULEO') THEN 'RECURSOS'
          WHEN r.disparador = 'SINI' THEN 'PUERTO' WHEN r.disparador = 'RECUPERO_ADMIN' THEN 'ADMINISTRATIVO' END) categoria
        FROM liq.cotizar($1, $2::date, $3) l LEFT JOIN tarifas.regla r ON r.id = l.regla_id
        LEFT JOIN LATERAL tarifas.codigo_de(l.codigo_rubro, r.puerto) cf ON true`, [o.contenedor, fecha_retiro, o.bl]);
      const [{ j }] = await q('SELECT liq.cotizar_json($1, $2::date, $3) j', [o.contenedor, fecha_retiro, o.bl]);
      const s = j.servicio;
      const [tf] = await q('SELECT dias_libres FROM tarifas.tarifario WHERE codigo = $1', [j.tarifario?.codigo]);
      const [activa] = await q(`SELECT id, version, estado FROM liq.liquidacion WHERE contenedor = $1 AND bl = $2
        AND estado IN ('EMITIDA','EN_REVISION','OBSERVADA','FACTURADA')`, [o.contenedor, s.bl]);
      const mapa = (l) => ({
        item: l.item, concepto: l.concepto, rubro: l.codigo_rubro, codigo_material: l.codigo_material || null,
        categoria: l.categoria || 'DT', subtipo: l.categoria === 'TRANSPORTE' ? subtipoDe(s) : null,
        unidad_negocio: l.unidad_negocio, unidad: l.unidad, cantidad: Number(l.cantidad), moneda: l.moneda || 'USD',
        ...(['PORCENTAJE', 'PCT_REFACT'].includes(l.unidad)
          ? (() => { const y = j.lineas.find((z) => z.porcentaje != null && z.concepto.startsWith(l.concepto)); const v = y ? Number(y.neto) : 0;
              return { precio_venta: v, subtotal: v, porcentaje: Number(l.tarifa) }; })()
          : { precio_venta: Number(l.tarifa), subtotal: Math.round(Number(l.tarifa) * Number(l.cantidad) * 100) / 100 }),
        origen: l.origen, regla: l.disparador || null,
        evidencia: l.origen === 'SERV_ADICIONAL' ? (l.nota || 'Facturación del puerto') : (EVIDENCIA[l.disparador]?.(l, { dias_libres: tf?.dias_libres }) ?? null),
        nota: l.origen === 'SERV_ADICIONAL' ? null : l.nota,
      });
      resultados.push({
        contenedor: o.contenedor, ok: true, bl: s.bl,
        caracteristicas: { tamano: s.tamano, clase: s.clase, isotype: s.isotype, tipo_carga: s.tipo_carga, clase_imo: s.clase_imo,
          operador_portuario: s.operador_portuario, linea_naviera: s.linea_naviera, agencia_aduana: s.agencia_aduana,
          fecha_ingreso: s.fecha_ingreso, fecha_retiro: s.fecha_retiro, dias_en_deposito: s.dias_en_deposito },
        cliente: j.cliente, acuerdo: j.acuerdo, tarifario: j.tarifario,
        servicios: lineas.filter((l) => l.incluido).map(mapa),
        opcionales: lineas.filter((l) => !l.incluido).map(mapa),
        // totales = USD; si hay sobrecostos del puerto en soles, van aparte en totales_por_moneda.PEN (otra factura)
        totales: j.totales, totales_por_moneda: j.totales_por_moneda, monedas: j.monedas, alertas: j.alertas,
        liquidacion_activa: activa ? { id: Number(activa.id), codigo: 'LQ-' + String(activa.id).padStart(6, '0'), version: activa.version, estado: activa.estado } : null,
      });
    } catch (e) {
      resultados.push({ contenedor: o.contenedor, ok: false, error: e.message });
    }
  }
  return { ok: true, version: '1.0', fecha_retiro, contenedores: resultados };
}

// Las llamadas entre sistemas se autentican con una llave (variable INTEGRACION_KEY)
export function llaveValida(req) {
  const k = process.env.INTEGRACION_KEY;
  if (!k) return { ok: false, status: 503, error: 'La integración no está habilitada (falta INTEGRACION_KEY)' };
  const h = req.headers.get('x-api-key') || (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  return h === k ? { ok: true } : { ok: false, status: 401, error: 'Llave de integración no válida' };
}
