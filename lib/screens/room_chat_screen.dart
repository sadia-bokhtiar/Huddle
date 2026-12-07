import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/room.dart';
import '../services/room_realtime_service.dart';
import '../services/room_service.dart';
import '../services/youtube_links.dart';
import '../theme/room_colors.dart';
import '../widgets/linkified_text.dart';
import 'room_call_screen.dart';
import 'room_call_history_screen.dart';
import 'room_events_screen.dart';
import 'room_explore_screen.dart';
import 'room_media_screen.dart';
import 'room_scribble_screen.dart';

String _friendlyError(Object error) {
  final text = error.toString();
  if (text.startsWith('Exception: ')) {
    return text.replaceFirst('Exception: ', '');
  }
  return 'Cannot reach the server. Is the backend running?';
}

String _formatTime(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  final period = time.hour >= 12 ? 'PM' : 'AM';
  return '$hour:$minute $period';
}

/// Room chat: every message is saved in MySQL with the id of the person who
/// sent it, so it is still there when you come back, and everyone in the
/// room sees who wrote what. New messages are polled every 3 seconds, while
/// message deletions are broadcast immediately over Socket.IO.
class RoomChatScreen extends StatefulWidget {
  final RoomData room;

  /// Huddle ID of the signed-in user, to tell "my" messages from others.
  final String? myHuddleId;

  const RoomChatScreen({
    super.key,
    required this.room,
    required this.myHuddleId,
  });

  @override
  State<RoomChatScreen> createState() => _RoomChatScreenState();
}

class _RoomChatScreenState extends State<RoomChatScreen> {
  static const Duration _pollInterval = Duration(seconds: 3);

  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<RoomMessage> _messages = [];
  final Set<int> _deletingMessageIds = {};
  List<RoomMember> _members = [];
  RoomRealtimeService? _liveMessages;

  bool _loading = true;
  bool _sending = false;
  bool _loadingOlder = false;
  bool _hasOlder = false;
  int? _olderCursor;
  String? _error;

  Timer? _timer;
  bool _polling = false;

  // Newest message id we got from the server by loading/polling. Our own sent
  // message does NOT move it, so a message another person sent just before ours
  // is never skipped.
  int _pollCursor = 0;

  @override
  void initState() {
    super.initState();
    _loadInitial();
    unawaited(_connectRoomMessages());
    _timer = Timer.periodic(_pollInterval, (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _liveMessages?.dispose();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _connectRoomMessages() async {
    try {
      final realtime = await RoomRealtimeService.connect(
        listeners: {'room:message-deleted': _onMessageDeleted},
      );
      final subscription = await realtime.emitWithAck('room:subscribe', {
        'roomId': widget.room.id,
      });
      if (subscription['ok'] != true || !mounted) {
        realtime.dispose();
        return;
      }
      _liveMessages = realtime;
    } catch (_) {
      // The regular message refresh still works if live updates are offline.
    }
  }

  void _onMessageDeleted(dynamic raw) {
    if (raw is! Map) return;
    final messageId = (raw['messageId'] as num?)?.toInt();
    if (messageId == null || !mounted) return;
    setState(() {
      _messages.removeWhere((message) => message.id == messageId);
      _deletingMessageIds.remove(messageId);
    });
  }

  // ---------- loading ----------

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final page = await RoomService.fetchMessages(widget.room.id);
      final members = await RoomService.fetchMembers(widget.room.id);
      if (!mounted) return;

      setState(() {
        _messages
          ..clear()
          ..addAll(page.messages);
        _hasOlder = page.hasMore;
        _olderCursor = page.nextCursor;
        _members = members;
        _pollCursor = page.messages.isEmpty ? 0 : page.messages.last.id;
        _loading = false;
      });
      _scrollToBottom(jump: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(e);
        _loading = false;
      });
    }
  }

