import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/room.dart';
import '../services/room_realtime_service.dart';
import '../services/room_service.dart';
import '../theme/room_colors.dart';

class RoomExploreScreen extends StatefulWidget {
  /// Null room means a private solo map. Passing a room enables shared state.
  final RoomData? room;

  const RoomExploreScreen({super.key, this.room});

  @override
  State<RoomExploreScreen> createState() => _RoomExploreScreenState();
}

class _RoomExploreScreenState extends State<RoomExploreScreen> {
  static const _places = <({String name, LatLng point})>[
    (name: 'Dhaka', point: LatLng(23.8103, 90.4125)),
    (name: 'Tokyo', point: LatLng(35.6762, 139.6503)),
    (name: 'Paris', point: LatLng(48.8566, 2.3522)),
    (name: 'Cairo', point: LatLng(30.0444, 31.2357)),
    (name: 'New York', point: LatLng(40.7128, -74.0060)),
    (name: 'Reykjavik', point: LatLng(64.1466, -21.9426)),
  ];

  final MapController _mapController = MapController();
  RoomRealtimeService? _realtime;
  Timer? _saveDebounce;
  LatLng _center = const LatLng(23.8103, 90.4125);
  double _zoom = 4;
  Map<String, dynamic>? _session;
  String _placeName = 'Dhaka';
  bool _loading = true;
  bool _starting = false;
  String? _error;

