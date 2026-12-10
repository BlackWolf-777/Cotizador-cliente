import { cookies } from 'next/headers';
import { puede } from '@/lib/perfil';
import Vacios from '@/components/tr/Vacios';

export const dynamic = 'force-dynamic';

export default async function Page() {
  const perfil = (await cookies()).get('perfil')?.value;
  return <Vacios operar={puede(perfil, 'transporte_operar')} />;
}
