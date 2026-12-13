import 'package:flutter/cupertino.dart';

import '../app/pulso_brand.dart';
import '../controller/cloud_sync_controller.dart';
import 'pulso/pulso_widgets.dart';

/// «Cuenta en la nube» (opcional): crear cuenta, iniciar sesión, sincronizar
/// (subir / restaurar con fusión o reemplazo), sincronización automática y
/// cerrar sesión. Pulso funciona igual sin cuenta.
class CloudAccountView extends StatefulWidget {
  const CloudAccountView({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context, rootNavigator: true).push(
        CupertinoPageRoute(builder: (_) => const CloudAccountView()),
      );

  @override
  State<CloudAccountView> createState() => _CloudAccountViewState();
}

class _CloudAccountViewState extends State<CloudAccountView> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();
  bool _creating = false;
  final cloud = CloudSyncController.I;

  @override
  void initState() {
    super.initState();
    if (cloud.signedIn) cloud.refreshInfo();
  }

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _name.dispose();
    super.dispose();
  }

  static String _fmt(DateTime? d) {
    if (d == null) return 'nunca';
    final l = d.toLocal();
    final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
    return '${l.day}/${l.month}/${l.year} $h:${l.minute.toString().padLeft(2, '0')} ${l.hour < 12 ? 'a. m.' : 'p. m.'}';
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        backgroundColor: PulsoBrand.base,
        navigationBar: const CupertinoNavigationBar(
          middle: Text('Cuenta en la nube'),
          backgroundColor: Color(0xD90E0E16),
        ),
        child: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: cloud,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 140),
              children: [
                PulsoGlassCard(
                  gradient: PulsoBrand.softGradient(),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(CupertinoIcons.cloud_fill, color: CupertinoColors.white, size: 32),
                      const SizedBox(height: 10),
                      Text(
                        cloud.signedIn ? 'Conectado como ${cloud.email ?? ''}' : 'Respalda tu biblioteca (opcional)',
                        style: const TextStyle(color: CupertinoColors.white, fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Guarda tus playlists, Me gusta, historial, gustos y ajustes para recuperarlos en otro '
                        'teléfono. Nunca se sube música ni tus sesiones de YouTube Music o Spotify. '
                        'Pulso funciona igual sin cuenta.',
                        style: TextStyle(color: Color(0xD9FFFFFF), fontSize: 14, height: 1.35),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (cloud.signedIn) ..._signedIn(context) else ..._signedOut(),
                if (cloud.error != null) ...[
                  const SizedBox(height: 14),
                  Text(cloud.error!, style: const TextStyle(color: PulsoBrand.coral, fontSize: 14)),
                ],
                if (cloud.status != null) ...[
                  const SizedBox(height: 10),
                  Text(cloud.status!, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 14)),
                ],
                const SizedBox(height: 24),
                const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(CupertinoIcons.lock_fill, color: Color(0x99FFFFFF), size: 16),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tu contraseña no se guarda en el teléfono: solo un token de sesión en el almacenamiento '
                        'privado de la app. En el servidor se guarda cifrada (PBKDF2).',
                        style: TextStyle(color: Color(0x99FFFFFF), fontSize: 12.5, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  List<Widget> _signedOut() => [
        CupertinoSlidingSegmentedControl<bool>(
          groupValue: _creating,
          thumbColor: const Color(0xFF2A2A36),
          backgroundColor: const Color(0xFF15151D),
          children: const {
            false: Padding(
                padding: EdgeInsets.symmetric(vertical: 7),
                child: Text('Iniciar sesión', style: TextStyle(color: CupertinoColors.white))),
            true: Padding(
                padding: EdgeInsets.symmetric(vertical: 7),
                child: Text('Crear cuenta', style: TextStyle(color: CupertinoColors.white))),
          },
          onValueChanged: (v) => setState(() => _creating = v ?? false),
        ),
        const SizedBox(height: 14),
        if (_creating) ...[
          CupertinoTextField(controller: _name, placeholder: 'Nombre (opcional)', padding: const EdgeInsets.all(14)),
          const SizedBox(height: 10),
        ],
        CupertinoTextField(
          controller: _email,
          placeholder: 'Correo',
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          padding: const EdgeInsets.all(14),
        ),
        const SizedBox(height: 10),
        CupertinoTextField(
          controller: _pass,
          placeholder: _creating ? 'Contraseña (mínimo 8)' : 'Contraseña',
          obscureText: true,
          autocorrect: false,
          padding: const EdgeInsets.all(14),
        ),
        const SizedBox(height: 16),
        PulsoGradientButton(
          label: _creating ? 'Crear cuenta' : 'Iniciar sesión',
          icon: _creating ? CupertinoIcons.person_add_solid : CupertinoIcons.person_crop_circle_fill,
          busy: cloud.busy,
          onPressed: () async {
            final email = _email.text, pass = _pass.text;
            final ok = _creating
                ? await cloud.register(email, pass, name: _name.text.trim().isEmpty ? null : _name.text.trim())
                : await cloud.login(email, pass);
            _pass.clear(); // la contraseña nunca se queda en memoria de la pantalla
            if (ok && mounted && !_creating) _askRestore();
          },
        ),
      ];

  List<Widget> _signedIn(BuildContext context) => [
        Text('Última sincronización: ${_fmt(cloud.lastSync)}',
            key: const Key('cloud_last_sync'),
            style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w600)),
        if (cloud.serverUp == false)
          const Text('Servidor no disponible: tus datos siguen seguros en el teléfono.',
              style: TextStyle(color: Color(0xFFFF9F0A), fontSize: 13)),
        Text('Última subida: ${_fmt(cloud.lastUpload)}', style: const TextStyle(color: Color(0xCCFFFFFF))),
        Text(
          'En la nube: ${cloud.remoteUpdated == null ? 'vacío' : '${_fmt(cloud.remoteUpdated)} · ${(cloud.remoteSize / 1024).toStringAsFixed(0)} KB'}',
          style: const TextStyle(color: Color(0xCCFFFFFF)),
        ),
        const SizedBox(height: 14),
        PulsoGradientButton(
          label: 'Sincronizar ahora',
          icon: CupertinoIcons.arrow_2_circlepath,
          busy: cloud.busy,
          onPressed: cloud.syncNow,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: PulsoGhostButton(
                label: 'Subir',
                icon: CupertinoIcons.cloud_upload,
                onPressed: cloud.upload,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PulsoGhostButton(
                label: 'Restaurar',
                icon: CupertinoIcons.cloud_download,
                onPressed: _askRestore,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        CupertinoListTile(
          padding: EdgeInsets.zero,
          title: const Text('Sincronizar automáticamente', style: TextStyle(color: CupertinoColors.white)),
          subtitle: const Text('Al cambiar playlists, Me gusta o historial', style: TextStyle(color: Color(0x99FFFFFF))),
          trailing: CupertinoSwitch(value: cloud.autoSync, onChanged: cloud.setAutoSync),
        ),
        const SizedBox(height: 12),
        PulsoGhostButton(
          label: 'Cerrar sesión',
          icon: CupertinoIcons.power,
          color: PulsoBrand.coral,
          onPressed: cloud.logout,
        ),
      ];

  void _askRestore() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Traer tu biblioteca de la nube'),
        message: const Text('Fusionar junta lo de la nube con lo de este teléfono sin duplicados. '
            'Reemplazar deja la versión de la nube en playlists, gustos y ajustes. Nunca se borran archivos.'),
        actions: [
          CupertinoActionSheetAction(
            isDefaultAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              cloud.restore();
            },
            child: const Text('Fusionar (recomendado)'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              cloud.restore(replace: true);
            },
            child: const Text('Reemplazar con la nube'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Ahora no')),
      ),
    );
  }
}
