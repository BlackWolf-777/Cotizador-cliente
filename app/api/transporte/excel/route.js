import * as XLSX from 'xlsx';
import { q } from '@/lib/db';
import { contexto, COLS_SERVICIO, hoyLima } from '@/lib/tr';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const ddmm = (d) => (d ? String(d).slice(0, 10).split('-').reverse().join('/') : '');
const hora = (t) => (t ? new Date(t).toLocaleString('en-GB', { timeZone: 'America/Lima', day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' }).replace(',', '') : '');
const ESTADO = { POR_CONFIRMAR: 'Por confirmar (sin cupo)', REGISTRADO: 'Registrado', ASIGNADO: 'Asignado', RETIRADO: 'Retirado',
  EN_PLANTA: 'En planta', SALIO_PLANTA: 'Salió de planta', ENTREGADO: 'Entregado', CANCELADO: 'Cancelado' };

// Excel de servicios. Las primeras 16 columnas son las mismas que descarga Carcool (para la transición);
// luego el estado, la placa, el conductor y la hora de cada hito.
//   ?desde=&hasta=&op=IMPO|EXPO   o   ?vista=vacios
export async function GET(req) {
  const ctx = await contexto(req);
  if (ctx.error) return new Response(ctx.error, { status: 401 });
  const p = Object.fromEntries(new URL(req.url).searchParams);
  const solo = ctx.portal ? ctx.cliente_id : null;
  const desde = p.desde || hoyLima(), hasta = p.hasta || desde;
  const filas = p.vista === 'vacios'
    ? await q(`SELECT ${COLS_SERVICIO} FROM tr.v_vacios_pendientes WHERE ($1::int IS NULL OR cliente_id = $1) ORDER BY dias_a_sobreestadia NULLS LAST`, [solo])
    : await q(`SELECT ${COLS_SERVICIO} FROM tr.v_servicio v JOIN tr.turno t USING (operacion, turno)
               WHERE fecha_cita BETWEEN $1::date AND $2::date AND ($3::text = '' OR operacion = $3) AND ($4::int IS NULL OR cliente_id = $4)
               ORDER BY fecha_cita, t.orden, cliente, bk, contenedor`, [desde, hasta, p.op || '', solo]);

  const aoa = [[
    '#RQ', 'BL/Booking', 'Fecha (cita)', 'Cliente', 'Facturar a', 'Direccion', 'Zona', 'Contenedor', 'Tamano', 'Tipo de carga',
    'Sobre estadia', 'Deposito de retiro', 'Deposito de entrega', 'Resguardo', 'Registrado por', 'Creado el',
    'Operación', 'Estado', 'Placa', 'Conductor', 'Asignado', 'Retiro', 'Llegada a planta', 'Salida de planta',
    'Entrega / devolución', 'Horas en planta', 'Días a sobreestadía', 'Referencia', 'Comentarios']];
  for (const s of filas) aoa.push([
    s.id, s.bk, `${ddmm(s.fecha_cita)} ${s.turno === 'TARDE' ? 'TARDE' : s.turno}`, s.cliente, s.facturar_a, s.direccion, s.zona, s.contenedor || '',
    s.tamano, s.tipo_carga, ddmm(s.fecha_sobreestadia), s.deposito_retiro || '', s.deposito_entrega || '', s.resguardo ? 'SI' : 'NO',
    s.registrado_por || '', hora(s.creado_en),
    s.operacion, ESTADO[s.estado] || s.estado, s.placa || '', s.conductor || '', hora(s.asignado), hora(s.retirado), hora(s.en_planta),
    hora(s.salio_planta), hora(s.entregado), s.horas_en_planta != null ? Number(s.horas_en_planta) : '', s.dias_a_sobreestadia ?? '',
    s.referencia || '', s.comentarios || '']);
  const ws = XLSX.utils.aoa_to_sheet(aoa);
  ws['!cols'] = aoa[0].map((h, i) => ({ wch: [8, 18, 17, 34, 9, 44, 16, 13, 20, 14][i] || 15 }));
  ws['!autofilter'] = { ref: `A1:${XLSX.utils.encode_col(aoa[0].length - 1)}${aoa.length}` };
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, p.vista === 'vacios' ? 'Vacios pendientes' : 'Servicios');
  const nombre = p.vista === 'vacios' ? `Vacios_pendientes_${hoyLima()}.xlsx`
    : `Transporte_${p.op || 'todos'}_${desde}${hasta !== desde ? '_' + hasta : ''}.xlsx`;
  return new Response(XLSX.write(wb, { type: 'buffer', bookType: 'xlsx' }), {
    headers: { 'content-type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'content-disposition': `attachment; filename="${nombre}"` } });
}
