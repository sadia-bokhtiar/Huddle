import 'package:flutter/material.dart';

import '../models/room.dart';
import '../services/room_service.dart';
import '../theme/room_colors.dart';
import 'room_chat_screen.dart';

String _friendlyError(Object error) {
  final text = error.toString();
  if (text.startsWith('Exception: ')) {
    return text.replaceFirst('Exception: ', '');
  }
  return 'Cannot reach the server. Is the backend running?';
}

String descriptionForRoomType(String type) {
  switch (type) {
    case 'Movie night':
      return 'Pick a movie and watch together.';
    case 'Gaming':
      return 'Play games and have fun together.';
    case 'Studying':
      return 'Study, focus, and share ideas.';
    default:
      return 'Your people, your conversations.';
  }
}

/// The "Rooms" tab: rooms come from MySQL through the backend.
class RoomsPage extends StatefulWidget {
  /// Used by the chat screen to know which messages are "mine".
  final String? myHuddleId;

  const RoomsPage({super.key, required this.myHuddleId});

  @override
  State<RoomsPage> createState() => _RoomsPageState();
}

class _RoomsPageState extends State<RoomsPage> {
  List<RoomData> _rooms = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadRooms();
  }

  Future<void> _loadRooms({bool showSpinner = true}) async {
    if (showSpinner) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final rooms = await RoomService.fetchRooms();
      if (!mounted) return;
      setState(() {
        _rooms = rooms;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(e);
        _loading = false;
      });
    }
  }

  Future<void> _createRoom() async {
    final room = await showDialog<RoomData>(
      context: context,
      builder: (_) => const _CreateRoomDialog(),
    );

    if (room == null || !mounted) return;

    setState(() => _rooms.insert(0, room));

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Room "${room.name}" created!'),
        backgroundColor: roomRed,
      ),
    );
  }

  Future<void> _openRoom(RoomData room) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RoomChatScreen(
          room: room,
          myHuddleId: widget.myHuddleId,
        ),
      ),
    );

    // Member count may have changed while the user was inside the room
    if (mounted) _loadRooms(showSpinner: false);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: roomBlack,
      child: RefreshIndicator(
        color: roomRed,
        backgroundColor: roomSurface,
        onRefresh: () => _loadRooms(showSpinner: false),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'HUDDLE ROOMS',
                        style: TextStyle(
                          color: roomRed,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          letterSpacing: 2.5,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Your people.\nYour space.',
                        style: TextStyle(
                          color: roomText,
                          fontSize: 29,
                          height: 1.12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: roomRed,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Talk, share media, and watch together.',
              style: TextStyle(color: roomMuted, fontSize: 14),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _createRoom,
                icon: const Icon(Icons.add_rounded),
                label: const Text('CREATE A ROOM'),
                style: FilledButton.styleFrom(
                  backgroundColor: roomRed,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Your rooms',
                    style: TextStyle(
                      color: roomText,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '${_rooms.length} rooms',
                  style: const TextStyle(color: roomMuted, fontSize: 12),
                ),
                IconButton(
                  tooltip: 'Refresh rooms',
                  visualDensity: VisualDensity.compact,
                  onPressed: _loading ? null : () => _loadRooms(),
                  icon: const Icon(
                    Icons.refresh_rounded,
                    size: 20,
                    color: roomMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _buildRoomList(),
            const SizedBox(height: 18),
            const Text(
              'ROOM IDEAS',
              style: TextStyle(
                color: roomRed,
                fontSize: 12,
                letterSpacing: 2,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 14),
            _roomIdea(
              Icons.movie_creation_outlined,
              'Movie night',
              'Watch and chat with your friends',
            ),
            const SizedBox(height: 10),
            _roomIdea(
              Icons.mic_none_rounded,
              'Late-night talks',
              'Share stories and catch up',
            ),
            const SizedBox(height: 10),
            _roomIdea(
              Icons.menu_book_rounded,
              'Study together',
              'Keep each other focused',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomList() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 30),
        child: Center(child: CircularProgressIndicator(color: roomRed)),
      );
    }

    if (_error != null) {
      return _messageCard(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load rooms',
        message: _error!,
        buttonLabel: 'Try again',
        onPressed: () => _loadRooms(),
      );
    }

    if (_rooms.isEmpty) {
      return _messageCard(
        icon: Icons.forum_outlined,
        title: 'No rooms yet',
        message: 'Create your first room and invite your people.',
        buttonLabel: 'Create a room',
        onPressed: _createRoom,
      );
    }

    return Column(
      children: [
        for (final room in _rooms)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _buildRoomCard(room),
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
      padding: const EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: roomSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: [
          Icon(icon, size: 42, color: roomRed),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              color: roomText,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: roomMuted, height: 1.4),
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: onPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: roomText,
              side: const BorderSide(color: Colors.white24),
            ),
            child: Text(buttonLabel),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomCard(RoomData room) {
    return InkWell(
      onTap: () => _openRoom(room),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          color: roomSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: roomRed.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(17),
              ),
              child: const Icon(Icons.groups_rounded, color: roomRed, size: 30),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    room.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: roomText,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    room.description.isEmpty
                        ? descriptionForRoomType(room.type)
                        : room.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: roomMuted,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _chip(room.type.toUpperCase()),
                      if (room.isHost) ...[
                        const SizedBox(width: 6),
                        _chip('HOST'),
                      ],
                      const SizedBox(width: 10),
                      const Icon(
                        Icons.people_outline_rounded,
                        size: 14,
                        color: roomMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${room.memberCount}',
                        style: const TextStyle(color: roomMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              color: roomMuted,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: roomRed.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: roomRed,
          fontSize: 9,
          letterSpacing: 0.8,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _roomIdea(IconData icon, String title, String subtitle) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: roomSurface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: roomRed.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: roomRed),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: roomText,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(color: roomMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------
// "Create your room" dialog: saves the room in MySQL, returns it
// ---------------------------------------------------------------

class _CreateRoomDialog extends StatefulWidget {
  const _CreateRoomDialog();

  @override
  State<_CreateRoomDialog> createState() => _CreateRoomDialogState();
}

class _CreateRoomDialogState extends State<_CreateRoomDialog> {
  final _controller = TextEditingController();
  String _roomType = 'Chilling';
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _controller.text.trim();

    if (name.isEmpty) {
      setState(() => _error = 'Please enter a room name.');
      return;
    }
    if (_creating) return;

    setState(() {
      _creating = true;
      _error = null;
    });

    try {
      final room = await RoomService.createRoom(
        name: name,
        type: _roomType,
        description: descriptionForRoomType(_roomType),
      );
      if (!mounted) return;
      Navigator.of(context).pop(room);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(e);
        _creating = false;
      });
    }
  }

  InputDecoration _decoration(String label, {String? hint, String? error}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: error,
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
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: roomSurface,
      title: const Text(
        'Create your room',
        style: TextStyle(color: roomText, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: 100,
              style: const TextStyle(color: roomText),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _create(),
              decoration: _decoration(
                'Room name',
                hint: 'e.g. Firefighters',
                error: _error,
              ).copyWith(counterText: ''),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _roomType,
              dropdownColor: roomSurface,
              style: const TextStyle(color: roomText),
              decoration: _decoration('Room type'),
              items: const [
                DropdownMenuItem(value: 'Chilling', child: Text('Just chilling')),
                DropdownMenuItem(value: 'Movie night', child: Text('Movie night')),
                DropdownMenuItem(value: 'Gaming', child: Text('Gaming')),
                DropdownMenuItem(value: 'Studying', child: Text('Studying')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _roomType = value);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _creating ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: TextStyle(color: roomMuted)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: roomRed,
            foregroundColor: Colors.white,
          ),
          onPressed: _creating ? null : _create,
          child: _creating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Create'),
        ),
      ],
    );
  }
}