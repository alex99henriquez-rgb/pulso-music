import 'dart:async';

import '../dao/webview_session_dao.dart';
import 'package:flutter/cupertino.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/pulso_brand.dart';
import '../app/pulso_services.dart';
import '../controller/ytm_account_controller.dart';
import '../dto/track_dto.dart';
import 'pulso/pulso_widgets.dart';
import 'spotify_account_section.dart';
import 'widgets/track_tile.dart';
import '../dao/ytm_login_policy.dart';

/// "Conectar YouTube Music": inicia sesión en music.youtube.com dentro de la
/// app (o pega tu cookie), sincroniza historial y Me gusta, y permite
/// descargar tus canciones más escuchadas / Me gusta en un toque.
class YtmAccountView extends StatefulWidget {
  /// 0 = YouTube Music, 1 = Spotify.
  final int initialTab;
  const YtmAccountView({super.key, this.initialTab = 0});

  static Future<void> open(BuildContext context, {int tab = 0}) => Navigator.of(context, rootNavigator: true).push(
        CupertinoPageRoute(builder: (_) => YtmAccountView(initialTab: tab)),
      );

  @override
  State<YtmAccountView> createState() => _YtmAccountViewState();
}

/// "Cuentas conectadas": YouTube Music y Spotify (todo local en el teléfono).
class _YtmAccountViewState extends State<YtmAccountView> {
  late int _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final account = PulsoServices.I.account;
    return CupertinoPageScaffold(
      backgroundColor: PulsoBrand.base,
      navigationBar: const CupertinoNavigationBar(
        middle: Text('Cuentas conectadas'),
        backgroundColor: Color(0xD90E0E16),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<int>(
                  groupValue: _tab,
                  thumbColor: const Color(0xFF2A2A36),
                  backgroundColor: const Color(0xFF15151D),
                  children: const {
                    0: Padding(
                      padding: EdgeInsets.symmetric(vertical: 7),
                      child: Text('YouTube Music', style: TextStyle(color: CupertinoColors.white)),
                    ),
                    1: Padding(
                      padding: EdgeInsets.symmetric(vertical: 7),
                      child: Text('Spotify', style: TextStyle(color: CupertinoColors.white)),
                    ),
                  },
                  onValueChanged: (v) => setState(() => _tab = v ?? 0),
                ),
              ),
            ),
            Expanded(
              child: _tab == 1
                  ? const SpotifyAccountSection()
                  : ListenableBuilder(
                      listenable: Listenable.merge([account, PulsoServices.I.downloads]),
                      builder: (context, _) => account.connected
                          ? _Connected(account: account)
                          : _NotConnected(account: account),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotConnected extends StatelessWidget {
  final YtmAccountController account;
  const _NotConnected({required this.account});

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 140),
        children: [
          PulsoGlassCard(
            gradient: PulsoBrand.softGradient(),
            padding: const EdgeInsets.all(22),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(CupertinoIcons.music_note_2, color: CupertinoColors.white, size: 34),
                SizedBox(height: 12),
                Text('Conecta tu cuenta de YouTube Music',
                    style: TextStyle(color: CupertinoColors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                SizedBox(height: 8),
                Text(
                  'Pulso leerá tu historial y tus canciones con Me gusta para recomendarte mejor en Inicio, '
                  'Mixes, DJ Pulso y Tu Pulso, y podrás descargarlas en un toque.',
                  style: TextStyle(color: Color(0xD9FFFFFF), fontSize: 14.5, height: 1.35),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          PulsoGradientButton(
            label: 'Iniciar sesión en YouTube Music',
            icon: CupertinoIcons.person_crop_circle_fill,
            onPressed: () => Navigator.of(context).push(
              CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const _YtmLoginPage()),
            ),
          ),
          const SizedBox(height: 12),
          PulsoGhostButton(
            label: 'Opción avanzada: pegar cookie',
            icon: CupertinoIcons.doc_on_clipboard,
            onPressed: () => _pasteCookie(context),
          ),
          if (account.error != null) ...[
            const SizedBox(height: 16),
            Text(account.error!, style: const TextStyle(color: PulsoBrand.coral, fontSize: 14)),
          ],
          const SizedBox(height: 26),
          const _PrivacyNote(),
        ],
      );

  Future<void> _pasteCookie(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Pegar cookie'),
        content: Column(
          children: [
            const SizedBox(height: 8),
            const Text(
              'En una computadora abre music.youtube.com con tu sesión, copia el encabezado "cookie" '
              'de una petición (herramientas de desarrollador → Red) y pégalo aquí. Debe incluir SAPISID.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            CupertinoTextField(
              controller: ctrl,
              placeholder: 'SAPISID=…; __Secure-3PAPISID=…; …',
              maxLines: 4,
              autocorrect: false,
            ),
          ],
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Conectar'),
          ),
        ],
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    if (ok != true) return;
    final done = await account.connectWithCookie(text);
    if (done && context.mounted) showPulsoToast(context, 'YouTube Music conectado');
  }
}

/// Vista de cuentas conectadas: varias cuentas, vista unificada "Todas",
/// lista virtualizada con «Más escuchadas» / «Historial completo» / «Me gusta».
class _Connected extends StatefulWidget {
  final YtmAccountController account;
  const _Connected({required this.account});

  @override
  State<_Connected> createState() => _ConnectedState();
}

class _ConnectedState extends State<_Connected> {
  /// 0 = Más escuchadas, 1 = Historial completo, 2 = Me gusta.
  int _mode = 0;

  YtmAccountController get account => widget.account;

  @override
  Widget build(BuildContext context) {
    final s = PulsoServices.I;
    final tracks = switch (_mode) {
      1 => account.historyTracks,
      2 => account.liked,
      _ => account.mostPlayed,
    };
    final scope = account.selectedId ?? 'all';
    final modeKey = ['most', 'history', 'liked'][_mode];
    final modeName = ['Más escuchadas', 'Historial completo', 'Me gusta'][_mode];
    final who = account.selected?.display ?? (account.accounts.length > 1 ? 'todas tus cuentas' : account.accountName ?? 'YouTube Music');
    return CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
        for (final a in account.accounts)
          SliverToBoxAdapter(child: _AccountCard(account: account, acc: a)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: PulsoGhostButton(
                    label: 'Agregar cuenta',
                    icon: CupertinoIcons.person_add_solid,
                    onPressed: () => _YtmLoginPage.addAccount(context),
                  ),
                ),
                if (account.accounts.length > 1) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: PulsoGradientButton(
                      label: 'Sincronizar',
                      icon: CupertinoIcons.arrow_2_circlepath,
                      busy: account.syncing,
                      onPressed: account.syncAll,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (account.accounts.length > 1)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                children: [
                  _ScopeChip(label: 'Todas', selected: account.selectedId == null, onTap: () => account.select(null)),
                  for (final a in account.accounts)
                    _ScopeChip(label: a.display, selected: account.selectedId == a.id, onTap: () => account.select(a.id)),
                ],
              ),
            ),
          ),
        if (account.topArtists.isNotEmpty) ...[
          SliverToBoxAdapter(child: PulsoSectionTitle('Lo que más escuchas · $who')),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final a in account.topArtists)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0x14FFFFFF),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: PulsoBrand.cardBorder),
                      ),
                      child: Text('${a.$1} · ${a.$2}', style: const TextStyle(color: CupertinoColors.white, fontSize: 13)),
                    ),
                ],
              ),
            ),
          ),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: _mode,
                thumbColor: const Color(0xFF2A2A36),
                backgroundColor: const Color(0xFF15151D),
                children: const {
                  0: _Seg('Más escuchadas'),
                  1: _Seg('Historial completo'),
                  2: _Seg('Me gusta'),
                },
                onValueChanged: (v) => setState(() => _mode = v ?? 0),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _CollectionHeader(
            title: modeName,
            name: '$modeName (YouTube Music${account.selected != null ? ' · ${account.selected!.display}' : ''})',
            id: 'ytm:$scope:$modeKey',
            tracks: tracks,
          ),
        ),
        if (tracks.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                account.syncing ? 'Sincronizando…' : 'Nada por aquí todavía. Toca «Sincronizar».',
                style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 14),
              ),
            ),
          )
        else
          // Lista virtualizada: miles de canciones sin trabar la pantalla.
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, i) => TrackTile(
              track: tracks[i],
              playerController: s.player,
              downloadController: s.downloads,
              showDownloadButton: true,
              onTap: () => s.player.playQueue(tracks, startIndex: i),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: PulsoGhostButton(
              label: account.accounts.length > 1 ? 'Desconectar todas las cuentas' : 'Desconectar cuenta',
              icon: CupertinoIcons.power,
              color: PulsoBrand.coral,
              onPressed: () => _confirmDisconnect(context, null),
            ),
          ),
        ),
        const SliverToBoxAdapter(
          child: Padding(padding: EdgeInsets.fromLTRB(16, 20, 16, 140), child: _PrivacyNote()),
        ),
      ],
    );
  }

  static void _confirmDisconnect(BuildContext context, YtmAccount? acc) {
    final ctrl = PulsoServices.I.account;
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(acc == null ? '¿Desconectar YouTube Music?' : '¿Desconectar ${acc.display}?'),
        content: const Text(
            'Se borran las cookies de esa sesión y lo sincronizado. Tus descargas, playlists y gustos aprendidos se quedan.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              if (acc == null) {
                for (final a in [...ctrl.accounts]) {
                  ctrl.disconnect(accountId: a.id);
                }
              } else {
                ctrl.disconnect(accountId: acc.id);
              }
            },
            child: const Text('Desconectar'),
          ),
        ],
      ),
    );
  }
}

