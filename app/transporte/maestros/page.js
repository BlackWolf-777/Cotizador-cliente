import { cookies } from 'next/headers';
import { q } from '@/lib/db';
import { puede, perfilValido } from '@/lib/perfil';
import Maestros from '@/components/tr/Maestros';

export const dynamic = 'force-dynamic';

export default async function Page() {
  const perfil = perfilValido((await cookies()).get('perfil')?.value);
  const supervisor = puede(perfil, 'accesos_cliente');
  const [clientes, direcciones, depositos, zonas, turnos, accesos] = await Promise.all([
    q(`SELECT id, razon_social, ruc::text FROM core.cliente WHERE activo AND tipo = 'CLIENTE' ORDER BY razon_social`),
    q(`SELECT d.id, d.nombre, d.direccion, d.zona, k.razon_social, k.ruc::text,
              (SELECT count(*)::int FROM tr.servicio s WHERE s.direccion_id = d.id) servicios
       FROM tr.direccion d JOIN core.cliente k ON k.id = d.cliente_id WHERE d.activo ORDER BY k.razon_social, d.direccion`),
    q(`SELECT codigo FROM tr.deposito WHERE activo ORDER BY codigo`),
    q(`SELECT codigo FROM tr.zona WHERE activo ORDER BY codigo`),
    q(`SELECT operacion, turno, orden, cupo_base FROM tr.turno ORDER BY operacion, orden`),
    supervisor ? q(`SELECT a.id, a.nombre, a.activo, a.creado_por, a.creado_en, k.razon_social FROM tr.acceso_cliente a
                    JOIN core.cliente k ON k.id = a.cliente_id ORDER BY a.activo DESC, k.razon_social`) : [],
  ]);
  return <Maestros clientes={clientes} direcciones={direcciones} depositos={depositos.map((x) => x.codigo)} zonas={zonas.map((x) => x.codigo)}
    turnos={turnos} accesos={accesos} editar={puede(perfil, 'transporte_maestros')} supervisor={supervisor} />;
}
