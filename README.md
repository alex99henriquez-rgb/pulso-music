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

## Novedades en v1.0.10

versionCode: 21

1. **Voz humana para el DJ Pulso:** la voz robótica del teléfono se reemplaza por **Sofía – Confianza & Calidez** (ElevenLabs), una voz femenina cálida y natural.
2. **30 clips empaquetados** con la voz de Sofía (saludos de mañana/tarde/noche, cambios de vibra, favoritas, descubrimientos, éxitos olvidados, energía, chill, rap, regional, urbano y más; ~820 KB en total). Suenan al instante y sin internet.
3. **Frases personalizadas con tus artistas:** si una frase no está guardada, se genera al momento con ElevenLabs (a través del servidor propio de Pulso) y **se guarda para siempre** en el teléfono y en el servidor. La misma frase nunca vuelve a gastar créditos.
4. **Pre-caché inteligente:** mientras suena un set, el DJ deja lista la frase del siguiente para que al cambiar suene sin espera.
5. **Sin internet o con red lenta:** usa al instante el clip de Sofía de esa categoría. Nunca vuelve la voz robótica.
6. Mientras habla el DJ, la música baja suave (a ~22 %) y siempre vuelve a su volumen. Se mantienen los modos **Con voz**, **Solo texto** y **Silencioso**.

## Novedades en v1.0.9

versionCode: 20

1. **Android Auto con diseño propio:** tema oscuro con el violeta de Pulso y cuatro pestañas con ícono: **Inicio**, **Biblioteca**, **Sin conexión** y **DJ Pulso**.
2. **Inicio:** sección «DJ y tu vibra» (DJ Pulso, tus estaciones por estilo, «Con energía» y «Para relajarse»), «Volver a escuchar» y «Descubrimientos para ti», en tarjetas con portada.
3. **Biblioteca:** Me gusta, Recientes, Éxitos olvidados y tus playlists (cada una con «Reproducir playlist» y sus canciones).
4. **Sin conexión:** «Reproducir todo sin conexión» (en orden aleatorio) y tus descargas marcadas como descargadas.
5. **DJ Pulso:** Iniciar DJ, Cambiar vibra, estaciones de tus estilos y ánimos (Más prendido, Solo descubrimientos, Relajado, Éxitos olvidados), todo desde la pantalla del carro.
6. **Arte propio:** portadas con degradado e ícono para el DJ, descubrimientos, descargas, Me gusta, olvidados, recientes, ánimos y cada estilo, de modo que ninguna tarjeta queda vacía. Las canciones sin carátula usan el arte de su sección.
7. Se mantienen los botones Me gusta / No me gusta / Cambiar vibra de v1.0.8 y todo lo anterior.
8. Nota: en apps instaladas fuera de Play Store hay que activar «Fuentes desconocidas» en los ajustes para desarrolladores de Android Auto.

## Novedades en v1.0.8

versionCode: 19

1. **Botones personalizados en Android Auto (y en la notificación multimedia):** junto a Anterior / Play-Pausa / Siguiente aparecen **Me gusta**, **No me gusta** y **Cambiar vibra**.
2. **Me gusta** (`…action.LIKE`): alterna Me gusta en la canción actual (gustos, favoritos y la app se actualizan). El ícono sale relleno si la canción ya tiene Me gusta y en contorno si no, y cambia al instante en el carro.
3. **No me gusta** (`…action.DISLIKE`): marca la canción actual como No me gusta con la lógica de siempre de Pulso Music (no se vuelve a recomendar, sale de favoritos y de lo que viene) y salta a la siguiente canción.
4. **Cambiar vibra** (`…action.DJ_SWITCH_VIBE`): con el DJ Pulso activo hace la misma transición que el botón «Cambiar vibra» (baja suave el volumen, frase corta y salta al siguiente set) y va primero entre los botones nuevos. Sin DJ activo aparece al final como «DJ Pulso» y lo inicia.
5. La estrella de Favoritos de siempre se mantiene. Se mantiene todo lo de v1.0.7 (DJ por sets, autoplay ∞ sin conexión, Android Auto navegable).
6. Nota: en apps instaladas fuera de Play Store hay que activar «Fuentes desconocidas» en los ajustes para desarrolladores de Android Auto.

## Novedades en v1.0.7

versionCode: 18

