import 'package:flutter/material.dart';

import '../models/room.dart';
import '../services/room_service.dart';
import '../theme/room_colors.dart';

class RoomCallHistoryScreen extends StatefulWidget {
  final RoomData room;

  const RoomCallHistoryScreen({super.key, required this.room});

  @override
  State<RoomCallHistoryScreen> createState() => _RoomCallHistoryScreenState();
}

class _RoomCallHistoryScreenState extends State<RoomCallHistoryScreen> {
  List<Map<String, dynamic>> _calls = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final calls = await RoomService.fetchCallHistory(widget.room.id);
      if (!mounted) return;
      setState(() {
        _calls = calls;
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

  String _duration(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final remainingSeconds = seconds % 60;
    if (hours > 0) return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    return '${minutes}m ${remainingSeconds.toString().padLeft(2, '0')}s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: roomBlack,
      appBar: AppBar(
        backgroundColor: roomBlack,
        foregroundColor: roomText,
        title: Text('${widget.room.name} · Calls'),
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
                      Icons.history_rounded,
                      color: roomMuted,
                      size: 44,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: roomMuted),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : _calls.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.video_call_outlined, color: roomRed, size: 52),
                    SizedBox(height: 12),
                    Text(
                      'No room calls yet',
                      style: TextStyle(
                        color: roomText,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Incoming, missed and completed calls will show here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: roomMuted),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              color: roomRed,
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: _calls.length,
                separatorBuilder: (context, index) => const SizedBox(height: 9),
                itemBuilder: (context, index) {
                  final call = _calls[index];
                  final status = call['callStatus']?.toString() ?? 'completed';
                  final isCaller = call['isCaller'] == true;
                  final duration =
                      (call['durationSeconds'] as num?)?.toInt() ?? 0;
                  final created = DateTime.tryParse(
                    call['createdAt']?.toString() ?? '',
                  )?.toLocal();
                  final hour = created == null
                      ? ''
                      : '${created.hour % 12 == 0 ? 12 : created.hour % 12}:${created.minute.toString().padLeft(2, '0')} ${created.hour >= 12 ? 'PM' : 'AM'}';
                  final day = created == null
                      ? ''
                      : '${created.day}/${created.month}/${created.year}';
                  final declined = call['myStatus'] == 'declined';
                  final missed =
                      !declined &&
                      (status == 'missed' || call['myStatus'] == 'missed');
                  return Card(
                    color: roomSurface,
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 8,
                      ),
                      leading: CircleAvatar(
                        backgroundColor: missed
                            ? Colors.red.withValues(alpha: .15)
                            : roomRed.withValues(alpha: .14),
                        child: Icon(
                          missed
                              ? Icons.phone_missed_rounded
                              : isCaller
                              ? Icons.call_made_rounded
                              : Icons.call_received_rounded,
                          color: missed ? Colors.redAccent : roomRed,
                        ),
                      ),
                      title: Text(
                        isCaller
                            ? 'You called the room'
                            : 'Call from ${call['callerName'] ?? 'room member'}',
                        style: const TextStyle(
                          color: roomText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        '$day · $hour\n${declined
                            ? 'Declined'
                            : missed
                            ? 'Missed'
                            : status == 'cancelled'
                            ? 'Cancelled'
                            : status == 'ringing'
                            ? 'No answer'
                            : status == 'active'
                            ? 'In progress'
                            : 'Completed'}${duration > 0 ? ' · ${_duration(duration)}' : ''}',
                        style: TextStyle(
                          color: missed ? Colors.redAccent : roomMuted,
                          height: 1.4,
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
