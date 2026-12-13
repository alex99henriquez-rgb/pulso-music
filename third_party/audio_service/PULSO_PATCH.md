# Parche de Pulso Music (v1.0.14)

Copia de audio_service 0.18.19 (MIT, ryanheise) con un cambio mínimo en Android:

- AudioServicePlugin.java: setMediaItem y setQueue usan UN solo hilo de fondo
  compartido y en orden (METADATA_EXECUTOR). El original creaba un
  Executors.newSingleThreadExecutor() nuevo en cada llamada y nunca lo cerraba:
  un hilo vivo extra por cada canción y por cada cambio de la cola nativa
  (que en v1.0.13 se publica en cada cambio de la cola adaptable). Además las
  dos tareas corrían a la vez compitiendo por el candado de AudioService.
- AudioService.java: la caché de metadatos es ConcurrentHashMap (antes HashMap
  escrito desde varios hilos).