1. **DJ Pulso rediseñado, vivo y amigable (estilo DJ de Spotify):** un orbe / anillo de luz animado que respira suave cuando suena música, pulsa más marcado cuando el DJ habla y cambia de colores con la vibra del set (Rap conciencia índigo/violeta, Regional ámbar/cobre, Energía magenta/coral, Noche chill azul/cian, Descubrimientos esmeralda/turquesa, Olvidados dorado/vino). La tarjeta «Empezar DJ» de Inicio lleva un mini orbe con la misma paleta.
2. **Sets temáticos de 4–5 canciones con motivo real:** «Arrancamos con lo que más repetís de …», «Ahora van 4 joyas nuevas en la línea de …», «Un respiro con éxitos que tenías olvidados», «Subimos el ritmo con tu lado más prendido», «Sesión de Rap conciencia / Regional…». Se arman con tus señales de gusto, historial, estilos reales, descubrimientos y éxitos olvidados, sin repetir canciones. La pantalla muestra el título del set, la frase del DJ en una burbuja de vidrio y el progreso («Canción 2 de 5 · Set de Rap conciencia»).
3. **«Cambiar vibra» en 1 toque:** botón flotante protagonista; baja el volumen suave, el DJ dice una frase corta distinta y salta enseguida a otro set, nunca al que acabas de saltar.
4. **Voz natural + ducking real + 3 modos:** muchas más frases en español cercano (sin repetir seguidas, según la hora y tu nombre/artistas). La voz del teléfono habla mientras la música baja suave y vuelve sola, y nunca se queda muda aunque la voz falle. Selector **Con voz / Solo texto / Silencioso**, guardado en preferencias.
5. **Pídele algo al DJ:** chips con tus estilos reales (Rap conciencia, Regional / Banda…) y accesos rápidos: Más prendido, Solo descubrimientos, Relajado, Éxitos olvidados, Sin repetir. Cambian al instante a un set de esa petición.
6. **Vista previa del set:** las canciones del set con portada, título, artista y una etiqueta de por qué entró (Tu favorita, Nueva para ti, Olvidada, Misma vibra); toca una para saltar a ella.
7. **Autoplay ∞ sin conexión:** al llegar al final de «A continuación» sin internet (o con la radio vacía), la cola sigue sola con tus descargadas y música local: nada que ya esté en la cola, nunca «No me gusta», misma vibra que la canción actual, afinidad aprendida y tope por artista. Si ya sonó todo lo descargado, recicla las más antiguas sin repetir las últimas 20.
8. **Android Auto:** Pulso Music aparece en la pantalla del carro con carpetas Recientes, Descargadas y Me gusta (canciones reales con portada y duración) y «DJ Pulso · Iniciar DJ». Al tocar una canción se reproduce con la cola de esa carpeta. Nota: en apps instaladas fuera de Play Store hay que activar «Fuentes desconocidas» en los ajustes para desarrolladores de Android Auto.
9. Se mantiene todo lo de v1.0.6 y anteriores (reproducción desde Buscar, Inicio, Perfil, Sin conexión y voz de Android).

## Novedades en v1.0.6

versionCode: 17

