import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/pulso_brand.dart';
import '../app/pulso_services.dart';
import '../controller/spotify_account_controller.dart';
import '../dto/spotify_import_dto.dart';
import 'pulso/pulso_widgets.dart';
import 'spotify_import_view.dart';

const Color _spotifyGreen = Color(0xFF1DB954);

/// Sección "Spotify" de Cuentas conectadas (todo local en el teléfono).
class SpotifyAccountSection extends StatelessWidget {
  const SpotifyAccountSection({super.key});

  @override
  Widget build(BuildContext context) {
    final sp = PulsoServices.I.spotify;
    return ListenableBuilder(
      listenable: Listenable.merge([sp, PulsoServices.I.downloads]),
      builder: (context, _) => sp.connected ? _Connected(sp: sp) : _NotConnected(sp: sp),
    );
  }
}

Future<void> _openLogin(BuildContext context) => Navigator.of(context, rootNavigator: true).push(
      CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const _SpotifyLoginPage()),
    );

class _NotConnected extends StatelessWidget {
  final SpotifyAccountController sp;
  const _NotConnected({required this.sp});

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 140),
        children: [
          PulsoGlassCard(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x661DB954), Color(0x337C3AED)],
            ),
            padding: const EdgeInsets.all(22),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(CupertinoIcons.music_albums_fill, color: CupertinoColors.white, size: 34),
                SizedBox(height: 12),
                Text('Conecta tu cuenta de Spotify',
                    style: TextStyle(color: CupertinoColors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                SizedBox(height: 8),
                Text(
                  'Pulso leerá tus recientes, Me gusta, artistas y canciones top y tus playlists para '
                  'afinar Inicio, Mixes y DJ Pulso. Puedes importar y descargar tus Me gusta o Recientes en un toque.',
                  style: TextStyle(color: Color(0xD9FFFFFF), fontSize: 14.5, height: 1.35),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          PulsoGradientButton(
            label: 'Iniciar sesión en Spotify',
            icon: CupertinoIcons.person_crop_circle_fill,
            onPressed: () => _openLogin(context),
          ),
          const SizedBox(height: 12),
          PulsoGhostButton(
            label: 'Opción avanzada: pegar sp_dc o token',
            icon: CupertinoIcons.doc_on_clipboard,
            onPressed: () => _paste(context),
          ),
          if (sp.error != null) ...[
            const SizedBox(height: 16),
            Text(sp.error!, style: const TextStyle(color: PulsoBrand.coral, fontSize: 14)),
          ],
          const SizedBox(height: 26),
          const _PrivacyNote(),
        ],
      );

  Future<void> _paste(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Pegar sesión de Spotify'),
        content: Column(
          children: [
            const SizedBox(height: 8),
            const Text(
              'Pega el valor de la cookie sp_dc de open.spotify.com, o un token de acceso (Bearer). '
              'Se guarda solo en este teléfono.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            CupertinoTextField(controller: ctrl, placeholder: 'sp_dc=… o BQ…', maxLines: 3, autocorrect: false),
          ],
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Conectar')),
        ],
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    if (ok != true || text.trim().isEmpty) return;
    final done = await sp.connectWithPasted(text);
    if (done && context.mounted) showPulsoToast(context, 'Spotify conectado. Sincronizando…');
  }
}

class _Connected extends StatelessWidget {
  final SpotifyAccountController sp;
  const _Connected({required this.sp});

  @override
  Widget build(BuildContext context) {
    final last = sp.lastSync;
    return ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 140),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PulsoGlassCard(
            gradient: const LinearGradient(colors: [Color(0x551DB954), Color(0x22FFFFFF)]),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(CupertinoIcons.checkmark_seal_fill, color: _spotifyGreen, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        sp.accountName == null ? 'Spotify conectado' : 'Conectado como ${sp.accountName}',
                        style: const TextStyle(color: CupertinoColors.white, fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  sp.syncing
                      ? 'Sincronizando…'
                      : last == null
                          ? 'Aún no se ha sincronizado.'
                          : 'Última sincronización: ${last.day}/${last.month}/${last.year} '
                              '${last.hour.toString().padLeft(2, '0')}:${last.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
                ),
                Text(
                  '${sp.analyzed} canciones analizadas · ${sp.topArtists.length} artistas top · ${sp.playlists.length} playlists',
                  style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
                ),
                if (sp.error != null) ...[
                  const SizedBox(height: 8),
                  Text(sp.error!, style: const TextStyle(color: PulsoBrand.coral, fontSize: 13.5)),
                ],
                const SizedBox(height: 14),
                if (sp.needsLogin) ...[
                  PulsoGradientButton(
                    label: 'Renovar sesión',
                    icon: CupertinoIcons.arrow_clockwise,
                    onPressed: () => _openLogin(context),
                  ),
                  const SizedBox(height: 10),
                ],
                PulsoGradientButton(
                  label: 'Sincronizar ahora',
                  icon: CupertinoIcons.arrow_2_circlepath,
                  busy: sp.syncing,
                  onPressed: sp.sync,
                ),
              ],
            ),
          ),
        ),
        _ImportRow(sp: sp, kind: 'liked', title: 'Mis Me gusta', tracks: sp.liked),
        _ImportRow(sp: sp, kind: 'recent', title: 'Mis Recientes', tracks: sp.recent),
        if (sp.topArtists.isNotEmpty) ...[
          const PulsoSectionTitle('Tus artistas top en Spotify', subtitle: 'Ya están sumados a tus gustos y a DJ Pulso'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in sp.topArtists.take(24))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0x1A1DB954),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0x551DB954)),
                    ),
                    child: Text(a, style: const TextStyle(color: CupertinoColors.white, fontSize: 13)),
                  ),
              ],
            ),
          ),
        ],
        if (sp.topTracks.isNotEmpty) ...[
          const PulsoSectionTitle('Tus canciones top'),
          for (final t in sp.topTracks.take(10)) _SpRow(t),
        ],
        if (sp.playlists.isNotEmpty) ...[
          const PulsoSectionTitle('Tus playlists', subtitle: 'Toca una para importarla'),
          for (final p in sp.playlists)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context, rootNavigator: true).push(CupertinoPageRoute<void>(
                builder: (_) => SpotifyImportView(
                  ytmDao: PulsoServices.I.ytm,
                  playlists: PulsoServices.I.playlists,
                  player: PulsoServices.I.player,
                  downloads: PulsoServices.I.downloads,
                  source: ImportSource.spotify,
                  initialLink: 'https://open.spotify.com/playlist/${p.id}',
                ),
              )),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Row(
                  children: [
                    const Icon(CupertinoIcons.music_note_list, color: _spotifyGreen, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: CupertinoColors.white, fontSize: 15)),
                    ),
                    Text('${p.total}', style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 13)),
                    const SizedBox(width: 6),
                    const Icon(CupertinoIcons.chevron_right, color: Color(0x66FFFFFF), size: 15),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PulsoGhostButton(
            label: 'Desconectar cuenta',
            icon: CupertinoIcons.power,
            color: PulsoBrand.coral,
            onPressed: () => showCupertinoDialog<void>(
              context: context,
              builder: (ctx) => CupertinoAlertDialog(
                title: const Text('¿Desconectar Spotify?'),
                content: const Text(
                    'Se borran la cookie, el token y lo sincronizado. Tus playlists importadas, descargas y gustos se quedan.'),
                actions: [
                  CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
                  CupertinoDialogAction(
                    isDestructiveAction: true,
                    onPressed: () {
                      Navigator.pop(ctx);
                      sp.disconnect();
                    },
                    child: const Text('Desconectar'),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: _PrivacyNote()),
      ],
    );
  }
}

