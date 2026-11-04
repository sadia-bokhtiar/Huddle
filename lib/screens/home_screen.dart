import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import 'login_screen.dart';

const Color lavender = Color(0xFF63349B);
const Color lavenderLight = Color(0xFFE9DFFF);
const Color peach = Color(0xFFFFB078);
const Color peachLight = Color(0xFFFFF0E7);
const Color cream = Color(0xFFFFF8F2);
const Color ink = Color(0xFF282331);
const Color muted = Color(0xFF817B8D);
const Color mint = Color(0xFFDDF2E5);
const Color butter = Color(0xFFFFE9A8);
const Color pink = Color(0xFFF7DDE6);

// Room theme: black and red
const Color roomBlack = Color(0xFF101010);
const Color roomSurface = Color(0xFF1B1B1B);
const Color roomRed = Color(0xFFE50914);
const Color roomText = Color(0xFFF5F5F5);
const Color roomMuted = Color(0xFFAAAAAA);

class HomeScreen extends StatefulWidget {
  final String? name;
  final String? huddleId;

  const HomeScreen({
    super.key,
    this.name,
    this.huddleId,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;

  String get _displayName {
    final value = widget.name?.trim() ?? '';
    if (value.isEmpty) return 'Friend';
    return value.split(' ').first;
  }

  void _showComingSoon(String feature) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$feature is coming soon to Huddle!'),
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
      ),
    );
  }

  Future<void> _signOut() async {
    await AuthService.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: cream,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
              children: [
                _buildTopBar(),
                Expanded(
                  child: IndexedStack(
                    index: _selectedIndex,
                    children: [
                      _buildHomeFeed(),
                      _buildNotificationsPage(),
                      _buildRoomsPage(),
                      _buildFunPage(),
                      _buildProfilePage(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomNavigation(),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: lavender,
              borderRadius: BorderRadius.circular(15),
            ),
            child: const Icon(
              Icons.forum_rounded,
              color: Colors.white,
              size: 25,
            ),
          ),
          const SizedBox(width: 11),
          const Text(
            'huddle',
            style: TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
              color: ink,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => setState(() => _selectedIndex = 1),
            icon: const Icon(Icons.notifications_none_rounded),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: ink,
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 21,
            backgroundColor: peachLight,
            child: Text(
              _displayName.isNotEmpty
                  ? _displayName[0].toUpperCase()
                  : 'H',
              style: const TextStyle(
                color: ink,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // HOME PAGE
  // This page keeps the original light theme.

  Widget _buildHomeFeed() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
      children: [
        Text(
          'Hey, $_displayName! ✨',
          style: const TextStyle(
            fontSize: 29,
            fontWeight: FontWeight.w800,
            color: ink,
            letterSpacing: -0.8,
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          'Good things are better when shared.',
          style: TextStyle(fontSize: 15, color: muted),
        ),
        const SizedBox(height: 22),
        _buildWelcomeCard(),
        const SizedBox(height: 28),
        _sectionHeading('Share a little moment', 'Create a post'),
        const SizedBox(height: 14),
        _buildCreatePostCard(),
        const SizedBox(height: 27),
        _sectionHeading('Your community', 'Public feed'),
        const SizedBox(height: 13),
        _buildEmptyFeed(),
      ],
    );
  }

  Widget _buildWelcomeCard() {
    return Container(
      padding: const EdgeInsets.all(23),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFFE9E1FF),
            Color(0xFFFFE2D2),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(27),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 7,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(30),
            ),
            child: const Text(
              'YOUR SPACE, YOUR PEOPLE',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
                color: ink,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Life is better\nwhen we huddle.',
            style: TextStyle(
              fontSize: 30,
              height: 1.12,
              fontWeight: FontWeight.w800,
              color: ink,
              letterSpacing: -0.7,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Share stories, watch together and make memories.',
            style: TextStyle(
              fontSize: 14,
              color: ink,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () {
              setState(() => _selectedIndex = 2);
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('Explore Rooms'),
            style: FilledButton.styleFrom(
              backgroundColor: ink,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeading(String title, String subtitle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
        ),
        Text(
          subtitle,
          style: const TextStyle(
            fontSize: 12,
            color: muted,
          ),
        ),
      ],
    );
  }

  Widget _buildCreatePostCard() {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFFEDE7F1),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: lavenderLight,
                child: Text(
                  _displayName[0].toUpperCase(),
                  style: const TextStyle(
                    color: lavender,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: () => _showComingSoon('Post creation'),
                  borderRadius: BorderRadius.circular(25),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: cream,
                      borderRadius: BorderRadius.circular(25),
                    ),
                    child: const Text(
                      'What would you like to share?',
                      style: TextStyle(
                        color: muted,
                        fontSize: 13,
                      ),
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
                child: _postAction(
                  Icons.photo_library_outlined,
                  'Photo',
                  mint,
                ),
              ),
              Expanded(
                child: _postAction(
                  Icons.video_library_outlined,
                  'Video',
                  peachLight,
                ),
              ),
              Expanded(
                child: _postAction(
                  Icons.link_rounded,
                  'Share link',
                  lavenderLight,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _postAction(
    IconData icon,
    String label,
    Color color,
  ) {
    return InkWell(
      onTap: () => _showComingSoon('$label sharing'),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 19, color: ink),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: ink,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyFeed() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: 22,
        vertical: 30,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(
          color: const Color(0xFFEDE7F1),
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 66,
            height: 66,
            decoration: const BoxDecoration(
              color: lavenderLight,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              color: lavender,
              size: 31,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Your feed starts here',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
          const SizedBox(height: 7),
          const Text(
            'Connect with friends and share your first moment.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: muted,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => setState(() => _selectedIndex = 2),
            child: const Text('Explore Rooms'),
          ),
        ],
      ),
    );
  }

  // PART 2 continues with Notifications and the new Rooms experience.  // NOTIFICATIONS PAGE

  Widget _buildNotificationsPage() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
      children: [
        const Text(
          'Your notifications 🔔',
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Invites, friend requests and little updates—all in one place.',
          style: TextStyle(color: muted, fontSize: 14),
        ),
        const SizedBox(height: 22),
        _notificationTile(
          Icons.person_add_alt_1_rounded,
          lavenderLight,
          'Friend requests',
          'New people you may know',
          'View requests',
        ),
        const SizedBox(height: 12),
        _notificationTile(
          Icons.mark_chat_unread_rounded,
          peachLight,
          'Room invitations',
          'Friends inviting you to hang out',
          'View invites',
        ),
        const SizedBox(height: 12),
        _notificationTile(
          Icons.event_available_rounded,
          mint,
          'Upcoming Huddles',
          'Plans and scheduled hangouts',
          'View plans',
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Row(
            children: [
              Icon(
                Icons.tips_and_updates_outlined,
                color: lavender,
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'You’re all caught up for now. New updates will appear here.',
                  style: TextStyle(
                    color: muted,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _notificationTile(
    IconData icon,
    Color color,
    String title,
    String subtitle,
    String action,
  ) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(
          color: const Color(0xFFEDE7F1),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: ink),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _showComingSoon(action),
            child: Text(action),
          ),
        ],
      ),
    );
  }

  // ROOMS PAGE
  // Netflix-inspired black and red design.
  // Created rooms are stored locally in this screen's state.

  final List<RoomData> _rooms = [
    RoomData(
      name: 'Firefighters',
      type: 'Chilling',
      description: 'Your people, your conversations.',
    ),
    RoomData(
      name: 'Movie Night',
      type: 'Movie night',
      description: 'Pick a movie and hang out together.',
    ),
  ];

  Widget _buildRoomsPage() {
    return Container(
      color: roomBlack,
      child: ListView(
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
            style: TextStyle(
              color: roomMuted,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 24),

          // Create room button
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _showCreateRoomDialog,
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
                style: const TextStyle(
                  color: roomMuted,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (_rooms.isEmpty)
            _buildNoRooms()
          else
            ..._rooms.map(
              (room) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _buildRoomCard(room),
              ),
            ),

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

          _roomIdeaDark(
            Icons.movie_creation_outlined,
            'Movie night',
            'Watch and chat with your friends',
          ),
          const SizedBox(height: 10),
          _roomIdeaDark(
            Icons.mic_none_rounded,
            'Late-night talks',
            'Share stories and catch up',
          ),
          const SizedBox(height: 10),
          _roomIdeaDark(
            Icons.menu_book_rounded,
            'Study together',
            'Keep each other focused',
          ),
        ],
      ),
    );
  }

  Widget _buildNoRooms() {
    return Container(
      padding: const EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: roomSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.white12,
        ),
      ),
      child: const Column(
        children: [
          Icon(
            Icons.forum_outlined,
            size: 42,
            color: roomRed,
          ),
          SizedBox(height: 12),
          Text(
            'No rooms yet',
            style: TextStyle(
              color: roomText,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Create your first room and invite your people.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: roomMuted,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomCard(RoomData room) {
    return InkWell(
      onTap: () {
        _openRoom(room);
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          color: roomSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.08),
          ),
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
              child: const Icon(
                Icons.groups_rounded,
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
                    room.name,
                    style: const TextStyle(
                      color: roomText,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    room.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: roomMuted,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: roomRed.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      room.type.toUpperCase(),
                      style: const TextStyle(
                        color: roomRed,
                        fontSize: 9,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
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

  Widget _roomIdeaDark(
    IconData icon,
    String title,
    String subtitle,
  ) {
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
            child: Icon(
              icon,
              color: roomRed,
            ),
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
                  style: const TextStyle(
                    color: roomMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // CREATE ROOM DIALOG

  void _showCreateRoomDialog() {
    final controller = TextEditingController();
    String roomType = 'Chilling';

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: roomSurface,
              title: const Text(
                'Create your room',
                style: TextStyle(
                  color: roomText,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller,
                      style: const TextStyle(color: roomText),
                      decoration: InputDecoration(
                        labelText: 'Room name',
                        hintText: 'e.g. Firefighters',
                        labelStyle: const TextStyle(
                          color: roomMuted,
                        ),
                        hintStyle: const TextStyle(
                          color: roomMuted,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Colors.white24,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: roomRed,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: roomType,
                      dropdownColor: roomSurface,
                      style: const TextStyle(
                        color: roomText,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Room type',
                        labelStyle: const TextStyle(
                          color: roomMuted,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: Colors.white24,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: roomRed,
                          ),
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'Chilling',
                          child: Text('Just chilling'),
                        ),
                        DropdownMenuItem(
                          value: 'Movie night',
                          child: Text('Movie night'),
                        ),
                        DropdownMenuItem(
                          value: 'Gaming',
                          child: Text('Gaming'),
                        ),
                        DropdownMenuItem(
                          value: 'Studying',
                          child: Text('Studying'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() {
                            roomType = value;
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                  },
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: roomMuted),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: roomRed,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    final roomName = controller.text.trim();

                    if (roomName.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Please enter a room name.'),
                        ),
                      );
                      return;
                    }

                    setState(() {
                      _rooms.insert(
                        0,
                        RoomData(
                          name: roomName,
                          type: roomType,
                          description: _descriptionForRoom(roomType),
                        ),
                      );
                    });

                    Navigator.pop(dialogContext);

                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Room "$roomName" created!'),
                        backgroundColor: roomRed,
                      ),
                    );
                  },
                  child: const Text('Create'),
                ),
              ],
            );
          },
        );
      },
    ).then((_) {
      controller.dispose();
    });
  }

  String _descriptionForRoom(String type) {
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

Widget _buildProfilePage() {
  return Scaffold(
    backgroundColor: cream,
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Your Profile',
            style: TextStyle(
              color: ink,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 24),

          Center(
            child: CircleAvatar(
              radius: 48,
              backgroundColor: lavender,
              child: const Icon(
                Icons.person_rounded,
                size: 52,
                color: ink,
              ),
            ),
          ),
          const SizedBox(height: 14),

          Center(
            child: Text(
              widget.name ?? 'Welcome to Huddle',
              style: const TextStyle(
                color: ink,
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 6),

          Center(
            child: Text(
              widget.huddleId != null
                  ? '@${widget.huddleId}'
                  : 'Your space. Your people.',
              style: const TextStyle(color: muted),
            ),
          ),
          const SizedBox(height: 30),

          _profileOption(
            Icons.edit_rounded,
            'Edit profile',
            'Update your profile information',
            () => _showComingSoon('Edit profile'),
          ),
          _profileOption(
            Icons.notifications_active_outlined,
            'Notifications',
            'Manage your notifications',
            () => setState(() => _selectedIndex = 1),
          ),
          _profileOption(
            Icons.lock_outline_rounded,
            'Privacy',
            'Privacy settings',
            () => _showComingSoon('Privacy settings'),
          ),
          _profileOption(
            Icons.settings_outlined,
            'Settings',
            'Customize your experience',
            () => _showComingSoon('Settings'),
          ),
          _profileOption(
            Icons.logout_rounded,
            'Sign out',
            'Log out of this device',
            _signOut,
          ),
        ],
      ),
    ),
  );
}

Widget _profileOption(
  IconData icon,
  String title,
  String subtitle,
  VoidCallback onTap,
) {
  return Card(
    color: Colors.white,
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 12),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    ),
    child: ListTile(
      contentPadding: const EdgeInsets.all(10),
      leading: CircleAvatar(
        backgroundColor: lavenderLight,
        child: Icon(icon, color: ink),
      ),
      title: Text(
        title,
        style: const TextStyle(
          color: ink,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: muted, fontSize: 12),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: muted,
      ),
      onTap: onTap,
    ),
  );
}// ==========================================
// PART 5B: FUN SCREEN
// Paste inside _HomeScreenState
// ==========================================

Widget _buildFunPage() {
  final List<_FunData> funItems = [
    _FunData(
      'Would You Rather?',
      'Choose between two funny options.',
      Icons.question_mark_rounded,
      peachLight,
    ),
    _FunData(
      'Icebreakers',
      'Questions to get conversations started.',
      Icons.chat_bubble_outline_rounded,
      lavenderLight,
    ),
    _FunData(
      'Quick Quiz',
      'Challenge your friends.',
      Icons.quiz_outlined,
      mint,
    ),
    _FunData(
      'Truth or Dare',
      'Make your room more exciting.',
      Icons.bolt_rounded,
      butter,
    ),
  ];

  return Scaffold(
    backgroundColor: cream,
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          const Text(
            'Let’s Have Fun',
            style: TextStyle(
              color: ink,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Little games, bigger conversations.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 24),

          ...funItems.map((item) {
            return Card(
              color: Colors.white,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                leading: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: item.color,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(
                    item.icon,
                    color: ink,
                    size: 27,
                  ),
                ),
                title: Text(
                  item.title,
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    item.description,
                    style: const TextStyle(
                      color: muted,
                      fontSize: 12,
                    ),
                  ),
                ),
                trailing: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: muted,
                  size: 16,
                ),
                onTap: () => _showComingSoon(item.title),
              ),
            );
          }),
        ],
      ),
    ),
  );
}// ==========================================
// PART 5C: BOTTOM NAVIGATION
// Paste inside _HomeScreenState
// ==========================================

Widget _buildBottomNavigation() {
  return Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border(
        top: BorderSide(
          color: ink.withValues(alpha: 0.07),
        ),
      ),
    ),
    child: SafeArea(
      top: false,
      child: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: ink,
        unselectedItemColor: muted,
        selectedFontSize: 11,
        unselectedFontSize: 11,
        elevation: 0,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.notifications_none_rounded),
            activeIcon: Icon(Icons.notifications_rounded),
            label: 'Alerts',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.meeting_room_outlined),
            activeIcon: Icon(Icons.meeting_room_rounded),
            label: 'Rooms',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.celebration_outlined),
            activeIcon: Icon(Icons.celebration_rounded),
            label: 'Fun',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline_rounded),
            activeIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    ),
  );
}

  void _openRoom(RoomData room) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoomChatScreen(room: room),
      ),
    );
  }
}

