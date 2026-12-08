import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../models/room.dart';
import '../services/auth_service.dart';
import '../services/room_realtime_service.dart';
import '../services/room_service.dart';
import '../services/youtube_links.dart';
import '../theme/room_colors.dart';
import 'room_call_screen.dart';

String _mediaError(Object error) {
  final message = error.toString();
  return message.startsWith('Exception: ')
      ? message.substring('Exception: '.length)
      : 'Could not reach the Huddle server. Check that it is running.';
}

class RoomMediaScreen extends StatefulWidget {
  final RoomData room;
  final bool callInBackground;
  final bool autoOpenUploadOptions;
  final ValueChanged<RoomMediaItem>? onWatchOpen;

  const RoomMediaScreen({
    super.key,
    required this.room,
    this.callInBackground = false,
    this.autoOpenUploadOptions = false,
    this.onWatchOpen,
  });

  @override
  State<RoomMediaScreen> createState() => _RoomMediaScreenState();
}

class _RoomMediaScreenState extends State<RoomMediaScreen> {
  List<RoomMediaItem> _media = [];
  bool _loading = true;
  bool _uploading = false;
  String? _error;
  RoomRealtimeService? _galleryRealtime;
  int? _myUserId;

  @override
  void initState() {
    super.initState();
    _loadMedia();
    _loadCurrentUser();
    _connectGalleryRealtime();
    if (widget.autoOpenUploadOptions) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showUploadOptions();
      });
    }
  }

  Future<void> _loadCurrentUser() async {
    try {
      final user = await AuthService.currentUser();
      if (mounted) {
        setState(
          () => _myUserId = int.tryParse(user?['userId']?.toString() ?? ''),
        );
      }
    } catch (_) {}
  }

  Future<void> _connectGalleryRealtime() async {
    try {
      final realtime = await RoomRealtimeService.connect(
        listeners: {
          'media:added': _receiveAddedMedia,
          'media:deleted': _receiveDeletedMedia,
        },
      );
      final result = await realtime.emitWithAck('room:subscribe', {
        'roomId': widget.room.id,
      });
      if (!mounted || result['ok'] != true) {
        realtime.dispose();
        return;
      }
      _galleryRealtime = realtime;
    } catch (_) {
      // The gallery remains usable with pull-to-refresh if live updates fail.
    }
  }

  void _receiveDeletedMedia(dynamic raw) {
    if (raw is! Map || (raw['roomId'] as num?)?.toInt() != widget.room.id) {
      return;
    }
    final mediaId = (raw['mediaId'] as num?)?.toInt();
    if (mediaId == null || !mounted) return;
    setState(() => _media.removeWhere((item) => item.id == mediaId));
  }

  void _receiveAddedMedia(dynamic raw) {
    if (raw is! Map || raw['media'] is! Map) return;
    final media = RoomMediaItem.fromJson(
      Map<String, dynamic>.from(raw['media'] as Map),
    );
    if (media.roomId != widget.room.id || !mounted) return;
    setState(() {
      if (!_media.any((item) => item.id == media.id)) _media.insert(0, media);
    });
  }

  Future<void> _loadMedia() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final media = await RoomService.fetchMedia(widget.room.id);
      if (!mounted) return;
      setState(() {
        _media = media;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _mediaError(error);
        _loading = false;
      });
    }
  }

  Future<void> _pickAndUpload(
    FileType type, {
    List<String>? allowedExtensions,
  }) async {
    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(
        type: type,
        allowedExtensions: allowedExtensions,
      );
    } catch (error) {
      if (mounted) _showMessage(_mediaError(error));
      return;
    }
    if (file == null || !mounted) return;
    int? size;
    try {
      size = await file.length();
    } catch (error) {
      _showMessage(_mediaError(error));
      return;
    }
    if (size == null) {
      _showMessage('Could not read the selected file size. Try another file.');
      return;
    }
    final limit = type == FileType.custom
        ? 100 * 1024 * 1024
        : 500 * 1024 * 1024;
    if (size > limit) {
      if (type == FileType.custom) {
        _showMessage('Room documents and audio files are limited to 100 MB.');
        return;
      }
      _showMessage('The file is larger than the 500 MB upload limit.');
      return;
    }

    setState(() => _uploading = true);
    try {
      final uploaded = await RoomService.uploadMedia(widget.room.id, file);
      if (!mounted) return;
      setState(() {
        _media.insert(0, uploaded);
        _uploading = false;
      });
      _showMessage('Added “${uploaded.title}” to the room.');
      if (widget.callInBackground && uploaded.isVideo) {
        _openMedia(uploaded);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _uploading = false);
      _showMessage(_mediaError(error));
    }
  }

  Future<void> _addYouTubeLink() async {
    final urlController = TextEditingController();
    final titleController = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: roomSurface,
        title: const Text(
          'Add a YouTube video',
          style: TextStyle(color: roomText),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlController,
              keyboardType: TextInputType.url,
              style: const TextStyle(color: roomText),
              decoration: const InputDecoration(
                labelText: 'YouTube link',
                hintText: 'https://youtu.be/...',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: titleController,
              maxLength: 255,
              style: const TextStyle(color: roomText),
              decoration: const InputDecoration(
                labelText: 'Room title (optional)',
              ),
            ),
            const Text(
              'The video stays on YouTube. Room members can open it in the shared player.',
              style: TextStyle(color: roomMuted, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Add video'),
          ),
        ],
      ),
    );
    final url = urlController.text.trim();
    final title = titleController.text.trim();
    urlController.dispose();
    titleController.dispose();
    if (accepted != true || !mounted) return;
    if (youtubeVideoIdFromUrl(url) == null) {
      _showMessage('Paste a valid YouTube video link.');
      return;
    }

    setState(() => _uploading = true);
    try {
      final media = await RoomService.addYouTubeVideo(
        widget.room.id,
        url,
        title: title,
      );
      if (!mounted) return;
      setState(() {
        _media.insert(0, media);
        _uploading = false;
      });
      _showMessage('YouTube video added for the room.');
    } catch (error) {
      if (!mounted) return;
      setState(() => _uploading = false);
      _showMessage(_mediaError(error));
    }
  }

  void _showUploadOptions() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: roomSurface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Add to this room',
                  style: TextStyle(
                    color: roomText,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_rounded, color: roomRed),
              title: const Text(
                'Upload from files',
                style: TextStyle(color: roomText),
              ),
              subtitle: const Text(
                'Choose a movie or photo from your device',
                style: TextStyle(color: roomMuted),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickAndUpload(FileType.media);
              },
            ),
            ListTile(
              leading: const Icon(Icons.video_library_rounded, color: roomRed),
              title: const Text(
                'Upload a video',
                style: TextStyle(color: roomText),
              ),
              subtitle: const Text(
                'MP4, WebM or MOV · up to 500 MB',
                style: TextStyle(color: roomMuted),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickAndUpload(FileType.video);
              },
            ),
            ListTile(
              leading: const Icon(Icons.smart_display_rounded, color: roomRed),
              title: const Text(
                'Add YouTube link',
                style: TextStyle(color: roomText),
              ),
              subtitle: const Text(
                'Watch an embedded video together in this room',
                style: TextStyle(color: roomMuted),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _addYouTubeLink();
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: roomRed),
              title: const Text(
                'Upload a photo',
                style: TextStyle(color: roomText),
              ),
              subtitle: const Text(
                'JPG, PNG or WebP',
                style: TextStyle(color: roomMuted),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickAndUpload(FileType.image);
              },
            ),
            ListTile(
              leading: const Icon(Icons.attach_file_rounded, color: roomRed),
              title: const Text(
                'Upload a file',
                style: TextStyle(color: roomText),
              ),
              subtitle: const Text(
                'PDF, Office, text, ZIP or audio · up to 100 MB',
                style: TextStyle(color: roomMuted),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickAndUpload(
                  FileType.custom,
                  allowedExtensions: const [
                    'pdf',
                    'doc',
                    'docx',
                    'ppt',
                    'pptx',
                    'xls',
                    'xlsx',
                    'csv',
                    'txt',
                    'md',
                    'zip',
                    'mp3',
                    'wav',
                    'm4a',
                    'aac',
                    'ogg',
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: roomSurface),
    );
  }

  @override
  void dispose() {
    _galleryRealtime?.dispose();
    super.dispose();
  }

  void _openCall() {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: RoomCallScreen.routeName),
        builder: (_) => RoomCallScreen(room: widget.room),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: roomBlack,
      appBar: AppBar(
        backgroundColor: roomBlack,
        foregroundColor: roomText,
        title: Text(
          widget.callInBackground
              ? '${widget.room.name} · Files & media'
              : 'Room Media',
        ),
        actions: [
          if (!widget.callInBackground)
            IconButton(
              tooltip: 'Start room video call',
              onPressed: _openCall,
              icon: const Icon(Icons.video_call_rounded, color: roomRed),
            ),
          IconButton(
            tooltip: 'Upload media',
            onPressed: _uploading ? null : _showUploadOptions,
            icon: const Icon(Icons.add_circle_outline_rounded, color: roomRed),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: Row(
                children: [
                  const Icon(Icons.folder_shared_rounded, color: roomRed),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${widget.room.name} · shared gallery',
                      style: const TextStyle(
                        color: roomText,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${_media.length} items',
                    style: const TextStyle(color: roomMuted),
                  ),
                ],
              ),
            ),
            if (widget.callInBackground) _callInBackgroundBanner(),
            if (_uploading)
              const LinearProgressIndicator(color: roomRed, minHeight: 2),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _uploading ? null : _showUploadOptions,
        backgroundColor: roomRed,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Add media'),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: roomRed));
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: roomMuted),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _loadMedia,
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    if (_media.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.movie_outlined, size: 56, color: roomRed),
              const SizedBox(height: 16),
              const Text(
                'Your shared gallery is empty',
                style: TextStyle(
                  color: roomText,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Upload a video or photo, or add a YouTube link for everyone.',
                textAlign: TextAlign.center,
                style: TextStyle(color: roomMuted),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _showUploadOptions,
                icon: const Icon(Icons.add),
                label: const Text('Upload media'),
              ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadMedia,
      color: roomRed,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
        itemCount: _media.length,
        itemBuilder: (context, index) => _mediaCard(_media[index]),
      ),
    );
  }

  Widget _callInBackgroundBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: roomSurface,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.call_rounded, color: roomRed),
          title: const Text(
            'Your room call is still connected',
            style: TextStyle(color: roomText, fontWeight: FontWeight.w700),
          ),
          trailing: TextButton(
            onPressed: _returnToCall,
            child: const Text('Return to call'),
          ),
        ),
      ),
    );
  }

  void _returnToCall() {
    Navigator.of(context)
        .popUntil((route) => route.settings.name == RoomCallScreen.routeName);
  }

  Widget _mediaCard(RoomMediaItem item) {
    return Card(
      color: roomSurface,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: roomRed.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            item.isVideo
                ? Icons.play_arrow_rounded
                : item.isImage
                ? Icons.image_rounded
                : Icons.attach_file_rounded,
            color: roomRed,
            size: 30,
          ),
        ),
        title: Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: roomText, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${item.isVideo
              ? 'VIDEO'
              : item.isImage
              ? 'PHOTO'
              : 'FILE'} · ${item.uploaderName.isEmpty ? 'Room member' : item.uploaderName}',
          style: const TextStyle(color: roomMuted, fontSize: 11),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              item.isVideo || item.isFile
                  ? Icons.open_in_full_rounded
                  : Icons.chevron_right_rounded,
              color: roomRed,
            ),
            if (_myUserId == item.uploaderId || widget.room.isHost)
              PopupMenuButton<String>(
                onSelected: (action) {
                  if (action == 'delete') _deleteMedia(item);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('Remove from room'),
                  ),
                ],
              ),
          ],
        ),
        onTap: () => _openMedia(item),
      ),
    );
  }

  void _openMedia(RoomMediaItem item) {
    if (item.isVideo) {
      widget.onWatchOpen?.call(item);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RoomWatchScreen(
            room: widget.room,
            media: item,
            callInBackground: widget.callInBackground,
          ),
        ),
      );
      return;
    }
    if (item.isFile) {
      _downloadFile(item);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _RoomPhotoScreen(room: widget.room, media: item),
      ),
    );
  }

  Future<void> _deleteMedia(RoomMediaItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove this room media?'),
        content: const Text('It will disappear for every room member.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await RoomService.deleteMedia(widget.room.id, item.id);
      if (mounted) {
        setState(() => _media.removeWhere((media) => media.id == item.id));
      }
    } catch (error) {
      _showMessage(_mediaError(error));
    }
  }

  Future<void> _downloadFile(RoomMediaItem item) async {
    if (item.fileSize > 100 * 1024 * 1024) {
      _showMessage('This file is too large to save on this device.');
      return;
    }
    try {
      final bytes = await RoomService.downloadMediaFile(
        widget.room.id,
        item.fileUrl,
      );
      final saved = await FilePicker.saveFile(
        fileName: item.originalName.isEmpty ? item.title : item.originalName,
        bytes: bytes,
      );
      if (saved != null) _showMessage('Saved ${item.title}.');
    } catch (error) {
      _showMessage(_mediaError(error));
    }
  }
}