  bool get _shared => widget.room != null;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    if (!_shared) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final room = widget.room!;
      var realtime = _realtime;
      if (realtime == null) {
        realtime = await RoomRealtimeService.connect();
        if (!mounted) {
          realtime.dispose();
          return;
        }
        _realtime = realtime;
        realtime.on('explore:state', _onRemoteState);
        await realtime.emitWithAck('room:subscribe', {'roomId': room.id});
      }
      final saved = await RoomService.fetchExploration(room.id);
      if (!mounted) return;
      if (saved != null) _applySession(saved, moveCamera: false);
      setState(() {
        _session = saved;
        _error = null;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && saved != null) _mapController.move(_center, _zoom);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  void _applySession(Map<String, dynamic> data, {bool moveCamera = true}) {
    final lat = (data['latitude'] as num?)?.toDouble();
    final lng = (data['longitude'] as num?)?.toDouble();
    final zoom = (data['zoom'] as num?)?.toDouble();
    if (lat == null || lng == null || zoom == null) return;
    _center = LatLng(lat, lng);
    _zoom = zoom;
    _session = data;
    _placeName = data['placeName']?.toString() ?? _placeName;
    if (moveCamera) _mapController.move(_center, _zoom);
  }

  void _onRemoteState(dynamic raw) {
    if (!mounted || !_shared || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    final incomingId = (data['explorationId'] as num?)?.toInt();
    final currentId = (_session?['explorationId'] as num?)?.toInt();
    final isNewSession = incomingId != null && incomingId != currentId;
    final lat = (data['latitude'] as num?)?.toDouble();
    final lng = (data['longitude'] as num?)?.toDouble();
    final zoom = (data['zoom'] as num?)?.toDouble();
    if (lat == null || lng == null || zoom == null) {
      if (incomingId != null) {
        setState(() => _session = data);
      }
      return;
    }
    if (!isNewSession &&
        (_center.latitude - lat).abs() < 0.00001 &&
        (_center.longitude - lng).abs() < 0.00001 &&
        (_zoom - zoom).abs() < 0.02) {
      return;
    }
    setState(() => _applySession(data));
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    _center = camera.center;
    _zoom = camera.zoom;
    if (hasGesture) _queueSave();
  }

  void _queueSave() {
    if (!_shared || _session == null) return;
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), () async {
      final id = (_session?['explorationId'] as num?)?.toInt();
      if (id == null || !mounted) return;
      try {
        await RoomService.updateExploration(
          roomId: widget.room!.id,
          explorationId: id,
          latitude: _center.latitude,
          longitude: _center.longitude,
          zoom: _zoom,
        );
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Map sync paused: ${error.toString().replaceFirst('Exception: ', '')}',
              ),
            ),
          );
        }
      }
    });
  }

  Future<void> _startSharedTour() async {
    if (!_shared || _starting) return;
    setState(() => _starting = true);
    try {
      final session = await RoomService.startExploration(
        roomId: widget.room!.id,
        placeName: _placeName == 'Dhaka'
            ? 'World tour'
            : 'World tour · $_placeName',
        latitude: _center.latitude,
        longitude: _center.longitude,
        zoom: _zoom,
      );
      if (!mounted) return;
      setState(() {
        _session = session;
        _error = null;
      });
      _applySession(session);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _goToPlace(({String name, LatLng point}) place) {
    _placeName = place.name;
    _center = place.point;
    _zoom = 10;
    _mapController.move(_center, _zoom);
    if (_session != null) _queueSave();
    if (mounted) setState(() {});
  }

  void _onMapTap(TapPosition _, LatLng point) {
    setState(() {
      _center = point;
      _placeName = 'Pinned place';
    });
    if (_session != null) _queueSave();
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _realtime?.dispose();
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final marker = _session == null && _shared ? null : _center;
    return Scaffold(
      backgroundColor: roomBlack,
      appBar: AppBar(
        backgroundColor: roomBlack,
        foregroundColor: roomText,
        title: Text(
          _shared ? '${widget.room!.name} · Explore' : 'Explore the world',
        ),
        actions: [
          if (_shared)
            IconButton(
              tooltip: 'Reload shared map',
              onPressed: () async {
                setState(() => _loading = true);
                await _initialize();
              },
              icon: const Icon(Icons.sync_rounded),
            ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: _zoom,
              minZoom: 2,
              maxZoom: 18,
              onPositionChanged: _onPositionChanged,
              onTap: _onMapTap,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.huddle',
              ),
              if (marker != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: marker,
                      width: 54,
                      height: 62,
                      child: const Icon(
                        Icons.location_pin,
                        color: roomRed,
                        size: 50,
                      ),
                    ),
                  ],
                ),
              RichAttributionWidget(
                alignment: AttributionAlignment.bottomRight,
                attributions: const [
                  TextSourceAttribution('© OpenStreetMap contributors'),
                ],
              ),
            ],
          ),
          Positioned(
            left: 12,
            right: 12,
            top: 12,
            child: SizedBox(
              height: 47,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _places.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final place = _places[index];
                  return ActionChip(
                    backgroundColor: roomBlack.withValues(alpha: .9),
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: .18),
                    ),
                    avatar: const Icon(
                      Icons.public_rounded,
                      color: roomRed,
                      size: 18,
                    ),
                    label: Text(
                      place.name,
                      style: const TextStyle(color: roomText),
                    ),
                    onPressed: () => _goToPlace(place),
                  );
                },
              ),
            ),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 22,
            child: Card(
              color: roomBlack.withValues(alpha: .94),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.explore_rounded, color: roomRed),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _shared
                                ? (_session == null
                                      ? 'Room world tour'
                                      : _session!['placeName']?.toString() ??
                                            'World tour')
                                : 'Exploring solo',
                            style: const TextStyle(
                              color: roomText,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _shared
                                ? (_session == null
                                      ? 'Start once; room members can join later.'
                                      : 'Live · everyone in the room sees this map')
                                : 'Tap a place or map point to explore.',
                            style: const TextStyle(
                              color: roomMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_shared && _session == null)
                      FilledButton(
                        onPressed: _starting || _loading
                            ? null
                            : _startSharedTour,
                        style: FilledButton.styleFrom(backgroundColor: roomRed),
                        child: _starting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Start'),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (_loading)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x99000000),
                child: Center(child: CircularProgressIndicator(color: roomRed)),
              ),
            ),
          if (_error != null)
            Positioned(
              left: 16,
              right: 16,
              top: 68,
              child: Material(
                color: roomSurface,
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: roomMuted),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