  Future<void> _poll() async {
    if (_polling || _loading || _error != null) return;
    _polling = true;

    try {
      final page = await RoomService.fetchMessages(
        widget.room.id,
        after: _pollCursor,
        limit: 100,
      );
      if (!mounted || page.messages.isEmpty) return;

      final wasNearBottom = _isNearBottom();
      setState(() {
        for (final message in page.messages) {
          _mergeMessage(message);
        }
        _pollCursor = page.messages.last.id;
      });
      if (wasNearBottom) _scrollToBottom();
    } catch (_) {
      // A short network problem is fine: the next poll tries again.
    } finally {
      _polling = false;
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasOlder || _olderCursor == null) return;

    setState(() => _loadingOlder = true);

    try {
      final page = await RoomService.fetchMessages(
        widget.room.id,
        before: _olderCursor,
      );
      if (!mounted) return;
      setState(() {
        _messages.insertAll(0, page.messages);
        _hasOlder = page.hasMore;
        _olderCursor = page.nextCursor;
      });
    } catch (e) {
      if (!mounted) return;
      _showMessage(_friendlyError(e));
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _reloadMembers() async {
    try {
      final members = await RoomService.fetchMembers(widget.room.id);
      if (!mounted) return;
      setState(() => _members = members);
    } catch (_) {
      // Keep the old list
    }
  }

  // Adds a message once, even if polling and sending both bring it in.
  void _mergeMessage(RoomMessage message) {
    if (_messages.any((existing) => existing.id == message.id)) return;
    _messages.add(message);
    _messages.sort((a, b) => a.id.compareTo(b.id));
  }

  // ---------- sending ----------

  Future<void> _sendMessage([String? quickText]) async {
    final text = (quickText ?? _messageController.text).trim();
    if (text.isEmpty || _sending) return;

    setState(() => _sending = true);

    try {
      final message = await RoomService.sendMessage(widget.room.id, text);
      if (!mounted) return;

      setState(() {
        _mergeMessage(message);
        if (quickText == null) _messageController.clear();
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      // The text stays in the box so nothing is lost
      _showMessage(_friendlyError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteMessage(RoomMessage message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text(
          'This message will be removed for everyone in the room.',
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
    setState(() => _deletingMessageIds.add(message.id));
    try {
      await RoomService.deleteMessage(widget.room.id, message.id);
      if (!mounted) return;
      setState(() {
        _messages.removeWhere((item) => item.id == message.id);
        _deletingMessageIds.remove(message.id);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _deletingMessageIds.remove(message.id));
      _showMessage(_friendlyError(error));
    }
  }

  Future<void> _openMessageLink(Uri uri) async {
    final videoId = youtubeVideoIdFromUrl(uri.toString());
    if (videoId == null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
    try {
      final roomMedia = await RoomService.fetchMedia(widget.room.id);
      RoomMediaItem? media;
      for (final item in roomMedia) {
        if (item.sourceType == 'url' &&
            youtubeVideoIdFromUrl(item.fileUrl) == videoId) {
          media = item;
          break;
        }
      }
      media ??= await RoomService.addYouTubeVideo(
        widget.room.id,
        youtubeWatchUrl(videoId),
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RoomWatchScreen(room: widget.room, media: media!),
        ),
      );
    } catch (error) {
      if (mounted) _showMessage(_friendlyError(error));
    }
  }

  // ---------- helpers ----------

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  bool _isNearBottom() {
    if (!_scrollController.hasClients) return true;
    final position = _scrollController.position;
    return position.maxScrollExtent - position.pixels < 140;
  }

  void _scrollToBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (jump) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  bool _isMine(RoomMessage message) {
    return widget.myHuddleId != null &&
        message.senderHuddleId == widget.myHuddleId;
  }

  int get _memberCount =>
      _members.isNotEmpty ? _members.length : widget.room.memberCount;

  // ---------- build ----------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: roomBlack,
      appBar: AppBar(
        backgroundColor: roomBlack,
        foregroundColor: roomText,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              width: 39,
              height: 39,
              decoration: BoxDecoration(
                color: roomRed,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.groups_rounded, color: Colors.white),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.room.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: roomText,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Row(
                    children: [
                      Icon(Icons.circle, color: Color(0xFF36C878), size: 8),
                      SizedBox(width: 5),
                      Text(
                        'Room chat',
                        style: TextStyle(color: roomMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Start video call',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                settings: const RouteSettings(name: RoomCallScreen.routeName),
                builder: (_) => RoomCallScreen(room: widget.room),
              ),
            ),
            icon: const Icon(Icons.video_call_rounded, color: roomRed),
          ),
          IconButton(
            tooltip: 'Room members',
            onPressed: _showMembers,
            icon: const Icon(Icons.people_outline_rounded),
          ),
          IconButton(
            tooltip: 'Room options',
            onPressed: _showRoomOptions,
            icon: const Icon(Icons.more_vert_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildInfoBanner(),
          _buildMediaButton(),
          const Divider(color: Colors.white12, height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 13, 18, 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Messages',
                    style: TextStyle(
                      color: roomText,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '$_memberCount members',
                  style: const TextStyle(color: roomMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          Expanded(child: _buildMessageArea()),
          _buildMessageInput(),
        ],
      ),
    );
  }

  Widget _buildInfoBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(15, 8, 15, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: roomSurface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock_outline_rounded, color: roomRed, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.room.type,
                  style: const TextStyle(
                    color: roomText,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Only members can read and write here',
                  style: TextStyle(color: roomMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: roomRed.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              widget.room.isHost ? 'HOST' : 'MEMBER',
              style: const TextStyle(
                color: roomRed,
                fontSize: 9,
                fontWeight: FontWeight.w900,
                letterSpacing: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMediaButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(15, 0, 15, 12),
      child: InkWell(
        onTap: _openMedia,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: roomRed.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: roomRed.withValues(alpha: 0.45)),
          ),
          child: const Row(
            children: [
              Icon(Icons.play_circle_outline_rounded, color: roomRed, size: 25),
              SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Shared media & watch together',
                      style: TextStyle(
                        color: roomText,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Open photos, videos and shared files',
                      style: TextStyle(color: roomMuted, fontSize: 10),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, color: roomRed, size: 15),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageArea() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: roomRed));
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(25),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, color: roomRed, size: 40),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: roomMuted, height: 1.4),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: _loadInitial,
                style: OutlinedButton.styleFrom(
                  foregroundColor: roomText,
                  side: const BorderSide(color: Colors.white24),
                ),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }

    if (_messages.isEmpty) return _buildEmptyChat();

    final extra = _hasOlder ? 1 : 0;

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
      itemCount: _messages.length + extra,
      itemBuilder: (context, index) {
        if (_hasOlder && index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Center(
              child: TextButton(
                onPressed: _loadingOlder ? null : _loadOlder,
                child: _loadingOlder
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: roomRed,
                        ),
                      )
                    : const Text(
                        'Load older messages',
                        style: TextStyle(color: roomRed),
                      ),
              ),
            ),
          );
        }

        return _buildMessageBubble(_messages[index - extra]);
      },
    );
  }

  Widget _buildEmptyChat() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(25),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: roomRed.withValues(alpha: 0.13),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.forum_rounded, color: roomRed, size: 36),
            ),
            const SizedBox(height: 18),
            const Text(
              'Welcome to the room',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: roomText,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'You are in "${widget.room.name}".\nStart the conversation!',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: roomMuted,
                fontSize: 13,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                _quickMessage('Hey everyone 👋'),
                _quickMessage('How are you?'),
                _quickMessage('Movie time 🍿'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickMessage(String text) {
    return ActionChip(
      label: Text(text),
      backgroundColor: roomSurface,
      side: const BorderSide(color: Colors.white12),
      labelStyle: const TextStyle(color: roomText, fontSize: 11),
      onPressed: () => _sendMessage(text),
    );
  }

  Widget _buildMessageBubble(RoomMessage message) {
    final mine = _isMine(message);
    final canDelete = mine || widget.room.isHost;

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.76,
        ),
        margin: const EdgeInsets.only(bottom: 13),
        child: Column(
          crossAxisAlignment: mine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 2,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 4, right: 4, bottom: 5),
                  child: Text(
                    mine
                        ? 'You'
                        : '${message.senderName}  @${message.senderHuddleId}',
                    style: const TextStyle(color: roomMuted, fontSize: 10),
                  ),
                ),
                if (canDelete)
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: IconButton(
                      tooltip: 'Delete message',
                      padding: EdgeInsets.zero,
                      onPressed: _deletingMessageIds.contains(message.id)
                          ? null
                          : () => _deleteMessage(message),
                      icon: _deletingMessageIds.contains(message.id)
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.delete_outline_rounded,
                              color: roomMuted,
                              size: 17,
                            ),
                    ),
                  ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: mine ? roomRed : roomSurface,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(mine ? 16 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 16),
                ),
              ),
              child: LinkifiedText(
                text: message.text,
                onOpenLink: _openMessageLink,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.4,
                ),
                linkStyle: const TextStyle(
                  color: Color(0xFFBDE0FF),
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 4, top: 5),
              child: Text(
                _formatTime(message.createdAt),
                style: const TextStyle(color: roomMuted, fontSize: 9),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageInput() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
        decoration: const BoxDecoration(
          color: roomSurface,
          border: Border(top: BorderSide(color: Colors.white12)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Share media',
              onPressed: _openMedia,
              icon: const Icon(
                Icons.add_circle_outline_rounded,
                color: roomMuted,
                size: 27,
              ),
            ),
            Expanded(
              child: TextField(
                controller: _messageController,
                minLines: 1,
                maxLines: 5,
                style: const TextStyle(color: roomText, fontSize: 14),
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _sendMessage(),
                decoration: InputDecoration(
                  hintText: 'Message your room...',
                  hintStyle: const TextStyle(color: roomMuted, fontSize: 13),
                  filled: true,
                  fillColor: roomBlack,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(23),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 45,
              height: 45,
              decoration: BoxDecoration(
                color: roomRed,
                borderRadius: BorderRadius.circular(15),
              ),
              child: _sending
                  ? const Padding(
                      padding: EdgeInsets.all(13),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : IconButton(
                      tooltip: 'Send message',
                      onPressed: _sendMessage,
                      icon: const Icon(
                        Icons.send_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- members ----------

  void _showMembers() {
    _reloadMembers();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: roomSurface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 25),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Room members (${_members.length})',
                    style: const TextStyle(
                      color: roomText,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final member in _members)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: roomRed.withValues(alpha: 0.18),
                              child: Text(
                                member.displayName.isNotEmpty
                                    ? member.displayName[0].toUpperCase()
                                    : '?',
                                style: const TextStyle(
                                  color: roomRed,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Text(
                              member.huddleId == widget.myHuddleId
                                  ? '${member.displayName} (you)'
                                  : member.displayName,
                              style: const TextStyle(color: roomText),
                            ),
                            subtitle: Text(
                              '@${member.huddleId} · '
                              '${member.isHost ? 'Host' : 'Member'}',
                              style: const TextStyle(color: roomMuted),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (widget.room.isHost) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          _showAddMemberDialog();
                        },
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: const Text('Add member by Huddle ID'),
                        style: FilledButton.styleFrom(
                          backgroundColor: roomRed,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showAddMemberDialog() async {
    final added = await showDialog<RoomMember>(
      context: context,
      builder: (_) => _AddMemberDialog(roomId: widget.room.id),
    );

    if (added == null || !mounted) return;

    await _reloadMembers();
    if (!mounted) return;
    _showMessage('${added.displayName} (@${added.huddleId}) joined the room');
  }

  void _showRoomOptions() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: roomSurface,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.perm_media_outlined, color: roomRed),
                title: const Text(
                  'Shared media',
                  style: TextStyle(color: roomText),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _openMedia();
                },
              ),
              ListTile(
                leading: const Icon(Icons.draw_rounded, color: roomRed),
                title: const Text(
                  'Scribble Party',
                  style: TextStyle(color: roomText),
                ),
                subtitle: const Text(
                  'Take turns drawing and guessing with room members',
                  style: TextStyle(color: roomMuted),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RoomScribbleScreen(room: widget.room),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.public_rounded, color: roomRed),
                title: const Text(
                  'Explore together',
                  style: TextStyle(color: roomText),
                ),
                subtitle: const Text(
                  'Open the room’s shared world map',
                  style: TextStyle(color: roomMuted),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RoomExploreScreen(room: widget.room),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.event_available_rounded,
                  color: roomRed,
                ),
                title: const Text(
                  'Room events',
                  style: TextStyle(color: roomText),
                ),
                subtitle: const Text(
                  'Plan the next hangout',
                  style: TextStyle(color: roomMuted),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RoomEventsScreen(room: widget.room),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.history_rounded, color: roomRed),
                title: const Text(
                  'Call history',
                  style: TextStyle(color: roomText),
                ),
                subtitle: const Text(
                  'Missed calls and call duration',
                  style: TextStyle(color: roomMuted),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RoomCallHistoryScreen(room: widget.room),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.people_outline_rounded,
                  color: roomRed,
                ),
                title: const Text(
                  'View members',
                  style: TextStyle(color: roomText),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showMembers();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _openMedia() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RoomMediaScreen(room: widget.room)),
    );
  }
}

// ---------------------------------------------------------------
// Host adds a person by Huddle ID
// ---------------------------------------------------------------

class _AddMemberDialog extends StatefulWidget {
  final int roomId;

  const _AddMemberDialog({required this.roomId});

  @override
  State<_AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends State<_AddMemberDialog> {
  final _controller = TextEditingController();
  bool _adding = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final huddleId = _controller.text.trim();

    if (huddleId.isEmpty) {
      setState(() => _error = 'Enter a Huddle ID');
      return;
    }
    if (_adding) return;

    setState(() {
      _adding = true;
      _error = null;
    });

    try {
      final member = await RoomService.addMember(widget.roomId, huddleId);
      if (!mounted) return;
      Navigator.of(context).pop(member);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(e);
        _adding = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: roomSurface,
      title: const Text(
        'Add a member',
        style: TextStyle(color: roomText, fontWeight: FontWeight.w800),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        autocorrect: false,
        style: const TextStyle(color: roomText),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _add(),
        decoration: InputDecoration(
          labelText: 'Huddle ID',
          hintText: 'e.g. rita07',
          prefixText: '@',
          prefixStyle: const TextStyle(color: roomMuted),
          errorText: _error,
          labelStyle: const TextStyle(color: roomMuted),
          hintStyle: const TextStyle(color: roomMuted),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.white24),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: roomRed),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _adding ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: TextStyle(color: roomMuted)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: roomRed,
            foregroundColor: Colors.white,
          ),
          onPressed: _adding ? null : _add,
          child: _adding
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Add'),
        ),
      ],
    );
  }
}
