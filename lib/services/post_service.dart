import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;

import '../models/post.dart';
import 'auth_service.dart';
import 'graphql_service.dart';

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

  static Future<Post> createPost(String content, {PlatformFile? media}) async {
    if (media != null) {
      final fileLength = await media.length();
      if (fileLength == null || fileLength <= 0) {
        throw Exception('Could not read the selected media file');
      }
      final headers = await _headers();
      headers.remove('Content-Type');
      final request =
          http.MultipartRequest(
              'POST',
              Uri.parse('${AuthService.baseUrl}/posts/with-media'),
            )
            ..headers.addAll(headers)
            ..fields['content'] = content;
      request.files.add(
        http.MultipartFile(
          'file',
          media.readAsByteStream(),
          fileLength,
          filename: media.name,
        ),
      );

      final response = await http.Response.fromStream(
        await request.send().timeout(const Duration(minutes: 10)),
      );
      if (response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return Post.fromJson(data['post'] as Map<String, dynamic>);
      }
      throw _errorFrom(response, 'Could not create the post');
    }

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

  static Future<Uri> createPostMediaStreamUrl(int postId) async {
    final response = await http.post(
      Uri.parse('${AuthService.baseUrl}/posts/$postId/media/stream-token'),
      headers: await _headers(),
    );
    if (response.statusCode != 200) {
      throw _errorFrom(response, 'Could not prepare this post media');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return Uri.parse(
      '${AuthService.baseUrl}/posts/$postId/media/file',
    ).replace(queryParameters: {'streamToken': data['streamToken'] as String});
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
    final data = await GraphQlService.execute(
      r'''
      query Comments($postId: Int!) {
        comments(postId: $postId) {
          commentId content createdAt
          author { userId displayName huddleId }
        }
      }
      ''',
      variables: {'postId': postId},
    );
    return (data['comments'] as List)
        .map(
          (item) =>
              PostComment.fromJson(Map<String, dynamic>.from(item as Map)),
        )
        .toList();
  }

  static Future<PostComment> addComment(int postId, String content) async {
    final data = await GraphQlService.execute(
      r'''
      mutation AddComment($postId: Int!, $content: String!) {
        addComment(postId: $postId, content: $content) {
          commentId content createdAt
          author { userId displayName huddleId }
        }
      }
      ''',
      variables: {'postId': postId, 'content': content},
    );
    return PostComment.fromJson(
      Map<String, dynamic>.from(data['addComment'] as Map),
    );
  }

  static Future<void> deleteComment(int postId, int commentId) async {
    await GraphQlService.execute(
      r'''
      mutation DeleteComment($postId: Int!, $commentId: Int!) {
        deleteComment(postId: $postId, commentId: $commentId)
      }
      ''',
      variables: {'postId': postId, 'commentId': commentId},
    );
  }

  static Future<void> deletePost(int postId) async {
    await GraphQlService.execute(
      r'''
      mutation DeletePost($postId: Int!) {
        deletePost(postId: $postId)
      }
      ''',
      variables: {'postId': postId},
    );
  }

  static Future<Map<String, dynamic>> fetchRating(int postId) async {
    final response = await http.get(
      Uri.parse('${AuthService.baseUrl}/posts/$postId/rating'),
      headers: await _headers(),
    );
    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    }
    throw _errorFrom(response, 'Could not load post ratings');
  }

  static Future<Map<String, dynamic>> ratePost(int postId, int rating) async {
    final response = await http.put(
      Uri.parse('${AuthService.baseUrl}/posts/$postId/rating'),
      headers: await _headers(),
      body: jsonEncode({'rating': rating}),
    );
    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    }
    throw _errorFrom(response, 'Could not save your rating');
  }
}