class _Seg extends StatelessWidget {
  final String text;
  const _Seg(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Text(text, style: const TextStyle(color: CupertinoColors.white, fontSize: 13)),
      );
}

class _ScopeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ScopeChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              gradient: selected ? PulsoBrand.gradient : null,
              color: selected ? null : const Color(0x14FFFFFF),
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

/// Tarjeta de UNA cuenta: nombre, etiqueta, estado y acciones propias.
class _AccountCard extends StatelessWidget {
  final YtmAccountController account;
  final YtmAccount acc;
  const _AccountCard({required this.account, required this.acc});

  @override
  Widget build(BuildContext context) {
    final last = acc.lastSync;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: PulsoGlassCard(
        gradient: PulsoBrand.softGradient(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(CupertinoIcons.checkmark_seal_fill, color: Color(0xFF34D399), size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    acc.name == null ? acc.label : '${acc.name} · ${acc.label}',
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
              acc.syncing
                  ? 'Sincronizando historial y Me gusta…'
                  : last == null
                      ? 'Aún no se ha sincronizado.'
                      : 'Última sincronización: ${_fmt(last)}',
              style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
            ),
            Text(
              '${acc.history.length} del historial · ${acc.liked.length} Me gusta',
              style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
            ),
            if (acc.error != null) ...[
              const SizedBox(height: 6),
              Text(acc.error!, style: const TextStyle(color: PulsoBrand.coral, fontSize: 13.5)),
            ],
            const SizedBox(height: 12),
            PulsoGradientButton(
              label: 'Sincronizar ${acc.label}',
              icon: CupertinoIcons.arrow_2_circlepath,
              busy: acc.syncing,
              onPressed: () => account.sync(accountId: acc.id),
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
        title: Text(acc.display),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _rename(context);
            },
            child: const Text('Cambiar nombre (Personal, Trabajo…)'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _YtmLoginPage.addAccount(context);
            },
            child: const Text('Volver a iniciar sesión'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              _ConnectedState._confirmDisconnect(context, acc);
            },
            child: const Text('Desconectar esta cuenta'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
      ),
    );
  }

  Future<void> _rename(BuildContext context) async {
    final ctrl = TextEditingController(text: acc.label);
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Nombre de la cuenta'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(controller: ctrl, placeholder: 'Personal, Trabajo…', autofocus: true),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok == true) account.rename(acc.id, ctrl.text);
    ctrl.dispose();
  }

  static String _fmt(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '${d.day}/${d.month}/${d.year} $h:$m ${d.hour < 12 ? 'a. m.' : 'p. m.'}';
  }
}

class _CollectionHeader extends StatelessWidget {
  final String title;
  final String name;
  final String id;
  final List<TrackDto> tracks;
  const _CollectionHeader({required this.title, required this.name, required this.id, required this.tracks});

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) return const SizedBox.shrink();
    final s = PulsoServices.I;
    final job = s.downloads.jobFor(id);
    final all = s.downloads.allDownloaded(tracks);
    final pending = tracks.where((t) => !s.downloads.isDownloaded(t.id)).length;
    final failed = s.downloads.failedTasks.where((t) => tracks.any((x) => x.id == t.track.id)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PulsoSectionTitle(title,
            subtitle: '${tracks.length} canciones${pending < tracks.length ? ' · ${tracks.length - pending} ya descargadas' : ''}'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: PulsoGradientButton(
                  label: all
                      ? 'Todo descargado'
                      : job != null
                          ? 'Descargando ${job.finished}/${job.total}'
                          : 'Descargar todas ($pending)',
                  icon: all ? CupertinoIcons.checkmark_alt : CupertinoIcons.arrow_down_circle_fill,
                  busy: job != null,
                  onPressed: all
                      ? null
                      : () async {
                          await s.playlists.saveDownloadedCollection(
                            sourceId: id,
                            name: name,
                            thumbs: tracks.first.thumbs,
                            tracks: tracks,
                          );
                          // Solo baja las que faltan (las descargadas se saltan).
                          unawaited(s.downloads.downloadCollection(id: id, title: title, tracks: tracks));
                          if (context.mounted) {
                            showPulsoToast(context, 'Guardada en Biblioteca y descargando las que faltan');
                          }
                        },
                ),
              ),
              const SizedBox(width: 10),
              PulsoGhostButton(
                label: 'Reproducir todas',
                icon: CupertinoIcons.play_fill,
                onPressed: () => s.player.playQueue(tracks),
              ),
            ],
          ),
        ),
        if (failed > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: PulsoGhostButton(
              label: 'Reintentar fallidas ($failed)',
              icon: CupertinoIcons.arrow_clockwise,
              color: PulsoBrand.coral,
              onPressed: s.downloads.retryFailed,
            ),
          ),
      ],
    );
  }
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
              'Tu sesión se guarda solo en este teléfono, en el almacenamiento privado de Pulso Music. '
              'No se envía a ningún servidor de Pulso ni se incluye en los respaldos. Pulso Music no está '
              'afiliado a YouTube ni a Google.',
              style: TextStyle(color: Color(0x99FFFFFF), fontSize: 12.5, height: 1.35),
            ),
          ),
        ],
      );
}

