import { cookies } from 'next/headers';
import { puede } from '@/lib/perfil';
import Programacion from '@/components/tr/Programacion';

export const dynamic = 'force-dynamic';

export default async function Page() {
  const perfil = (await cookies()).get('perfil')?.value;
  return (
    <>
      {!puede(perfil, 'transporte_operar') && <div className="alert info">Confirmar, asignar y registrar el avance lo hace el perfil Transporte (o Supervisor). Tú puedes reprogramar o cancelar.</div>}
      <Programacion operar={puede(perfil, 'transporte_operar')} gestionar={puede(perfil, 'transporte_reprogramar')} />
    </>
  );
}
