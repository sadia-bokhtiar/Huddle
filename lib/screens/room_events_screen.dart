import 'dart:async';

import 'package:flutter/material.dart';

import '../models/room.dart';
import '../services/room_realtime_service.dart';
import '../services/room_service.dart';
import '../theme/room_colors.dart';

class RoomEventsScreen extends StatefulWidget {
  final RoomData room;

  const RoomEventsScreen({super.key, required this.room});

  @override
  State<RoomEventsScreen> createState() => _RoomEventsScreenState();
}

class _RoomEventsScreenState extends State<RoomEventsScreen> {
  List<Map<String, dynamic>> _events = [];
  RoomRealtimeService? _realtime;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_connectThenLoad());
  }

  Future<void> _connectThenLoad() async {
    await _connect();
    await _load();
  }

  Future<void> _load() async {
    try {
      final events = await RoomService.fetchRoomEvents(widget.room.id);
      if (!mounted) return;
      setState(() {
        _events = events;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _connect() async {
    try {
      final realtime = await RoomRealtimeService.connect();
      if (!mounted) {
        realtime.dispose();
        return;
      }
      _realtime = realtime;
      realtime.on('event:created', _onEventCreated);
      await realtime.emitWithAck('room:subscribe', {'roomId': widget.room.id});
    } catch (_) {
      // The saved event list is still available without live updates.
    }
  }

  void _onEventCreated(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final event = Map<String, dynamic>.from(raw);
    final eventId = (event['eventId'] as num?)?.toInt();
    if (eventId == null || _events.any((item) => item['eventId'] == eventId)) {
      return;
    }
    setState(() {
      _events.add(event);
      _events.sort(
        (a, b) =>
            DateTime.parse(a['startsAt'].toString())
                .compareTo(DateTime.parse(b['startsAt'].toString())),
      );
    });
  }

  String _dateLabel(DateTime date) {
    final local = date.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${local.day}/${local.month}/${local.year} · $hour:$minute $period';
  }

  Future<void> _createEvent() async {
    final title = TextEditingController();
    final details = TextEditingController();
    var startsAt = DateTime.now().add(const Duration(hours: 1));
    final create = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: roomSurface,
          title: const Text(
            'Plan a room event',
            style: TextStyle(color: roomText),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  maxLength: 120,
                  autofocus: true,
                  style: const TextStyle(color: roomText),
                  decoration: const InputDecoration(labelText: 'Event name'),
                ),
                TextField(
                  controller: details,
                  maxLength: 500,
                  maxLines: 2,
                  style: const TextStyle(color: roomText),
                  decoration: const InputDecoration(
                    labelText: 'Details (optional)',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final day = await showDatePicker(
                      context: context,
                      initialDate: startsAt,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 730)),
                      builder: (context, child) => Theme(
                        data: Theme.of(context).copyWith(
                          colorScheme: const ColorScheme.dark(
                            primary: roomRed,
                            surface: roomSurface,
                          ),
                        ),
                        child: child!,
                      ),
                    );
                    if (day == null || !dialogContext.mounted) return;
                    final date = DateTime(
                      day.year,
                      day.month,
                      day.day,
                      startsAt.hour,
                      startsAt.minute,
                    );
                    final time = await showTimePicker(
                      context: dialogContext,
                      initialTime: TimeOfDay.fromDateTime(startsAt),
                      builder: (context, child) => Theme(
                        data: Theme.of(context).copyWith(
                          colorScheme: const ColorScheme.dark(
                            primary: roomRed,
                            surface: roomSurface,
                          ),
                        ),
                        child: child!,
                      ),
                    );
                    if (!dialogContext.mounted) return;
                    setDialogState(
                      () => startsAt = time == null
                          ? date
                          : DateTime(
                              date.year,
                              date.month,
                              date.day,
                              time.hour,
                              time.minute,
                            ),
                    );
                  },
                  icon: const Icon(Icons.calendar_month_rounded),
                  label: Text(_dateLabel(startsAt)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(backgroundColor: roomRed),
              child: const Text('Create event'),
            ),
          ],
        ),
      ),
    );
    if (create != true || !mounted) {
      title.dispose();
      details.dispose();
      return;
    }
    if (title.text.trim().isEmpty) {
      title.dispose();
      details.dispose();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a name for the event first.')),
      );
      return;
    }
    if (!startsAt.isAfter(DateTime.now())) {
      title.dispose();
      details.dispose();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a future time for the event.')),
      );
      return;
    }
    try {
      final result = await RoomService.createRoomEvent(
        roomId: widget.room.id,
        title: title.text.trim(),
        description: details.text.trim(),
        startsAt: startsAt,
      );
      _onEventCreated(result['event']);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      title.dispose();
      details.dispose();
    }
  }

  @override
  void dispose() {
    _realtime?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: roomBlack,
      appBar: AppBar(
        backgroundColor: roomBlack,
        foregroundColor: roomText,
        title: Text('${widget.room.name} · Events'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createEvent,
        backgroundColor: roomRed,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Plan event'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: roomRed))
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.event_busy_rounded,
                      color: roomMuted,
                      size: 42,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: roomMuted),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : _events.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.event_available_rounded,
                      color: roomRed,
                      size: 52,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Make a plan together',
                      style: TextStyle(
                        color: roomText,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Pick a date and time. Everyone in this room will see the event.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: roomMuted),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _createEvent,
                      icon: const Icon(Icons.add),
                      label: const Text('Create first event'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              color: roomRed,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                itemCount: _events.length,
                itemBuilder: (context, index) {
                  final event = _events[index];
                  final date = DateTime.parse(event['startsAt'].toString());
                  return Card(
                    color: roomSurface,
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(16),
                      leading: Container(
                        width: 52,
                        height: 58,
                        decoration: BoxDecoration(
                          color: roomRed.withValues(alpha: .16),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '${date.toLocal().day}',
                              style: const TextStyle(
                                color: roomText,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${date.toLocal().month}',
                              style: const TextStyle(
                                color: roomMuted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      title: Text(
                        event['title'].toString(),
                        style: const TextStyle(
                          color: roomText,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '${_dateLabel(date)}\n${event['description'] ?? ''}\nCreated by ${event['creatorName'] ?? 'Room member'}',
                          style: const TextStyle(
                            color: roomMuted,
                            height: 1.45,
                          ),
                        ),
                      ),
                      isThreeLine: true,
                    ),
                  );
                },
              ),
            ),
    );
  }
}
