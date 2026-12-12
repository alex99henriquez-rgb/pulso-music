# pulso-music-sync

Worker independiente de Cloudflare para la **Cuenta en la nube (opcional)** de Pulso Music.
Base de datos D1 propia: `pulso_music_sync`. No comparte nada con otros proyectos.

URL: https://pulso-music-sync.fmmseguimiento.workers.dev

| Método | Ruta | Descripción |
|---|---|---|
| GET | `/api/health` | `{ ok: true }` |
| POST | `/api/auth/register` | `{ email, password, name? }` → token de sesión |
| POST | `/api/auth/login` | `{ email, password }` → token de sesión |
| POST | `/api/auth/logout` | Bearer → invalida la sesión |
| GET | `/api/sync` | Bearer → snapshot + `updated_at` |
| PUT | `/api/sync` | Bearer, `{ snapshot }` (máx. 5 MB) |
| DELETE | `/api/account` | Bearer, `{ password }` → borra cuenta y datos |
| POST | `/api/dj/tts` | `{ text, voiceId? }` (máx. 220 caracteres) → `audio/mpeg`; `X-Cache: HIT` si ya estaba en D1 (0 créditos), `MISS` si se generó con ElevenLabs y se guardó |

- Contraseñas: PBKDF2-SHA256 (100 000 iteraciones, salt aleatorio por usuario). Nunca en texto plano.
- Sesiones: token aleatorio de 32 bytes; en D1 solo se guarda su SHA-256. Duran 180 días.
- Límite de intentos de login/registro por IP (+correo) cada 15 minutos.
- El snapshot nunca guarda audio ni cookies/tokens de Google o Spotify (se filtran en el servidor).

```bash
npm install
npx wrangler d1 execute pulso_music_sync --remote --file=schema.sql
npx wrangler deploy
```

- Voz del DJ: secreto `ELEVENLABS_API_KEY` (`npx wrangler secret put ELEVENLABS_API_KEY`). Voz permitida: Sofía – Confianza & Calidez (`b2htR0pMe28pYwCY9gnP`). Las frases quedan en la tabla `dj_tts_cache` para no volver a gastar; máx. 60 frases nuevas por IP cada 15 min.
