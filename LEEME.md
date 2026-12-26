# El Trompo: pasos
1. Supabase > SQL Editor: pega y ejecuta `supabase/schema.sql` (una sola vez, en un proyecto nuevo).
2. Sube esta carpeta a GitHub e impórtala en Vercel.
3. En Vercel > Environment Variables:
   TELEGRAM_TOKEN, TELEGRAM_CHAT_ID, TELEGRAM_SECRET, AVISO_SECRET (inventa las dos claves, solo letras y números),
   SUPABASE_URL, SUPABASE_SERVICE_KEY (la service_role: nunca en la página ni en GitHub). Vuelve a desplegar.
4. Supabase > Database > Webhooks: tabla `pagos`, evento INSERT, POST a
   https://TU-APP.vercel.app/api/aviso con el header `x-secret` = AVISO_SECRET.
5. Conecta los botones (abre en el navegador, con tus datos):
   https://api.telegram.org/botTOKEN/setWebhook?url=https://TU-APP.vercel.app/api/telegram&secret_token=TELEGRAM_SECRET
6. Para ser admin: regístrate en la página (cuando esté) y en la tabla `jugadores` pon tu `es_admin` en true.

7. En `index.html` pon la URL y la clave anon de tu proyecto, y súbelo.
8. Supabase > Authentication > Providers > Email: desactiva "Confirm email".

Si ya habías ejecutado el SQL anterior, ejecuta solo las 3 últimas instrucciones de `schema.sql`.
Pendiente: verificar que el teléfono sea del jugador y recuperar clave olvidada.
