import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/pulso_brand.dart';
import '../dao/webview_session_dao.dart';
import '../app/pulso_services.dart';
import '../controller/spotify_account_controller.dart';
import '../dto/spotify_import_dto.dart';
import 'pulso/pulso_widgets.dart';
import 'spotify_import_view.dart';
import '../dao/spotify_login_policy.dart';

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
    return ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 140),
      children: [
        for (final d in sp.accounts) _SpAccountCard(sp: sp, d: d),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: PulsoGhostButton(
                  label: 'Agregar cuenta',
                  icon: CupertinoIcons.person_add_solid,
                  onPressed: () async {
                    await sp.beginAddAccount();
                    if (context.mounted) await _openLogin(context);
                  },
                ),
              ),
              if (sp.accounts.length > 1) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: PulsoGradientButton(
                    label: 'Sincronizar',
                    icon: CupertinoIcons.arrow_2_circlepath,
                    busy: sp.syncing,
                    onPressed: sp.syncAll,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (sp.accounts.length > 1)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              children: [
                _SpChip(label: 'Todas', selected: sp.selectedId == null, onTap: () => sp.select(null)),
                for (final d in sp.accounts)
                  _SpChip(label: d.display, selected: sp.selectedId == d.id, onTap: () => sp.select(d.id)),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Text(
            '${sp.analyzed} canciones analizadas · ${sp.topArtists.length} artistas top · ${sp.playlists.length} playlists'
            '${sp.accounts.length > 1 && sp.selectedId == null ? ' (todas las cuentas, sin duplicados)' : ''}',
            style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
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
            label: sp.accounts.length > 1 ? 'Desconectar todas las cuentas' : 'Desconectar cuenta',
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
                      for (final d in [...sp.accounts]) {
                        sp.disconnect(accountId: d.id);
                      }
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

class _SpChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _SpChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: selected ? _spotifyGreen : const Color(0x14FFFFFF),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: PulsoBrand.cardBorder),
            ),
            child: Text(label,
                style: TextStyle(
                    color: CupertinoColors.white, fontSize: 13.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
          ),
        ),
      );
}

/// Tarjeta de UNA cuenta de Spotify con sus propias acciones.
class _SpAccountCard extends StatelessWidget {
  final SpotifyAccountController sp;
  final SpotifyAccountData d;
  const _SpAccountCard({required this.sp, required this.d});

