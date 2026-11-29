import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/post.dart';
import 'auth_service.dart';

class PostService {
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

  static Future<Post> createPost(String content) async {
    final response = await http.post(
      Uri.parse('${AuthService.baseUrl}/posts'),
      headers: await _headers(),
      body: jsonEncode({'content': content}),
    );

    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return Post.fromJson(data['post'] as Map<String, dynamic>);
    }

    throw _errorFrom(response, 'Could not create the post');
  }

  /// First page: fetchPosts(). Next page: fetchPosts(before: page.nextCursor).
  static Future<PostPage> fetchPosts({int? before, int limit = 10}) async {
    final query = <String, String>{'limit': '$limit'};
    if (before != null) query['before'] = '$before';

    final uri = Uri.parse('${AuthService.baseUrl}/posts')
        .replace(queryParameters: query);

    final response = await http.get(uri, headers: await _headers());

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final posts = (data['posts'] as List)
          .map((item) => Post.fromJson(item as Map<String, dynamic>))
          .toList();

      return PostPage(
        posts: posts,
        hasMore: data['hasMore'] == true,
        nextCursor: (data['nextCursor'] as num?)?.toInt(),
      );
    }

    throw _errorFrom(response, 'Could not load the feed');
  }

  static Future<Map<String, dynamic>> reactToPost(
    int postId,
    String type,
  ) async {
    final response = await http.post(
      Uri.parse('${AuthService.baseUrl}/posts/$postId/reactions'),
      headers: await _headers(),
      body: jsonEncode({'type': type}),
    );
    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw _errorFrom(response, 'Could not save your reaction');
  }

  static Future<List<PostComment>> fetchComments(int postId) async {
    final response = await http.get(
      Uri.parse('${AuthService.baseUrl}/posts/$postId/comments'),
      headers: await _headers(),
    );
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return (data['comments'] as List)
          .map((item) => PostComment.fromJson(item as Map<String, dynamic>))
          .toList();
    }
    throw _errorFrom(response, 'Could not load comments');
  }

  static Future<PostComment> addComment(int postId, String content) async {
    final response = await http.post(
      Uri.parse('${AuthService.baseUrl}/posts/$postId/comments'),
      headers: await _headers(),
      body: jsonEncode({'content': content}),
    );
    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return PostComment.fromJson(data['comment'] as Map<String, dynamic>);
    }
    throw _errorFrom(response, 'Could not save your comment');
  }
}
