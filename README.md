<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="iconos-svg/app/icono-app-con-nombre-light.svg">
    <source media="(prefers-color-scheme: light)" srcset="iconos-svg/app/icono-app-con-nombre.svg">
    <img src="iconos-svg/app/icono-app-con-nombre-light.svg" alt="Apolo Music" height="84" />
  </picture>
</p>

<h1 align="center">Apolo Music</h1>

<p align="center">
  <a href="https://github.com/RicardoSync/Apolo-Music/releases/latest">
    <img src="https://img.shields.io/github/v/release/RicardoSync/Apolo-Music?label=Descargar%20APK&color=FA243C&style=for-the-badge" alt="Descargar última versión APK" />
  </a>
  <a href="https://whatsapp.com/channel/0029Vb9djFBHVvTZLep5at0k">
    <img src="https://img.shields.io/badge/Canal%20de%20WhatsApp-Unirme-25D366?style=for-the-badge&logo=whatsapp&logoColor=white" alt="Canal Oficial de WhatsApp" />
  </a>
</p>

<p align="center">
  Reproductor de música para Android con estética inspirada en Apple Music, reproducción continua en segundo plano, controles en pantalla de bloqueo y letras sincronizadas animadas.
</p>

<p align="center">
  Desarrollado por <strong>Ing. Richard García Escobedo</strong> · <strong><a href="https://softwarescobedo.com.mx">Software Escobedo</a></strong> (<code>softwarescobedo.com.mx</code>)
</p>

---

## Características Principales

- **Diseño fluido estilo Apple Music**: Interfaz oscura con barra de mini-reproductor translúcida, paleta de colores dinámica extraída automáticamente de la portada del álbum y transiciones suaves.
- **Reproducción en segundo plano**: Servicio de audio persistente que mantiene la música sonando incluso al cerrar o deslizar la aplicación desde las apps recientes.
- **Widget de pantalla de bloqueo y notificaciones**: Integración nativa con `MediaSession` de Android que muestra la portada del álbum, barra de progreso y controles de reproducción (Anterior, Reproducir/Pausar, Siguiente) directamente en la pantalla de bloqueo y la barra de notificaciones.
- **Letras sincronizadas estilo Apple Music**: Animación fluida a 60 fps con desenfoque progresivo en líneas inactivas, iluminación y elevación palabra por palabra / sílaba por sílaba, indicador animado para pausas instrumentales, desplazamiento interactivo (toca cualquier línea para saltar a ese momento), ajuste de desfase (`-0.1s` / `+0.1s`) y traducción integrada.
- **Descargas offline y Perfiles aislados**: Crea múltiples perfiles locales en el mismo dispositivo (por ejemplo, *Ing. Escobedo* y *Familia*). Cada perfil guarda sus propias canciones, portadas y letras en almacenamiento completamente separado; un perfil nunca ve ni reproduce las descargas guardadas en otro perfil.
- **Cola inteligente y Radio**: Reproducción continua con sugerencias automáticas al escuchar una canción individual, modo aleatorio y repetición.
- **Gestos intuitivos**: Desliza de arriba hacia abajo en la pantalla de reproducción para minimizarla suavemente hacia el mini-reproductor.

---

## Telemetría: Qué, Cómo y Por Qué

Apolo Music integra telemetría ligera y anónima orientada a mejorar la calidad del reproductor.

- **¿Para qué se usa?**
  Para conocer el nivel de adopción real de la aplicación, medir el tiempo efectivo de reproducción frente al tiempo de uso en pantalla, identificar las regiones donde más se utiliza Apolo y detectar patrones de uso (modo online vs. offline) que guíen futuras mejoras de rendimiento y estabilidad.
