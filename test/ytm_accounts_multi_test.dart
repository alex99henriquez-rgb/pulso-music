import 'dart:convert';
import 'dart:io';

import 'package:apple_ytm/controller/play_history_controller.dart';
import 'package:apple_ytm/controller/ytm_account_controller.dart';
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/ytm_dao.dart';
import 'package:apple_ytm/dao/ytm_login_policy.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// InnerTube falso: el nombre de la cuenta depende de la cookie activa.
class _FakeApi extends InnerTubeDao {
  String? cookie;
  @override
  bool get isSignedIn => cookie != null;
  @override
  void setSession({required String cookie, int sessionIndex = 0, String? pageId, String? visitorData}) {
    this.cookie = cookie;
  }

  @override
  void signOut() => cookie = null;
}

class _FakeYtm extends YtmDao {
  _FakeYtm(this.api) : super(api);
  final _FakeApi api;

  /// Si no es null, todas las cuentas devuelven este nombre.
  String? forcedName;

  @override
  Future<String?> fetchAccountName() async {
    if (forcedName != null) return forcedName;
    final c = api.cookie ?? '';
    return RegExp(r'SAPISID=(\w+)').firstMatch(c)?.group(1);
  }

  @override
  Future<List<Never>> fetchAccountTracks(String browseId, {int maxPages = 8, int maxItems = 2000}) async =>
      const [];
}

class _FakeHistory implements PlayHistoryController {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

String cookieFor(String sap) => 'SID=x$sap; SAPISID=$sap; __Secure-3PAPISID=$sap';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pulso_ytm_accounts');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
  });

  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  YtmAccountController make(_FakeYtm Function(_FakeApi) _) {
    final api = _FakeApi();
    return YtmAccountController(api, _ytm = _FakeYtm(api), _FakeHistory());
  }

  test('YouTube Music: agregar 4 cuentas, borrar todas y volver a agregar sin bloqueo', () async {
    final c = make((a) => _FakeYtm(a));
    for (var i = 1; i <= 4; i++) {
      expect(await c.connectWithCookie(cookieFor('S$i')), isTrue);
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.accounts.length, 4);
    expect(c.accounts.map((a) => a.id).toSet().length, 4, reason: 'IDs sin colisión');

    // Borrar una por una.
    for (final id in c.accounts.map((a) => a.id).toList()) {
      await c.disconnect(accountId: id);
    }
    expect(c.accounts, isEmpty);

    // Volver a agregar varias veces.
    for (var round = 0; round < 2; round++) {
      for (var i = 1; i <= 3; i++) {
        expect(await c.connectWithCookie(cookieFor('R${round}S$i')), isTrue);
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(c.accounts.length, 3);
      final saved = jsonDecode(await File('${dir.path}/pulso_ytm_accounts.json').readAsString());
      expect((saved['accounts'] as List).length, 3);
      await c.disconnect();
      expect(c.accounts, isEmpty);
    }

    // Tras reiniciar la app se puede seguir agregando.
    final again = make((a) => _FakeYtm(a));
    await again.init();
    for (var i = 1; i <= 3; i++) {
      await again.connectWithCookie(cookieFor('Z$i'));
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(again.accounts.length, 3);
  });

  test('YouTube Music: dos cuentas distintas con el mismo nombre no se fusionan', () async {
    final c = make((a) => _FakeYtm(a));
    _ytm.forcedName = 'Alex';
    await c.connectWithCookie(cookieFor('AAA'));
    await c.connectWithCookie(cookieFor('BBB'));
    await c.connectWithCookie(cookieFor('CCC'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.accounts.length, 3);
    // La misma cuenta (mismo SAPISID) sí se renueva, no se duplica.
    await c.connectWithCookie('${cookieFor('BBB')}; EXTRA=1');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.accounts.length, 3);
  });

  test('Login YTM: la primera carga de accounts.google.com no autoriza capturar una cookie vieja', () {
    const old = 'SAPISID=OLD';
    // Cookie vieja que sobrevivió a la limpieza, sin login real: no capturar.
    expect(
      YtmLoginPolicy.shouldCapture(
          cookie: old, hasAuth: true, initialCookie: old, sawCredentialPage: false, returnedToMusic: false),
      isFalse,
    );
    expect(
      YtmLoginPolicy.shouldCapture(
          cookie: old, hasAuth: true, initialCookie: old, sawCredentialPage: true, returnedToMusic: false),
      isFalse,
    );
    // Login real y vuelta a YouTube Music: capturar.
    expect(
      YtmLoginPolicy.shouldCapture(
          cookie: old, hasAuth: true, initialCookie: old, sawCredentialPage: true, returnedToMusic: true),
      isTrue,
    );
    // Cookie nueva: capturar.
    expect(
      YtmLoginPolicy.shouldCapture(
          cookie: 'SAPISID=NEW', hasAuth: true, initialCookie: old, sawCredentialPage: false, returnedToMusic: false),
      isTrue,
    );
    expect(
      YtmLoginPolicy.shouldCapture(
          cookie: 'SID=1', hasAuth: false, initialCookie: null, sawCredentialPage: true, returnedToMusic: true),
      isFalse,
    );
    expect(YtmLoginPolicy.loginUrl.contains('prompt=select_account'), isTrue);
    expect(YtmLoginPolicy.isGoogleHost('https://accounts.google.com/ServiceLogin'), isTrue);
    expect(YtmLoginPolicy.isMusicHost('https://music.youtube.com/'), isTrue);
  });
}

late _FakeYtm _ytm;
