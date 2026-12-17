import Link from 'next/link';
import { cookies } from 'next/headers';
import { q } from '@/lib/db';
import { perfilValido, puede } from '@/lib/perfil';
import Textos from './Textos';

export const dynamic = 'force-dynamic';
export const metadata = { title: 'Textos de la propuesta · Comercial' };

export default async function Page() {
  const edita = puede(perfilValido((await cookies()).get('perfil')?.value), 'comercial');
  const textos = await q('SELECT operacion, seccion, texto FROM tarifas.texto_propuesta ORDER BY seccion, orden, id');
  return (
    <>
      <p className="muted" style={{ margin: '0 0 6px' }}><Link href="/comercial">← Comercial</Link></p>
      <h1>Textos de la propuesta</h1>
      <p className="sub">Viñetas generales que salen en el PDF de todos los acuerdos: qué incluye el servicio, beneficios y condiciones.
        Las condiciones del servicio de aquí son las de partida: cada acuerdo las tiene por escrito y Comercial las ajusta al actualizarlo (las del acuerdo reemplazan a estas en su PDF).</p>
      <Textos inicial={textos} edita={edita} />
    </>
  );
}
