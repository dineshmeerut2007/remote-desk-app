import Flutter
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let secureChannelName = "com.remotedesk/secure_storage"
  private let rdpChannelName = "com.remotedesk/rdp"
  private let keychainService = "com.remotedesk.remoteDeskApp"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    let secureChannel = FlutterMethodChannel(
      name: secureChannelName,
      binaryMessenger: messenger
    )
    secureChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self,
            let args = call.arguments as? [String: Any],
            let key = args["key"] as? String,
            !key.isEmpty else {
        result(FlutterError(code: "INVALID_KEY", message: "Storage key is required", details: nil))
        return
      }
      switch call.method {
      case "write":
        let value = args["value"] as? String ?? ""
        self.keychainWrite(key: key, value: value)
        result(nil)
      case "read":
        result(self.keychainRead(key: key))
      case "delete":
        self.keychainDelete(key: key)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let rdpChannel = FlutterMethodChannel(
      name: rdpChannelName,
      binaryMessenger: messenger
    )
    rdpChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "openUri":
        guard let raw = args["uri"] as? String, let url = URL(string: raw) else {
          result(false)
          return
        }
        DispatchQueue.main.async {
          if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:]) { success in
              result(success)
            }
          } else {
            result(false)
          }
        }
      case "shareRdpFile":
        let filename = args["filename"] as? String ?? "connection.rdp"
        let content = args["content"] as? String ?? ""
        result(self.shareRdpFile(filename: filename, content: content))
      case "connectFreeRdp":
        // Hook point: integrate FreeRDP iOS XCFramework and present native RDP VC here.
        result(false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func keychainWrite(key: String, value: String) {
    let data = Data(value.utf8)
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: key,
    ]
    SecItemDelete(query as CFDictionary)
    var attributes = query
    attributes[kSecValueData as String] = data
    attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    SecItemAdd(attributes as CFDictionary, nil)
  }

  private func keychainRead(key: String) -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: key,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  private func keychainDelete(key: String) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: key,
    ]
    SecItemDelete(query as CFDictionary)
  }

  private func shareRdpFile(filename: String, content: String) -> Bool {
    let safeName = filename.replacingOccurrences(
      of: "[^A-Za-z0-9._-]",
      with: "_",
      options: .regularExpression
    )
    let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
    do {
      try content.write(to: fileURL, atomically: true, encoding: .utf8)
    } catch {
      return false
    }
    DispatchQueue.main.async {
      guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
            let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
        return
      }
      let activityVC = UIActivityViewController(
        activityItems: [fileURL],
        applicationActivities: nil
      )
      activityVC.popoverPresentationController?.sourceView = root.view
      root.present(activityVC, animated: true)
    }
    return true
  }
}
