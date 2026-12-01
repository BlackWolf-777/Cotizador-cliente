'use client';
import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { PERFILES } from '@/lib/perfil';

const setCookie = (k, v) => { document.cookie = `${k}=${encodeURIComponent(v)}; path=/; max-age=31536000; samesite=lax`; };

// Selector de perfil del piloto (sin contraseña). Luego lo reemplaza el inicio de sesión corporativo.
export default function Perfil({ perfil }) {
  const router = useRouter();
  const [usuario, setUsuario] = useState('');
  useEffect(() => {
    try {
      const c = decodeURIComponent(document.cookie.match(/(?:^|; )usuario=([^;]*)/)?.[1] || '');
      const u = localStorage.getItem('usuario') || c;
      if (u && !localStorage.getItem('usuario')) localStorage.setItem('usuario', u);
      setUsuario(u);
      if (u) setCookie('usuario', u);
    } catch {}
  }, []);
  return (
    <div className="perfil">
      <label className="f">Perfil (piloto)
        <select value={perfil} onChange={(e) => { setCookie('perfil', e.target.value); router.refresh(); }}>
          {Object.entries(PERFILES).map(([k, v]) => <option key={k} value={k}>{v.nombre}</option>)}
        </select></label>
      <label className="f">Tu nombre
        <input value={usuario} placeholder="Ej. Ana Torres" onChange={(e) => {
          setUsuario(e.target.value); setCookie('usuario', e.target.value);
          try { localStorage.setItem('usuario', e.target.value); } catch {}
        }} /></label>
      <small className="muted">{PERFILES[perfil].desc}. Sin contraseña mientras dura el piloto.</small>
    </div>
  );
}