1. **«Mi Pollito Amarillito» (y otros videos «hechos para niños») ya se reproducen.** Causa: YouTube rechaza esos videos para VISIONOS y ANDROID_VR («This video is not available»), y los únicos clientes que responden (IOS y ANDROID) entregan URLs sin PO Token que googlevideo corta con 403 pasado el primer minuto (~1 MiB), así que la app rechazaba todos los candidatos y mostraba «No se pudo abrir el audio directo…». Ahora, cuando ningún cliente da audio completo, se busca OTRA subida de la misma canción (mismo título; mismo artista, o de otro canal con la misma duración ±5 s), se verifica y suena esa, con un aviso. Además, si el audio no abre en el reproductor, la cadena es directo → HLS → otra subida, y solo entonces el aviso de error. La etiqueta de calidad («OPUS HQ»…) ya no se arrastra de la canción anterior.
2. **Descubrimientos para ti:** bloque nuevo en Inicio con música NUEVA (radio de YouTube Music de tus artistas top) sin nada de tu historial, Me gusta, descargas ni «No me gusta»; rota con la sesión, la franja del día y el refresco, con tope por artista. Sin internet muestra lo último guardado, sin errores.
3. **Por estilo y vibra:** Inicio detecta tus estilos reales (Rap conciencia, Regional / Banda, Reggaetón / Urbano, Románticas, Rock, Electrónica, Chill; los artistas de nicho se agrupan por con quién los escuchas) y los estados de ánimo «Para relajarse» y «Con energía». Al tocar uno suena una estación coherente: tus canciones de ese estilo + similares nuevas, sin mezclar otros géneros.
4. **La cola «Siguiente» aprende de ti:** al reproducir una canción (Buscar, Inicio, Biblioteca o voz), las siguientes siguen la vibra de la actual, priorizan los artistas y canciones con más afinidad aprendida (escuchas completas, Me gusta), penalizan lo que sueles saltar, excluyen «No me gusta» y mezclan conocidas con descubrimientos nuevos.
5. **Sin conexión → «Límite de espacio»:** ya no se queda en `0 MB`: se suman los bytes reales de los archivos descargados (sin bloquear la pantalla), se actualiza al entrar y al terminar o borrar una descarga, y se muestra `XXX MB / 16 GB` o `X.XX GB / 16 GB`.
6. Se mantiene todo lo de v1.0.5 (voz, Perfil sin duplicados, Inicio dinámico).

## Novedades en v1.0.5

1. **Reproducir una canción encontrada en Buscar.** Desde la caja probé 5 búsquedas (canciones, videos y «sin filtros», en calidad alta, normal y ahorro): todas se resolvieron en menos de 1 segundo con el mismo buscador y resolvedor de la app, y el proxy local respondió 206 con el arranque y con un salto en la mitad. El fallo solo aparece en el teléfono, así que se endureció el camino que podía quedarse sin salida:
   - Una red lenta ya no descarta un stream bueno: antes, si el rango profundo de la prueba no llegaba en 3 segundos, se rechazaba y la canción fallaba. Ahora solo se rechaza una URL que googlevideo responde con 403/404/410.
   - El reintento ya no se salta el único cliente que sirve audio completo (VISIONOS) y intenta HLS primero. Antes se excluía ese cliente y el reintento no tenía salida.
   - Un cortón de red o un tiempo de espera ahora también se reintentan una vez (antes se mostraba «Sin conexión» sin reintentar).
   - El aviso de error dice qué falló (cliente, directo o HLS, motivo).
2. **Inicio limpio con 5 bloques personales:** chips filtrables (Todo, Sin conexión, DJ Pulso, Energía, Mixes, Éxitos olvidados), tarjeta «Empezar DJ», «Volver a escuchar» (grilla 3×2), «Selecciones rápidas» (5 filas, con punto verde en las descargadas) y «Éxitos olvidados» y «Tus Mixes» en carruseles horizontales. Se quitaron el saludo, los accesos rápidos y las secciones viejas apiladas.
3. **Sin solapamiento:** una canción que sale en «Volver a escuchar» no se repite en «Selecciones rápidas» ni en «Éxitos olvidados» (por id y por título + artista).
4. **Los chips filtran Inicio en vivo.** «Sin conexión» muestra solo canciones descargadas; «Éxitos olvidados» enfoca ese bloque; «Energía» prioriza pistas enérgicas (por título, artista y duración; no hay análisis de audio); «Mixes» enfoca tus mixes. Tocar el chip activo o «Todo» vuelve a la vista completa.
5. **Inicio dinámico según tu comportamiento.** Las canciones se sortean con pesos a partir de tus escuchas recientes, tus «Me gusta», la afinidad por artista y canción (que baja con los saltos tempranos), y excluyen «No me gusta». Cada sesión, franja del día (cada 6 horas) y pull-to-refresh sale una selección distinta, con un máximo de 2 canciones por artista.
6. **Tendencias y catálogo ahora viven en Explorar.** Inicio es 100 % personal.
7. 🎤 **Reproducción por voz de Android:** di «Hey Google, reproduce [canción] en Pulso Music» (intent `MEDIA_PLAY_FROM_SEARCH` y `playFromSearch` de la sesión de medios, compatible con Asistente y controles de Android Auto). Si la canción ya está descargada suena al instante; si no, se busca en YouTube Music y se reproduce el mejor resultado por la misma ruta corregida de Buscar. «Pon música en Pulso Music» reanuda o inicia el DJ Pulso. Funciona con la app cerrada (arranque en frío) o abierta.
8. **Perfil sin duplicados:** «Canciones que más repites» (y los totales de Perfil) ya no muestran la misma canción dos veces cuando tiene dos ids distintos: se fusionan por título + artista normalizados (sin tildes, mayúsculas, espacios ni «(Official Video)»), con la mejor portada y sin inflar el conteo si era la misma reproducción registrada dos veces. «Artistas que más escuchas» y «Tu Pulso» también normalizan el nombre del artista y la canción.
9. Se mantienen todas las funciones y correcciones anteriores.

