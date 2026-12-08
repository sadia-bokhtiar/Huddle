import 'dart:async';

import 'package:flutter/material.dart';

import '../models/room.dart';
import '../services/auth_service.dart';
import '../services/room_realtime_service.dart';
import '../services/room_service.dart';
import 'feed_section.dart';
import 'login_screen.dart';
import 'room_events_screen.dart';
import 'room_explore_screen.dart';
import 'room_call_screen.dart';
import 'room_scribble_screen.dart';
import 'rooms_page.dart';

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

class HomeScreen extends StatefulWidget {
  final String? name;
  final String? huddleId;
  final RoomData? backgroundCallRoom;

  const HomeScreen({
    super.key,
    this.name,
    this.huddleId,
    this.backgroundCallRoom,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  RoomRealtimeService? _liveCalls;
  final Set<int> _seenIncomingCalls = {};

  @override
  void initState() {
    super.initState();
    if (widget.backgroundCallRoom == null) {
      unawaited(_connectCallNotifications());
    }
  }

  Future<void> _connectCallNotifications() async {
    try {
      final live = await RoomRealtimeService.connect(
        listeners: {
          'call:incoming': _showIncomingCall,
          'call:invite-response': _showCallResponse,
        },
      );
      if (!mounted) {
        live.dispose();
        return;
      }
      _liveCalls = live;
    } catch (_) {
      // This live connection is optional for browsing; calls show a clear error
      // when the user tries to start one if the backend is offline.
    }
  }

  void _showCallResponse(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    final status = data['status'] == 'accepted'
        ? 'accepted the call'
        : 'declined the call';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('A room member $status.')));
  }

