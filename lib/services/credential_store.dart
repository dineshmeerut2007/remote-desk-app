import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/connection_profile.dart';

/// Persists connection profiles and passwords using native platform security:
/// - Android: Keystore-backed AES/GCM encryption in `MainActivity.kt`
/// - iOS: Keychain Services (`Security.framework`) in `AppDelegate.swift`
///
/// Falls back to an in-memory map during unit tests or unsupported platforms.
class CredentialStore {
  CredentialStore({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.remotedesk/secure_storage');

  static const String _profilesKey = 'remotedesk.profiles.v1';
  static String _passwordKey(String id) => 'remotedesk.password.$id';

  final MethodChannel _channel;
  final Map<String, String> _memoryFallback = {};
  bool usingSecureBackend = true;

  Future<String?> _read(String key) async {
    try {
      final result = await _channel.invokeMethod<String>('read', {'key': key});
      return result;
    } on MissingPluginException {
      usingSecureBackend = false;
      return _memoryFallback[key];
    } on PlatformException {
      return _memoryFallback[key];
    }
  }

  Future<void> _write(String key, String value) async {
    try {
      await _channel.invokeMethod<void>('write', {'key': key, 'value': value});
    } on MissingPluginException {
      usingSecureBackend = false;
      _memoryFallback[key] = value;
    } on PlatformException {
      _memoryFallback[key] = value;
    }
  }

  Future<void> _delete(String key) async {
    try {
      await _channel.invokeMethod<void>('delete', {'key': key});
    } on MissingPluginException {
      usingSecureBackend = false;
      _memoryFallback.remove(key);
    } on PlatformException {
      _memoryFallback.remove(key);
    }
  }

  /// Loads saved profiles sorted by most recently used.
  Future<List<ConnectionProfile>> loadProfiles() async {
    final raw = await _read(_profilesKey);
    if (raw == null || raw.isEmpty) {
      return [];
    }
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final list = decoded
          .whereType<Map<String, dynamic>>()
          .map(ConnectionProfile.fromJson)
          .toList();
      list.sort((a, b) => b.lastConnectedAt.compareTo(a.lastConnectedAt));
      return list;
    } catch (_) {
      return [];
    }
  }

  /// Saves or updates a profile and optionally stores its password securely.
  Future<void> saveProfile(
    ConnectionProfile profile, {
    String? password,
  }) async {
    final profiles = await loadProfiles();
    final idx = profiles.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      profiles[idx] = profile;
    } else {
      profiles.insert(0, profile);
    }
    await _write(
      _profilesKey,
      jsonEncode(profiles.map((p) => p.toJson()).toList()),
    );

    if (profile.savePassword && password != null && password.isNotEmpty) {
      await _write(_passwordKey(profile.id), password);
    } else if (!profile.savePassword) {
      await _delete(_passwordKey(profile.id));
    }
  }

  /// Reads the stored password for a profile ID, or `null` if not saved.
  Future<String?> loadPassword(String profileId) =>
      _read(_passwordKey(profileId));

  /// Deletes a profile and its associated stored password.
  Future<void> deleteProfile(String profileId) async {
    final profiles = await loadProfiles()
      ..removeWhere((p) => p.id == profileId);
    await _write(
      _profilesKey,
      jsonEncode(profiles.map((p) => p.toJson()).toList()),
    );
    await _delete(_passwordKey(profileId));
  }
}