/// WebView de inicio de sesión. Cuando aparecen las cookies SAPISID de
/// music.youtube.com, conecta la cuenta y se cierra sola.
class _YtmLoginPage extends StatefulWidget {
  const _YtmLoginPage();

  /// «Agregar otra cuenta»: limpia las cookies de Google del WebView (las
  /// sesiones guardadas siguen en la app) y abre el inicio de sesión.
  static Future<void> addAccount(BuildContext context) async {
    await YtmAccountController.prepareAddAccount();
    if (!context.mounted) return;
    await Navigator.of(context).push(
      CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const _YtmLoginPage()),
    );
  }

  @override
  State<_YtmLoginPage> createState() => _YtmLoginPageState();
}

class _YtmLoginPageState extends State<_YtmLoginPage> {
  late final WebViewController _web;
  Timer? _poll;
  bool _done = false;
  int _progress = 0;

  static const _loginUrl = YtmLoginPolicy.loginUrl;
  // Chrome para Android sin la marca "wv" para que Google permita iniciar sesión.
  static const _ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  bool _ready = false;
  bool _sawGoogleLogin = false;
  // v1.0.4: la primera carga ya es accounts.google.com; no cuenta como login.
  String? _firstUrl;
  bool _returnedToMusic = false;
  String? _initialCookie;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(_ua)
      ..setBackgroundColor(PulsoBrand.base)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageFinished: (url) {
          _noteUrl(url);
          _check();
        },
        onUrlChange: (c) => _noteUrl(c.url),
      ));
    unawaited(_prepare());
  }

  /// v1.0.2: limpiar SIEMPRE cookies, caché y almacenamiento antes de abrir
  /// el login, y recordar la cookie inicial para no capturar una vieja.
  Future<void> _prepare() async {
    await WebViewSessionDao.clearAll();
    await WebViewSessionDao.clearController(_web);
    _initialCookie = await YtmAccountController.readWebViewCookies();
    if (_initialCookie != null && !YtmAccountController.hasAuthCookies(_initialCookie!)) {
      _initialCookie = null;
    }
    await _web.loadRequest(Uri.parse(_loginUrl));
    _ready = true;
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
  }

  void _noteUrl(String? url) {
    if (url == null || url.isEmpty) return;
    _firstUrl ??= url;
    if (YtmLoginPolicy.isGoogleHost(url)) {
      // Solo una página de Google distinta de la primera carga indica que el
      // usuario avanzó en el inicio de sesión o eligió una cuenta.
      if (url != _firstUrl) _sawGoogleLogin = true;
    } else if (_sawGoogleLogin && YtmLoginPolicy.isMusicHost(url)) {
      _returnedToMusic = true;
    }
  }

  Future<void> _check() async {
    if (_done || !_ready) return;
    final cookie = await YtmAccountController.readWebViewCookies();
    if (cookie == null || !YtmAccountController.hasAuthCookies(cookie) || _done) return;
    // No capturar cookies que ya existían antes de abrir el login, salvo
    // que el usuario haya pasado por la pantalla de Google.
    if (!YtmLoginPolicy.shouldCapture(
      cookie: cookie,
      hasAuth: true,
      initialCookie: _initialCookie,
      sawCredentialPage: _sawGoogleLogin,
      returnedToMusic: _returnedToMusic,
    )) {
      return;
    }
    _done = true;
    _poll?.cancel();
    final ok = await PulsoServices.I.account.connectWithCookie(cookie);
    if (!mounted) return;
    Navigator.of(context).pop();
    if (ok) showPulsoToast(context, 'YouTube Music conectado. Sincronizando…');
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
          middle: const Text('Iniciar sesión'),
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
                    child: Container(decoration: const BoxDecoration(gradient: PulsoBrand.gradient)),
                  ),
                ),
              Expanded(child: WebViewWidget(controller: _web)),
            ],
          ),
        ),
      );
}
