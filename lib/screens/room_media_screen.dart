import 'package:flutter/material.dart';

import '../models/room.dart';
import '../theme/room_colors.dart';

// ==========================================
// PART 4: ROOM MEDIA SCREEN
// Paste this AFTER Part 3
// ==========================================

class RoomMediaScreen extends StatefulWidget {
  final RoomData room;

  const RoomMediaScreen({
    super.key,
    required this.room,
  });

  @override
  State<RoomMediaScreen> createState() =>
      _RoomMediaScreenState();
}

class _RoomMediaScreenState extends State<RoomMediaScreen> {
  final List<RoomMediaItem> _mediaItems = [
    RoomMediaItem(
      name: 'Room Photos',
      type: 'Photo',
      details: 'Shared photos will appear here',
      icon: Icons.photo_library_rounded,
    ),
    RoomMediaItem(
      name: 'Movie Night',
      type: 'Video',
      details: 'Choose a video to watch together',
      icon: Icons.movie_creation_rounded,
    ),
    RoomMediaItem(
      name: 'Shared Documents',
      type: 'File',
      details: 'PDFs, notes and other files',
      icon: Icons.folder_rounded,
    ),
  ];

  void _showUploadOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: roomSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Add to your room',
                  style: TextStyle(
                    color: roomText,
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 18),

                _uploadOption(
                  sheetContext,
                  Icons.photo_rounded,
                  'Upload photo',
                ),

                _uploadOption(
                  sheetContext,
                  Icons.video_library_rounded,
                  'Upload video',
                ),

                _uploadOption(
                  sheetContext,
                  Icons.attach_file_rounded,
                  'Share a file',
                ),

                _uploadOption(
                  sheetContext,
                  Icons.link_rounded,
                  'Add a video link',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _uploadOption(
    BuildContext sheetContext,
    IconData icon,
    String title,
  ) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: roomRed.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: roomRed),
      ),
      title: Text(
        title,
        style: const TextStyle(
          color: roomText,
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: roomMuted,
      ),
      onTap: () {
        Navigator.pop(sheetContext);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: roomSurface,
            content: Text(
              '$title: file selection is not connected yet.',
              style: const TextStyle(color: roomText),
            ),
          ),
        );
      },
    );
  }

  void _openMedia(RoomMediaItem item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoomWatchScreen(
          room: widget.room,
          media: item,
        ),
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
        elevation: 0,
        title: const Text(
          'Room Media',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'Add media',
            onPressed: _showUploadOptions,
            icon: const Icon(
              Icons.add_circle_outline_rounded,
              color: roomRed,
              size: 28,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            Text(
              widget.room.name,
              style: const TextStyle(
                color: roomRed,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),

            const Text(
              'Everything you share,\nin one place.',
              style: TextStyle(
                color: roomText,
                fontSize: 29,
                height: 1.2,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),

            const Text(
              'Photos, videos and files for your room.',
              style: TextStyle(
                color: roomMuted,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 24),

            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _showUploadOptions,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add media'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: roomRed,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    vertical: 15,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 30),

            const Text(
              'YOUR MEDIA',
              style: TextStyle(
                color: roomMuted,
                fontSize: 12,
                letterSpacing: 2,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 14),

            ..._mediaItems.map(_buildMediaCard),

            const SizedBox(height: 24),

            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.chat_bubble_outline_rounded),
              label: const Text('Back to room chat'),
              style: OutlinedButton.styleFrom(
                foregroundColor: roomText,
                side: const BorderSide(color: Colors.white24),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaCard(RoomMediaItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: roomSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.06),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openMedia(item),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: roomRed.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  item.icon,
                  color: roomRed,
                  size: 30,
                ),
              ),
              const SizedBox(width: 14),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: const TextStyle(
                        color: roomText,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      item.details,
                      style: const TextStyle(
                        color: roomMuted,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      item.type.toUpperCase(),
                      style: const TextStyle(
                        color: roomRed,
                        fontSize: 10,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),

              const Icon(
                Icons.arrow_forward_ios_rounded,
                color: roomMuted,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }
}


// ==========================================
// PART 4B: WATCH SCREEN
// ==========================================

class RoomWatchScreen extends StatefulWidget {
  final RoomData room;
  final RoomMediaItem media;

  const RoomWatchScreen({
    super.key,
    required this.room,
    required this.media,
  });

  @override
  State<RoomWatchScreen> createState() =>
      _RoomWatchScreenState();
}

class _RoomWatchScreenState extends State<RoomWatchScreen> {
  bool _showChat = true;

  final TextEditingController _messageController =
      TextEditingController();

  final List<String> _messages = [
    'Welcome to watch together!',
    'Share your reactions here.',
  ];

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  void _sendMessage() {
    final message = _messageController.text.trim();

    if (message.isEmpty) return;

    setState(() {
      _messages.add(message);
      _messageController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: roomBlack,
      appBar: AppBar(
        backgroundColor: roomBlack,
        foregroundColor: roomText,
        title: Text(
          widget.media.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: _showChat ? 'Hide chat' : 'Show chat',
            onPressed: () {
              setState(() {
                _showChat = !_showChat;
              });
            },
            icon: Icon(
              _showChat
                  ? Icons.chat_bubble_rounded
                  : Icons.chat_bubble_outline_rounded,
              color: roomRed,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Video / media preview area
            Expanded(
              flex: _showChat ? 5 : 9,
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: roomSurface,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: roomRed,
                        borderRadius: BorderRadius.circular(50),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 48,
                      ),
                    ),
                    const SizedBox(height: 18),

                    Text(
                      widget.media.name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: roomText,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),

                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        'Your media player will appear here when video playback is connected.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: roomMuted,
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),

                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                      },
                      icon: const Icon(
                        Icons.video_library_outlined,
                      ),
                      label: const Text('Choose other media'),
                      style: TextButton.styleFrom(
                        foregroundColor: roomRed,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Optional chat section
            if (_showChat) ...[
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                alignment: Alignment.centerLeft,
                child: const Text(
                  'LIVE ROOM CHAT',
                  style: TextStyle(
                    color: roomMuted,
                    fontSize: 11,
                    letterSpacing: 2,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

              Expanded(
                flex: 4,
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: roomSurface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _messages[index],
                        style: const TextStyle(
                          color: roomText,
                          fontSize: 13,
                        ),
                      ),
                    );
                  },
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        style: const TextStyle(color: roomText),
                        decoration: InputDecoration(
                          hintText: 'React to the movie...',
                          hintStyle: const TextStyle(
                            color: roomMuted,
                            fontSize: 13,
                          ),
                          filled: true,
                          fillColor: roomSurface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding:
                              const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        onSubmitted: (_) => _sendMessage(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: _sendMessage,
                      icon: const Icon(
                        Icons.send_rounded,
                        color: roomRed,
                      ),
                    ),
                  ],
                ),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton.icon(
                  onPressed: () {
                    setState(() {
                      _showChat = true;
                    });
                  },
                  icon: const Icon(Icons.chat_rounded),
                  label: const Text('Show chat'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: roomText,
                    side: const BorderSide(color: Colors.white24),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}


// ==========================================
// MEDIA ITEM MODEL
// ==========================================

class RoomMediaItem {
  final String name;
  final String type;
  final String details;
  final IconData icon;

  const RoomMediaItem({
    required this.name,
    required this.type,
    required this.details,
    required this.icon,
  });
}