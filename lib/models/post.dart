class Post {
  final int id;
  final String content;
  final String? imageUrl;
  final String? mediaType;
  final String? mediaUrl;
  final String? mediaName;
  final int mediaSize;
  final DateTime createdAt;

  final int authorId;
  final String authorHuddleId;
  final String authorName;

  int likeCount;
  int dislikeCount;
  int commentCount;
  String? myReaction; // 'like', 'dislike' or null

  Post({
    required this.id,
    required this.content,
    required this.imageUrl,
    required this.mediaType,
    required this.mediaUrl,
    required this.mediaName,
    required this.mediaSize,
    required this.createdAt,
    required this.authorId,
    required this.authorHuddleId,
    required this.authorName,
    required this.likeCount,
    required this.dislikeCount,
    required this.commentCount,
    required this.myReaction,
  });

  factory Post.fromJson(Map<String, dynamic> json) {
    final author = json['author'] as Map<String, dynamic>;

    return Post(
      id: (json['postId'] as num).toInt(),
      content: json['content'] as String,
      imageUrl: json['imageUrl'] as String?,
      mediaType: json['mediaType'] as String?,
      mediaUrl: json['mediaUrl'] as String?,
      mediaName: json['mediaName'] as String?,
      mediaSize: (json['mediaSize'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
      authorId: (author['userId'] as num).toInt(),
      authorHuddleId: author['huddleId'] as String,
      authorName: author['displayName'] as String,
      likeCount: (json['likeCount'] as num).toInt(),
      dislikeCount: (json['dislikeCount'] as num).toInt(),
      commentCount: (json['commentCount'] as num).toInt(),
      myReaction: json['myReaction'] as String?,
    );
  }
}

class PostComment {
  final int id;
  final String content;
  final DateTime createdAt;
  final int authorId;
  final String authorHuddleId;
  final String authorName;

  const PostComment({
    required this.id,
    required this.content,
    required this.createdAt,
    required this.authorId,
    required this.authorHuddleId,
    required this.authorName,
  });

  factory PostComment.fromJson(Map<String, dynamic> json) {
    final author = json['author'] as Map<String, dynamic>;
    return PostComment(
      id: (json['commentId'] as num).toInt(),
      content: json['content'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
      authorId: (author['userId'] as num).toInt(),
      authorHuddleId: author['huddleId'] as String,
      authorName: author['displayName'] as String,
    );
  }
}

/// One page of the feed, plus the cursor for the next (older) page.
class PostPage {
  final List<Post> posts;
  final bool hasMore;
  final int? nextCursor;

  const PostPage({
    required this.posts,
    required this.hasMore,
    required this.nextCursor,
  });
}
