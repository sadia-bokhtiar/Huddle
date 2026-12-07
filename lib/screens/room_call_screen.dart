import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/room.dart';
import '../services/room_realtime_service.dart';
import '../services/room_service.dart';
import '../theme/room_colors.dart';
import 'room_media_screen.dart';
import 'room_explore_screen.dart';

/// A small room video call using a peer-to-peer mesh. Each participant joins
/// the same room and negotiates a WebRTC connection with the other members.
class RoomCallScreen extends StatefulWidget {
  static const routeName = '/room-call';

  final RoomData room;
  final int? callId;

  const RoomCallScreen({super.key, required this.room, this.callId});

  @override
  State<RoomCallScreen> createState() => _RoomCallScreenState();
}

class _RoomCallScreenState extends State<RoomCallScreen> {
  static const _fallbackRtcConfig = <String, dynamic>{
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
    ],
  };
  Map<String, dynamic> _rtcConfig = _fallbackRtcConfig;

  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final Map<String, RTCVideoRenderer> _remoteRenderers = {};
  final Map<String, String> _remoteNames = {};
  final Map<String, RTCPeerConnection> _connections = {};
  final Map<String, List<RTCIceCandidate>> _pendingCandidates = {};
  RoomRealtimeService? _realtime;
  MediaStream? _localStream;
  MediaStream? _screenStream;
  bool _loading = true;
  bool _muted = false;
  bool _cameraOff = false;
  bool _sharingScreen = false;
  bool _endingScreenShare = false;
  int? _callId;
  String _callStatus = 'Connecting to the room…';
  String? _error;

  @override
  void initState() {
    super.initState();
    _joinCall();
  }

  Future<void> _joinCall() async {
    try {
      try {
        final iceServers = await RoomService.fetchIceServers();
        if (iceServers.isNotEmpty) _rtcConfig = {'iceServers': iceServers};
      } catch (_) {
        // The public STUN fallback is enough for devices on the same LAN.
      }
      await _localRenderer.initialize();

      final realtime = await RoomRealtimeService.connect();
      _realtime = realtime;
      realtime.on('call:joined', _onCallJoined);
      realtime.on('call:peer-joined', _onPeerJoined);
      realtime.on('call:peer-left', _onPeerLeft);
      realtime.on('call:signal', _onSignal);
      realtime.on('call:error', _onCallError);

      if (widget.callId == null) {
        final invitation = await realtime.emitWithAck('call:invite', {
          'roomId': widget.room.id,
        });
        if (invitation['ok'] != true) {
          throw Exception(
            invitation['error'] ?? 'Could not invite room members',
          );
        }
        _callId = (invitation['callId'] as num?)?.toInt();
      } else {
        _callId = widget.callId;
      }

      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {
          'facingMode': 'user',
          'width': {'ideal': 640},
          'height': {'ideal': 480},
          'frameRate': {'ideal': 24},
        },
      });
      _localRenderer.srcObject = _localStream;

      if (widget.callId != null) {
        final response = await realtime.emitWithAck('call:respond', {
          'callId': _callId,
          'accept': true,
        });
        if (response['ok'] != true) {
          throw Exception(response['error'] ?? 'This invitation has expired');
        }
      }

      realtime.emit('call:join', {'roomId': widget.room.id, 'callId': _callId});
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (error) {
      if (_callId != null) {
        _realtime?.emit(
          widget.callId == null ? 'call:cancel' : 'call:respond',
          widget.callId == null
              ? {'callId': _callId}
              : {'callId': _callId, 'accept': false},
        );
      }
      if (!mounted) return;
      setState(() {
        _error = _friendlyCallError(error);
        _loading = false;
      });
    }
  }

  String _friendlyCallError(Object error) {
    final message = error.toString().replaceFirst('Exception: ', '');
    final lower = message.toLowerCase();
    if (lower.contains('notallowederror') || lower.contains('permission')) {
      return 'Huddle cannot use your camera or microphone. Allow Camera and Microphone for Huddle in Android Settings (Apps → Huddle → Permissions), then retry. In Chrome, allow camera and microphone for this site and reload.';
    }
    return message;
  }

  Map<String, dynamic> _asMap(dynamic data) =>
      Map<String, dynamic>.from(data as Map);

  Future<void> _onCallJoined(dynamic raw) async {
    final data = _asMap(raw);
    if (data['ok'] != true) {
      _onCallError(data);
      return;
    }
    final peers = (data['peers'] as List? ?? const []);
    if (mounted) {
      setState(
        () => _callStatus = peers.isEmpty
            ? 'Calling room members · waiting for someone to join'
            : 'Connected with ${peers.length} room member${peers.length == 1 ? '' : 's'}',
      );
    }
    for (final rawPeer in peers) {
      final peer = _asMap(rawPeer);
      final peerId = peer['peerId'] as String;
      final user = peer['user'];
      if (user is Map) {
        _remoteNames[peerId] = user['displayName']?.toString() ?? 'Room member';
      }
      await _createOffer(peerId);
    }
  }

  Future<void> _onPeerJoined(dynamic raw) async {
    final peer = _asMap(raw);
    final peerId = peer['peerId'] as String?;
    if (peerId != null && !_connections.containsKey(peerId)) {
      final user = peer['user'];
      if (user is Map) {
        _remoteNames[peerId] = user['displayName']?.toString() ?? 'Room member';
      }
      await _ensurePeer(peerId);
      if (mounted) {
        setState(() => _callStatus = 'A room member joined the call');
      }
    }
  }

  void _onPeerLeft(dynamic raw) {
    final peer = _asMap(raw);
    final peerId = peer['peerId'] as String?;
    if (peerId != null) _removePeer(peerId);
  }

  void _onCallError(dynamic raw) {
    final data = _asMap(raw);
    if (mounted) {
      setState(() {
        _error = data['error'] as String? ?? 'Could not join the room call';
        _loading = false;
      });
    }
  }

  Future<RTCPeerConnection> _ensurePeer(String peerId) async {
    final existing = _connections[peerId];
    if (existing != null) return existing;

    final renderer = RTCVideoRenderer();
    await renderer.initialize();
    _remoteRenderers[peerId] = renderer;
    final connection = await createPeerConnection(_rtcConfig);
    _connections[peerId] = connection;

    final sendingStream = _sharingScreen ? _screenStream : _localStream;
    for (final track in sendingStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await connection.addTrack(track, sendingStream!);
    }

    connection.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      _realtime?.emit('call:signal', {
        'targetId': peerId,
        'signal': {'type': 'candidate', 'candidate': candidate.toMap()},
      });
    };
    connection.onTrack = (event) {
      if (event.streams.isNotEmpty) renderer.srcObject = event.streams.first;
      if (mounted) setState(() {});
    };
    if (mounted) setState(() {});
    return connection;
  }

  Future<void> _createOffer(String peerId) async {
    if (_connections.containsKey(peerId)) return;
    final connection = await _ensurePeer(peerId);
    final offer = await connection.createOffer();
    await connection.setLocalDescription(offer);
    _realtime?.emit('call:signal', {
      'targetId': peerId,
      'signal': {'type': 'offer', ...offer.toMap()},
    });
  }

  Future<void> _onSignal(dynamic raw) async {
    final data = _asMap(raw);
    final peerId = data['fromId'] as String?;
    final signal = data['signal'];
    if (peerId == null || signal is! Map) return;
    final message = Map<String, dynamic>.from(signal);
    final type = message['type'] as String?;

    if (type == 'candidate') {
      final candidateData = Map<String, dynamic>.from(
        message['candidate'] as Map,
      );
      final candidate = RTCIceCandidate(
        candidateData['candidate'] as String?,
        candidateData['sdpMid'] as String?,
        (candidateData['sdpMLineIndex'] as num?)?.toInt(),
      );
      final connection = _connections[peerId];
      if (connection == null ||
          await connection.getRemoteDescription() == null) {
        _pendingCandidates.putIfAbsent(peerId, () => []).add(candidate);
      } else {
        await connection.addCandidate(candidate);
      }
      return;
    }

    final connection = await _ensurePeer(peerId);
    if (type == 'offer') {
      await connection.setRemoteDescription(
        RTCSessionDescription(message['sdp'] as String?, 'offer'),
      );
      await _addPendingCandidates(peerId, connection);
      final answer = await connection.createAnswer();
      await connection.setLocalDescription(answer);
      _realtime?.emit('call:signal', {
        'targetId': peerId,
        'signal': {'type': 'answer', ...answer.toMap()},
      });
    } else if (type == 'answer') {
      await connection.setRemoteDescription(
        RTCSessionDescription(message['sdp'] as String?, 'answer'),
      );
      await _addPendingCandidates(peerId, connection);
    }
  }

  Future<void> _addPendingCandidates(
    String peerId,
    RTCPeerConnection connection,
  ) async {
    final candidates = _pendingCandidates.remove(peerId) ?? const [];
    for (final candidate in candidates) {
      await connection.addCandidate(candidate);
    }
  }

  Future<void> _removePeer(String peerId) async {
    final connection = _connections.remove(peerId);
    await connection?.close();
    final renderer = _remoteRenderers.remove(peerId);
    _remoteNames.remove(peerId);
    await renderer?.dispose();
    _pendingCandidates.remove(peerId);
    if (mounted) setState(() {});
  }

  void _toggleMute() {
    _muted = !_muted;
    for (final track
        in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !_muted;
    }
    setState(() {});
  }

  void _toggleCamera() {
    _cameraOff = !_cameraOff;
    for (final track
        in _localStream?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !_cameraOff;
    }
    setState(() {});
  }

  Future<void> _toggleScreenShare() async {
    try {
      if (!_sharingScreen) {
        final constraints = kIsWeb
            ? <String, dynamic>{
                'video': {'displaySurface': 'browser'},
                'audio': false,
                // These are getDisplayMedia options, not video constraints.
                // Keeping them at the top level lets Chromium hide the Huddle
                // call tab from its picker and avoids capturing itself.
                'selfBrowserSurface': 'exclude',
                'preferCurrentTab': false,
                'surfaceSwitching': 'include',
                'systemAudio': 'exclude',
              }
            : <String, dynamic>{'video': true, 'audio': false};
        final screen = await navigator.mediaDevices.getDisplayMedia(
          constraints,
        );
        if (screen.getVideoTracks().isEmpty) {
          await screen.dispose();
          throw Exception('No shareable screen or tab was selected');
        }
        final screenTrack = screen.getVideoTracks().first;
        for (final connection in _connections.values) {
          final senders = await connection.getSenders();
          for (final sender in senders.where(
            (item) => item.track?.kind == 'video',
          )) {
            await sender.replaceTrack(screenTrack);
          }
        }
        _screenStream = screen;
        _localRenderer.srcObject = screen;
        _sharingScreen = true;
        screenTrack.onEnded = () => unawaited(_stopScreenShare());
      } else {
        await _stopScreenShare();
      }
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              kIsWeb
                  ? 'Choose “Chrome Tab” and then the tab you want. Sharing “Entire Screen” shows Huddle recursively.'
                  : 'Could not share the screen: $error',
            ),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    }
  }

  Future<void> _stopScreenShare() async {
    if (_endingScreenShare || !_sharingScreen) return;
    _endingScreenShare = true;
    try {
      final cameraTracks =
          _localStream?.getVideoTracks() ?? <MediaStreamTrack>[];
      final cameraTrack = cameraTracks.isEmpty ? null : cameraTracks.first;
      if (cameraTrack != null) {
        for (final connection in _connections.values) {
          final senders = await connection.getSenders();
          for (final sender in senders.where(
            (item) => item.track?.kind == 'video',
          )) {
            await sender.replaceTrack(cameraTrack);
          }
        }
      }
      final screen = _screenStream;
      _screenStream = null;
      for (final track in screen?.getTracks() ?? <MediaStreamTrack>[]) {
        track.onEnded = null;
        track.stop();
      }
      await screen?.dispose();
      _localRenderer.srcObject = _localStream;
      _sharingScreen = false;
      if (mounted) setState(() {});
    } finally {
      _endingScreenShare = false;
    }
  }

  Future<void> _leaveCall() async {
    _realtime?.emit('call:leave', {});
    if (mounted) Navigator.of(context).pop();
  }

  void _openSharedMedia() {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/room-media'),
        builder: (_) =>
            RoomMediaScreen(room: widget.room, callInBackground: true),
      ),
    );
  }

  void _openRoomMap() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => RoomExploreScreen(room: widget.room)),
    );
  }

  @override
  void dispose() {
    _realtime?.emit('call:leave', {});
    _realtime?.dispose();
    for (final connection in _connections.values) {
      unawaited(connection.close());
    }
    for (final renderer in _remoteRenderers.values) {
      unawaited(renderer.dispose());
    }
    _localRenderer.srcObject = null;
    unawaited(_localRenderer.dispose());
    for (final track in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      track.stop();
    }
    for (final track in _screenStream?.getTracks() ?? <MediaStreamTrack>[]) {
      track.stop();
    }
    unawaited(_screenStream?.dispose() ?? Future<void>.value());
    unawaited(_localStream?.dispose() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: roomBlack,
      appBar: AppBar(
        backgroundColor: roomBlack,
        foregroundColor: roomText,
        title: Text('${widget.room.name} · Video call'),
        actions: [
          if (!_loading && _error == null)
            IconButton(
              tooltip: 'Watch room media while staying in the call',
              onPressed: _openSharedMedia,
              icon: const Icon(Icons.movie_outlined, color: roomRed),
            ),
          if (!_loading && _error == null)
            IconButton(
              tooltip: 'Explore the world together',
              onPressed: _openRoomMap,
              icon: const Icon(Icons.public_rounded, color: roomRed),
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
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.videocam_off_rounded,
                        color: roomRed,
                        size: 48,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: roomMuted),
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Back to room'),
                      ),
                    ],
                  ),
                ),
              )
            : Column(
                children: [
                  Expanded(child: _buildVideoGrid()),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        _callButton(
                          icon: _muted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          label: _muted ? 'Unmute' : 'Mute',
                          onPressed: _toggleMute,
                          active: _muted,
                        ),
                        _callButton(
                          icon: _cameraOff
                              ? Icons.videocam_off_rounded
                              : Icons.videocam_rounded,
                          label: _cameraOff ? 'Camera on' : 'Camera off',
                          onPressed: _toggleCamera,
                          active: _cameraOff,
                        ),
                        _callButton(
                          icon: _sharingScreen
                              ? Icons.stop_screen_share_rounded
                              : Icons.screen_share_rounded,
                          label: _sharingScreen
                              ? 'Stop share'
                              : kIsWeb
                              ? 'Share tab'
                              : 'Share screen',
                          tooltip: kIsWeb
                              ? 'Choose Chrome Tab and select the tab you want to share'
                              : null,
                          onPressed: _toggleScreenShare,
                          active: _sharingScreen,
                        ),
                        FloatingActionButton(
                          heroTag: 'end-room-call',
                          backgroundColor: Colors.redAccent,
                          onPressed: _leaveCall,
                          child: const Icon(
                            Icons.call_end_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildVideoGrid() {
    final peers = _remoteRenderers.entries.toList();
    final tiles = <Widget>[
      _videoTile(_localRenderer, 'You', mirror: true),
      ...peers.map(
        (peer) =>
            _videoTile(peer.value, _remoteNames[peer.key] ?? 'Room member'),
      ),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              const Icon(Icons.circle, color: Color(0xFF36C878), size: 8),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _callStatus,
                  style: const TextStyle(color: roomMuted, fontSize: 12),
                ),
              ),
              Text(
                '${_connections.length + 1} here',
                style: const TextStyle(color: roomMuted, fontSize: 12),
              ),
            ],
          ),
        ),
        Expanded(
          child: GridView.count(
            padding: const EdgeInsets.all(12),
            crossAxisCount: tiles.length <= 1 ? 1 : 2,
            childAspectRatio: tiles.length == 1 ? 1.2 : 0.85,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            children: tiles,
          ),
        ),
      ],
    );
  }

  Widget _videoTile(
    RTCVideoRenderer renderer,
    String label, {
    bool mirror = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            backgroundColor: roomBlack,
            appBar: AppBar(
              backgroundColor: roomBlack,
              foregroundColor: roomText,
              title: Text(label),
            ),
            body: Center(
              child: RTCVideoView(
                renderer,
                mirror: mirror,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
              ),
            ),
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: roomSurface),
            RTCVideoView(
              renderer,
              mirror: mirror,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            ),
            Positioned(
              left: 10,
              bottom: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  child: Text(
                    label,
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _callButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    required bool active,
    String? tooltip,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filled(
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: active ? roomRed : roomSurface,
            foregroundColor: roomText,
            padding: const EdgeInsets.all(15),
          ),
          icon: Icon(icon),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(color: roomMuted, fontSize: 10)),
      ],
    );
  }
}