class _FunData {
  final String title;
  final String description;
  final IconData icon;
  final Color color;

  const _FunData(this.title, this.description, this.icon, this.color);
}

// ROOM DATA MODEL

class RoomData {
  final String name;
  final String type;
  final String description;

  const RoomData({
    required this.name,
    required this.type,
    required this.description,
  });
}

// CHAT MESSAGE MODEL

class ChatMessage {
  final String text;
  final String sender;
  final DateTime time;
  final bool isMine;

  const ChatMessage({
    required this.text,
    required this.sender,
    required this.time,
    required this.isMine,
  });
}

// ROOM CHAT SCREEN

class RoomChatScreen extends StatefulWidget {
  final RoomData room;

  const RoomChatScreen({
    super.key,
    required this.room,
  });

  @override
  State<RoomChatScreen> createState() => _RoomChatScreenState();
}

class _RoomChatScreenState extends State<RoomChatScreen> {
  final TextEditingController _messageController =
      TextEditingController();

  final ScrollController _scrollController = ScrollController();

  final List<ChatMessage> _messages = [];

  final List<String> _members = [
    'You',
    'Alex',
    'Sam',
  ];

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _sendMessage() {
    final text = _messageController.text.trim();

    if (text.isEmpty) return;

    setState(() {
      _messages.add(
        ChatMessage(
          text: text,
          sender: 'You',
          time: DateTime.now(),
          isMine: true,
        ),
      );

      _messageController.clear();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _formatTime(DateTime time) {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final minute = time.minute.toString().padLeft(2, '0');
    final period = time.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $period';
  }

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
              child: const Icon(
                Icons.groups_rounded,
                color: Colors.white,
              ),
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
                      Icon(
                        Icons.circle,
                        color: Color(0xFF36C878),
                        size: 8,
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Room chat',
                        style: TextStyle(
                          color: roomMuted,
                          fontSize: 11,
                        ),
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
          // Room information banner
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(15, 8, 15, 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: roomSurface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.07),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.lock_outline_rounded,
                  color: roomRed,
                  size: 20,
                ),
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
                        'A space to hang out together',
                        style: TextStyle(
                          color: roomMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: roomRed.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Text(
                    'HUDDLE',
                    style: TextStyle(
                      color: roomRed,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Media button: media is NOT permanently displayed.
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 0, 15, 12),
            child: InkWell(
              onTap: _openMedia,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 13,
                ),
                decoration: BoxDecoration(
                  color: roomRed.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: roomRed.withValues(alpha: 0.45),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.play_circle_outline_rounded,
                      color: roomRed,
                      size: 25,
                    ),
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
                            style: TextStyle(
                              color: roomMuted,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      color: roomRed,
                      size: 15,
                    ),
                  ],
                ),
              ),
            ),
          ),