- **¿Cómo funciona?**
  Al abrir la aplicación por primera vez se genera un identificador aleatorio local (`client_id` UUID) que no contiene datos personales (no solicita correo, teléfono ni cuenta). De forma periódica y no bloqueante (al abrir la app, al cambiar de pista, cada 60 segundos mientras está activa o al pasar a segundo plano), la app envía un resumen ligero en JSON por HTTPS al servidor de Software Escobedo, el cual resuelve la ubicación aproximada (ciudad/país/ISP) exclusivamente a partir de la dirección IP pública de conexión. Si el dispositivo no tiene internet, el envío se omite de manera silenciosa sin afectar la reproducción offline.
- **¿Por qué la incluimos?**
  Porque al ser un reproductor independiente sin cuentas ni servidores de terceros, contar con métricas agregadas de uso y reproducción permite tomar decisiones técnicas basadas en datos reales (optimizar caché, soporte offline, consumo de batería y experiencia en cada región) manteniendo transparencia total con los usuarios.

---

## Cómo Funciona

1. **Exploración y Búsqueda**: La aplicación consulta el catálogo musical (Inicio, álbumes, artistas, playlists y búsqueda en tiempo real) sin necesidad de cuentas adicionales.
2. **Resolución y Reproducción de Audio**: Al seleccionar una pista, Apolo verifica primero si existe una copia descargada localmente; de lo contrario, resuelve el flujo de audio de alta calidad y lo entrega al reproductor nativo a través de un servicio en segundo plano (`audio_service` + `just_audio`).
3. **Controles del Sistema**: Cada cambio de pista publica metadatos completos (`MediaItem`: título, artista, álbum, duración y carátula en alta resolución) y el estado de reproducción (`PlaybackState`) al sistema operativo, habilitando el reproductor en pantalla de bloqueo, notificaciones y controles Bluetooth.
4. **Letras Sincronizadas**: Consulta en paralelo múltiples fuentes de letras sincronizadas (sílaba, palabra y línea), calcula la compensación perceptual de tiempo y anima la vista de letras en sincronía con el reloj del reproductor.

---

## Requisitos y Compilación

### Requisitos Previos

- **Flutter SDK** (`>= 3.14.0` / Dart SDK `^3.14.0`)
- **Android SDK** (API 24+ recomendado, Java 17)
- Un dispositivo Android o emulador configurado

### Instalación y Ejecución

```bash
# 1. Clonar el repositorio
git clone https://github.com/RicardoSync/Apolo-Music.git
cd Apolo-Music

# 2. Instalar dependencias
flutter pub get

# 3. Ejecutar en dispositivo conectado
flutter run

# 4. Compilar APK de producción (release)
flutter build apk --release
```

### Pruebas

```bash
flutter test
```

### Documentación Técnica

Consulta la documentación completa de la arquitectura (DTO, DAO, Controller, Views y configuración Android) en [docs/ARQUITECTURA_APP.md](docs/ARQUITECTURA_APP.md).

---

## Créditos y Reconocimientos

### Proyecto Base / Backend: `ytm-rs`

Apolo Music está basado y adaptado a partir de la investigación, lógica de backend, resolución de audio y sincronización de letras del proyecto open-source **[ytm-rs](https://github.com/grapedjuice/ytm-rs)**, creado por **[grapedjuice](https://github.com/grapedjuice)** y su comunidad de colaboradores bajo licencia **GPL-3.0**.

- Repositorio oficial de `ytm-rs`: https://github.com/grapedjuice/ytm-rs

Todo el reconocimiento y agradecimiento a **grapedjuice** y a los contribuidores de `ytm-rs` por sentar las bases técnicas que hicieron posible este proyecto.

### Desarrollo y Diseño

- **Ing. Richard García Escobedo** — **Software Escobedo**

<p align="left">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="iconos-svg/logo-softwarescobedo-light.svg">
    <source media="(prefers-color-scheme: light)" srcset="iconos-svg/logo-softwarescobedo.svg">
    <img src="iconos-svg/logo-softwarescobedo-light.svg" alt="Software Escobedo" height="48" />
  </picture>
</p>

---

## Licencia

Este proyecto se distribuye bajo la licencia **GNU General Public License v3.0 (GPL-3.0)**, en concordancia con la licencia del proyecto base `ytm-rs`.
