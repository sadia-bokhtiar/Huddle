import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/room.dart';
import 'auth_service.dart';

class RoomService {
  static Future<Map<String, String>> _headers() async {
    final token = await AuthService.getToken();
    if (token == null) {
      throw Exception('Please sign in again');
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  static Exception _errorFrom(http.Response response, String fallback) {
    if (response.statusCode == 401) {
      return Exception('Your session expired. Please sign in again');
    }
    try {
      final data = jsonDecode(response.body);
      return Exception(data['error'] ?? fallback);
    } catch (_) {
      return Exception(fallback);
    }
  }

  static Uri _uri(String path, [Map<String, String>? query]) {
    return Uri.parse('${AuthService.baseUrl}$path')
        .replace(queryParameters: query);
  }

  // ---------- rooms ----------

  static Future<List<RoomData>> fetchRooms() async {
    final response = await http.get(_uri('/rooms'), headers: await _headers());

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return (data['rooms'] as List)
          .map((item) => RoomData.fromJson(item as Map<String, dynamic>))
          .toList();
    }

    throw _errorFrom(response, 'Could not load rooms');
  }

  static Future<RoomData> createRoom({
    required String name,
    required String type,
    required String description,
  }) async {
    final response = await http.post(
      _uri('/rooms'),
      headers: await _headers(),
      body: jsonEncode({
        'roomName': name,
        'roomType': type,
        'description': description,
      }),
    );

    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RoomData.fromJson(data['room'] as Map<String, dynamic>);
    }

    throw _errorFrom(response, 'Could not create the room');
  }

  // ---------- messages ----------

  /// Latest page:        fetchMessages(roomId)
  /// Older messages:     fetchMessages(roomId, before: page.nextCursor)
  /// Only new messages:  fetchMessages(roomId, after: lastSeenMessageId)
  static Future<MessagePage> fetchMessages(
    int roomId, {
    int? before,
    int? after,
    int limit = 30,
  }) async {
    final query = <String, String>{'limit': '$limit'};
    if (before != null) query['before'] = '$before';
    if (after != null) query['after'] = '$after';

    final response = await http.get(
      _uri('/rooms/$roomId/messages', query),
      headers: await _headers(),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final messages = (data['messages'] as List)
          .map((item) => RoomMessage.fromJson(item as Map<String, dynamic>))
          .toList();

      return MessagePage(
        messages: messages,
        hasMore: data['hasMore'] == true,
        nextCursor: (data['nextCursor'] as num?)?.toInt(),
      );
    }

    throw _errorFrom(response, 'Could not load messages');
  }

  static Future<RoomMessage> sendMessage(int roomId, String text) async {
    final response = await http.post(
      _uri('/rooms/$roomId/messages'),
      headers: await _headers(),
      body: jsonEncode({'message': text}),
    );

    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RoomMessage.fromJson(data['message'] as Map<String, dynamic>);
    }

    throw _errorFrom(response, 'Could not send the message');
  }

  // ---------- members ----------

  static Future<List<RoomMember>> fetchMembers(int roomId) async {
    final response = await http.get(
      _uri('/rooms/$roomId/members'),
      headers: await _headers(),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return (data['members'] as List)
          .map((item) => RoomMember.fromJson(item as Map<String, dynamic>))
          .toList();
    }

    throw _errorFrom(response, 'Could not load members');
  }

  /// Host only. Adds a person by Huddle ID (with or without the @).
  static Future<RoomMember> addMember(int roomId, String huddleId) async {
    final response = await http.post(
      _uri('/rooms/$roomId/members'),
      headers: await _headers(),
      body: jsonEncode({'huddleId': huddleId}),
    );

    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RoomMember.fromJson(data['member'] as Map<String, dynamic>);
    }

    throw _errorFrom(response, 'Could not add the member');
  }
}