versionName: 1.0.5 · versionCode: 16 · Firmada con la misma llave que v1.0.0 a v1.0.4 (se instala encima, sin desinstalar).

## Novedades en v1.0.4

1. **Corregido: YouTube Music no dejaba agregar más cuentas.** La página de login es `accounts.google.com`, y la app tomaba esa primera carga como si el usuario ya hubiera iniciado sesión. Si quedaba una cookie vieja, la capturaba al instante, cerraba el navegador y volvía a conectar la cuenta anterior. Ahora la primera carga no cuenta como login: una cookie vieja solo se acepta si el usuario pasó de verdad por el inicio de sesión de Google y volvió a YouTube Music. Además, el login pide elegir cuenta (`prompt=select_account`).
2. **Cuentas distintas con el mismo nombre.** Antes, si dos cuentas de Google tenían el mismo nombre, la nueva se fusionaba con la anterior y desaparecía. Ahora solo se fusionan si son la misma sesión.
3. **La limpieza de cookies ya no puede dejar colgado el botón «Agregar cuenta».** Si tarda más de 4 segundos, se continúa igual.
4. **Sin canciones repetidas en Inicio.** «Volver a escuchar», «Selecciones rápidas» y «Éxitos olvidados» ya no muestran la misma canción dos veces, aunque tenga otro ID pero el mismo título y artista (sin distinguir mayúsculas, tildes ni puntuación).
5. **Todos los «Me gusta» de Spotify.** Antes solo se traían los primeros 50. Ahora se leen de 50 en 50, hasta 2,000 canciones.
6. **Aviso de «Importar y descargar» de Spotify.** El aviso se cierra solo a los 3.5 segundos o al tocarlo. Debajo del botón se ve el progreso real: primero la búsqueda en el catálogo y después cuántas canciones se llevan descargadas. El aviso dice cuántas se pusieron a descargar o si ya estaban descargadas.
7. Se mantienen todas las funciones y correcciones anteriores, incluido el inicio de sesión de Spotify con Google.

versionName: 1.0.4 · versionCode: 15 · Firmada con la misma llave que v1.0.0 a v1.0.3 (se instala encima, sin desinstalar).

## Novedades en v1.0.3

1. **Corregido: «Continuar con Google» en Spotify.** Google mostraba «No puedes acceder — Es posible que no sean seguros este navegador o la app» porque el inicio de sesión de Spotify usaba un agente de Chrome de escritorio (Windows) dentro del navegador de Android. Ahora usa el mismo agente que el inicio de sesión de YouTube Music (Chrome para Android), que Google sí acepta.
2. **Conexión automática al volver de Google.** El login de Spotify abre directamente la página de inicio de sesión de Spotify. En cuanto aparece la cookie de sesión `sp_dc` al volver de Google a Spotify, la cuenta se conecta sola, sin esperar a que cargue el reproductor web. Después la sincronización obtiene el token con `sp_dc`.
3. **El flujo de Google se queda dentro de Pulso.** Las páginas http/https (Google y Spotify) siempre se abren en el mismo navegador interno, incluidas las ventanas emergentes (`target="_blank"` / `window.open`). Solo se bloquean los enlaces que intentan abrir otra app.
4. **Se lee la sesión en todos los sitios de Spotify** (open.spotify.com, accounts.spotify.com y www.spotify.com), por si la cookie quedó solo en uno de ellos.
5. Se mantienen todas las funciones y correcciones de v1.0.2.

versionName: 1.0.3 · versionCode: 14 · Firmada con la misma llave que v1.0.0, v1.0.1 y v1.0.2 (se instala encima, sin desinstalar).

## Novedades en v1.0.2