          const Divider(
            color: Colors.white12,
            height: 1,
          ),

          // CHAT HEADER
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
                  '${_members.length} members',
                  style: const TextStyle(
                    color: roomMuted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),

          // MESSAGE LIST
          Expanded(
            child: _messages.isEmpty
                ? _buildEmptyChat()
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      18,
                    ),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[index];
                      return _buildMessageBubble(message);
                    },
                  ),
          ),

          // MESSAGE INPUT
          _buildMessageInput(),
        ],
      ),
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
              child: const Icon(
                Icons.forum_rounded,
                color: roomRed,
                size: 36,
              ),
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
              'You are in "${widget.room.name}".\n'
              'Start the conversation!',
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
      labelStyle: const TextStyle(
        color: roomText,
        fontSize: 11,
      ),
      onPressed: () {
        _messageController.text = text;
        _sendMessage();
      },
    );
  }

  Widget _buildMessageBubble(ChatMessage message) {
    return Align(
      alignment: message.isMine
          ? Alignment.centerRight
          : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.76,
        ),
        margin: const EdgeInsets.only(bottom: 13),
        child: Column(
          crossAxisAlignment: message.isMine
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                left: 4,
                right: 4,
                bottom: 5,
              ),
              child: Text(
                message.sender,
                style: const TextStyle(
                  color: roomMuted,
                  fontSize: 10,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 11,
              ),
              decoration: BoxDecoration(
                color: message.isMine ? roomRed : roomSurface,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(
                    message.isMine ? 16 : 4,
                  ),
                  bottomRight: Radius.circular(
                    message.isMine ? 4 : 16,
                  ),
                ),
              ),
              child: Text(
                message.text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(
                left: 4,
                right: 4,
                top: 5,
              ),
              child: Text(
                _formatTime(message.time),
                style: const TextStyle(
                  color: roomMuted,
                  fontSize: 9,
                ),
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
          border: Border(
            top: BorderSide(color: Colors.white12),
          ),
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
                style: const TextStyle(
                  color: roomText,
                  fontSize: 14,
                ),
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _sendMessage(),
                decoration: InputDecoration(
                  hintText: 'Message your room...',
                  hintStyle: const TextStyle(
                    color: roomMuted,
                    fontSize: 13,
                  ),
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
              child: IconButton(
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

  void _showMembers() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: roomSurface,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 25),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Room members',
                  style: TextStyle(
                    color: roomText,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 15),
                ..._members.map(
                  (member) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: roomRed.withValues(alpha: 0.18),
                      child: const Icon(
                        Icons.person_rounded,
                        color: roomRed,
                      ),
                    ),
                    title: Text(
                      member,
                      style: const TextStyle(color: roomText),
                    ),
                    subtitle: const Text(
                      'Member',
                      style: TextStyle(color: roomMuted),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showRoomOptions() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: roomSurface,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(
                  Icons.perm_media_outlined,
                  color: roomRed,
                ),
                title: const Text(
                  'Shared media',
                  style: TextStyle(color: roomText),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _openMedia();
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
                  Navigator.pop(context);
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
      MaterialPageRoute(
        builder: (_) => RoomMediaScreen(
          room: widget.room,
        ),
      ),
    );
  }
}// ==========================================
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