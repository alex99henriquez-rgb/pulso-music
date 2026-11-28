import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../app/apple_music_theme.dart';
import '../dao/update_dao.dart';
import 'feedback_view.dart';
import 'widgets/whatsapp_invite_dialog.dart';

/// iOS / Apple Music-style "Información" screen for Apolo by Software Escobedo,
/// crediting Ing. Richard García Escobedo and ytm-rs (grapedjuice) as the base
/// project adapted for Apolo.
class AboutView extends StatefulWidget {
  const AboutView({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      CupertinoPageRoute<void>(builder: (_) => const AboutView()),
    );
  }

  @override
  State<AboutView> createState() => _AboutViewState();
}

class _AboutViewState extends State<AboutView> {
  static const String _ytmRsRepoUrl = 'https://github.com/grapedjuice/ytm-rs';
  bool _copied = false;
  bool _checkingUpdate = false;
  String? _updateStatus;

  Future<void> _checkUpdates() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateStatus = null;
    });
    final info = await UpdateDao.checkForUpdate();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    if (info != null) {
      await UpdateDao.showUpdateDialog(context, info);
    } else {
      setState(() => _updateStatus = 'Tienes la última versión (${UpdateDao.currentVersion})');
    }
  }

  Future<void> _copyRepoUrl() async {
    await Clipboard.setData(const ClipboardData(text: _ytmRsRepoUrl));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: AppleMusicTheme.backgroundDark,
      navigationBar: const CupertinoNavigationBar(
        middle: Text('Información'),
      ),
      child: ListView(
        padding: const EdgeInsets.only(top: 108, bottom: 140),
        children: [
          // App Icon & Brand Hero (using official Apolo SVG logos)
          Column(
            children: [
              const _ApoloLogoBadge(),
              const SizedBox(height: 18),
              SvgPicture.asset(
                'iconos-svg/app/icono-app-con-nombre.svg',
                height: 44,
                colorFilter: const ColorFilter.mode(
                  CupertinoColors.white,
                  BlendMode.srcIn,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Tu música favorita con una experiencia fluida y moderna.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppleMusicTheme.labelSecondaryDark,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: AppleMusicTheme.accentSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0x55FA243C),
                    width: 0.8,
                  ),
                ),
                child: const Text(
                  'Versión 0.0.2',
                  style: TextStyle(
                    color: AppleMusicTheme.accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 28),

          // WhatsApp Community Channel Section
          CupertinoListSection.insetGrouped(
            backgroundColor: AppleMusicTheme.backgroundDark,
            header: const Text(
              'COMUNIDAD Y NOVEDADES',
              style: TextStyle(
                color: AppleMusicTheme.labelSecondaryDark,
                fontSize: 12,
                letterSpacing: 0.6,
              ),
            ),
            footer: const Text(
              'Mantente al día con nuevas versiones, funciones y noticias de Apolo Music en nuestro canal oficial de WhatsApp.',
              style: TextStyle(
                color: AppleMusicTheme.labelSecondaryDark,
                fontSize: 12,
              ),
            ),
            children: [
              CupertinoListTile.notched(
                backgroundColor: AppleMusicTheme.surfaceDark,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                leadingSize: 40,
                onTap: () => WhatsAppCommunity.openChannel(),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: WhatsAppCommunity.whatsappGreen,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    CupertinoIcons.chat_bubble_2_fill,
                    color: CupertinoColors.white,
                    size: 21,
                  ),
                ),
                title: const Text(
                  'Canal Oficial de WhatsApp',
                  style: TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: const Text(
                  'Únete a la comunidad para novedades y avisos',
                  style: TextStyle(
                    color: AppleMusicTheme.labelSecondaryDark,
                    fontSize: 13,
                  ),
                ),
                trailing: const Icon(
                  CupertinoIcons.arrow_up_right_square,
                  color: WhatsAppCommunity.whatsappGreen,
                  size: 20,
                ),
              ),
              CupertinoListTile.notched(
                backgroundColor: AppleMusicTheme.surfaceDark,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                leadingSize: 40,
                onTap: () => FeedbackView.open(context),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0x330A84FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    CupertinoIcons.paperplane_fill,
                    color: CupertinoColors.systemBlue,
                    size: 20,
                  ),
                ),
                title: const Text(
                  'Recomendaciones y Errores',
                  style: TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: const Text(
                  'Envía sugerencias o reporta fallos al equipo',
                  style: TextStyle(
                    color: AppleMusicTheme.labelSecondaryDark,
                    fontSize: 13,
                  ),
                ),
                trailing: const Icon(
                  CupertinoIcons.chevron_forward,
                  color: AppleMusicTheme.labelSecondaryDark,
                  size: 18,
                ),
              ),
              CupertinoListTile.notched(
                backgroundColor: AppleMusicTheme.surfaceDark,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                leadingSize: 40,
                onTap: _checkingUpdate ? null : _checkUpdates,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppleMusicTheme.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    CupertinoIcons.arrow_down_circle_fill,
                    color: AppleMusicTheme.accent,
                    size: 22,
                  ),
                ),
                title: const Text(
                  'Buscar actualizaciones',
                  style: TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  _updateStatus ?? 'Verifica nuevas versiones en GitHub Releases',
                  style: const TextStyle(
                    color: AppleMusicTheme.labelSecondaryDark,
                    fontSize: 13,
                  ),
                ),
                trailing: _checkingUpdate
                    ? const CupertinoActivityIndicator(radius: 9)
                    : const Icon(
                        CupertinoIcons.chevron_forward,
                        color: AppleMusicTheme.labelSecondaryDark,
                        size: 18,
                      ),
              ),
            ],
          ),

          // Software Escobedo Developer Card (with official SVG logos)
          CupertinoListSection.insetGrouped(
            backgroundColor: AppleMusicTheme.backgroundDark,
            header: const Text(
              'DESARROLLADO POR',
              style: TextStyle(
                color: AppleMusicTheme.labelSecondaryDark,
                fontSize: 12,
                letterSpacing: 0.6,
              ),
            ),
            children: [
              Container(
                color: AppleMusicTheme.surfaceDark,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                child: Center(
                  child: SvgPicture.asset(
                    'iconos-svg/logo-softwarescobedo.svg',
                    height: 52,
                    colorFilter: const ColorFilter.mode(
                      CupertinoColors.white,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
              CupertinoListTile.notched(
                backgroundColor: AppleMusicTheme.surfaceDark,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                leadingSize: 44,
                leading: const _SoftwareEscobedoIsotipo(),
                title: const Text(
                  'Ing. Richard García Escobedo',
                  style: TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: const Text(
                  'Software Escobedo',
                  style: TextStyle(
                    color: AppleMusicTheme.labelSecondaryDark,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),

          // Credits & Attribution to ytm-rs (fork / backend base)
          CupertinoListSection.insetGrouped(
            backgroundColor: AppleMusicTheme.backgroundDark,
            header: const Text(
              'CRÉDITOS Y RECONOCIMIENTOS',
              style: TextStyle(
                color: AppleMusicTheme.labelSecondaryDark,
                fontSize: 12,
                letterSpacing: 0.6,
              ),
            ),
            footer: const Text(
              'Apolo está desarrollado como una adaptación basada en ytm-rs (creado por grapedjuice y su comunidad bajo licencia GPL-3.0), utilizado como proyecto base y backend de referencia para ofrecer la mejor experiencia musical.',
              style: TextStyle(
                color: AppleMusicTheme.labelSecondaryDark,
                fontSize: 12,
              ),
            ),
            children: [
              const CupertinoListTile(
                backgroundColor: AppleMusicTheme.surfaceDark,
                leading: Icon(
                  CupertinoIcons.sparkles,
                  color: CupertinoColors.systemOrange,
                ),
                title: Text(
                  'Proyecto Base / Fork',
                  style: TextStyle(color: CupertinoColors.white),
                ),
                additionalInfo: Text(
                  'ytm-rs',
                  style: TextStyle(
                    color: AppleMusicTheme.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const CupertinoListTile(
                backgroundColor: AppleMusicTheme.surfaceDark,
                leading: Icon(
                  CupertinoIcons.person_2_fill,
                  color: CupertinoColors.systemTeal,
                ),
                title: Text(
                  'Autores de ytm-rs',
                  style: TextStyle(color: CupertinoColors.white),
                ),
                additionalInfo: Text(
                  'grapedjuice & colaboradores',
                  style: TextStyle(
                    color: AppleMusicTheme.labelSecondaryDark,
                    fontSize: 13,
                  ),
                ),
              ),
              CupertinoListTile.notched(
                backgroundColor: AppleMusicTheme.surfaceDark,
                onTap: _copyRepoUrl,
                leading: const Icon(
                  CupertinoIcons.link,
                  color: CupertinoColors.systemBlue,
                ),
                title: const Text(
                  'Repositorio oficial de ytm-rs',
                  style: TextStyle(color: CupertinoColors.white),
                ),
                subtitle: const Text(
                  _ytmRsRepoUrl,
                  style: TextStyle(
                    color: CupertinoColors.systemBlue,
                    fontSize: 12.5,
                  ),
                ),
                trailing: Icon(
                  _copied
                      ? CupertinoIcons.checkmark_alt
                      : CupertinoIcons.doc_on_doc,
                  size: 18,
                  color: _copied
                      ? CupertinoColors.systemGreen
                      : AppleMusicTheme.labelSecondaryDark,
                ),
              ),
            ],
          ),

          const SizedBox(height: 28),

          // Footer copyright
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                Text(
                  '© 2026 Software Escobedo',
                  style: TextStyle(
                    color: AppleMusicTheme.labelSecondaryDark,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Ing. Richard García Escobedo · Apolo Music\nAgradecimientos especiales a ytm-rs y su comunidad open-source.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppleMusicTheme.labelTertiaryDark,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Official Apolo app icon badge using `iconos-svg/app/icono-app.svg`.
class _ApoloLogoBadge extends StatelessWidget {
  const _ApoloLogoBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFF4D6D),
            Color(0xFFFA243C),
            Color(0xFFC9184A),
          ],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66FA243C),
            blurRadius: 28,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SvgPicture.asset(
            'iconos-svg/app/icono-app.svg',
            colorFilter: const ColorFilter.mode(
              CupertinoColors.white,
              BlendMode.srcIn,
            ),
          ),
        ),
      ),
    );
  }
}

/// Official Software Escobedo isotipo using `iconos-svg/isotipo-softwarescobedo.svg`.
class _SoftwareEscobedoIsotipo extends StatelessWidget {
  const _SoftwareEscobedoIsotipo();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF2B2D42),
            Color(0xFF1A1B26),
          ],
        ),
        border: Border.all(
          color: const Color(0x66FA243C),
          width: 1.0,
        ),
      ),
      child: SvgPicture.asset(
        'iconos-svg/isotipo-softwarescobedo.svg',
        colorFilter: const ColorFilter.mode(
          CupertinoColors.white,
          BlendMode.srcIn,
        ),
      ),
    );
  }
}
