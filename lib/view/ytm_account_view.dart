import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app/pulso_brand.dart';
import '../app/pulso_services.dart';
import '../controller/ytm_account_controller.dart';
import '../dto/track_dto.dart';
import 'pulso/pulso_widgets.dart';
import 'spotify_account_section.dart';
import 'widgets/track_tile.dart';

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

class _Connected extends StatelessWidget {
  final YtmAccountController account;
  const _Connected({required this.account});

  @override
  Widget build(BuildContext context) {
    final s = PulsoServices.I;
    final most = account.mostPlayed.take(50).toList();
    final liked = account.liked;
    final last = account.lastSync;
    return ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 140),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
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
                        account.accountName == null ? 'Cuenta conectada' : 'Conectado como ${account.accountName}',
                        style: const TextStyle(
                            color: CupertinoColors.white, fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  account.syncing
                      ? 'Sincronizando historial y Me gusta…'
                      : last == null
                          ? 'Aún no se ha sincronizado.'
                          : 'Última sincronización: ${_fmt(last)}',
                  style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
                ),
                Text(
                  '${account.historyAnalyzed} canciones del historial analizadas · ${liked.length} Me gusta',
                  style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13.5),
                ),
                if (account.error != null) ...[
                  const SizedBox(height: 8),
                  Text(account.error!, style: const TextStyle(color: PulsoBrand.coral, fontSize: 13.5)),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: PulsoGradientButton(
                        label: 'Sincronizar ahora',
                        icon: CupertinoIcons.arrow_2_circlepath,
                        busy: account.syncing,
                        onPressed: account.sync,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (account.topArtists.isNotEmpty) ...[
          const PulsoSectionTitle('Lo que más escuchas en YouTube Music'),
          Padding(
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
                    child: Text('${a.$1} · ${a.$2}',
                        style: const TextStyle(color: CupertinoColors.white, fontSize: 13)),
                  ),
              ],
            ),
          ),
        ],
        _CollectionHeader(
          title: 'Tus más escuchadas',
          id: 'ytm:most',
          tracks: most,
        ),
        for (var i = 0; i < most.length && i < 15; i++)
          TrackTile(
            track: most[i],
            playerController: s.player,
            downloadController: s.downloads,
            showDownloadButton: true,
            onTap: () => s.player.playQueue(most, startIndex: i),
          ),
        _CollectionHeader(
          title: 'Tus Me gusta',
          id: 'ytm:liked',
          tracks: liked,
        ),
        for (var i = 0; i < liked.length && i < 40; i++)
          TrackTile(
            track: liked[i],
            playerController: s.player,
            downloadController: s.downloads,
            showDownloadButton: true,
            onTap: () => s.player.playQueue(liked, startIndex: i),
          ),
        if (liked.length > 40)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('…y ${liked.length - 40} más (se guardan todas al descargar).',
                style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 13)),
          ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PulsoGhostButton(
            label: 'Desconectar cuenta',
            icon: CupertinoIcons.power,
            color: PulsoBrand.coral,
            onPressed: () => _confirmDisconnect(context),
          ),
        ),
        const SizedBox(height: 20),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: _PrivacyNote()),
      ],
    );
  }

  static String _fmt(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '${d.day}/${d.month}/${d.year} $h:$m ${d.hour < 12 ? 'a. m.' : 'p. m.'}';
  }

  void _confirmDisconnect(BuildContext context) {
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('¿Desconectar YouTube Music?'),
        content: const Text(
            'Se borran las cookies de la sesión y lo sincronizado. Tus descargas, playlists y gustos aprendidos se quedan.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              PulsoServices.I.account.disconnect();
            },
            child: const Text('Desconectar'),
          ),
        ],
      ),
    );
  }
}

class _CollectionHeader extends StatelessWidget {
  final String title;
  final String id;
  final List<TrackDto> tracks;
  const _CollectionHeader({required this.title, required this.id, required this.tracks});

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) return const SizedBox.shrink();
    final s = PulsoServices.I;
    final job = s.downloads.jobFor(id);
    final all = s.downloads.allDownloaded(tracks);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PulsoSectionTitle(title, subtitle: '${tracks.length} canciones'),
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
                          : 'Descargar todas',
                  icon: all ? CupertinoIcons.checkmark_alt : CupertinoIcons.arrow_down_circle_fill,
                  busy: job != null,
                  onPressed: all
                      ? null
                      : () async {
                          await s.playlists.saveDownloadedCollection(
                            sourceId: id,
                            name: id == 'ytm:liked' ? 'Me gusta (YouTube Music)' : 'Más escuchadas (YouTube Music)',
                            thumbs: tracks.first.thumbs,
                            tracks: tracks,
                          );
                          unawaited(s.downloads.downloadCollection(id: id, title: title, tracks: tracks));
                          if (context.mounted) {
                            showPulsoToast(context, 'Guardada en Biblioteca y descargando para escuchar sin conexión');
                          }
                        },
                ),
              ),
              const SizedBox(width: 10),
              PulsoGhostButton(
                label: 'Reproducir',
                icon: CupertinoIcons.play_fill,
                onPressed: () => s.player.playQueue(tracks),
              ),
            ],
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

  @override
  State<_YtmLoginPage> createState() => _YtmLoginPageState();
}

class _YtmLoginPageState extends State<_YtmLoginPage> {
  late final WebViewController _web;
  Timer? _poll;
  bool _done = false;
  int _progress = 0;

  static const _loginUrl =
      'https://accounts.google.com/ServiceLogin?service=youtube&passive=true&continue=https%3A%2F%2Fmusic.youtube.com%2F';
  // Chrome para Android sin la marca "wv" para que Google permita iniciar sesión.
  static const _ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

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
        onPageFinished: (url) => _check(),
      ))
      ..loadRequest(Uri.parse(_loginUrl));
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
  }

  Future<void> _check() async {
    if (_done) return;
    final cookie = await YtmAccountController.readWebViewCookies();
    if (cookie == null || !YtmAccountController.hasAuthCookies(cookie) || _done) return;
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