class _ImportRow extends StatelessWidget {
  final SpotifyAccountController sp;
  final String kind;
  final String title;
  final List<SpotifyTrackDto> tracks;
  const _ImportRow({required this.sp, required this.kind, required this.title, required this.tracks});

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) return const SizedBox.shrink();
    final busy = sp.importing == kind;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PulsoSectionTitle(title, subtitle: '${tracks.length} canciones'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: PulsoGradientButton(
            label: busy
                ? 'Buscando ${sp.importDone}/${sp.importTotal} (${sp.importFound} encontradas)'
                : 'Importar y descargar $title'.replaceFirst('Mis ', 'mis '),
            icon: CupertinoIcons.arrow_down_circle_fill,
            busy: busy,
            onPressed: sp.importing != null
                ? null
                : () async {
                    final pl = await sp.importAndDownload(kind);
                    if (!context.mounted) return;
                    showPulsoToast(
                      context,
                      pl == null
                          ? 'No encontramos esas canciones en el catálogo'
                          : '«${pl.name}» guardada en Biblioteca y descargando',
                    );
                  },
          ),
        ),
        for (final t in tracks.take(5)) _SpRow(t),
      ],
    );
  }
}

class _SpRow extends StatelessWidget {
  final SpotifyTrackDto t;
  const _SpRow(this.t);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
        child: Row(
          children: [
            const Icon(CupertinoIcons.music_note, color: Color(0x99FFFFFF), size: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: CupertinoColors.white, fontSize: 14.5)),
                  Text(t.artists.join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12.5)),
                ],
              ),
            ),
          ],
        ),
      );
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();

  @override
  Widget build(BuildContext context) => const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(CupertinoIcons.lock_fill, color: Color(0x99FFFFFF), size: 16),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Tu sesión de Spotify (cookie sp_dc y token) se guarda solo en este teléfono, en el '
              'almacenamiento privado de Pulso Music. No se envía a ningún servidor de Pulso ni se '
              'incluye en los respaldos. Pulso Music no está afiliado a Spotify.',
              style: TextStyle(color: Color(0x99FFFFFF), fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      );
}