  @override
  Widget build(BuildContext context) {
    final last = d.last;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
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
                    d.name == null ? d.label : '${d.name} · ${d.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: CupertinoColors.white, fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(32, 32),
                  onPressed: () => _menu(context),
                  child: const Icon(CupertinoIcons.ellipsis_circle, color: CupertinoColors.white),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              d.syncing
                  ? 'Sincronizando…'
                  : last == null
                      ? 'Aún no se ha sincronizado.'
                      : 'Última sincronización: ${last.day}/${last.month}/${last.year} '
                          '${last.hour.toString().padLeft(2, '0')}:${last.minute.toString().padLeft(2, '0')}',
              style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
            ),
            Text(
              '${d.liked.length} Me gusta · ${d.recent.length} recientes · ${d.artists.length} artistas',
              style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
            ),
            if (d.error != null) ...[
              const SizedBox(height: 6),
              Text(d.error!, style: const TextStyle(color: PulsoBrand.coral, fontSize: 13.5)),
            ],
            const SizedBox(height: 12),
            if (d.needsLogin) ...[
              PulsoGradientButton(
                label: 'Renovar sesión',
                icon: CupertinoIcons.arrow_clockwise,
                onPressed: () {
                  sp.beginRenew(d.id);
                  _openLogin(context);
                },
              ),
              const SizedBox(height: 10),
            ],
            PulsoGradientButton(
              label: 'Sincronizar ${d.label}',
              icon: CupertinoIcons.arrow_2_circlepath,
              busy: d.syncing,
              onPressed: () => sp.sync(accountId: d.id),
            ),
          ],
        ),
      ),
    );
  }

  void _menu(BuildContext context) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(d.display),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () async {
              Navigator.pop(ctx);
              final ctrl = TextEditingController(text: d.label);
              final ok = await showCupertinoDialog<bool>(
                context: context,
                builder: (c2) => CupertinoAlertDialog(
                  title: const Text('Nombre de la cuenta'),
                  content: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: CupertinoTextField(controller: ctrl, placeholder: 'Personal, Trabajo…', autofocus: true),
                  ),
                  actions: [
                    CupertinoDialogAction(onPressed: () => Navigator.pop(c2, false), child: const Text('Cancelar')),
                    CupertinoDialogAction(
                        isDefaultAction: true, onPressed: () => Navigator.pop(c2, true), child: const Text('Guardar')),
                  ],
                ),
              );
              if (ok == true) sp.rename(d.id, ctrl.text);
              ctrl.dispose();
            },
            child: const Text('Cambiar nombre (Personal, Trabajo…)'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              sp.beginRenew(d.id);
              _openLogin(context);
            },
            child: const Text('Renovar sesión'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              sp.disconnect(accountId: d.id);
            },
            child: const Text('Desconectar esta cuenta'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
      ),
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
                    final dl = PulsoServices.I.downloads;
                    final job = sp.lastImportJobId == null ? null : dl.jobFor(sp.lastImportJobId!);
                    final queued = sp.lastImportSaved - sp.lastImportAlready;
                    showPulsoToast(
                      context,
                      pl == null
                          ? 'No encontramos esas canciones en el catálogo'
                          : job != null
                              ? '«${pl.name}» guardada en Biblioteca · descargando $queued canciones'
                              : '«${pl.name}» guardada en Biblioteca · las ${sp.lastImportSaved} ya estaban descargadas',
                    );
                  },
          ),
        ),
        _SpotifyImportStatus(sp: sp, kind: kind),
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

  /// v1.0.3: el mismo agente que el login de YouTube Music (Chrome para
  /// Android sin «wv»). El agente de escritorio de v1.0.2 hacía que Google
  /// bloqueara «Continuar con Google» («navegador o app no seguros»).
  static const _ua = SpotifyLoginPolicy.userAgent;
  int _polls = 0;

  // Engancha fetch/XHR para leer el encabezado Authorization del reproductor
  // web, y lee el token de la sesión si la página lo trae embebido.
  static const _hook = r'''
(function(){
  function send(h){ try{ if(h && /^Bearer\s+\S{40,}/i.test(String(h))){ window.__pulsoTok=String(h).replace(/^Bearer\s+/i,''); PulsoToken.postMessage(String(h)); } }catch(e){} }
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
    _web = WebViewController(
      // Contenido protegido (EME/Widevine): sin esto Spotify cree que el
      // navegador bloquea contenido protegido.
      onPermissionRequest: (request) => request.grant(),
    )
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_ua)
      ..setBackgroundColor(PulsoBrand.base)
      ..addJavaScriptChannel('PulsoToken', onMessageReceived: (m) => _onToken(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        // Todo http/https se queda dentro del WebView (el flujo de Google
        // no se pierde); solo se bloquean esquemas externos (intent://…).
        onNavigationRequest: (req) => SpotifyLoginPolicy.allowNavigation(req.url)
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
        onPageStarted: (url) {
          _noteUrl(url);
          _inject();
        },
        onPageFinished: (url) {
          _noteUrl(url);
          _inject();
          unawaited(_checkCookie());
        },
        onUrlChange: (c) {
          _noteUrl(c.url);
          unawaited(_checkCookie());
        },
      ));
    unawaited(_prepareSpotify());
  }

  bool _spReady = false;
  String? _initialDc;
  bool _sawGoogle = false;
  bool _returnedFromGoogle = false;

  void _noteUrl(String? url) {
    if (SpotifyLoginPolicy.isGoogleHost(url)) {
      _sawGoogle = true;
    } else if (_sawGoogle && SpotifyLoginPolicy.isSpotifyHost(url)) {
      _returnedFromGoogle = true;
    }
  }

  /// v1.0.2: limpiar SIEMPRE cookies, caché y almacenamiento antes del login.
  Future<void> _prepareSpotify() async {
    await WebViewSessionDao.clearAll();
    await WebViewSessionDao.clearController(_web);
    final c = await SpotifyAccountController.readWebViewCookies();
    _initialDc = c == null ? null : SpotifyAccountController.spDcFrom(c);
    await _web.loadRequest(Uri.parse(SpotifyLoginPolicy.loginUrl));
    _spReady = true;
    _poll = Timer.periodic(const Duration(seconds: 2), (_) {
      _inject();
      unawaited(_checkCookie());
    });
  }

  void _inject() {
    if (_done) return;
    _web.runJavaScript(_hook).catchError((_) {});
  }

  /// En cuanto existe la cookie `sp_dc` (sesión iniciada) se conecta la
  /// cuenta sin pedir que el usuario toque nada: se intenta leer el token
  /// desde el propio WebView y, si no, la sincronización lo obtiene con
  /// `sp_dc` + TOTP.
  Future<void> _checkCookie() async {
    if (_done || !_spReady) return;
    _polls++;
    final cookie = await SpotifyAccountController.readWebViewCookies();
    final dc = cookie == null ? null : SpotifyAccountController.spDcFrom(cookie);
    if (dc == null || _done) return;
    // Cookie vieja que ya estaba antes de abrir el login: no capturarla.
    if (_initialDc != null && dc == _initialDc) return;
    String? bearer;
    try {
      final res = await _web.runJavaScriptReturningResult(r'''
