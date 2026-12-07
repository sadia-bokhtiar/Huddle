import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../models/post.dart';
import '../services/auth_service.dart';
import '../services/post_service.dart';
import '../theme/app_colors.dart';
import '../widgets/linkified_text.dart';

const Color _cardBorder = Color(0xFFEDE7F1);

Future<void> _openExternalLink(Uri uri) async {
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

String _friendlyError(Object error) {
  final text = error.toString();
  if (text.startsWith('Exception: ')) {
    return text.replaceFirst('Exception: ', '');
  }
  return 'Cannot reach the server. Is the backend running?';
}

String _timeAgo(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${time.day}/${time.month}/${time.year}';
}

/// "Create a post" card + the public feed with "Load more" pagination.
/// Used inside the Home page's ListView.
class FeedSection extends StatefulWidget {
  final String userName;

  const FeedSection({super.key, required this.userName});

  @override
  State<FeedSection> createState() => _FeedSectionState();
}

class _FeedSectionState extends State<FeedSection> {
  final List<Post> _posts = [];
  int? _nextCursor;
  bool _hasMore = false;
  bool _loadingFirst = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFirstPage();
  }

  Future<void> _loadFirstPage() async {
    setState(() {
      _loadingFirst = true;
      _error = null;
    });

    try {
      final page = await PostService.fetchPosts();
      if (!mounted) return;
      setState(() {
        _posts
          ..clear()
          ..addAll(page.posts);
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingFirst = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(e);
        _loadingFirst = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;

    setState(() => _loadingMore = true);

    try {
      final page = await PostService.fetchPosts(before: _nextCursor);
      if (!mounted) return;
      setState(() {
        _posts.addAll(page.posts);
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_friendlyError(e))));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _openComposer({FileType? mediaType}) async {
    PlatformFile? attachment;
    if (mediaType != null) {
      attachment = await FilePicker.pickFile(type: mediaType);
      if (attachment == null || !mounted) return;
      final size = await attachment.length();
      if (!mounted) return;
      if (size == null || size <= 0) {
        _showPostError('Could not read the selected media file.');
        return;
      }
      if (size > 500 * 1024 * 1024) {
        _showPostError('Post photos and videos are limited to 500 MB.');
        return;
      }
    }

    final created = await showModalBottomSheet<Post>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _ComposerSheet(attachment: attachment),
    );

    if (created != null && mounted) {
      setState(() => _posts.insert(0, created));
    }
  }

  Future<void> _deletePost(Post post) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this post?'),
        content: const Text(
          'The post, its comments, reactions, rating and uploaded media will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await PostService.deletePost(post.id);
      if (mounted) {
        setState(() => _posts.removeWhere((item) => item.id == post.id));
      }
    } catch (error) {
      _showPostError(_friendlyError(error));
    }
  }

  void _showPostError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('Share a little moment', 'Create a post'),
        const SizedBox(height: 14),
        _buildCreateCard(),
        const SizedBox(height: 27),
        _heading(
          'Your community',
          'Public feed',
          trailing: IconButton(
            tooltip: 'Refresh feed',
            visualDensity: VisualDensity.compact,
            onPressed: _loadingFirst ? null : _loadFirstPage,
            icon: const Icon(Icons.refresh_rounded, size: 20),
          ),
        ),
        const SizedBox(height: 13),
        _buildFeed(),
      ],
    );
  }

  Widget _heading(String title, String subtitle, {Widget? trailing}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
        ),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
        ?trailing,
      ],
    );
  }

  Widget _buildCreateCard() {
    final initial = widget.userName.isNotEmpty
        ? widget.userName[0].toUpperCase()
        : 'H';

    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _cardBorder),
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.lavender,
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: AppColors.purple,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: _openComposer,
                  borderRadius: BorderRadius.circular(25),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cream,
                      borderRadius: BorderRadius.circular(25),
                    ),
                    child: const Text(
                      'What would you like to share?',
                      style: TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 15),
            child: Divider(height: 1),
          ),
          Row(
            children: [
              Expanded(
                child: _createAction(
                  Icons.photo_library_outlined,
                  'Photo',
                  () => _openComposer(mediaType: FileType.image),
                ),
              ),
              Expanded(
                child: _createAction(
                  Icons.video_library_outlined,
                  'Video',
                  () => _openComposer(mediaType: FileType.video),
                ),
              ),
              Expanded(
                child: _createAction(
                  Icons.folder_open_rounded,
                  'Files',
                  () => _openComposer(mediaType: FileType.media),
                ),
              ),
              Expanded(
                child: _createAction(
                  Icons.edit_note_rounded,
                  'Write',
                  _openComposer,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _createAction(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 19, color: AppColors.ink),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeed() {
    if (_loadingFirst) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return _messageCard(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load the feed',
        message: _error!,
        buttonLabel: 'Try again',
        onPressed: _loadFirstPage,
      );
    }

    if (_posts.isEmpty) {
      return _messageCard(
        icon: Icons.auto_awesome_rounded,
        title: 'Your feed starts here',
        message: 'No posts yet. Be the first to share something!',
        buttonLabel: 'Write a post',
        onPressed: _openComposer,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final post in _posts) ...[
          _PostCard(post: post, onDelete: () => _deletePost(post)),
          const SizedBox(height: 14),
        ],
        if (_hasMore)
          Center(
            child: OutlinedButton(
              onPressed: _loadingMore ? null : _loadMore,
              child: _loadingMore
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Load more'),
            ),
          )
        else
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'You are all caught up',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ),
          ),
      ],
    );
  }

  Widget _messageCard({
    required IconData icon,
    required String title,
    required String message,
    required String buttonLabel,
    required VoidCallback onPressed,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 30),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: _cardBorder),
      ),
      child: Column(
        children: [
          Container(
            width: 66,
            height: 66,
            decoration: const BoxDecoration(
              color: AppColors.lavender,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppColors.purple, size: 31),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.muted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onPressed, child: Text(buttonLabel)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------
// One post in the feed
// ---------------------------------------------------------------

class _PostCard extends StatefulWidget {
  final Post post;
  final VoidCallback onDelete;

  const _PostCard({required this.post, required this.onDelete});

  @override
  State<_PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<_PostCard> {
  bool _reacting = false;
  bool _ratingSaving = false;
  double _ratingAverage = 0;
  int _ratingCount = 0;
  int? _myRating;
  int? _currentUserId;

  @override
  void initState() {
    super.initState();
    _loadRating();
    _loadCurrentUser();
  }

  Future<void> _loadCurrentUser() async {
    try {
      final user = await AuthService.currentUser();
      if (mounted) {
        setState(() => _currentUserId = (user?['userId'] as num?)?.toInt());
      }
    } catch (_) {}
  }

  Future<void> _loadRating() async {
    try {
      final rating = await PostService.fetchRating(widget.post.id);
      if (!mounted) return;
      setState(() {
        _ratingAverage = (rating['averageRating'] as num?)?.toDouble() ?? 0;
        _ratingCount = (rating['ratingCount'] as num?)?.toInt() ?? 0;
        _myRating = (rating['myRating'] as num?)?.toInt();
      });
    } catch (_) {
      // The stars remain available; an uninstalled SQL migration is shown on save.
    }
  }

  Future<void> _rate(int rating) async {
    if (_ratingSaving) return;
    setState(() => _ratingSaving = true);
    try {
      final result = await PostService.ratePost(widget.post.id, rating);
      if (!mounted) return;
      setState(() {
        _myRating = (result['myRating'] as num?)?.toInt();
        _ratingAverage = (result['averageRating'] as num?)?.toDouble() ?? 0;
        _ratingCount = (result['ratingCount'] as num?)?.toInt() ?? 0;
        _ratingSaving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _ratingSaving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_friendlyError(error))));
    }
  }

  Future<void> _react(String type) async {
    if (_reacting) return;
    setState(() => _reacting = true);
    try {
      final result = await PostService.reactToPost(widget.post.id, type);
      if (!mounted) return;
      setState(() {
        widget.post.likeCount = (result['likeCount'] as num).toInt();
        widget.post.dislikeCount = (result['dislikeCount'] as num).toInt();
        widget.post.myReaction = result['myReaction'] as String?;
        _reacting = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _reacting = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_friendlyError(error))));
    }
  }

  Future<void> _openComments() async {
    final count = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _PostCommentsSheet(
        postId: widget.post.id,
        postAuthorId: widget.post.authorId,
        initialCount: widget.post.commentCount,
      ),
    );
    if (count != null && mounted) {
      setState(() => widget.post.commentCount = count);
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final initial = post.authorName.isNotEmpty
        ? post.authorName[0].toUpperCase()
        : 'H';

    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.lavender,
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: AppColors.purple,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      post.authorName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    Text(
                      '@${post.authorHuddleId} · ${_timeAgo(post.createdAt)}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (_currentUserId == post.authorId)
                PopupMenuButton<String>(
                  tooltip: 'Post options',
                  onSelected: (value) {
                    if (value == 'delete') widget.onDelete();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'delete', child: Text('Delete post')),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 14),
          LinkifiedText(
            text: post.content,
            onOpenLink: _openExternalLink,
            style: const TextStyle(
              fontSize: 15,
              height: 1.45,
              color: AppColors.ink,
            ),
            linkStyle: const TextStyle(
              color: AppColors.purple,
              decoration: TextDecoration.underline,
            ),
          ),
          if (post.mediaType != null && post.mediaUrl != null) ...[
            const SizedBox(height: 12),
            _PostMedia(post: post),
          ],
          const SizedBox(height: 10),
          _buildRating(),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _reactionButton(
                  type: 'like',
                  icon: Icons.thumb_up_alt_outlined,
                  count: post.likeCount,
                  active: post.myReaction == 'like',
                ),
              ),
              Expanded(
                child: _reactionButton(
                  type: 'dislike',
                  icon: Icons.thumb_down_alt_outlined,
                  count: post.dislikeCount,
                  active: post.myReaction == 'dislike',
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: _openComments,
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                  label: Text('${post.commentCount}'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRating() {
    return Row(
      children: [
        const Text(
          'Rate this post',
          style: TextStyle(fontSize: 12, color: AppColors.muted),
        ),
        const SizedBox(width: 6),
        for (var value = 1; value <= 5; value++)
          InkWell(
            onTap: _ratingSaving ? null : () => _rate(value),
            borderRadius: BorderRadius.circular(18),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: value <= (_myRating ?? 0)
                    ? AppColors.lavender
                    : Colors.transparent,
                shape: BoxShape.circle,
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: Icon(
                  value <= (_myRating ?? 0)
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  key: ValueKey(value <= (_myRating ?? 0)),
                  size: 19,
                  color: value <= (_myRating ?? 0)
                      ? AppColors.purple
                      : AppColors.muted,
                ),
              ),
            ),
          ),
        const SizedBox(width: 5),
        Text(
          _ratingCount == 0
              ? 'No ratings'
              : '${_ratingAverage.toStringAsFixed(1)} ($_ratingCount)',
          style: const TextStyle(fontSize: 11, color: AppColors.muted),
        ),
        if (_ratingSaving) ...[
          const SizedBox(width: 8),
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 1.7),
          ),
        ],
      ],
    );
  }

  Widget _reactionButton({
    required String type,
    required IconData icon,
    required int count,
    required bool active,
  }) {
    return TextButton.icon(
      onPressed: _reacting ? null : () => _react(type),
      icon: Icon(icon, size: 18),
      label: Text('$count'),
      style: TextButton.styleFrom(
        foregroundColor: active ? AppColors.purple : AppColors.muted,
      ),
    );
  }
}

class _PostMedia extends StatefulWidget {
  final Post post;

  const _PostMedia({required this.post});

  @override
  State<_PostMedia> createState() => _PostMediaState();
}

class _PostMediaState extends State<_PostMedia> {
  Uri? _mediaUrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    PostService.createPostMediaStreamUrl(widget.post.id)
        .then((url) {
          if (mounted) setState(() => _mediaUrl = url);
        })
        .catchError((Object error) {
          if (mounted) setState(() => _error = _friendlyError(error));
        });
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Text(_error!, style: const TextStyle(color: AppColors.muted));
    }
    final url = _mediaUrl;
    if (url == null) {
      return const SizedBox(
        height: 170,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (widget.post.mediaType == 'image') {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.network(
          url.toString(),
          height: 230,
          width: double.infinity,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox(
            height: 170,
            child: Center(child: Text('Could not load this photo')),
          ),
        ),
      );
    }

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _PostVideoScreen(
            title: widget.post.mediaName ?? 'Shared video',
            mediaUrl: url,
          ),
        ),
      ),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 170,
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.play_circle_fill, color: Colors.white, size: 54),
              const SizedBox(height: 8),
              Text(
                widget.post.mediaName ?? 'Play video',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PostVideoScreen extends StatefulWidget {
  final String title;
  final Uri mediaUrl;

  const _PostVideoScreen({required this.title, required this.mediaUrl});

  @override
  State<_PostVideoScreen> createState() => _PostVideoScreenState();
}

class _PostVideoScreenState extends State<_PostVideoScreen> {
  late final VideoPlayerController _controller =
      VideoPlayerController.networkUrl(widget.mediaUrl);
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller
        .initialize()
        .then((_) {
          if (mounted) setState(() {});
        })
        .catchError((Object error) {
          if (mounted) setState(() => _error = error.toString());
        });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _togglePlayback() async {
    if (_controller.value.isPlaying) {
      await _controller.pause();
    } else {
      await _controller.play();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: _error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              )
            : !_controller.value.isInitialized
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AspectRatio(
                    aspectRatio: _controller.value.aspectRatio,
                    child: VideoPlayer(_controller),
                  ),
                  IconButton(
                    onPressed: _togglePlayback,
                    icon: Icon(
                      _controller.value.isPlaying
                          ? Icons.pause_circle_filled
                          : Icons.play_circle_fill,
                      size: 48,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _PostCommentsSheet extends StatefulWidget {
  final int postId;
  final int postAuthorId;
  final int initialCount;

  const _PostCommentsSheet({
    required this.postId,
    required this.postAuthorId,
    required this.initialCount,
  });

  @override
  State<_PostCommentsSheet> createState() => _PostCommentsSheetState();
}

class _PostCommentsSheetState extends State<_PostCommentsSheet> {
  final _controller = TextEditingController();
  final List<PostComment> _comments = [];
  final Set<int> _deletingCommentIds = {};
  bool _loading = true;
  bool _posting = false;
  int _newComments = 0;
  int _deletedComments = 0;
  int? _currentUserId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadComments();
    _loadCurrentUser();
  }

  Future<void> _loadCurrentUser() async {
    try {
      final user = await AuthService.currentUser();
      if (!mounted) return;
      setState(() => _currentUserId = (user?['userId'] as num?)?.toInt());
    } catch (_) {
      // Comments remain readable if the profile request fails.
    }
  }

  Future<void> _loadComments() async {
    try {
      final comments = await PostService.fetchComments(widget.postId);
      if (!mounted) return;
      setState(() {
        _comments
          ..clear()
          ..addAll(comments);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendlyError(error);
      });
    }
  }

  Future<void> _submit() async {
    final content = _controller.text.trim();
    if (content.isEmpty || _posting) return;
    if (content.length > 500) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Comments can be up to 500 characters.')),
      );
      return;
    }
    setState(() => _posting = true);
    try {
      final comment = await PostService.addComment(widget.postId, content);
      if (!mounted) return;
      setState(() {
        _comments.add(comment);
        _newComments++;
        _posting = false;
      });
      _controller.clear();
    } catch (error) {
      if (!mounted) return;
      setState(() => _posting = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_friendlyError(error))));
    }
  }

  void _close() => Navigator.of(context).pop(
    (widget.initialCount + _newComments - _deletedComments).clamp(0, 1 << 30),
  );

  Future<void> _deleteComment(PostComment comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete comment?'),
        content: const Text('This comment will be removed from the post.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deletingCommentIds.add(comment.id));
    try {
      await PostService.deleteComment(widget.postId, comment.id);
      if (!mounted) return;
      setState(() {
        _comments.removeWhere((item) => item.id == comment.id);
        _deletedComments++;
        _deletingCommentIds.remove(comment.id);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _deletingCommentIds.remove(comment.id));
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_friendlyError(error))));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    return SizedBox(
      height: availableHeight * 0.88,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Comments',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(onPressed: _close, icon: const Icon(Icons.close)),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(child: _buildComments()),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        hintText: 'Write a comment…',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _posting ? null : _submit,
                    icon: _posting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComments() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            TextButton(onPressed: _loadComments, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_comments.isEmpty) {
      return const Center(
        child: Text('No comments yet. Start the conversation.'),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      itemCount: _comments.length,
      separatorBuilder: (_, _) => const Divider(height: 18),
      itemBuilder: (context, index) {
        final comment = _comments[index];
        final canDelete =
            _currentUserId == comment.authorId ||
            _currentUserId == widget.postAuthorId;
        final deleting = _deletingCommentIds.contains(comment.id);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: AppColors.lavender,
              child: Text(
                comment.authorName.isEmpty
                    ? 'H'
                    : comment.authorName[0].toUpperCase(),
                style: const TextStyle(color: AppColors.purple),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          comment.authorName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (canDelete)
                        IconButton(
                          tooltip: 'Delete comment',
                          visualDensity: VisualDensity.compact,
                          onPressed: deleting
                              ? null
                              : () => _deleteComment(comment),
                          icon: deleting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 19,
                                ),
                        ),
                    ],
                  ),
                  Text(
                    _commentTime(comment.createdAt),
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 5),
                  LinkifiedText(
                    text: comment.content,
                    onOpenLink: _openExternalLink,
                    style: DefaultTextStyle.of(context).style,
                    linkStyle: const TextStyle(
                      color: AppColors.purple,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String _commentTime(DateTime time) {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final minute = time.minute.toString().padLeft(2, '0');
    final period = time.hour >= 12 ? 'PM' : 'AM';
    return '${time.day}/${time.month}/${time.year} · $hour:$minute $period';
  }
}

// ---------------------------------------------------------------
// Bottom sheet where the user writes a post
// ---------------------------------------------------------------

class _ComposerSheet extends StatefulWidget {
  final PlatformFile? attachment;

  const _ComposerSheet({this.attachment});

  @override
  State<_ComposerSheet> createState() => _ComposerSheetState();
}

class _ComposerSheetState extends State<_ComposerSheet> {
  static const int _maxLength = 1000;

  final _controller = TextEditingController();
  bool _posting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();

    if (text.isEmpty && widget.attachment == null) {
      setState(() => _error = 'Write something to share');
      return;
    }
    if (_posting) return;

    setState(() {
      _posting = true;
      _error = null;
    });

    try {
      final post = await PostService.createPost(text, media: widget.attachment);
      if (!mounted) return;
      Navigator.of(context).pop(post);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(e);
        _posting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Lifts the sheet above the keyboard
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Create a post',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 14),
          if (widget.attachment != null) ...[
            Chip(
              avatar: Icon(
                widget.attachment!.name.toLowerCase().endsWith('.mp4') ||
                        widget.attachment!.name.toLowerCase().endsWith(
                          '.mov',
                        ) ||
                        widget.attachment!.name.toLowerCase().endsWith('.webm')
                    ? Icons.video_file_outlined
                    : Icons.image_outlined,
              ),
              label: Text(
                widget.attachment!.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: _controller,
            autofocus: widget.attachment == null,
            minLines: 4,
            maxLines: 8,
            maxLength: _maxLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'What would you like to share?',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _posting ? null : _submit,
            child: _posting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Post'),
          ),
        ],
      ),
    );
  }
}
