import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SecureAuthStorage extends LocalStorage {
  static const _key = 'finnora.auth.v1';
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  @override
  Future<void> initialize() async {}
  @override
  Future<String?> accessToken() => _storage.read(key: _key);
  @override
  Future<bool> hasAccessToken() async => (await accessToken()) != null;
  @override
  Future<void> persistSession(String persistSessionString) =>
      _storage.write(key: _key, value: persistSessionString);
  @override
  Future<void> removePersistedSession() => _storage.delete(key: _key);
}

class SecurePkceStorage extends GotrueAsyncStorage {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  @override
  Future<String?> getItem({required String key}) =>
      _storage.read(key: 'finnora.pkce.$key');
  @override
  Future<void> removeItem({required String key}) =>
      _storage.delete(key: 'finnora.pkce.$key');
  @override
  Future<void> setItem({required String key, required String value}) =>
      _storage.write(key: 'finnora.pkce.$key', value: value);
}
