import 'package:flutter/cupertino.dart';
import 'package:flutter/widgets.dart';

import '../../app/apple_music_theme.dart';
import '../../app/pulso_services.dart';
import '../../controller/profile_controller.dart';
import '../../dao/taste_dao.dart';
import '../../dao/taste_quick_start.dart';
import '../../dao/taste_signals_dao.dart';

/// v1.0.13 · Onboarding rápido de gustos (15 s): 3–5 estilos y, si quiere,
/// algunos artistas. Solo con la app en pantalla; nunca en Android Auto ni
/// en segundo plano. Se reabre desde Ajustes / Perfil («Ajustar mis gustos»).
class TasteQuickStartSheet extends StatefulWidget {
  final ProfileController profiles;
  final bool firstRun;
  const TasteQuickStartSheet({
    super.key,
    required this.profiles,
    this.firstRun = false,
  });

  /// Primer arranque: solo si no hay historial ni gustos y no se completó u
  /// omitió antes.
  static Future<bool> maybeShowFirstRun(
    BuildContext context, {
    required ProfileController profiles,
  }) async {
    final foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    final done = await TasteQuickStart.doneOrSkipped();
    final taste = await TasteDao.load(profiles.activeProfileId);
    var history = 0;
    try {
      history = PulsoServices.I.history.entries.length;
    } catch (_) {}
    final show = TasteQuickStart.shouldShow(
      foreground: foreground,
      doneOrSkipped: done,
      hasTaste: taste != null,
      historyCount: history,
      likedCount: TasteSignals.I.likedTracks.length,
    );
    if (!show || !context.mounted) return false;
    await open(context, profiles: profiles, firstRun: true);
    return true;
  }

  static Future<void> open(
    BuildContext context, {
    required ProfileController profiles,
    bool firstRun = false,
  }) {
    return showCupertinoModalPopup<void>(
      context: context,
      barrierDismissible: !firstRun,
      builder: (_) =>
          TasteQuickStartSheet(profiles: profiles, firstRun: firstRun),
    );
  }

  @override
  State<TasteQuickStartSheet> createState() => _TasteQuickStartSheetState();
}

class _TasteQuickStartSheetState extends State<TasteQuickStartSheet> {
  final Set<String> _genres = {};

  /// Artista → género del que se eligió.
  final Map<String, String> _artists = {};
  bool _saving = false;

  bool get _canSave =>
      TasteQuickStart.canSave(_genres, _artists.keys.toSet()) && !_saving;

  void _toggleGenre(String id) {
    setState(() {
      if (_genres.contains(id)) {
        _genres.remove(id);
        _artists.removeWhere((_, g) => g == id);
      } else if (_genres.length < TasteQuickStart.maxPicks) {
        _genres.add(id);
      }
    });
  }

  void _toggleArtist(String name, String genre) {
    setState(() {
      if (_artists.containsKey(name)) {
        _artists.remove(name);
      } else {
        _artists[name] = genre;
      }
    });
  }

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() => _saving = true);
    try {
      await TasteQuickStart.save(
        widget.profiles.activeProfileId,
        genreIds: _genres,
        artistGenre: _artists,
      );
    } catch (_) {}
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _skip() async {
    await TasteQuickStart.markDone(skipped: true);
    // Omitir también evita el selector grande obligatorio del primer
    // arranque (queda en Ajustes).
    if (widget.firstRun) await TasteDao.markSetupDone();
    if (mounted) Navigator.of(context).pop();
  }

  Widget _chip(
    String label,
    bool on,
    VoidCallback onTap, {
    bool small = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(
          horizontal: small ? 12 : 14,
          vertical: small ? 7 : 10,
        ),
        decoration: BoxDecoration(
          color: on ? AppleMusicTheme.accent : const Color(0x22FFFFFF),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: on ? AppleMusicTheme.accent : const Color(0x33FFFFFF),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: CupertinoColors.white,
            fontSize: small ? 13 : 15,
            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = _genres.length;
    final hint = count < TasteQuickStart.minPicks
        ? 'Elige al menos ${TasteQuickStart.minPicks - count} más'
        : '$count de ${TasteQuickStart.maxPicks} elegidos';
    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        decoration: const BoxDecoration(
          color: Color(0xFF101014),
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '¿Qué te gusta escuchar?',
              style: TextStyle(
                color: CupertinoColors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Elige de 3 a 5 estilos (y si quieres, algunos artistas). Tu Inicio y DJ Pulso arrancan con esto y siguen aprendiendo de lo que escuches. $hint.',
              style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 14),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final g in TasteQuickStart.genres)
                          _chip(
                            '${g.emoji}  ${g.label}',
                            _genres.contains(g.id),
                            () => _toggleGenre(g.id),
                          ),
                      ],
                    ),
                    for (final g in TasteQuickStart.genres)
                      if (_genres.contains(g.id)) ...[
                        const SizedBox(height: 16),
                        Text(
                          g.label.toUpperCase(),
                          style: const TextStyle(
                            color: Color(0x99FFFFFF),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final a in TasteQuickStart.suggestedArtists(
                              g.id,
                            ))
                              _chip(
                                a,
                                _artists.containsKey(a),
                                () => _toggleArtist(a, g.id),
                                small: true,
                              ),
                          ],
                        ),
                      ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  onPressed: _saving ? null : _skip,
                  child: Text(
                    widget.firstRun ? 'Omitir' : 'Cancelar',
                    style: const TextStyle(color: Color(0xB3FFFFFF)),
                  ),
                ),
                const Spacer(),
                CupertinoButton.filled(
                  onPressed: _canSave ? _save : null,
                  child: Text(_saving ? 'Guardando…' : 'Listo'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
