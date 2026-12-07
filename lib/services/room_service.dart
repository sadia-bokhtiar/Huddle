import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;

import '../models/room.dart';
import 'auth_service.dart';
import 'graphql_service.dart';
import 'youtube_links.dart';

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

  static Future<List<Map<String, dynamic>>> fetchIceServers() async {
    final response = await http.get(
      _uri('/rtc-config'),
      headers: await _headers(),
    );
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return (data['iceServers'] as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    }
    throw _errorFrom(response, 'Could not load call network settings');
  }

  // ---------- room calls, events and shared exploration ----------

  static Future<Map<String, dynamic>> _getRoomFeature(String path) async {
    final response = await http.get(_uri(path), headers: await _headers());
    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    }
    throw _errorFrom(response, 'Could not load room details');
  }

  static Future<Map<String, dynamic>> _postRoomFeature(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await http.post(
      _uri(path),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    }
    throw _errorFrom(response, 'Could not save room details');
  }

  static Future<Map<String, dynamic>> _putRoomFeature(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await http.put(
      _uri(path),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    }
    throw _errorFrom(response, 'Could not update room details');
  }

  static Future<List<Map<String, dynamic>>> fetchCallHistory(int roomId) async {
    final data = await _getRoomFeature('/rooms/$roomId/calls');
    return (data['calls'] as List? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> fetchRoomEvents(int roomId) async {
    final data = await _getRoomFeature('/rooms/$roomId/events');
    return (data['events'] as List? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  static Future<Map<String, dynamic>> createRoomEvent({
    required int roomId,
    required String title,
    required String description,
    required DateTime startsAt,
  }) => _postRoomFeature('/rooms/$roomId/events', {
    'title': title,
    'description': description,
    'startsAt': startsAt.toUtc().toIso8601String(),
  });

  static Future<Map<String, dynamic>?> fetchExploration(int roomId) async {
    final data = await _getRoomFeature('/rooms/$roomId/exploration');
    final session = data['session'];
    return session == null ? null : Map<String, dynamic>.from(session as Map);
  }

  static Future<Map<String, dynamic>> startExploration({
    required int roomId,
    required String placeName,
    required double latitude,
    required double longitude,
    required double zoom,
  }) async {
    final data = await _postRoomFeature('/rooms/$roomId/exploration', {
      'placeName': placeName,
      'latitude': latitude,
      'longitude': longitude,
      'zoom': zoom,
    });
    return Map<String, dynamic>.from(data['session'] as Map);
  }

  static Future<void> updateExploration({
    required int roomId,
    required int explorationId,
    required double latitude,
    required double longitude,
    required double zoom,
  }) async {
    await _putRoomFeature('/rooms/$roomId/exploration/$explorationId', {
      'latitude': latitude,
      'longitude': longitude,
      'zoom': zoom,
    });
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
    if (after == null) {
      final data = await GraphQlService.execute(
        r'''
        query RoomMessages($roomId: Int!, $limit: Int!, $before: Int) {
          roomMessages(roomId: $roomId, limit: $limit, before: $before) {
            messageId roomId message createdAt
            sender { userId displayName huddleId }
          }
        }
        ''',
        variables: {'roomId': roomId, 'limit': limit, 'before': before},
      );
      final messages = (data['roomMessages'] as List)
          .map(
            (item) =>
                RoomMessage.fromJson(Map<String, dynamic>.from(item as Map)),
          )
          .toList();
      final hasMore = messages.length == limit;
      return MessagePage(
        messages: messages,
        hasMore: hasMore,
        nextCursor: hasMore && messages.isNotEmpty ? messages.first.id : null,
      );
    }

    final query = <String, String>{'limit': '$limit'};
    if (before != null) query['before'] = '$before';
    query['after'] = '$after';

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
    final data = await GraphQlService.execute(
      r'''
      mutation AddRoomMessage($roomId: Int!, $content: String!) {
        addRoomMessage(roomId: $roomId, content: $content) {
          messageId roomId message createdAt
          sender { userId displayName huddleId }
        }
      }
      ''',
      variables: {'roomId': roomId, 'content': text},
    );
    return RoomMessage.fromJson(
      Map<String, dynamic>.from(data['addRoomMessage'] as Map),
    );
  }

  static Future<void> deleteMessage(int roomId, int messageId) async {
    await GraphQlService.execute(
      r'''
      mutation DeleteRoomMessage($roomId: Int!, $messageId: Int!) {
        deleteRoomMessage(roomId: $roomId, messageId: $messageId)
      }
      ''',
      variables: {'roomId': roomId, 'messageId': messageId},
    );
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

  // ---------- room media ----------

  static Future<List<RoomMediaItem>> fetchMedia(int roomId) async {
    final response = await http.get(
      _uri('/rooms/$roomId/media'),
      headers: await _headers(),
    );
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return (data['media'] as List)
          .map((item) => RoomMediaItem.fromJson(item as Map<String, dynamic>))
          .toList();
    }
    throw _errorFrom(response, 'Could not load room media');
  }

  static Future<RoomMediaItem> uploadMedia(
    int roomId,
    PlatformFile file, {
    String? title,
  }) async {
    final fileLength = await file.length();
    if (fileLength == null) {
      throw Exception('Could not read the selected file. Choose it again.');
    }
    final headers = await _headers();
    headers.remove('Content-Type'); // MultipartRequest adds its own boundary.
    final request = http.MultipartRequest('POST', _uri('/rooms/$roomId/media'))
      ..headers.addAll(headers)
      ..fields['title'] = (title?.trim().isNotEmpty ?? false)
          ? title!.trim()
          : file.name;

    request.files.add(
      http.MultipartFile(
        'file',
        file.readAsByteStream(),
        fileLength,
        filename: file.name,
      ),
    );

    final response = await http.Response.fromStream(await request.send());
    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RoomMediaItem.fromJson(data['media'] as Map<String, dynamic>);
    }
    throw _errorFrom(response, 'Could not upload the media');
  }

  static Future<RoomMediaItem> addYouTubeVideo(
    int roomId,
    String url, {
    String? title,
  }) async {
    final videoId = youtubeVideoIdFromUrl(url);
    if (videoId == null) {
      throw Exception('Paste a valid YouTube video link');
    }
    final response = await http.post(
      _uri('/rooms/$roomId/media/youtube'),
      headers: await _headers(),
      body: jsonEncode({
        'url': youtubeWatchUrl(videoId),
        'title': title?.trim() ?? '',
      }),
    );
    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RoomMediaItem.fromJson(data['media'] as Map<String, dynamic>);
    }
    throw _errorFrom(response, 'Could not add this YouTube video');
  }

  static Future<void> deleteMedia(int roomId, int mediaId) async {
    final response = await http.delete(
      _uri('/rooms/$roomId/media/$mediaId'),
      headers: await _headers(),
    );
    if (response.statusCode == 200) return;
    throw _errorFrom(response, 'Could not remove this room media');
  }

  static Future<Uint8List> downloadMediaFile(int roomId, String fileUrl) async {
    final token = await AuthService.getToken();
    if (token == null) throw Exception('Please sign in again');

    final response = await http
        .get(_uri(fileUrl), headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(minutes: 3));
    if (response.statusCode == 200) return response.bodyBytes;
    throw _errorFrom(response, 'Could not download this room file');
  }

  static Future<Uri> createMediaStreamUrl(
    int roomId,
    int mediaId,
    String fileUrl,
  ) async {
    final response = await http.post(
      _uri('/rooms/$roomId/media/$mediaId/stream-token'),
      headers: await _headers(),
    );
    if (response.statusCode != 200) {
      throw _errorFrom(response, 'Could not prepare this media for playback');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return Uri.parse(
      '${AuthService.baseUrl}$fileUrl',
    ).replace(queryParameters: {'streamToken': data['streamToken'] as String});
  }

  // ---------- shared playback ----------

  static Future<WatchSessionData> startOrResumeWatchSession(
    int roomId,
    int mediaId,
  ) async {
    final response = await http.post(
      _uri('/rooms/$roomId/watch-sessions'),
      headers: await _headers(),
      body: jsonEncode({'mediaId': mediaId}),
    );
    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return WatchSessionData.fromJson(data['session'] as Map<String, dynamic>);
    }
    throw _errorFrom(response, 'Could not start shared playback');
  }

  static Future<void> savePlaybackState({
    required int roomId,
    required int sessionId,
    required int currentPositionMs,
    required String playbackStatus,
  }) async {
    final response = await http.patch(
      _uri('/rooms/$roomId/watch-sessions/$sessionId'),
      headers: await _headers(),
      body: jsonEncode({
        'currentPositionMs': currentPositionMs,
        'playbackStatus': playbackStatus,
      }),
    );
    if (response.statusCode != 200) {
      throw _errorFrom(response, 'Could not update shared playback');
    }
  }

  static Future<void> saveWatchReaction({
    required int roomId,
    required int sessionId,
    required String reactionType,
  }) async {
    final response = await http.post(
      _uri('/rooms/$roomId/watch-sessions/$sessionId/reactions'),
      headers: await _headers(),
      body: jsonEncode({'reactionType': reactionType}),
    );
    if (response.statusCode != 201) {
      throw _errorFrom(response, 'Could not save the reaction');
    }
  }
}