  Future<void> _showIncomingCall(dynamic raw) async {
    if (!mounted || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    final callId = (data['callId'] as num?)?.toInt();
    final roomId = (data['roomId'] as num?)?.toInt();
    if (callId == null || roomId == null || !_seenIncomingCalls.add(callId)) {
      return;
    }
    final caller = data['callerName']?.toString() ?? 'A room member';
    final roomName = data['roomName']?.toString() ?? 'a Huddle room';
    final accept = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        icon: const CircleAvatar(
          radius: 28,
          backgroundColor: lavenderLight,
          child: Icon(Icons.video_call_rounded, color: lavender, size: 30),
        ),
        title: const Text('Incoming room call'),
        content: Text('$caller is calling you in $roomName.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Decline'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.call_rounded),
            label: const Text('Join call'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (accept != true) {
      _liveCalls?.emit('call:respond', {'callId': callId, 'accept': false});
      _seenIncomingCalls.remove(callId);
      return;
    }
    try {
      final rooms = await RoomService.fetchRooms();
      if (!mounted) return;
      RoomData? selectedRoom;
      for (final candidate in rooms) {
        if (candidate.id == roomId) {
          selectedRoom = candidate;
          break;
        }
      }
      if (selectedRoom == null) {
        _liveCalls?.emit('call:respond', {'callId': callId, 'accept': false});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This room is no longer available to you.'),
          ),
        );
        return;
      }
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          settings: const RouteSettings(name: RoomCallScreen.routeName),
          builder: (_) => RoomCallScreen(room: selectedRoom!, callId: callId),
        ),
      );
      _seenIncomingCalls.remove(callId);
    } catch (error) {
      _seenIncomingCalls.remove(callId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open the call: $error')),
      );
    }
  }

  @override
  void dispose() {
    _liveCalls?.dispose();
    super.dispose();
  }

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

  Future<RoomData?> _pickRoomFor(String feature) async {
    try {
      final rooms = await RoomService.fetchRooms();
      if (!mounted) return null;
      if (rooms.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Join or create a room before opening $feature.'),
          ),
        );
        return null;
      }
      return await showModalBottomSheet<RoomData>(
        context: context,
        backgroundColor: cream,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 12),
                child: Text(
                  'Choose a room for $feature',
                  style: const TextStyle(
                    color: ink,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ...rooms.map(
                (room) => Card(
                  color: Colors.white,
                  elevation: 0,
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: lavenderLight,
                      child: Icon(Icons.groups_rounded, color: lavender),
                    ),
                    title: Text(
                      room.name,
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      '${room.memberCount} members · ${room.type}',
                      style: const TextStyle(color: muted),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: muted,
                    ),
                    onTap: () => Navigator.pop(sheetContext, room),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
      return null;
    }
  }

  Future<void> _openExploreModePicker() async {
    final mode = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: cream,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Explore the world',
                  style: TextStyle(
                    color: ink,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Go solo or let everyone in a room explore the same map.',
                  style: TextStyle(color: muted),
                ),
              ),
              const SizedBox(height: 14),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: mint,
                  child: Icon(Icons.person_pin_circle_rounded, color: ink),
                ),
                title: const Text('Explore by myself'),
                subtitle: const Text('A private map for you'),
                onTap: () => Navigator.pop(sheetContext, 'solo'),
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: lavenderLight,
                  child: Icon(Icons.groups_rounded, color: lavender),
                ),
                title: const Text('Explore with a room'),
                subtitle: const Text(
                  'Room members see the same place and map position',
                ),
                onTap: () => Navigator.pop(sheetContext, 'room'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || mode == null) return;
    if (mode == 'solo') {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const RoomExploreScreen()));
      return;
    }
    final room = await _pickRoomFor('world explore');
    if (room == null || !mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => RoomExploreScreen(room: room)));
  }

  Future<void> _openRoomEventPicker() async {
    final room = await _pickRoomFor('room events');
    if (room == null || !mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => RoomEventsScreen(room: room)));
  }

  Future<void> _openScribblePicker() async {
    final room = await _pickRoomFor('Scribble Party');
    if (room == null || !mounted) return;
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => RoomScribbleScreen(room: room)));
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
                if (widget.backgroundCallRoom != null)
                  _backgroundCallBanner(widget.backgroundCallRoom!),
                Expanded(
                  child: IndexedStack(
                    index: _selectedIndex,
                    children: [
                      _buildHomeFeed(),
                      _buildNotificationsPage(),
                      RoomsPage(myHuddleId: widget.huddleId),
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

  Widget _backgroundCallBanner(RoomData room) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: lavender,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.call_rounded, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${room.name} call is continuing',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(
              'Return to call',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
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
              _displayName.isNotEmpty ? _displayName[0].toUpperCase() : 'H',
              style: const TextStyle(color: ink, fontWeight: FontWeight.bold),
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
        FeedSection(userName: _displayName),
      ],
    );
  }

  Widget _buildWelcomeCard() {
    return Container(
      padding: const EdgeInsets.all(23),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFE9E1FF), Color(0xFFFFE2D2)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(27),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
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
            style: TextStyle(fontSize: 14, color: ink, height: 1.5),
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
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            ),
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
              Icon(Icons.tips_and_updates_outlined, color: lavender),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'You’re all caught up for now. New updates will appear here.',
                  style: TextStyle(color: muted, height: 1.4),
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
        border: Border.all(color: const Color(0xFFEDE7F1)),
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
                  style: const TextStyle(fontSize: 12, color: muted),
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
                child: const Icon(Icons.person_rounded, size: 52, color: ink),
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding: const EdgeInsets.all(10),
        leading: CircleAvatar(
          backgroundColor: lavenderLight,
          child: Icon(icon, color: ink),
        ),
        title: Text(
          title,
          style: const TextStyle(color: ink, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: muted, fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: muted),
        onTap: onTap,
      ),
    );
  } // ==========================================
  // PART 5B: FUN SCREEN
  // Paste inside _HomeScreenState
  // ==========================================

  Widget _buildFunPage() {
    final List<_FunData> funItems = [
      _FunData(
        'Explore the world',
        'Pick a map together or wander on your own.',
        Icons.public_rounded,
        lavenderLight,
      ),
      _FunData(
        'Room events',
        'Plan a watch party or hangout with a date picker.',
        Icons.event_available_rounded,
        mint,
      ),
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
        'Scribble Party',
        'Draw a secret word while your room members race to guess it.',
        Icons.draw_rounded,
        lavenderLight,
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
                    child: Icon(item.icon, color: ink, size: 27),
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
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: muted,
                    size: 16,
                  ),
                  onTap: () {
                    if (item.title == 'Explore the world') {
                      _openExploreModePicker();
                    } else if (item.title == 'Room events') {
                      _openRoomEventPicker();
                    } else if (item.title == 'Scribble Party') {
                      _openScribblePicker();
                    } else {
                      _showComingSoon(item.title);
                    }
                  },
                ),
              );
            }),
          ],
        ),
      ),
    );
  } // ==========================================
  // PART 5C: BOTTOM NAVIGATION
  // Paste inside _HomeScreenState
  // ==========================================

  Widget _buildBottomNavigation() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: ink.withValues(alpha: 0.07))),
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
}

class _FunData {
  final String title;
  final String description;
  final IconData icon;
  final Color color;

  const _FunData(this.title, this.description, this.icon, this.color);
}
