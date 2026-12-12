-- Envía el correo de recuperación de contraseña a la cuenta "Lulo".
-- Correr en modo "leer". El correo de la persona NO se imprime completo
-- (el registro del workflow es público): solo se muestra enmascarado.
-- El aviso lo manda Supabase Auth (POST /auth/v1/recover), igual que el botón
-- "¿Olvidaste tu contraseña?" de la app, y el enlace lleva a /auth/nueva-clave.

-- 1. Cuentas que coinciden con el nombre
select p.nombre, p.role, p.activo,
       regexp_replace(u.email, '^(.{2})[^@]*', '\1***') as correo
from public.profiles p
join auth.users u on u.id = p.id
where p.nombre ilike '%lulo%';

-- 2. Si hay exactamente una, pedir el correo de recuperación
create temp table _envio as
select net.http_post(
  url := 'https://qnumwwgadflkhvqvszzv.supabase.co/auth/v1/recover?redirect_to='
         || 'https%3A%2F%2Fhome-als.vercel.app%2Fauth%2Fnueva-clave',
  body := jsonb_build_object('email', lower(u.email)),
  headers := jsonb_build_object(
    'Content-Type', 'application/json',
    -- Llave pública (anon) de la app: la misma de src/environments
    'apikey', 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InFudW13d2dhZGZsa2h2cXZzenp2Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTA4MjMwNzAsImV4cCI6MjEwNjM5OTA3MH0.d0HpIuUXVWALruZlC5g00_lPktFmrEZv4xV69e9vz3Y'
  ),
  timeout_milliseconds := 10000
) as id
from public.profiles p
join auth.users u on u.id = p.id
where p.nombre ilike '%lulo%'
  and (select count(*) from public.profiles x where x.nombre ilike '%lulo%') = 1;

select case when count(*) = 1 then 'Solicitud enviada' else 'No se envió: no hay exactamente una cuenta "Lulo"' end as resultado
from _envio;

-- 3. Respuesta de Supabase Auth (200 = correo enviado)
select pg_sleep(4);
select r.status_code, left(coalesce(r.content, r.error_msg, ''), 200) as detalle
from net._http_response r
where r.id in (select id from _envio);
