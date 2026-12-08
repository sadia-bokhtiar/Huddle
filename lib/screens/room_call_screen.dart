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
import 'home_screen.dart';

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
  final RTCVideoRenderer _localShareRenderer = RTCVideoRenderer();
  final Map<String, RTCVideoRenderer> _remoteRenderers = {};
  final Map<String, RTCVideoRenderer> _remoteShareRenderers = {};
  final Map<String, Map<String, MediaStream>> _remoteStreams = {};
  final Map<String, String> _remoteShareStreamIds = {};
  final Map<String, String> _remoteNames = {};
  final Map<String, RTCPeerConnection> _connections = {};
  final Map<String, RTCRtpSender> _screenSenders = {};
  final Map<String, List<RTCIceCandidate>> _pendingCandidates = {};
  RoomRealtimeService? _realtime;
  MediaStream? _localStream;
  MediaStream? _screenStream;
  bool _loading = true;
  bool _muted = false;
  bool _cameraOff = false;
  bool _cameraSwitching = false;
  int _webCameraIndex = 0;
  bool _sharingScreen = false;
  bool _endingScreenShare = false;
  bool _endingCall = false;
  int? _callId;
  String _callStatus = 'Connecting to the room…';
  String? _error;
  final TextEditingController _commentController = TextEditingController();
  final List<RoomMessage> _comments = [];
  Timer? _commentTimer;
  bool _sendingComment = false;
  String? _liveReaction;
  Timer? _reactionTimer;

  @override
  void initState() {
    super.initState();
    _commentTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _loadComments(),
    );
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
      await _localShareRenderer.initialize();

      final realtime = await RoomRealtimeService.connect();
      _realtime = realtime;
      realtime.on('call:joined', _onCallJoined);
      realtime.on('call:peer-joined', _onPeerJoined);
      realtime.on('call:peer-left', _onPeerLeft);
      realtime.on('call:signal', _onSignal);
      realtime.on('call:error', _onCallError);
      realtime.on('call:screen-state', _onRemoteScreenState);
      realtime.on('call:reaction', _onRemoteReaction);
      realtime.on('watch:open', _onSharedWatchOpen);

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
      if (_screenStream != null) {
        _realtime?.emit('call:screen-state', {'streamId': _screenStream!.id});
      }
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

    for (final track in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await connection.addTrack(track, _localStream!);
    }
    final screen = _screenStream;
    if (screen != null) {
      for (final track in screen.getVideoTracks()) {
        _screenSenders[peerId] = await connection.addTrack(track, screen);
      }
    }

    connection.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      _realtime?.emit('call:signal', {
        'targetId': peerId,
        'signal': {'type': 'candidate', 'candidate': candidate.toMap()},
      });
    };
    connection.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        final stream = event.streams.first;
        _remoteStreams.putIfAbsent(peerId, () => {})[stream.id] = stream;
        _refreshRemoteStreams(peerId);
      }
      if (mounted) setState(() {});
    };
    if (mounted) setState(() {});
    return connection;
  }

  Future<void> _renegotiate(String peerId, RTCPeerConnection connection) async {
    final offer = await connection.createOffer();
    await connection.setLocalDescription(offer);
    _realtime?.emit('call:signal', {
      'targetId': peerId,
      'signal': {'type': 'offer', ...offer.toMap()},
    });
  }

  void _refreshRemoteStreams(String peerId) {
    final streams = _remoteStreams[peerId] ?? const <String, MediaStream>{};
    final shareId = _remoteShareStreamIds[peerId];
    final share = shareId == null ? null : streams[shareId];
    if (share != null) {
      final renderer = _remoteShareRenderers[peerId];
      if (renderer != null) renderer.srcObject = share;
    }
    final cameras = streams.entries
        .where((entry) => entry.key != shareId)
        .map((entry) => entry.value)
        .toList();
    final camera = cameras.isEmpty ? null : cameras.first;
    final renderer = _remoteRenderers[peerId];
    if (renderer != null && camera != null) renderer.srcObject = camera;
  }

  void _onRemoteScreenState(dynamic raw) {
    if (raw is! Map) return;
    final peerId = raw['peerId']?.toString();
    if (peerId == null) return;
    final streamId = raw['streamId']?.toString();
    if (streamId == null) {
      _remoteShareStreamIds.remove(peerId);
      final renderer = _remoteShareRenderers.remove(peerId);
      if (renderer != null) unawaited(renderer.dispose());
    } else {
      _remoteShareStreamIds[peerId] = streamId;
      final renderer = _remoteShareRenderers.putIfAbsent(
        peerId,
        () => RTCVideoRenderer(),
      );
      unawaited(
        renderer.initialize().then((_) => _refreshRemoteStreams(peerId)),
      );
    }
    _refreshRemoteStreams(peerId);
    if (mounted) setState(() {});
  }

  void _onRemoteReaction(dynamic raw) {
    if (raw is! Map || raw['reaction'] is! String) return;
    _reactionTimer?.cancel();
    if (mounted) setState(() => _liveReaction = raw['reaction'] as String);
    _reactionTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _liveReaction = null);
    });
  }

  Future<void> _loadComments() async {
    try {
      final page = await RoomService.fetchMessages(widget.room.id, limit: 20);
      if (!mounted) return;
      setState(
        () => _comments
          ..clear()
          ..addAll(page.messages),
      );
    } catch (_) {
      // The call stays usable while comments are temporarily offline.
    }
  }

  Future<void> _sendComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _sendingComment) return;
    setState(() => _sendingComment = true);
    try {
      final message = await RoomService.sendMessage(widget.room.id, text);
      if (!mounted) return;
      setState(() {
        _comments.add(message);
        if (_comments.length > 20) _comments.removeAt(0);
        _commentController.clear();
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingComment = false);
    }
  }

  void _sendReaction(String reaction) {
    _realtime?.emit('call:reaction', {'reaction': reaction});
    _onRemoteReaction({'reaction': reaction});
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
    final shareRenderer = _remoteShareRenderers.remove(peerId);
    _remoteNames.remove(peerId);
    await renderer?.dispose();
    await shareRenderer?.dispose();
    _remoteStreams.remove(peerId);
    _remoteShareStreamIds.remove(peerId);
    _screenSenders.remove(peerId);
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

  Future<void> _switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? <MediaStreamTrack>[];
    if (tracks.isEmpty || _cameraSwitching) return;
    setState(() => _cameraSwitching = true);
    try {
      final currentTrack = tracks.first;
      if (kIsWeb) {
        final cameras = await Helper.cameras;
        if (cameras.length < 2) {
          throw Exception('Only one camera is available on this device');
        }
        final nextIndex = (_webCameraIndex + 1) % cameras.length;
        await Helper.switchCamera(
          currentTrack,
          cameras[nextIndex].deviceId,
          _localStream,
        );
        _webCameraIndex = nextIndex;
        final newTrack = _localStream!.getVideoTracks().first;
        newTrack.enabled = !_cameraOff;
        for (final connection in _connections.values) {
          final videoSenders = (await connection.getSenders())
              .where((item) => item.track?.kind == 'video')
              .toList();
          final sender = videoSenders.isEmpty ? null : videoSenders.first;
          if (sender != null) await sender.replaceTrack(newTrack);
        }
        _localRenderer.srcObject = _localStream;
      } else {
        await Helper.switchCamera(currentTrack);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not switch camera: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _cameraSwitching = false);
    }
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
        _localShareRenderer.srcObject = screen;
        _realtime?.emit('call:screen-state', {'streamId': screen.id});
        for (final entry in _connections.entries) {
          final sender = await entry.value.addTrack(screenTrack, screen);
          _screenSenders[entry.key] = sender;
          await _renegotiate(entry.key, entry.value);
        }
        _screenStream = screen;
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
      for (final entry in _connections.entries) {
        final sender = _screenSenders.remove(entry.key);
        if (sender != null) {
          await entry.value.removeTrack(sender);
          await _renegotiate(entry.key, entry.value);
        }
      }
      _realtime?.emit('call:screen-state', {});
      final screen = _screenStream;
      _screenStream = null;
      for (final track in screen?.getTracks() ?? <MediaStreamTrack>[]) {
        track.onEnded = null;
        track.stop();
      }
      await screen?.dispose();
      _localShareRenderer.srcObject = null;
      _sharingScreen = false;
      if (mounted) setState(() {});
    } finally {
      _endingScreenShare = false;
    }
  }

  Future<void> _leaveCall() async {
    if (_endingCall) return;
    setState(() => _endingCall = true);
    _realtime?.emit('call:leave', {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  void _dismissFailedCall() {
    if (_endingCall) return;
    setState(() => _endingCall = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  void _minimizeCall() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HomeScreen(backgroundCallRoom: widget.room),
      ),
    );
  }

  void _openSharedMedia() {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/room-media'),
        builder: (_) => RoomMediaScreen(
          room: widget.room,
          callInBackground: true,
          onWatchOpen: _broadcastWatchOpen,
        ),
      ),
    );
  }

  Future<void> _broadcastWatchOpen(RoomMediaItem media) async {
    final realtime = _realtime;
    if (realtime == null) return;
    try {
      final result = await realtime.emitWithAck('watch:open', {
        'roomId': widget.room.id,
        'mediaId': media.id,
      });
      if (result['ok'] != true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result['error']?.toString() ?? 'Could not open shared video',
            ),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _onSharedWatchOpen(dynamic raw) async {
    if (raw is! Map || (raw['roomId'] as num?)?.toInt() != widget.room.id) {
      return;
    }
    final mediaId = (raw['mediaId'] as num?)?.toInt();
    if (mediaId == null || !mounted) return;
    try {
      final media = await RoomService.fetchMedia(widget.room.id);
      RoomMediaItem? selected;
      for (final item in media) {
        if (item.id == mediaId) {
          selected = item;
          break;
        }
      }
      final selectedMedia = selected;
      if (!mounted || selectedMedia == null) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RoomWatchScreen(
            room: widget.room,
            media: selectedMedia,
            callInBackground: true,
          ),
        ),
      );
    } catch (_) {}
  }

  void _openRoomMap() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => RoomExploreScreen(room: widget.room)),
    );
  }

  @override
  void dispose() {
    _commentTimer?.cancel();
    _reactionTimer?.cancel();
    _commentController.dispose();
    _realtime?.emit('call:leave', {});
    _realtime?.dispose();
    for (final connection in _connections.values) {
      unawaited(connection.close());
    }
    for (final renderer in _remoteRenderers.values) {
      unawaited(renderer.dispose());
    }
    for (final renderer in _remoteShareRenderers.values) {
      unawaited(renderer.dispose());
    }
    _localRenderer.srcObject = null;
    _localShareRenderer.srcObject = null;
    unawaited(_localRenderer.dispose());
    unawaited(_localShareRenderer.dispose());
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
    return PopScope<void>(
      canPop: _endingCall,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _minimizeCall();
      },
      child: Scaffold(
        backgroundColor: roomBlack,
        appBar: AppBar(
          backgroundColor: roomBlack,
          foregroundColor: roomText,
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: 'Minimize call',
            onPressed: _minimizeCall,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
          title: Text('${widget.room.name} · Video call'),
          actions: [
            if (!_loading && _error == null)
              IconButton(
                tooltip: 'Open room media and files',
                onPressed: _openSharedMedia,
                icon: const Icon(Icons.folder_shared_rounded, color: roomRed),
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
                          onPressed: _dismissFailedCall,
                          child: const Text('Back to room'),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Expanded(child: _buildVideoGrid()),
                    if (_liveReaction != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          _liveReaction!,
                          style: const TextStyle(fontSize: 24),
                        ),
                      ),
                    if (_comments.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${_comments.last.senderName}: ${_comments.last.text}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: roomText,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _commentController,
                              style: const TextStyle(color: roomText),
                              decoration: const InputDecoration(
                                hintText: 'Write a live comment…',
                                isDense: true,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: _sendingComment ? null : _sendComment,
                            icon: const Icon(
                              Icons.send_rounded,
                              color: roomRed,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          for (final emoji in ['❤️', '😂', '👏', '😮'])
                            IconButton(
                              onPressed: () => _sendReaction(emoji),
                              icon: Text(
                                emoji,
                                style: const TextStyle(fontSize: 21),
                              ),
                            ),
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
                            icon: Icons.cameraswitch_rounded,
                            label: 'Switch camera',
                            onPressed: _switchCamera,
                            active: _cameraSwitching,
                          ),
                          _callButton(
                            icon: Icons.folder_open_rounded,
                            label: 'Files',
                            tooltip:
                                'Upload room media without ending the call',
                            onPressed: () => _openCallFiles(),
                            active: false,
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
      ),
    );
  }

  void _openCallFiles() {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/room-media'),
        builder: (_) => RoomMediaScreen(
          room: widget.room,
          callInBackground: true,
          autoOpenUploadOptions: true,
          onWatchOpen: _broadcastWatchOpen,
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
    if (_sharingScreen && _localShareRenderer.srcObject != null) {
      tiles.insert(0, _videoTile(_localShareRenderer, 'Your shared screen'));
    }
    for (final peer in peers) {
      final shared = _remoteShareRenderers[peer.key];
      if (shared?.srcObject != null) {
        tiles.insert(
          0,
          _videoTile(
            shared!,
            '${_remoteNames[peer.key] ?? 'Room member'} · sharing',
          ),
        );
      }
    }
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
