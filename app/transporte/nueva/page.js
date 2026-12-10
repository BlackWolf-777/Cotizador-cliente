import { cookies } from 'next/headers';
import { puede } from '@/lib/perfil';
import Solicitud from '@/components/tr/Solicitud';

export const dynamic = 'force-dynamic';

export default async function Page() {
  const perfil = (await cookies()).get('perfil')?.value;
  if (!puede(perfil, 'transporte_solicitar')) return <div className="alert info">Tu perfil no registra solicitudes de transporte (lo hace el ejecutivo de servicios).</div>;
  return <Solicitud />;
}