(function(){
  try{ var s=document.getElementById('session'); if(s){ var j=JSON.parse(s.textContent||'{}'); if(j.accessToken && !j.isAnonymous) return j.accessToken; } }catch(e){}
  return window.__pulsoTok || '';
})()''');
      final t = res.toString().replaceAll('"', '').trim();
      if (t.length > 40 && t != 'null') bearer = t;
    } catch (_) {}
    // Con token, o al volver de Google, basta sp_dc (el token sale de
    // sp_dc + TOTP). Si no, se esperan un par de vueltas por si aparece.
    if (!SpotifyLoginPolicy.shouldConnect(
      dc: dc,
      initialDc: _initialDc,
      hasBearer: bearer != null,
      polls: _polls,
      returnedFromGoogle: _returnedFromGoogle,
    )) {
      return;
    }
    if (_done) return;
    _done = true;
    _poll?.cancel();
    final ok = await PulsoServices.I.spotify.connect(token: bearer, cookie: cookie);
    if (!mounted) return;
    Navigator.of(context).pop();
    if (ok) showPulsoToast(context, 'Spotify conectado. Sincronizando…');
  }

  Future<void> _onToken(String bearer) async {
    if (_done || !_spReady) return;
    final cookie = await SpotifyAccountController.readWebViewCookies();
    // Solo cuando ya hay sesión iniciada (cookie sp_dc): el token anónimo no sirve.
    if (cookie == null || SpotifyAccountController.spDcFrom(cookie) == null || _done) return;
    if (_initialDc != null && SpotifyAccountController.spDcFrom(cookie) == _initialDc) return;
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
                  'Inicia sesión con «Continuar con Google» o con tu correo. Al volver a Spotify, la cuenta se conecta sola.',
                  style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 12.5),
                ),
              ),
              Expanded(child: WebViewWidget(controller: _web)),
            ],
          ),
        ),
      );
}


/// v1.0.4: progreso visible de «Importar y descargar»: búsqueda en el
/// catálogo y luego descargas reales (DownloadController).
class _SpotifyImportStatus extends StatelessWidget {
  final SpotifyAccountController sp;
  final String kind;
  const _SpotifyImportStatus({required this.sp, required this.kind});

  @override
  Widget build(BuildContext context) {
    final dl = PulsoServices.I.downloads;
    return AnimatedBuilder(
      animation: Listenable.merge([sp, dl]),
      builder: (context, _) {
        String? text;
        double? value;
        if (sp.importing == kind) {
          text = 'Buscando en el catálogo ${sp.importDone}/${sp.importTotal} · ${sp.importFound} encontradas';
          value = sp.importTotal == 0 ? null : sp.importDone / sp.importTotal;
        } else if (sp.importing == null && sp.lastImportJobId != null &&
            sp.lastImportKind == kind) {
          final job = dl.jobFor(sp.lastImportJobId!);
          if (job != null) {
            text = 'Descargando ${job.finished}/${job.total}'
                '${job.failed > 0 ? ' · ${job.failed} con error' : ''} · guardadas ${sp.lastImportSaved} en Biblioteca';
            value = job.progress;
          } else if (sp.lastImportSaved > 0) {
            text = 'Listo: ${sp.lastImportSaved} guardadas en Biblioteca · '
                '${sp.lastImportAlready} ya estaban descargadas';
            value = 1;
          }
        }
        if (text == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12.5)),
              const SizedBox(height: 6),
              SizedBox(
                height: 4,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: _Bar(value: value),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Bar extends StatelessWidget {
  final double? value;
  const _Bar({required this.value});
  @override
  Widget build(BuildContext context) => value == null
      ? const CupertinoActivityIndicator()
      : Stack(children: [
          Container(color: const Color(0x33FFFFFF)),
          FractionallySizedBox(
            widthFactor: value!.clamp(0.0, 1.0),
            child: Container(color: const Color(0xFF86EFAC)),
          ),
        ]);
}
