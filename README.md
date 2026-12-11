<p align="center">
  <img src="assets/branding/pulso-music-icon-512.png" alt="Pulso Music" width="120" />
</p>

<h1 align="center">Pulso Music</h1>

<p align="center">
  <strong>Tu música, a tu ritmo.</strong><br/>
  Reproductor para Android con DJ mezclador, importador de playlists, descargas sin conexión,
  letras sincronizadas y estadísticas de escucha. Sin anuncios.
</p>

<p align="center">
  <a href="https://github.com/alex99henriquez-rgb/pulso-music/releases/latest">
    <img src="https://img.shields.io/github/v/release/alex99henriquez-rgb/pulso-music?label=Descargar%20APK&color=FF2D55&style=for-the-badge&logo=android&logoColor=white" alt="Descargar APK" />
  </a>
  <img src="https://img.shields.io/badge/Android-7.0%2B-0A0A0F?style=for-the-badge&logo=android&logoColor=3DDC84" alt="Android 7.0+" />
  <img src="https://img.shields.io/badge/Licencia-GPL--3.0-7C3AED?style=for-the-badge" alt="Licencia GPL-3.0" />
</p>

---

## Novedades en v1.0.1

1. **Reproducción y descargas sin `HTTP 403`.** Pulso prueba cada stream a fondo (inicio y parte profunda del archivo) antes de usarlo. Si un cliente de YouTube falla, cambia a otro o a HLS, y el proxy renueva la URL a mitad de canción. Así el audio no se congela y adelantar funciona. Las cookies de la cuenta **nunca** se usan para `/player` ni para googlevideo.
2. **Descargas en lote estables.** Máximo 2 descargas a la vez, una pausa de 400 ms entre ellas y 3 reintentos con espera creciente. Si sale el `!` rojo, tócalo para reintentar esa canción; también está el botón «Reintentar fallidas».
3. **Varias cuentas de YouTube Music y de Spotify.** Hay una vista «Todas» que junta las cuentas sin duplicados y suma las frecuencias. Incluye «Agregar otra cuenta», «Sincronizar todas», y sincronizar o desconectar cada cuenta por separado.
4. **Historial completo de YouTube Music.** Lee hasta 2000 canciones en vez de 50. Puedes elegir «Más escuchadas», «Historial completo» o «Me gusta», y usar «Descargar todas» o «Reproducir todas».
5. **Mixes personalizados de verdad.** «Seleccionado para ti» usa tus artistas y canciones reales y se actualiza apenas sincronizas o guardas artistas.
6. **Descarga inteligente.** Baja sola las canciones que escuchaste de verdad (≥ 75 % en 2 días distintos), cada una una sola vez. Tiene opciones de «Solo por Wi-Fi», límite de espacio (pausa la cola, nunca borra), pausar, reanudar y reintentar. Lo que no se puede bajar queda marcado como «No disponible sin conexión».
7. **DJ renovado.** El botón grande «Empezar DJ» en Inicio arma tu mezcla con favoritas, canciones olvidadas y descubrimientos. No repite canciones y evita el mismo artista seguido. En modo sin conexión usa solo tus descargas y te avisa si hay poca variedad.
8. **«No me gusta» con «Deshacer».** Salta la canción, la quita del DJ y de futuras recomendaciones, y **no borra el archivo**.
9. **Importar playlists con revisión.** Las canciones se separan en «Confirmadas», «Por revisar» y «No encontradas», con título, artista y duración. Un remix, cover o versión en vivo nunca reemplaza solo a la versión de estudio. Al guardar se muestra por separado cuántas canciones entraron a la biblioteca y cuántas ya están disponibles sin conexión.
10. **Vista «Sin conexión».** Muestra el estado de las descargas, los controles de Descarga inteligente y portadas grandes.
11. **Perfil opcional.** Puedes tocar «Omitir por ahora» y Pulso usa el perfil «Mi perfil».
12. **Cuenta en la nube (opcional).** Respalda tus playlists, historial, gustos y ajustes. **Nunca** guarda audio ni cookies de Google o Spotify; la app guarda solo un token de sesión, nunca la contraseña. Se abre desde Inicio, Perfil y Ajustes.

## Lo nuevo de Pulso Music

