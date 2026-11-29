import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/room.dart';
import '../services/room_realtime_service.dart';
import '../services/room_service.dart';
import '../theme/room_colors.dart';
import 'room_media_screen.dart';

/// A small room video call using a peer-to-peer mesh. Each participant joins
/// the same room and negotiates a WebRTC connection with the other members.
class RoomCallScreen extends StatefulWidget {
  static const routeName = '/room-call';

  final RoomData room;

  const RoomCallScreen({super.key, required this.room});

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
  final Map<String, RTCPeerConnection> _connections = {};
  final Map<String, List<RTCIceCandidate>> _pendingCandidates = {};
  RoomRealtimeService? _realtime;
  MediaStream? _localStream;
  MediaStream? _screenStream;
  bool _loading = true;
  bool _muted = false;
  bool _cameraOff = false;
  bool _sharingScreen = false;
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

      final realtime = await RoomRealtimeService.connect();
      _realtime = realtime;
      realtime.on('call:joined', _onCallJoined);
      realtime.on('call:peer-joined', _onPeerJoined);
      realtime.on('call:peer-left', _onPeerLeft);
      realtime.on('call:signal', _onSignal);
      realtime.on('call:error', _onCallError);
      realtime.emit('call:join', {'roomId': widget.room.id});
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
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
    for (final rawPeer in peers) {
      final peer = _asMap(rawPeer);
      await _createOffer(peer['peerId'] as String);
    }
  }

  Future<void> _onPeerJoined(dynamic raw) async {
    final peer = _asMap(raw);
    final peerId = peer['peerId'] as String?;
    if (peerId != null && !_connections.containsKey(peerId)) {
      await _ensurePeer(peerId);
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
        final screen = await navigator.mediaDevices.getDisplayMedia({
          'video': true,
          'audio': false,
        });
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
      } else {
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
        for (final track
            in _screenStream?.getTracks() ?? <MediaStreamTrack>[]) {
          track.stop();
        }
        await _screenStream?.dispose();
        _screenStream = null;
        _localRenderer.srcObject = _localStream;
        _sharingScreen = false;
      }
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not share the screen: $error')),
        );
      }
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
                          label: _sharingScreen ? 'Stop share' : 'Share screen',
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
      ...peers.map((peer) => _videoTile(peer.value, 'Room member')),
    ];
    return GridView.count(
      padding: const EdgeInsets.all(12),
      crossAxisCount: tiles.length <= 1 ? 1 : 2,
      childAspectRatio: tiles.length == 1 ? 1.2 : 0.85,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      children: tiles,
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
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filled(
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
