import { q } from '@/lib/db';
import { ok, fail } from '@/lib/api';

// GET ?ids=1,2,3 → comprobante propuesto para la app de facturación de TI (una factura por cliente y moneda:
// los sobrecostos del puerto en soles van en un comprobante aparte en PEN).
// Es la "interfaz" entre el cotizador y la facturación electrónica: TI lo lee, emite ante SUNAT
// con sus accesos y devuelve el número (pantalla Facturación → Importar facturas, o la API).
export async function GET(req) {
  try {
    const ids = (new URL(req.url).searchParams.get('ids') || '').split(',').map(Number).filter(Boolean);
    if (!ids.length) return fail('Indica las liquidaciones (?ids=)');
    const ls = await q(`SELECT l.*, coalesce(l.facturar_ruc, c.ruc) ruc, coalesce(l.facturar_razon, c.razon_social) razon
      FROM liq.liquidacion l JOIN core.cliente c ON c.id = l.cliente_id WHERE l.id = ANY ($1::bigint[]) ORDER BY l.id`, [ids]);
    const [{ valor: igv }] = await q(`SELECT valor FROM core.parametro WHERE clave = 'IGV'`);
    const porCliente = new Map();
    for (const l of ls) {
      const monedas = [...new Set(l.json.lineas.map((x) => x.moneda || 'USD'))];
      for (const m of monedas) {
        const k = String(l.ruc ?? 'SIN_RUC:' + l.razon) + '|' + m;
        if (!porCliente.has(k)) porCliente.set(k, { moneda: m, ls: [] });
        porCliente.get(k).ls.push(l);
      }
    }
    const r2 = (n) => Math.round(n * 100) / 100;
    const comprobantes = [...porCliente.values()].sort((a, b) => b.moneda.localeCompare(a.moneda)).map(({ moneda, ls: g }) => {
      const items = g.flatMap((l) => l.json.lineas.filter((x) => (x.moneda || 'USD') === moneda).map((x) => ({
        liquidacion: 'LQ-' + String(l.id).padStart(6, '0'), codigo_producto: x.rubro ?? null, descripcion: x.concepto,
        unidad_negocio: x.unidad_negocio, unidad_medida: 'ZZ', cantidad: Number(x.cantidad), valor_unitario: Number(x.tarifa),
        valor_venta: Number(x.neto), afectacion_igv: '10', igv: Number(x.igv), total: Number(x.total),
        referencia: l.tipo === 'FCL' ? `BL ${l.bl} · CNT ${l.contenedor}` : `${l.bl}`,
      })));
      const neto = r2(items.reduce((a, x) => a + x.valor_venta, 0)), tigv = r2(items.reduce((a, x) => a + x.igv, 0));
      return {
        tipo_comprobante: '01', moneda,
        cliente: { tipo_documento: '6', ruc: g[0].ruc ? String(g[0].ruc) : null, razon_social: g[0].razon },
        alertas: [
          ...(g[0].ruc ? [] : ['Cliente sin RUC: completar antes de emitir']),
          ...g.filter((l) => !['EMITIDA', 'EN_REVISION'].includes(l.estado)).map((l) => `LQ-${String(l.id).padStart(6, '0')} está ${l.estado}`),
        ],
        liquidaciones: g.map((l) => ({ id: l.id, codigo: 'LQ-' + String(l.id).padStart(6, '0'), version: l.version, estado: l.estado,
          tipo: l.tipo, bl: l.bl, contenedor: l.tipo === 'FCL' ? l.contenedor : null, fecha_servicio: l.fecha_retiro, total: Number(moneda === 'PEN' ? l.total_pen : l.total), huella: l.hash })),
        items,
        totales: { valor_venta: neto, igv: tigv, total: r2(neto + tigv), igv_tasa: Number(igv) },
        pendiente_de_ti: ['serie', 'numero', 'tipo_cambio', 'detraccion', 'forma_pago'],
      };
    });
    return ok({ tipo: 'PAQUETE_FACTURACION', version: '1.0', generado_en: new Date().toISOString(),
      instrucciones: 'Un comprobante por cliente y moneda (los sobrecostos del puerto en soles van en un comprobante en PEN). Al emitirlo ante SUNAT, devolver por cada liquidación: liquidacion, factura (serie-número), fecha, total, moneda.',
      comprobantes });
  } catch (e) { return fail(e); }
}