class _RoomPhotoScreen extends StatefulWidget {
  final RoomData room;
  final RoomMediaItem media;

  const _RoomPhotoScreen({required this.room, required this.media});

  @override
  State<_RoomPhotoScreen> createState() => _RoomPhotoScreenState();
}

class _RoomPhotoScreenState extends State<_RoomPhotoScreen> {
  Uri? _streamUrl;
  String? _error;

  @override
  void initState() {
    super.initState();
    RoomService.createMediaStreamUrl(
          widget.room.id,
          widget.media.id,
          widget.media.fileUrl,
        )
        .then((url) {
          if (mounted) setState(() => _streamUrl = url);
        })
        .catchError((Object error) {
          if (mounted) setState(() => _error = _mediaError(error));
        });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: roomBlack,
      appBar: AppBar(
        backgroundColor: roomBlack,
        foregroundColor: roomText,
        title: Text(widget.media.title),
      ),
      body: _error != null
          ? Center(
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: roomMuted),
              ),
            )
          : _streamUrl == null
          ? const Center(child: CircularProgressIndicator(color: roomRed))
          : Center(
              child: InteractiveViewer(
                child: Image.network(
                  _streamUrl.toString(),
                  errorBuilder: (_, _, _) => const Text(
                    'Could not load this room photo',
                    style: TextStyle(color: roomMuted),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Full-page shared player. Playback position/status is stored in MySQL and
/// updates are broadcast to the other room members over Socket.IO.
class RoomWatchScreen extends StatefulWidget {
  final RoomData room;
  final RoomMediaItem media;
  final bool callInBackground;

  const RoomWatchScreen({
    super.key,
    required this.room,
    required this.media,
    this.callInBackground = false,
  });

  @override
  State<RoomWatchScreen> createState() => _RoomWatchScreenState();
}

class _RoomWatchScreenState extends State<RoomWatchScreen> {
  VideoPlayerController? _player;
  YoutubePlayerController? _youtubePlayer;
  StreamSubscription<YoutubePlayerValue>? _youtubeValueSubscription;
  StreamSubscription<YoutubeVideoState>? _youtubePositionSubscription;
  Timer? _youtubeSyncTimer;
  Duration _youtubePosition = Duration.zero;
  WatchSessionData? _session;
  RoomRealtimeService? _realtime;
  bool _loading = true;
  bool _applyingRemote = false;
  bool _closingSharedWatch = false;
  final bool _canControl = true;
  double? _sliderPositionMs;
  String? _error;
  String? _reaction;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final token = await AuthService.getToken();
      if (token == null) throw Exception('Please sign in again');
      final session = await RoomService.startOrResumeWatchSession(
        widget.room.id,
        widget.media.id,
      );
      _session = session;
      final youtubeId = widget.media.sourceType == 'url'
          ? youtubeVideoIdFromUrl(widget.media.fileUrl)
          : null;
      if (youtubeId != null) {
        final youtubePlayer = YoutubePlayerController.fromVideoId(
          videoId: youtubeId,
          autoPlay: false,
          params: const YoutubePlayerParams(
            showControls: false,
            showFullscreenButton: false,
            enableKeyboard: false,
            videoStateUpdateInterval: 1000,
          ),
        );
        _youtubePlayer = youtubePlayer;
        _youtubeValueSubscription = youtubePlayer.stream.listen((_) {
          if (mounted) setState(() {});
        });
        _youtubePositionSubscription = youtubePlayer.videoStateStream.listen((
          state,
        ) {
          if (mounted) setState(() => _youtubePosition = state.position);
        });
      } else {
        final url = await RoomService.createMediaStreamUrl(
          widget.room.id,
          widget.media.id,
          widget.media.fileUrl,
        );
        final player = VideoPlayerController.networkUrl(
          url,
          httpHeaders: {'Authorization': 'Bearer $token'},
        );
        _player = player;
        await player.initialize();
        await player.setLooping(false);
        player.addListener(_refreshPlayer);
      }

      try {
        final realtime = await RoomRealtimeService.connect();
        _realtime = realtime;
        realtime.on('watch:state', _receivePlaybackState);
        realtime.on('watch:reaction', _receiveReaction);
        realtime.on('watch:close', _receiveSharedClose);
        final joined = await realtime.emitWithAck('watch:join', {
          'roomId': widget.room.id,
        });
        if (joined['ok'] != true) {
          throw Exception(joined['error'] ?? 'Could not join shared playback');
        }
        final initialState = joined['state'] is Map
            ? Map<String, dynamic>.from(joined['state'] as Map)
            : <String, dynamic>{
                'sessionId': session.id,
                'currentPositionMs': session.currentPositionMs,
                'playbackStatus': session.playbackStatus,
              };
        initialState['sessionId'] ??= session.id;
        _pendingInitialWatchState = initialState;
      } catch (_) {
        // Local playback still works; the saved session can be re-synced later.
      }

      _youtubeSyncTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        final youtube = _youtubePlayer;
        if (_canControl && youtube?.value.playerState == PlayerState.playing) {
          _publishPlayback();
        }
      });
      if (!mounted) return;
      setState(() => _loading = false);
      final initialState = _pendingInitialWatchState;
      if (initialState != null) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        if (mounted) await _receivePlaybackState(initialState);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _mediaError(error);
        _loading = false;
      });
    }
  }

  Map<String, dynamic>? _pendingInitialWatchState;

  void _refreshPlayer() {
    if (mounted) setState(() {});
  }

  Map<String, dynamic> _asMap(dynamic data) =>
      Map<String, dynamic>.from(data as Map);

  Future<void> _receivePlaybackState(dynamic raw) async {
    final data = _asMap(raw);
    final session = _session;
    if (session == null || (data['sessionId'] as num?)?.toInt() != session.id) {
      return;
    }

    _applyingRemote = true;
    try {
      final position = Duration(
        milliseconds: (data['currentPositionMs'] as num).toInt(),
      );
      final youtube = _youtubePlayer;
      if (youtube != null) {
        final currentSeconds = await youtube.currentTime;
        if ((currentSeconds * 1000 - position.inMilliseconds).abs() > 1200) {
          await youtube.seekTo(
            seconds: position.inMilliseconds / 1000,
            allowSeekAhead: true,
          );
        }
        if (data['playbackStatus'] == 'playing' &&
            youtube.value.playerState != PlayerState.playing) {
          await youtube.playVideo();
        } else if (data['playbackStatus'] == 'paused' &&
            youtube.value.playerState == PlayerState.playing) {
          await youtube.pauseVideo();
        }
        return;
      }
      final player = _player;
      if (player == null) return;
      if ((player.value.position - position).inMilliseconds.abs() > 1200 &&
          position < player.value.duration) {
        await player.seekTo(position);
      }
      if (data['playbackStatus'] == 'playing' && !player.value.isPlaying) {
        await player.play();
      } else if (data['playbackStatus'] == 'paused' && player.value.isPlaying) {
        await player.pause();
      }
    } finally {
      _applyingRemote = false;
    }
  }

  void _receiveReaction(dynamic raw) {
    final data = _asMap(raw);
    final emoji = _emojiFor(data['reactionType'] as String? ?? 'like');
    if (mounted) setState(() => _reaction = emoji);
  }

  void _receiveSharedClose(dynamic raw) {
    if (raw is! Map || _closingSharedWatch) return;
    final data = Map<String, dynamic>.from(raw);
    if ((data['roomId'] as num?)?.toInt() != widget.room.id ||
        (data['sessionId'] as num?)?.toInt() != _session?.id ||
        !mounted) {
      return;
    }
    setState(() => _closingSharedWatch = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  void _closeSharedWatch() {
    if (_closingSharedWatch) return;
    final session = _session;
    setState(() => _closingSharedWatch = true);
    if (session != null) {
      _realtime?.emit('watch:close', {
        'roomId': widget.room.id,
        'sessionId': session.id,
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  Future<void> _publishPlayback({
    String? statusOverride,
    int? positionOverrideMs,
  }) async {
    if (_applyingRemote || !_canControl || _session == null) return;
    final youtube = _youtubePlayer;
    final player = _player;
    if (youtube == null && player == null) return;
    try {
      final playbackStatus =
          statusOverride ??
          (youtube != null
              ? (youtube.value.playerState == PlayerState.playing
                    ? 'playing'
                    : 'paused')
              : (player!.value.isPlaying ? 'playing' : 'paused'));
      final positionMs =
          positionOverrideMs ??
          (youtube != null
              ? (await youtube.currentTime * 1000).round()
              : player!.value.position.inMilliseconds);
      await RoomService.savePlaybackState(
        roomId: widget.room.id,
        sessionId: _session!.id,
        currentPositionMs: positionMs,
        playbackStatus: playbackStatus,
      );
      _realtime?.emit('watch:state', {
        'roomId': widget.room.id,
        'sessionId': _session!.id,
        'currentPositionMs': positionMs,
        'playbackStatus': playbackStatus,
      });
    } catch (error) {
      _showMessage(_mediaError(error));
    }
  }

  Future<void> _togglePlayback() async {
    if (!_canControl) return;
    final youtube = _youtubePlayer;
    final player = _player;
    if (youtube != null) {
      final shouldPlay = youtube.value.playerState != PlayerState.playing;
      if (!shouldPlay) {
        await youtube.pauseVideo();
      } else {
        await youtube.playVideo();
      }
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await _publishPlayback(statusOverride: shouldPlay ? 'playing' : 'paused');
    } else {
      if (player == null) return;
      if (player.value.isPlaying) {
        await player.pause();
      } else {
        await player.play();
      }
      await _publishPlayback(
        statusOverride: player.value.isPlaying ? 'playing' : 'paused',
      );
    }
  }

  Future<void> _seek(double value) async {
    if (!_canControl) return;
    final youtube = _youtubePlayer;
    final player = _player;
    if (youtube != null) {
      await youtube.seekTo(seconds: value / 1000, allowSeekAhead: true);
    } else if (player != null) {
      await player.seekTo(Duration(milliseconds: value.round()));
    } else {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await _publishPlayback(positionOverrideMs: value.round());
  }

  Future<void> _sendReaction(String type) async {
    final session = _session;
    if (session == null) return;
    try {
      await RoomService.saveWatchReaction(
        roomId: widget.room.id,
        sessionId: session.id,
        reactionType: type,
      );
      _realtime?.emit('watch:reaction', {
        'roomId': widget.room.id,
        'reactionType': type,
      });
      if (mounted) setState(() => _reaction = _emojiFor(type));
    } catch (error) {
      _showMessage(_mediaError(error));
    }
  }

  String _emojiFor(String type) => switch (type) {
    'love' => '❤️',
    'laugh' => '😂',
    'wow' => '😮',
    'angry' => '😡',
    _ => '👍',
  };

  String _time(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = duration.inHours;
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _youtubeSyncTimer?.cancel();
    _youtubeValueSubscription?.cancel();
    _youtubePositionSubscription?.cancel();
    _youtubePlayer?.close();
    _player?.removeListener(_refreshPlayer);
    _player?.dispose();
    _realtime?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final youtubePlayer = _youtubePlayer;
    return PopScope<void>(
      canPop: _closingSharedWatch,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSharedWatch();
      },
      child: Scaffold(
        backgroundColor: roomBlack,
        appBar: AppBar(
          backgroundColor: roomBlack,
          foregroundColor: roomText,
          leading: IconButton(
            tooltip: 'Stop shared playback for everyone',
            onPressed: _closeSharedWatch,
            icon: const Icon(Icons.close_rounded),
          ),
          title: Text(
            widget.media.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (!widget.callInBackground)
              IconButton(
                tooltip: 'Open room video call',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    settings: const RouteSettings(
                      name: RoomCallScreen.routeName,
                    ),
                    builder: (_) => RoomCallScreen(room: widget.room),
                  ),
                ),
                icon: const Icon(Icons.video_call_rounded, color: roomRed),
              ),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: roomRed))
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: roomMuted),
                    ),
                  ),
                )
              : Column(
                  children: [
                    if (widget.callInBackground) _callInBackgroundBanner(),
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: player?.value.isInitialized == true
                              ? player!.value.aspectRatio
                              : 16 / 9,
                          child: youtubePlayer != null
                              ? YoutubePlayer(
                                  controller: youtubePlayer,
                                  aspectRatio: 16 / 9,
                                )
                              : player?.value.isInitialized == true
                              ? VideoPlayer(player!)
                              : const Center(
                                  child: CircularProgressIndicator(
                                    color: roomRed,
                                  ),
                                ),
                        ),
                      ),
                    ),
                    if (_reaction != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          _reaction!,
                          style: const TextStyle(fontSize: 40),
                        ),
                      ),
                    youtubePlayer != null
                        ? _youtubeControls(youtubePlayer)
                        : _playerControls(player),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: Text(
                        'Play, pause and seek together. Controls are shared with all room members.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: roomMuted, fontSize: 11),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _youtubeControls(YoutubePlayerController player) {
    final duration = player.metadata.duration;
    final durationMs = duration.inMilliseconds.toDouble();
    final positionMs = _youtubePosition.inMilliseconds
        .clamp(0, durationMs.toInt())
        .toDouble();
    final isPlaying = player.value.playerState == PlayerState.playing;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                _time(_youtubePosition),
                style: const TextStyle(color: roomMuted, fontSize: 11),
              ),
              Expanded(
                child: Slider(
                  value: durationMs <= 0
                      ? 0
                      : (_sliderPositionMs ?? positionMs).clamp(0, durationMs),
                  max: durationMs <= 0 ? 1 : durationMs,
                  activeColor: roomRed,
                  onChanged: _canControl
                      ? (value) => setState(() => _sliderPositionMs = value)
                      : null,
                  onChangeEnd: _canControl
                      ? (value) {
                          setState(() => _sliderPositionMs = null);
                          _seek(value);
                        }
                      : null,
                ),
              ),
              Text(
                _time(duration),
                style: const TextStyle(color: roomMuted, fontSize: 11),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: isPlaying ? 'Pause for everyone' : 'Play for everyone',
                onPressed: _canControl ? _togglePlayback : null,
                icon: Icon(
                  isPlaying
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_fill,
                  color: _canControl ? roomRed : roomMuted,
                  size: 46,
                ),
              ),
              IconButton(
                tooltip: 'Fullscreen',
                onPressed: () => player.enterFullScreen(),
                icon: const Icon(Icons.fullscreen_rounded, color: roomMuted),
              ),
              for (final entry in const [
                ('like', '👍'),
                ('love', '❤️'),
                ('laugh', '😂'),
                ('wow', '😮'),
              ])
                IconButton(
                  tooltip: entry.$1,
                  onPressed: () => _sendReaction(entry.$1),
                  icon: Text(entry.$2, style: const TextStyle(fontSize: 22)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _callInBackgroundBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Material(
        color: roomSurface,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.call_rounded, color: roomRed),
          title: const Text(
            'Watching together · call connected',
            style: TextStyle(color: roomText, fontWeight: FontWeight.w700),
          ),
          trailing: TextButton(
            onPressed: _closeSharedWatch,
            child: const Text('Return to call'),
          ),
        ),
      ),
    );
  }

  Widget _playerControls(VideoPlayerController? player) {
    if (player == null || !player.value.isInitialized) {
      return const SizedBox.shrink();
    }
    final durationMs = player.value.duration.inMilliseconds.toDouble();
    final positionMs = player.value.position.inMilliseconds
        .clamp(0, durationMs.toInt())
        .toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                _time(player.value.position),
                style: const TextStyle(color: roomMuted, fontSize: 11),
              ),
              Expanded(
                child: Slider(
                  value: durationMs == 0
                      ? 0
                      : (_sliderPositionMs ?? positionMs)
                            .clamp(0, durationMs)
                            .toDouble(),
                  max: durationMs <= 0 ? 1 : durationMs,
                  activeColor: roomRed,
                  onChanged: _canControl
                      ? (value) => setState(() => _sliderPositionMs = value)
                      : null,
                  onChangeEnd: _canControl
                      ? (value) async {
                          setState(() => _sliderPositionMs = null);
                          await _seek(value);
                        }
                      : null,
                ),
              ),
              Text(
                _time(player.value.duration),
                style: const TextStyle(color: roomMuted, fontSize: 11),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: _canControl ? _togglePlayback : null,
                icon: Icon(
                  player.value.isPlaying
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_fill,
                  color: _canControl ? roomRed : roomMuted,
                  size: 46,
                ),
              ),
              const SizedBox(width: 10),
              for (final entry in const [
                ('like', '👍'),
                ('love', '❤️'),
                ('laugh', '😂'),
                ('wow', '😮'),
              ])
                IconButton(
                  tooltip: entry.$1,
                  onPressed: () => _sendReaction(entry.$1),
                  icon: Text(entry.$2, style: const TextStyle(fontSize: 22)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
