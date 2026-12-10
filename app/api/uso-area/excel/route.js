import * as XLSX from 'xlsx';
import { q } from '@/lib/db';

export const runtime = 'nodejs';

const IGV = 0.18;
const r2 = (n) => Math.round(n * 100) / 100;
const ddmm = (d) => (d ? new Date(d).toLocaleDateString('en-GB', { timeZone: 'UTC' }) : '');
const MONEDA = { USD: 'Dólares (USD)', PEN: 'Soles (S/)' };

// Excel del uso de área para enviar al cliente (para su visto bueno).
//   ?parte_id=1&desde=2026-11-01&hasta=2026-11-30&excluir=12,15   → lo pendiente (lo marcado en pantalla)
//   ?liq=123                                                      → lo incluido en una liquidación ya emitida
export async function GET(req) {
  try {
    const p = Object.fromEntries(new URL(req.url).searchParams);
    let filas, cli, desde, hasta, codigo = null;
    if (p.liq) {
      const [l] = await q(`SELECT id, cliente_id, json FROM liq.liquidacion WHERE id = $1 AND tipo = 'USO_AREA'`, [p.liq]);
      if (!l) return new Response('Liquidación de uso de área no encontrada', { status: 404 });
      desde = l.json.servicio.desde; hasta = l.json.servicio.hasta; codigo = `LQ-${String(l.id).padStart(6, '0')}`;
      [cli] = await q('SELECT id, razon_social, ruc, nombre_corto FROM core.cliente WHERE id = $1', [l.cliente_id]);
      filas = await q(`SELECT u.* FROM liq.uso_area() u JOIN liq.uso_area_item it ON it.servicio_id = u.servicio_id
                       WHERE it.liquidacion_id = $1 ORDER BY u.fecha, u.contenedor, u.servicio_id`, [l.id]);
    } else {
      if (!p.parte_id || !p.desde || !p.hasta) return new Response('Falta cliente o fechas', { status: 400 });
      desde = p.desde; hasta = p.hasta;
      const excluir = (p.excluir || '').split(',').filter(Boolean).map(Number);
      [cli] = await q('SELECT id, razon_social, ruc, nombre_corto FROM core.cliente WHERE id = $1', [p.parte_id]);
      filas = (await q(`SELECT * FROM liq.uso_area($1::date, $2::date) WHERE parte_id = $3 AND estado = 'PENDIENTE'
                        ORDER BY fecha, contenedor, servicio_id`, [desde, hasta, p.parte_id]))
        .filter((f) => !excluir.includes(Number(f.servicio_id)));
    }
    if (!cli) return new Response('Cliente no encontrado', { status: 404 });

    const aoa = [
      ['DEPOSITO TEMPORAL DEMO S.A.C. — Depósito Temporal Callao'],
      ['Detalle de uso de área operativa facturado por el terminal portuario'],
      [],
      ['Cliente', cli.razon_social],
      ['RUC', cli.ruc ? String(cli.ruc) : ''],
      ['Periodo del servicio', `${ddmm(desde)} al ${ddmm(hasta)}`],
      ...(codigo ? [['Liquidación', codigo]] : []),
      ['Fecha de emisión', new Date().toLocaleDateString('en-GB', { timeZone: 'America/Lima' })],
      [],
      ['N°', 'Fecha desde', 'Fecha hasta', 'Contenedor', 'BL / Booking', 'Consignatario', 'Terminal', 'Factura del terminal', 'Descripción', 'Moneda', 'Monto (sin IGV)'],
    ];
    const inicioTabla = aoa.length;
    filas.forEach((f, i) => aoa.push([i + 1, ddmm(f.fecha), ddmm(f.fecha_hasta), f.contenedor, f.bl || '', f.cliente_dt || '',
      f.proveedor, f.factura_puerto, f.descripcion || '', f.moneda, Number(f.monto)]));
    aoa.push([]);
    for (const m of ['USD', 'PEN']) {
      const sub = r2(filas.filter((f) => f.moneda === m).reduce((a, f) => a + Number(f.monto), 0));
      if (!sub) continue;
      const igv = r2(sub * IGV);
      aoa.push(['', '', '', '', '', '', '', '', `Subtotal ${MONEDA[m]}`, m, sub]);
      aoa.push(['', '', '', '', '', '', '', '', 'IGV 18%', m, igv]);
      aoa.push(['', '', '', '', '', '', '', '', `Total ${MONEDA[m]}`, m, r2(sub + igv)]);
      aoa.push([]);
    }
    aoa.push(['Nota: cada moneda se factura por separado. Se adjuntan las facturas del terminal portuario como sustento.']);

    const ws = XLSX.utils.aoa_to_sheet(aoa);
    ws['!cols'] = [6, 12, 12, 14, 18, 30, 9, 16, 50, 8, 15].map((wch) => ({ wch }));
    ws['!autofilter'] = { ref: XLSX.utils.encode_range({ s: { r: inicioTabla - 1, c: 0 }, e: { r: inicioTabla - 1 + filas.length, c: 10 } }) };
    for (let r = inicioTabla; r < aoa.length; r++) {             // formato de montos
      const c = ws[XLSX.utils.encode_cell({ r, c: 10 })];
      if (c && typeof c.v === 'number') c.z = '#,##0.00';
    }
    const wb = XLSX.utils.book_new();
    XLSX.utils.book_append_sheet(wb, ws, 'Uso de área');
    const buf = XLSX.write(wb, { type: 'buffer', bookType: 'xlsx' });
    const nombre = `Uso_de_area_${(cli.nombre_corto || cli.razon_social).replace(/[^A-Za-z0-9]+/g, '_')}_${desde}_${hasta}${codigo ? '_' + codigo : ''}.xlsx`;
    return new Response(buf, { headers: {
      'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'content-disposition': `attachment; filename="${nombre}"`,
    } });
  } catch (e) { return new Response(e.message, { status: 500 }); }
}
