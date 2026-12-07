import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Thrown by login() when the password is right but the email was never
/// verified. The app then opens the "enter your code" screen.
class VerificationRequiredException implements Exception {
  final String email;
  final String message;

  VerificationRequiredException(
    this.email, [
    this.message = 'Please verify your email to continue',
  ]);

  @override
  String toString() => message;
}

class AuthService {
  static const _configuredBaseUrl = String.fromEnvironment(
    'HUDDLE_API_BASE_URL',
    defaultValue: '',
  );

  // Chrome and desktop use the backend on this computer. A physical Android
  // phone reaches the same backend over Wi-Fi using the computer's LAN IP.
  static String get baseUrl {
    if (_configuredBaseUrl.trim().isNotEmpty) {
      return _configuredBaseUrl.trim().replaceFirst(RegExp(r'/$'), '');
    }
    if (kIsWeb ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux) {
      return 'http://localhost:3000';
    }

    // Update this if the computer receives a different Wi-Fi IP address.
    return 'http://192.168.0.106:3000';
  }

  static const storage = FlutterSecureStorage();
  static const _tokenKey = 'auth_token';

  static Future<String?> getToken() => storage.read(key: _tokenKey);

  // ---------------------------------------------------------------
  // Common helpers
  // ---------------------------------------------------------------

  static Future<Map<String, String>> _authHeaders() async {
    final token = await getToken();

    if (token == null) {
      throw Exception('Please login first');
    }

    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  static Map<String, dynamic> _decodeResponse(http.Response response) {
    final data = jsonDecode(response.body);

    if (data is Map<String, dynamic>) {
      return data;
    }

    throw Exception('Invalid server response');
  }

  static void _checkResponse(
    http.Response response,
    Map<String, dynamic> data,
  ) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(data['error'] ?? 'Something went wrong');
    }
  }

  // ---------------------------------------------------------------
  // Registration
  // ---------------------------------------------------------------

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

    final data = _decodeResponse(response);

    if (response.statusCode == 201) {
      return {
        'email': data['email'] as String,
        'emailSent': data['emailSent'] == true,
      };
    }

    throw Exception(data['error'] ?? 'Registration failed');
  }

  // ---------------------------------------------------------------
  // Email verification
  // ---------------------------------------------------------------

  static Future<Map<String, dynamic>> verifyEmail({
    required String email,
    required String code,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/verify-email'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'code': code}),
    );

    final data = _decodeResponse(response);

    if (response.statusCode == 200) {
      await storage.write(key: _tokenKey, value: data['token']);
      return Map<String, dynamic>.from(data['user']);
    }

    throw Exception(data['error'] ?? 'Verification failed');
  }

  static Future<void> resendCode(String email) async {
    final response = await http.post(
      Uri.parse('$baseUrl/resend-code'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email}),
    );

    if (response.statusCode == 200) return;

    final data = _decodeResponse(response);
    throw Exception(data['error'] ?? 'Could not send a new code');
  }

  // ---------------------------------------------------------------
  // Login
  // ---------------------------------------------------------------

  static Future<String> login({
    required String email,
    required String password,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'password': password}),
    );

    final data = _decodeResponse(response);

    if ((response.statusCode == 200 || response.statusCode == 429) &&
        data['needsLoginVerification'] == true) {
      return data['email'] as String? ?? email;
    }

    if ((response.statusCode == 403 || response.statusCode == 429) &&
        data['needsVerification'] == true) {
      throw VerificationRequiredException(data['email'] as String? ?? email);
    }

    throw Exception(data['error'] ?? 'Login failed');
  }

  static Future<Map<String, dynamic>> verifyLoginCode({
    required String email,
    required String code,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/verify-login-code'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'code': code}),
    );

    final data = _decodeResponse(response);

    if (response.statusCode == 200) {
      await storage.write(key: _tokenKey, value: data['token']);
      return Map<String, dynamic>.from(data['user']);
    }

    throw Exception(data['error'] ?? 'Verification failed');
  }

  // ---------------------------------------------------------------
  // Current user
  // ---------------------------------------------------------------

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
      final data = _decodeResponse(response);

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

  // ---------------------------------------------------------------
  // Huddle ID availability
  // ---------------------------------------------------------------

  static Future<bool> isHuddleIdAvailable(String huddleId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/check-huddle-id/$huddleId'),
    );

    final data = _decodeResponse(response);
    return data['available'] == true;
  }

  // ---------------------------------------------------------------
  // ROOMS
  // ---------------------------------------------------------------

  /// Create a new room.
  /// The logged-in user automatically becomes the host.
  static Future<Map<String, dynamic>> createRoom({
    required String roomName,
    required String roomType,
    String description = '',
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/rooms'),
      headers: await _authHeaders(),
      body: jsonEncode({
        'roomName': roomName,
        'roomType': roomType,
        'description': description,
      }),
    );

    final data = _decodeResponse(response);
    _checkResponse(response, data);

    return Map<String, dynamic>.from(data['room']);
  }

  /// Get all rooms where the current user is a member.
  static Future<List<Map<String, dynamic>>> getRooms() async {
    final response = await http.get(
      Uri.parse('$baseUrl/rooms'),
      headers: await _authHeaders(),
    );

    final data = _decodeResponse(response);
    _checkResponse(response, data);

    final rooms = data['rooms'] as List<dynamic>;

    return rooms.map((room) => Map<String, dynamic>.from(room)).toList();
  }

  // ---------------------------------------------------------------
  // ROOM MESSAGES
  // ---------------------------------------------------------------

  /// Load messages from a room.
  ///
  /// First page:
  /// getRoomMessages(roomId: 1)
  ///
  /// Older messages:
  /// getRoomMessages(roomId: 1, before: 50)
  static Future<Map<String, dynamic>> getRoomMessages({
    required int roomId,
    int limit = 20,
    int? before,
  }) async {
    final queryParameters = <String, String>{'limit': limit.toString()};

    if (before != null) {
      queryParameters['before'] = before.toString();
    }

    final uri = Uri.parse('$baseUrl/rooms/$roomId/messages')
        .replace(queryParameters: queryParameters);

    final response = await http.get(uri, headers: await _authHeaders());

    final data = _decodeResponse(response);
    _checkResponse(response, data);

    return {
      'messages': (data['messages'] as List<dynamic>)
          .map((message) => Map<String, dynamic>.from(message))
          .toList(),
      'hasMore': data['hasMore'] == true,
      'nextCursor': data['nextCursor'],
    };
  }

  /// Send a message to a room.
  /// The server identifies the sender using the JWT token.
  static Future<Map<String, dynamic>> sendRoomMessage({
    required int roomId,
    required String message,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/rooms/$roomId/messages'),
      headers: await _authHeaders(),
      body: jsonEncode({'message': message}),
    );

    final data = _decodeResponse(response);
    _checkResponse(response, data);

    return Map<String, dynamic>.from(data['message']);
  }

  // ---------------------------------------------------------------
  // Logout
  // ---------------------------------------------------------------

  static Future<void> logout() async {
    await storage.delete(key: _tokenKey);
  }
}
