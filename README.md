# RemoteDesk — Android & iOS Remote Desktop App (Flutter)

एक cross-platform **Android & iOS** Flutter ऐप जिससे आप **RDP** और **VNC** दोनों प्रोटोकॉल से किसी भी रिमोट डेस्कटॉप से जुड़ सकते हैं।

## मुख्य Features
- **Server Address (IPv4 / IPv6 / Hostname)**: अलग-अलग input mode chips, strict validation, और numeric-friendly keyboard।
- **Port Number**: प्रोटोकॉल बदलने पर default port auto-fill होता है (**RDP: `3389`**, **VNC: `5900`**), custom port (`1–65535`) व quick preset chips।
- **Username & Password Authentication**: शो/हाइड पासवर्ड टॉगल, RDP के लिए optional **Domain** और **TLS / NLA (CredSSP)** स्विच।
- **Secure Credential Storage**: पासवर्ड plaintext JSON में नहीं रखे जाते — Android पर **Keystore AES/GCM** (`MainActivity.kt`) और iOS पर **Keychain** (`AppDelegate.swift`) का उपयोग होता है।
- **Built-in VNC (RFB 3.3 / 3.8) Engine**: Pure-Dart TCP client (`lib/services/vnc_client.dart`) जो DES challenge-response authentication (`lib/services/des_cipher.dart`), live framebuffer rendering, touch-to-mouse, और keyboard (`Ctrl+Alt+Del` सहित) सपोर्ट करता है।
- **Real RDP X.224 Handshake Probe + `.rdp` Export**: `lib/services/rdp_protocol.dart` असली `TPKT + X.224 (RDP_NEG_REQ)` पैकेट भेजकर सर्वर की उपलब्धता, latency (ms), और NLA/TLS सुरक्षा जाँचता है। साथ ही standard `.rdp` फ़ाइल जेनरेट/शेयर करने, `rdp://` app से खोलने, और native **FreeRDP SDK** जोड़ने के लिए `MethodChannel('com.remotedesk/rdp')` hook उपलब्ध है।

## Project Structure
```text
remote_desk_app/
├── lib/
│   ├── main.dart
│   ├── models/connection_profile.dart
│   ├── screens/
│   │   ├── connect_screen.dart
│   │   ├── saved_screen.dart
│   │   └── session_screen.dart
│   └── services/
│       ├── credential_store.dart
│       ├── des_cipher.dart
│       ├── rdp_protocol.dart
│       ├── rdp_service.dart
│       ├── validators.dart
│       └── vnc_client.dart
├── android/app/src/main/
│   ├── AndroidManifest.xml          # INTERNET, FileProvider, rdp/vnc queries
│   ├── res/xml/file_paths.xml
│   └── kotlin/.../MainActivity.kt   # Keystore AES/GCM & RDP/Share bridge
├── ios/Runner/
│   ├── Info.plist                   # Local Network permission & URL schemes
│   └── AppDelegate.swift            # Keychain & RDP/Share bridge
└── test/
    ├── verify_core.dart             # Zero-dependency Dart verification suite
    └── remote_desk_test.dart        # Flutter unit & widget tests
```

## Run & Build (Android & iOS)

1. Dependencies लाएँ और tests चलाएँ:
   ```bash
   cd remote_desk_app
   flutter pub get
   flutter test
   ```
2. **Android APK Build**:
   ```bash
   flutter build apk --release
   ```
3. **iOS IPA Build** (macOS + Xcode आवश्यक):
   ```bash
   flutter build ipa --release
   ```
4. **Core Protocol Verification (Zero Dependencies)**:
   ```bash
   dart run test/verify_core.dart
   ```

## Embedded RDP (Optional)
Full in-app Windows RDP rendering के लिए आप FreeRDP (`libfreerdp-client` Android / `FreeRDP.xcframework` iOS) को `MainActivity.kt` और `AppDelegate.swift` में `connectFreeRdp` MethodChannel handler से जोड़ सकते हैं। तब तक ऐप `.rdp` फ़ाइल शेयरिंग और `rdp://` app handoff के साथ काम करता है।
