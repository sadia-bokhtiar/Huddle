import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class AuthService {
  // Chrome / Windows desktop: localhost
  // Android emulator: http://10.0.2.2:3000
  static const String baseUrl = 'http://localhost:3000';

  static const storage = FlutterSecureStorage();
  static const _tokenKey = 'auth_token';

  static Future<String?> getToken() => storage.read(key: _tokenKey);

  static Future<Map<String, dynamic>> register({
    required String huddleId,
    required String displayName,
    required String email,
    required String password,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'huddleId': huddleId,
        'displayName': displayName,
        'email': email,
        'password': password,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 201) {
      await storage.write(key: _tokenKey, value: data['token']);
      return Map<String, dynamic>.from(data['user']);
    }

    throw Exception(data['error'] ?? 'Registration failed');
  }

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email,
        'password': password,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      await storage.write(key: _tokenKey, value: data['token']);
      return Map<String, dynamic>.from(data['user']);
    }

    throw Exception(data['error'] ?? 'Login failed');
  }

  /// Saved token diye user ferot dey.
  /// Token na thakle ba invalid/expired hole null (ar token muche dey).
  /// Server-e pouchate na parle exception throw kore, token muchha hoy na.
  static Future<Map<String, dynamic>?> currentUser() async {
    final token = await getToken();
    if (token == null) return null;

    final response = await http
        .get(
          Uri.parse('$baseUrl/me'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return {
        'userId': data['user_id'],
        'huddleId': data['huddle_id'],
        'displayName': data['display_name'],
        'email': data['email'],
      };
    }

    if (response.statusCode == 401 || response.statusCode == 404) {
      await logout();
    }
    return null;
  }

  static Future<bool> isHuddleIdAvailable(String huddleId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/check-huddle-id/$huddleId'),
    );
    final data = jsonDecode(response.body);
    return data['available'] == true;
  }

  static Future<void> logout() async {
    await storage.delete(key: _tokenKey);
  }
}