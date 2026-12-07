import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // Same channel the Android MainActivity exposes; on iOS only versionInfo
    // exists (self-update is impossible: the app is sideloaded).
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ApoloUpdater") {
      let channel = FlutterMethodChannel(
        name: "apolo/updater", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "versionInfo" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let info = Bundle.main.infoDictionary ?? [:]
        result([
          "versionName": info["CFBundleShortVersionString"] as? String ?? "",
          "versionCode": Int(info["CFBundleVersion"] as? String ?? "") ?? 0,
          "model": AppDelegate.machineModel(),
        ])
      }
    }
  }

  /// Hardware identifier such as "iPhone10,3" (iPhone X).
  private static func machineModel() -> String {
    var sys = utsname()
    uname(&sys)
    let id = withUnsafeBytes(of: &sys.machine) { raw in
      String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
    }
    return "Apple \(id)"
  }
}
