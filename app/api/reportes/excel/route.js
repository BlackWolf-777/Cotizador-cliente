import * as XLSX from 'xlsx';
import { q } from '@/lib/db';
import { filtros } from '@/lib/reportes';

export const runtime = 'nodejs';

// Historial completo para trabajar en Excel: seguimiento por liquidación, facturas, bitácora y resumen por cliente
export async function GET(req) {
  const f = filtros(Object.fromEntries(new URL(req.url).searchParams));
  const seg = await q(`SELECT codigo "Liquidación", version "Versión", estado "Estado", tipo "Tipo", cliente "Cliente", cliente_ruc "RUC",
      acuerdo_agencia "Acuerdo agencia", bl "BL", contenedor "Contenedor", fecha_retiro "Fecha servicio", neto::float "Neto", igv::float "IGV", total::float "Total liquidado",
      (emitido_en AT TIME ZONE 'America/Lima') "Emitida", emitido_por "Emitida por", dias_retiro_a_emision "Días retiro→emisión",
      veces_observada "Veces observada", observado_motivo "Última observación", factura "Factura", factura_fecha "Fecha factura",
      estado_factura "Estado factura", pagado_en "Cancelada el", total_facturado::float "Total facturado", diferencia::float "Diferencia",
      dias_atencion "Días de atención", horas_atencion::float "Horas de atención", dias_pendiente "Días pendiente", anulado_motivo "Motivo anulación", origen "Origen",
      total_pen::float "Total liquidado S/", total_facturado_pen::float "Total facturado S/", diferencia_pen::float "Diferencia S/"
    FROM liq.v_seguimiento WHERE ${f.where} ORDER BY emitido_en`, f.params);
  const fac = await q(`SELECT f.numero "Factura", f.tipo "Tipo", (SELECT n.numero FROM liq.factura n WHERE n.id = f.referencia_id) "Referencia",
      f.fecha_emision "Fecha", f.cliente_razon "Cliente", f.cliente_ruc "RUC", f.moneda "Moneda", f.neto::float "Neto", f.igv::float "IGV", f.total::float "Total",
      f.estado "Estado", f.pagado_en "Cancelada el", f.anulado_motivo "Motivo anulación", f.origen "Origen", f.registrado_por "Registrada por",
      (f.registrado_en AT TIME ZONE 'America/Lima') "Registrada",
      (SELECT string_agg('LQ-' || lpad(fl.liquidacion_id::text, 6, '0'), ', ') FROM liq.factura_liquidacion fl WHERE fl.factura_id = f.id) "Liquidaciones"
    FROM liq.factura f WHERE f.fecha_emision BETWEEN $1 AND $2 ORDER BY f.fecha_emision, f.numero`, [f.desde, f.hasta]);
  const ev = await q(`SELECT 'LQ-' || lpad(e.liquidacion_id::text, 6, '0') "Liquidación", (e.en AT TIME ZONE 'America/Lima') "Cuándo", e.accion "Acción",
      e.de_estado "De", e.a_estado "A", e.usuario "Usuario", e.perfil "Perfil", e.comentario "Comentario"
    FROM liq.evento e JOIN liq.liquidacion l ON l.id = e.liquidacion_id
    WHERE (l.emitido_en AT TIME ZONE 'America/Lima')::date BETWEEN $1 AND $2 ORDER BY e.en, e.id`, [f.desde, f.hasta]);
  const res = await q(`SELECT cliente "Cliente", count(*) FILTER (WHERE estado <> 'ANULADA') "Liquidaciones",
      sum(total) FILTER (WHERE estado <> 'ANULADA')::float "Enviado a facturar", sum(total_facturado) FILTER (WHERE estado = 'FACTURADA')::float "Facturado",
      sum(diferencia) FILTER (WHERE estado = 'FACTURADA')::float "Diferencia", sum(total) FILTER (WHERE estado IN ('EMITIDA','EN_REVISION','OBSERVADA'))::float "Pendiente",
      round(avg(dias_atencion), 1)::float "Atención promedio (días)", round(avg(dias_retiro_a_emision), 1)::float "Retiro→emisión promedio (días)"
    FROM liq.v_seguimiento WHERE ${f.where} GROUP BY 1 ORDER BY 3 DESC NULLS LAST`, f.params);

  const wb = XLSX.utils.book_new();
  const hoja = (rows, nombre, vacio) => {
    const ws = rows.length ? XLSX.utils.json_to_sheet(rows, { cellDates: true, dateNF: 'dd/mm/yyyy' }) : XLSX.utils.aoa_to_sheet([[vacio]]);
    if (rows.length) ws['!cols'] = Object.keys(rows[0]).map((k) => ({ wch: Math.max(10, Math.min(40, k.length + 2)) }));
    if (rows.length) ws['!autofilter'] = { ref: ws['!ref'] };
    XLSX.utils.book_append_sheet(wb, ws, nombre);
  };
  hoja(res, 'Resumen por cliente', 'Sin datos');
  hoja(seg, 'Seguimiento', 'Sin liquidaciones en el periodo');
  hoja(fac, 'Facturas', 'Sin facturas en el periodo');
  hoja(ev, 'Bitácora', 'Sin eventos');
  XLSX.utils.book_append_sheet(wb, XLSX.utils.aoa_to_sheet([
    ['Historial de liquidaciones y facturación'], ['Periodo de emisión', `${f.desde} a ${f.hasta}`], ['Cliente', f.cliente || 'Todos'],
    ['Incluye pruebas', f.pruebas ? 'Sí' : 'No'], ['Generado', new Date().toLocaleString('es-PE', { timeZone: 'America/Lima' })], [],
    ['Días de atención', 'Fecha de la factura menos fecha de emisión de la liquidación'],
    ['Diferencia', 'Total facturado menos total liquidado (si una factura agrupa varias liquidaciones, se reparte en proporción)'],
    ['Montos', 'En USD; los sobrecostos del puerto facturados en soles van en las columnas "S/" y en su propia factura en PEN']]), 'Filtros');
  const buf = XLSX.write(wb, { type: 'buffer', bookType: 'xlsx' });
  return new Response(buf, { headers: {
    'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'content-disposition': `attachment; filename="historial_${f.desde}_${f.hasta}.xlsx"`,
  } });
}