1. **DJ Pulso**: sesiones infinitas por vibra (Energía, Chill, Nostalgia, Descubrimiento, Tus favoritas y Modo Fiesta) con botón «Cambiar vibra».
2. **Mezclador**: transición entre canciones de 0 a 12 segundos y presets Suave, Club, Radio y Sin mezcla.
3. **Importar playlist**: playlists y álbumes públicos de Spotify, playlists de Apple Music, YouTube / YouTube Music y listas de texto («Artista - Canción», una por línea), con progreso en vivo.
4. **Descargar automáticamente para escuchar sin conexión** al importar (interruptor que se recuerda).
5. **Conectar YouTube Music** (opcional): inicia sesión dentro de la app para leer tu historial y tus «Me gusta», mejorar las recomendaciones y descargarlos en un toque. La sesión se guarda solo en tu teléfono.
6. **Conectar Spotify** (opcional, 100 % local): inicia sesión en open.spotify.com dentro de la app (o pega tu cookie `sp_dc` / token); Pulso lee tus recientes, Me gusta, tops y playlists, los suma a tus gustos y a DJ Pulso, y puede importar y descargar tus Me gusta o Recientes.
7. **Me gusta / No me gusta** en el reproductor y en el menú de cada canción; «No me gusta» salta a la siguiente y deja de recomendarla. También puedes dejar de recomendar un artista.
8. **Motor de gustos**: canciones escuchadas completas (≥75%) suman afinidad, parciales (25–74%) son neutrales y las saltadas (<25% o <30 s) restan. Se usa en Inicio, Mixes, Radio y DJ Pulso.
9. **Tu Pulso**: minutos escuchados (total, 7 y 30 días), gráfica semanal, racha, top canciones, top artistas y resumen de cómo aprende Pulso.
10. **Búsqueda** con botón de descarga directa en cada canción (con progreso y marca de descargada) y caché de resultados.
11. **Cola reordenable**: arrastra para ordenar, desliza para quitar, «Similares» para radio infinita y «Limpiar siguientes».
12. **Velocidad** 0,75× / 1× / 1,25× / 1,5×, temporizador para dormir (5, 10, 15, 30, 45, 60, 90 min o al terminar la canción) y ecualizador.
13. **Respaldo .json** para exportar / importar playlists, favoritos, historial, ajustes, estadísticas y gustos.
14. **Elige tus artistas** al abrir por primera vez (y cuando quieras desde Inicio o Ajustes).
15. **Privacidad**: sin telemetría ni reportes a servidores externos; las sugerencias se envían como *issues* de GitHub.
16. Nueva identidad visual: modo oscuro profundo (#0A0A0F), degradado coral → fucsia → violeta y paneles de vidrio.

## Lo que ya traía Apolo Music (y se conserva)

- Reproducción en segundo plano con controles en notificación y pantalla de bloqueo (MediaSession).
- Letras sincronizadas palabra por palabra a 60 fps, traducción y editor de letras propias.
- Audio de alta calidad (AAC/Opus) con calidad separada para Wi-Fi y datos.
- Descargas sin conexión con perfiles independientes, música local y respaldo automático por carpeta.
- Mixes diarios, Radar, radio automática, widget y modo para Android Auto.

## Instalar

1. Descarga `Pulso-Music-vX.Y.Z.apk` desde [Releases](https://github.com/alex99henriquez-rgb/pulso-music/releases/latest).
2. Abre el archivo en tu Android y permite «Instalar apps desconocidas» para tu navegador o administrador de archivos.
3. Pulso Music se instala como app nueva (no reemplaza a Apolo Music; pueden convivir).
4. Las actualizaciones se revisan desde **Ajustes → Información y actualizaciones**.

## Compilar

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release   # requiere android/key.properties para firmar
```

En GitHub Actions, el flujo `release.yml` compila el APK firmado al publicar una etiqueta `v*` (o manualmente) usando los secretos `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` y `ANDROID_KEY_PASSWORD`.

## Créditos y licencia

Pulso Music es un *fork* de **[Apolo Music](https://github.com/RicardoSync/Apolo-Music)**, creado por
**Ing. Richard García Escobedo · Software Escobedo**, que a su vez se basa en
**[ytm-rs](https://github.com/grapedjuice/ytm-rs)** de grapedjuice y su comunidad.
Gracias a ellos por su trabajo publicado como software libre.

Pulso Music (Nexo Digital) se distribuye bajo la **GNU General Public License v3.0**; consulta [LICENSE](LICENSE) y [NOTICE.md](NOTICE.md).
Pulso Music no está afiliado a YouTube, Google, Spotify ni Apple. El contenido pertenece a sus respectivos dueños.