1. **Nuevo diseño #6 «YT Music + Vidrio adaptativo».** Fondo carbón profundo, superficies de vidrio translúcido con bordes finos, acentos violeta/fucsia suave y verde claro para «Descargado». Se conservan todas las funciones y datos.
2. **Inicio renovado.**
   - Encabezado con el logo de onda de Pulso Music, buscador rápido y perfil.
   - Chips de vidrio: Sin conexión, DJ Pulso, Energía y Mixes, más el acceso «Para ti».
   - Tarjeta translúcida «Empezar DJ» con botón de play.
   - «Volver a escuchar» en grilla de portadas cuadradas.
   - «Selecciones rápidas» en filas compactas, con punto verde «Descargado» y menú rápido.
3. **Barra inferior nueva:** Inicio · Explorar · Biblioteca · Tu Pulso. El mini-reproductor de vidrio con barra de progreso se mantiene encima.
4. **Reproductor a pantalla completa.**
   - Fila de píldoras de vidrio: Me gusta, No me gusta, Descargado/Descargar, Ecualizador y Temporizador.
   - Pestañas inferiores estilo YT Music: SIGUIENTE · LETRA · SIMILARES.
5. **Corregido: la carátula desaparecía y el fondo quedaba negro a mitad de canción.** El video de fondo (Canvas) seguía marcado como «listo» aunque fallara o se congelara, y la carátula seguía oculta. Ahora, si el video da error o deja de avanzar unos 6 segundos, se descarta y vuelven la carátula y el fondo. Esa canción no vuelve a intentar el Canvas en la sesión.
6. **Corregido: silencio después de pulsar DJ.** Un fundido de entrada de una carga anterior (por ejemplo, un crossfade que empezó justo antes) podía poner el volumen en 0 después de que la sesión del DJ ya había empezado. Ahora una carga vieja ya no toca el volumen, y una revisión de seguridad lo devuelve a 1 y reanuda la reproducción si quedó detenida sin motivo.
7. **Corregido: Spotify «no devolvió datos».**
   - Spotify cerró `get_access_token`. Ahora el token se renueva con `/api/token` y TOTP usando la cookie `sp_dc`.
   - Si `api.spotify.com` rechaza el token, se usa la API web (GraphQL pathfinder) para leer perfil, Me gusta, recientes y playlists.
   - El inicio de sesión de Spotify en el WebView usa un agente de Chrome de escritorio y permite contenido protegido, así ya no aparece «Reproducción deshabilitada».
   - En cuanto existe la cookie `sp_dc`, la cuenta se conecta sola.
   - Los errores muestran el código HTTP.
8. **«No me gusta» en una canción descargada.** Aparece el aviso «Se eliminará la descarga y no la volveremos a recomendar» con «Deshacer» durante 5 segundos. Si no lo deshaces, la descarga se borra al cerrarse el aviso. «Deshacer» cancela el borrado y restaura tu gusto.

9. **Corregido: «Agregar otra cuenta» se cerraba sola.** Antes de abrir el inicio de sesión de YouTube Music o Spotify (Conectar, Agregar otra cuenta o Reconectar), ahora se borran siempre las cookies, la caché y el almacenamiento del navegador interno. Las cuentas guardadas en Pulso no se tocan. Tampoco se capturan cookies que ya existían antes de abrir el login. Al desconectar la última cuenta de un proveedor también se limpian las cookies.
10. **Botones de «Cuentas conectadas» completos.** Ahora dicen «Agregar cuenta» y «Sincronizar», sin cortarse.
11. **Arranque más rápido de canciones online.** Siempre se usa primero el audio directo. HLS queda solo como último recurso, y si tarda más de 12 segundos en abrir se reintenta con audio directo en vez de quedarse en «Cargando canción…». Las pruebas de stream tienen un tiempo máximo de 3–4 segundos y se prueba primero el último cliente de InnerTube que funcionó rápido.
12. **Nueva sección «Éxitos olvidados» en Inicio.** Reúne favoritos antiguos y canciones que escuchaste varias veces hace tiempo, sin las recientes (las últimas 30 del historial de YouTube Music o las de los últimos 14 días) ni las marcadas «No me gusta». Tiene el subtítulo «De tus favoritos antiguos», un botón «Reproducir» y un chip «Éxitos olvidados».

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
