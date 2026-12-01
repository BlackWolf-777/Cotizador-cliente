import { q } from '@/lib/db';
import { fail } from '@/lib/api';

// Descarga el XML UBL 2.1 de una factura emitida desde el cotizador
export async function GET(req) {
  const id = Number(new URL(req.url).searchParams.get('id'));
  const [f] = await q('SELECT numero, xml FROM liq.factura WHERE id = $1', [id]);
  if (!f?.xml) return fail('Esta factura no tiene XML (se registró sin emitirla desde el cotizador)', 404);
  return new Response(f.xml, { headers: { 'content-type': 'application/xml; charset=utf-8',
    'content-disposition': `attachment; filename="20999999990-01-${f.numero}.xml"` } });
}
