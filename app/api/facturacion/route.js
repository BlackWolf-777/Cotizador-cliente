import { q, tx } from '@/lib/db';
import { ok, fail } from '@/lib/api';
import { negar, usuarioDe } from '@/lib/perfil';
import { createHash } from 'crypto';
import { facturaUBL } from '@/lib/ubl';
import { enLetras } from '@/lib/letras';
import { codigoFactura } from '@/lib/liq';

const idLq = (v) => Number(String(v ?? '').replace(/^LQ-?/i, '').replace(/\D/g, '')) || null;

// POST { accion, ... }
//  tomar      { ids }                        → EN_REVISION
//  soltar     { id }                         → vuelve a pendiente
//  observar   { id, motivo }                 → OBSERVADA (vuelve al ejecutivo)
//  registrar  { ids, numero, fecha, total }  → factura que agrupa liquidaciones del mismo cliente
//  pagar      { factura_id, fecha }
//  anular     { factura_id, motivo, nota_credito }
//  emitir     { ids, moneda (USD|PEN), serie, numero?, fecha?, dias_credito? } → arma el XML UBL 2.1 y registra la factura (envío a SUNAT simulado)
//  importar   { filas: [{ liquidacion, factura, fecha, total }] } → facturas emitidas por la app de TI
export async function POST(req) {
  try {
    const b = await req.json();
    const n = negar(req, 'facturar');
    if (n) return fail(n, 403);
    const u = usuarioDe(req);
    switch (b.accion) {
      case 'tomar': {
        const [r] = await q('SELECT liq.tomar($1::bigint[], $2) n', [b.ids, u]);
        return ok({ tomadas: r.n });
      }
      case 'soltar': await q('SELECT liq.soltar($1, $2)', [b.id, u]); return ok({ ok: true });
      case 'observar': await q('SELECT liq.observar($1, $2, $3)', [b.id, b.motivo, u]); return ok({ ok: true });
      case 'registrar': {
        const total = b.total === '' || b.total == null ? null : Number(b.total);
        const [r] = await q('SELECT liq.registrar_factura($1::bigint[], $2, $3::date, $4, $5, $6, $7, $8) id',
          [b.ids, b.numero, b.fecha || null, total, u, 'MANUAL', b.observacion || null, b.moneda || 'USD']);
        return ok({ factura_id: r.id });
      }
      case 'emitir': {
        const fecha = b.fecha || new Date().toLocaleDateString('en-CA', { timeZone: 'America/Lima' });
        const vence = new Date(fecha); vence.setDate(vence.getDate() + (Number(b.dias_credito) || 30));
        const r = await tx(async (c) => {
          const numero = (b.numero || '').trim() || (await c.query('SELECT liq.siguiente_numero($1) n', [b.serie || 'F154'])).rows[0].n;
          const ls = (await c.query(`SELECT l.*, coalesce(l.facturar_ruc, cl.ruc) ruc, coalesce(l.facturar_razon, cl.razon_social) razon
            FROM liq.liquidacion l JOIN core.cliente cl ON cl.id = l.cliente_id WHERE l.id = ANY ($1::bigint[]) ORDER BY l.id`, [b.ids])).rows;
          if (!ls.length) throw new Error('Selecciona al menos una liquidación');
          if (!ls[0].ruc) throw new Error('El cliente no tiene RUC: no se puede emitir la factura electrónica');
          const tasa = Number((await c.query(`SELECT valor FROM core.parametro WHERE clave = 'IGV'`)).rows[0].valor);
          const codigos = (await c.query('SELECT rubro, puerto, codigo_material FROM tarifas.codigo_facturacion')).rows;
          // Solo las líneas de la moneda de esta factura (los sobrecostos del puerto en soles van en otra)
          const moneda = b.moneda === 'PEN' ? 'PEN' : 'USD';
          const deMoneda = (x) => (x.moneda || 'USD') === moneda;
          const lineas = ls.flatMap((l) => l.json.lineas.filter(deMoneda).map((x) => ({ codigo: codigoFactura(codigos, x.rubro, l.json.servicio?.operador_portuario).codigo, descripcion: x.concepto, cantidad: x.cantidad,
            valor_unitario: x.tarifa, valor_venta: x.neto, igv: x.igv, total: x.total })));
          if (!lineas.length) throw new Error(`Las liquidaciones no tienen montos en ${moneda === 'PEN' ? 'soles' : 'dólares'}`);
          const r2 = (n) => Math.round(n * 100) / 100;
          const tot = lineas.reduce((a, x) => ({ neto: r2(a.neto + Number(x.valor_venta)), igv: r2(a.igv + Number(x.igv)), total: r2(a.total + Number(x.total)) }), { neto: 0, igv: 0, total: 0 });
          const xml = facturaUBL({ numero, fecha, vence: vence.toISOString().slice(0, 10), moneda, tasa,
            cliente: { ruc: String(ls[0].ruc), razon: ls[0].razon }, lineas, ...tot, leyenda: 'SON: ' + enLetras(tot.total, moneda === 'PEN' ? 'SOLES' : undefined),
            referencias: ls.map((l) => `LQ-${String(l.id).padStart(6, '0')} · BL ${l.bl}${l.tipo === 'FCL' ? ' · CNT ' + l.contenedor : ''}`) });
          const id = (await c.query('SELECT liq.registrar_factura($1::bigint[], $2, $3::date, NULL, $4, $5, NULL, $6) id', [b.ids, numero, fecha, u, 'EMITIDO', moneda])).rows[0].id;
          await c.query(`UPDATE liq.factura SET xml = $2, xml_hash = $3, fecha_vencimiento = $4, envio = 'SIMULADO' WHERE id = $1`,
            [id, xml, createHash('sha256').update(xml).digest('hex'), vence.toISOString().slice(0, 10)]);
          return { factura_id: id, numero };
        });
        return ok(r);
      }
      case 'pagar': await q('SELECT liq.pagar_factura($1, $2::date, $3)', [b.factura_id, b.fecha || null, u]); return ok({ ok: true });
      case 'anular': await q('SELECT liq.anular_factura($1, $2, $3, $4)', [b.factura_id, b.motivo, b.nota_credito || null, u]); return ok({ ok: true });
      case 'importar': {
        // Agrupa por número de factura; cada factura se registra en su propia transacción
        const grupos = new Map();
        for (const f of b.filas || []) {
          const num = String(f.factura || '').trim().toUpperCase();
          const id = idLq(f.liquidacion);
          if (!num || !id) continue;
          const g = grupos.get(num) || { ids: [], total: 0, conTotal: true, fecha: f.fecha || null,
            moneda: /^(PEN|S\/|SOL)/i.test(String(f.moneda || '').trim()) ? 'PEN' : 'USD' };
          g.ids.push(id);
          if (f.total === '' || f.total == null || Number.isNaN(Number(f.total))) g.conTotal = false; else g.total += Number(f.total);
          grupos.set(num, g);
        }
        const resultado = [];
        for (const [numero, g] of grupos) {
          try {
            const r = await tx(async (c) => (await c.query('SELECT liq.registrar_factura($1::bigint[], $2, $3::date, $4, $5, $6, NULL, $7) id',
              [g.ids, numero, g.fecha, g.conTotal ? Math.round(g.total * 100) / 100 : null, u, 'IMPORTADO', g.moneda])).rows[0]);
            resultado.push({ numero, liquidaciones: g.ids.length, ok: true, factura_id: r.id });
          } catch (e) { resultado.push({ numero, liquidaciones: g.ids.length, ok: false, error: e.message }); }
        }
        return ok({ resultado });
      }
      default: return fail('Acción no reconocida');
    }
  } catch (e) { return fail(e); }
}
