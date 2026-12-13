package com.nexodigital.pulsomusic

import android.content.Context
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Environment
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * v1.0.11 · Canales que Dart necesita aunque MainActivity no exista
 * (Android Auto arranca AudioService y el motor Flutter en segundo plano).
 *
 * Antes solo se registraban en MainActivity.configureFlutterEngine: en el
 * carro «apolo/storage» no existía, hasAccess() devolvía false aunque el
 * permiso SÍ estaba concedido, se pedía el permiso en una pantalla invisible
 * y el arranque de datos quedaba esperando hasta abrir la app en el teléfono.
 * MainActivity vuelve a registrar sus versiones (con Activity) encima.
 */
object HeadlessChannels {
    private var speech: DjSpeech? = null

    fun register(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        MethodChannel(messenger, "apolo/storage").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasAccess" -> result.success(hasStorageAccess(app))
                // Sin Activity no se puede abrir Ajustes: informa el estado real.
                "requestAccess" -> result.success(hasStorageAccess(app))
                "rescan" -> {
                    val paths = call.argument<List<String>>("paths").orEmpty()
                    if (paths.isNotEmpty()) {
                        MediaScannerConnection.scanFile(app, paths.toTypedArray(), null, null)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "apolo/network").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(networkStatus(app))
                // v1.0.13: espacio libre (Mezcla diaria del carro).
                "freeBytes" -> result.success(freeBytes(app))
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "apolo/widget").setMethodCallHandler { call, result ->
            if (call.method == "update") {
                ApoloWidgetProvider.save(
                    app,
                    call.argument<String>("title"),
                    call.argument<String>("artist"),
                    call.argument<Boolean>("playing") ?: false,
                    call.argument<String>("artPath")
                )
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        // v1.0.12: la versión instalada también sin pantalla. Antes este canal
        // solo existía en MainActivity: si Android Auto arrancaba la app, Dart
        // no podía leer PackageInfo, se quedaba con «1.0.0» (y versionCode 0)
        // y el motor reutilizado lo mostraba aunque luego se abriera la app.
        MethodChannel(messenger, "apolo/updater").setMethodCallHandler { call, result ->
            when (call.method) {
                "versionInfo" -> result.success(versionInfo(app))
                "canInstall" -> result.success(AppUpdater.canInstall(app))
                "openInstallSettings" -> {
                    AppUpdater.openInstallPermissionSettings(app)
                    result.success(null)
                }
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("ARG", "path requerido", null)
                    } else {
                        val main = android.os.Handler(android.os.Looper.getMainLooper())
                        Thread {
                            try {
                                AppUpdater.install(app, path)
                                main.post { result.success(true) }
                            } catch (e: Exception) {
                                main.post { result.error("INSTALL", e.message, null) }
                            }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
        speech?.shutdown()
        speech = DjSpeech(app, messenger)
    }

    /** MainActivity crea su propio DjSpeech: libera el del modo sin pantalla. */
    fun release() {
        speech?.shutdown()
        speech = null
    }

    /** versionName / versionCode reales del paquete instalado (PackageInfo). */
    fun versionInfo(context: Context): Map<String, Any?> {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION") info.versionCode.toLong()
        }
        return mapOf(
            "versionName" to info.versionName,
            "versionCode" to code,
            "sdkInt" to Build.VERSION.SDK_INT,
            "model" to "${Build.MANUFACTURER} ${Build.MODEL}"
        )
    }

    fun hasStorageAccess(context: Context): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            context.checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        }

    /** v1.0.13 · Bytes libres en el almacenamiento interno de la app. */
    fun freeBytes(context: Context): Long = try {
        android.os.StatFs(context.filesDir.path).availableBytes
    } catch (_: Throwable) {
        -1L
    }

    fun networkStatus(context: Context): Map<String, Boolean> {
        return try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val caps = cm.getNetworkCapabilities(cm.activeNetwork)
            val connected = caps != null &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            mapOf("connected" to connected, "metered" to cm.isActiveNetworkMetered)
        } catch (_: Exception) {
            mapOf("connected" to true, "metered" to false)
        }
    }
}
