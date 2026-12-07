import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

/// Small authenticated GraphQL client used by the Flutter feed.
class GraphQlService {
  static Future<Map<String, dynamic>> execute(
    String query, {
    Map<String, dynamic> variables = const {},
  }) async {
    final token = await AuthService.getToken();
    if (token == null) throw Exception('Please sign in again');

    final response = await http.post(
      Uri.parse('${AuthService.baseUrl}/graphql'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'query': query, 'variables': variables}),
    );
    Map<String, dynamic> body;
    try {
      body = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    } catch (_) {
      throw Exception('The server returned an invalid GraphQL response');
    }

    if (response.statusCode == 401) {
      throw Exception('Your session expired. Please sign in again');
    }
    final errors = body['errors'];
    if (errors is List && errors.isNotEmpty) {
      final error = errors.first;
      final message = error is Map ? error['message']?.toString() : null;
      throw Exception(message ?? 'GraphQL request failed');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('GraphQL request failed (${response.statusCode})');
    }
    return Map<String, dynamic>.from(body['data'] as Map? ?? const {});
  }
}
