import Link from 'next/link';
import { q } from '@/lib/db';
import Editor from './Editor';

export const dynamic = 'force-dynamic';
export const metadata = { title: 'Actualizar acuerdo · Comercial' };

export default async function Page({ searchParams }) {
  const sp = await searchParams;
  // Acuerdos vigentes que pueden servir de base para uno nuevo (se copian sus conceptos)
  const bases = sp.nuevo ? await q(`SELECT t.id, c.razon_social, t.operacion, t.terminal, t.codigo FROM tarifas.tarifario t JOIN core.cliente c ON c.id = t.cliente_id
    WHERE t.vigente_desde <= current_date AND (t.vigente_hasta IS NULL OR t.vigente_hasta >= current_date) ORDER BY c.razon_social, t.operacion`) : [];
  return (
    <>
      <p className="muted" style={{ margin: '0 0 6px' }}><Link href="/comercial">← Comercial</Link></p>
      <Editor id={sp.id ? Number(sp.id) : null} nuevo={sp.nuevo ? { ruc: sp.ruc || '', razon: sp.razon || '' } : null} bases={bases} />
    </>
  );
}