/// WebView de open.spotify.com: captura el token Bearer que usa el
/// reproductor web (y la cookie sp_dc) y conecta la cuenta.
class _SpotifyLoginPage extends StatefulWidget {
  const _SpotifyLoginPage();

  @override
  State<_SpotifyLoginPage> createState() => _SpotifyLoginPageState();
}

class _SpotifyLoginPageState extends State<_SpotifyLoginPage> {
  late final WebViewController _web;
  Timer? _poll;
  bool _done = false;
  int _progress = 0;

  static const _ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  // Engancha fetch/XHR para leer el encabezado Authorization del reproductor
  // web, y lee el token de la sesión si la página lo trae embebido.
  static const _hook = r'''
(function(){
  function send(h){ try{ if(h && /^Bearer\s+\S{40,}/i.test(String(h))) PulsoToken.postMessage(String(h)); }catch(e){} }
  try{ var s=document.getElementById('session'); if(s){ var j=JSON.parse(s.textContent||'{}'); if(j.accessToken && !j.isAnonymous) send('Bearer '+j.accessToken); } }catch(e){}
  if(window.__pulsoHook) return; window.__pulsoHook=1;
  var of=window.fetch;
  window.fetch=function(i,o){
    try{
      var v=null, h=o&&o.headers;
      if(h){ v=(typeof Headers!=='undefined' && h instanceof Headers)? h.get('authorization') : (h['authorization']||h['Authorization']); }
      if(!v && typeof Request!=='undefined' && i instanceof Request) v=i.headers.get('authorization');
      send(v);
    }catch(e){}
    return of.apply(this, arguments);
  };
  var os=XMLHttpRequest.prototype.setRequestHeader;
  XMLHttpRequest.prototype.setRequestHeader=function(k,v){ try{ if(String(k).toLowerCase()==='authorization') send(v); }catch(e){} return os.apply(this, arguments); };
})();
''';

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_ua)
      ..setBackgroundColor(PulsoBrand.base)
      ..addJavaScriptChannel('PulsoToken', onMessageReceived: (m) => _onToken(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageStarted: (_) => _inject(),
        onPageFinished: (_) => _inject(),
      ))
      ..loadRequest(Uri.parse(SpotifyAccountController.webUrl));
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _inject());
  }

  void _inject() {
    if (_done) return;
    _web.runJavaScript(_hook).catchError((_) {});
  }

  Future<void> _onToken(String bearer) async {
    if (_done) return;
    final cookie = await SpotifyAccountController.readWebViewCookies();
    // Solo cuando ya hay sesión iniciada (cookie sp_dc): el token anónimo no sirve.
    if (cookie == null || SpotifyAccountController.spDcFrom(cookie) == null || _done) return;
    _done = true;
    _poll?.cancel();
    final ok = await PulsoServices.I.spotify.connect(token: bearer, cookie: cookie);
    if (!mounted) return;
    Navigator.of(context).pop();
    if (ok) showPulsoToast(context, 'Spotify conectado. Sincronizando…');
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        backgroundColor: PulsoBrand.base,
        navigationBar: CupertinoNavigationBar(
          middle: const Text('Spotify'),
          backgroundColor: const Color(0xD90E0E16),
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cerrar'),
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              if (_progress < 100)
                SizedBox(
                  height: 3,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: _progress / 100,
                    child: Container(color: _spotifyGreen),
                  ),
                ),
              Container(
                width: double.infinity,
                color: const Color(0xFF14141C),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: const Text(
                  'Inicia sesión. Cuando veas tu inicio de Spotify, toca cualquier playlist si no se conecta solo.',
                  style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 12.5),
                ),
              ),
              Expanded(child: WebViewWidget(controller: _web)),
            ],
          ),
        ),
      );
}
