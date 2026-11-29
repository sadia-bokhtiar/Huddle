import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/room.dart';
import '../services/auth_service.dart';
import '../services/room_realtime_service.dart';
import '../services/room_service.dart';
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

  const RoomMediaScreen({
    super.key,
    required this.room,
    this.callInBackground = false,
  });

  @override
  State<RoomMediaScreen> createState() => _RoomMediaScreenState();
}

class _RoomMediaScreenState extends State<RoomMediaScreen> {
  List<RoomMediaItem> _media = [];
  bool _loading = true;
  bool _uploading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMedia();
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
    final file = await FilePicker.pickFile(
      type: type,
      allowedExtensions: allowedExtensions,
    );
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
        title: const Text('Room Media'),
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
                'Upload a video or photo. Every room member will see it here.',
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
        trailing: Icon(
          item.isVideo || item.isFile
              ? Icons.open_in_full_rounded
              : Icons.chevron_right_rounded,
          color: roomRed,
        ),
        onTap: () => _openMedia(item),
      ),
    );
  }

  void _openMedia(RoomMediaItem item) {
    if (item.isVideo) {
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
                  errorBuilder: (_, __, ___) => const Text(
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
  WatchSessionData? _session;
  RoomRealtimeService? _realtime;
  bool _loading = true;
  bool _applyingRemote = false;
  bool _canControl = false;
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
      final currentUser = await AuthService.currentUser();
      final userId = int.tryParse(currentUser?['userId']?.toString() ?? '');
      _canControl = widget.room.isHost || session.startedBy == userId;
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
      if (session.currentPositionMs > 0) {
        final position = Duration(milliseconds: session.currentPositionMs);
        if (position < player.value.duration) await player.seekTo(position);
      }
      await player.setLooping(false);
      player.addListener(_refreshPlayer);

      try {
        final realtime = await RoomRealtimeService.connect();
        _realtime = realtime;
        realtime.on('watch:state', _receivePlaybackState);
        realtime.on('watch:reaction', _receiveReaction);
        realtime.emit('watch:join', {'roomId': widget.room.id});
      } catch (_) {
        // Local playback still works; the saved session can be re-synced later.
      }

      if (session.playbackStatus == 'playing') await player.play();
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _mediaError(error);
        _loading = false;
      });
    }
  }

  void _refreshPlayer() {
    if (mounted) setState(() {});
  }

  Map<String, dynamic> _asMap(dynamic data) =>
      Map<String, dynamic>.from(data as Map);

  Future<void> _receivePlaybackState(dynamic raw) async {
    final data = _asMap(raw);
    final session = _session;
    final player = _player;
    if (session == null ||
        player == null ||
        (data['sessionId'] as num?)?.toInt() != session.id)
      return;

    _applyingRemote = true;
    try {
      final position = Duration(
        milliseconds: (data['currentPositionMs'] as num).toInt(),
      );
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

  Future<void> _publishPlayback() async {
    if (_applyingRemote || !_canControl || _session == null || _player == null)
      return;
    final state = _player!.value;
    final playbackStatus = state.isPlaying ? 'playing' : 'paused';
    final positionMs = state.position.inMilliseconds;
    try {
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
    final player = _player;
    if (player == null || !_canControl) return;
    if (player.value.isPlaying) {
      await player.pause();
    } else {
      await player.play();
    }
    await _publishPlayback();
  }

  Future<void> _seek(double value) async {
    final player = _player;
    if (player == null || !_canControl) return;
    await player.seekTo(Duration(milliseconds: value.round()));
    await _publishPlayback();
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
    _player?.removeListener(_refreshPlayer);
    _player?.dispose();
    _realtime?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    return Scaffold(
      backgroundColor: roomBlack,
      appBar: AppBar(
        backgroundColor: roomBlack,
        foregroundColor: roomText,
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
                  settings: const RouteSettings(name: RoomCallScreen.routeName),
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
                        child: player?.value.isInitialized == true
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
                  _playerControls(player),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      'Playback is shared with room members. Only the host or session starter can control it.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: roomMuted, fontSize: 11),
                    ),
                  ),
                ],
              ),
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
            onPressed: () => Navigator.of(context).popUntil(
              (route) => route.settings.name == RoomCallScreen.routeName,
            ),
            child: const Text('Return to call'),
          ),
        ),
      ),
    );
  }

  Widget _playerControls(VideoPlayerController? player) {
    if (player == null || !player.value.isInitialized)
      return const SizedBox.shrink();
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
