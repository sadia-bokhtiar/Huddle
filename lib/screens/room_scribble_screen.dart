import 'dart:async';

import 'package:flutter/material.dart';

import '../models/room.dart';
import '../services/auth_service.dart';
import '../services/room_realtime_service.dart';

const _ink = Color(0xFF2D1A45);
const _purple = Color(0xFF7040A8);
const _canvasBackground = Color(0xFFFFFEFF);
const _palette = <Color>[
  Color(0xFF2D1A45),
  Color(0xFFE84D74),
  Color(0xFF318C62),
  Color(0xFF3576CC),
  Color(0xFFE29A24),
  Color(0xFF1E1E1E),
];

class RoomScribbleScreen extends StatefulWidget {
  final RoomData room;

  const RoomScribbleScreen({super.key, required this.room});

  @override
  State<RoomScribbleScreen> createState() => _RoomScribbleScreenState();
}

class _RoomScribbleScreenState extends State<RoomScribbleScreen> {
  final _guessController = TextEditingController();
  final List<_ScribbleStroke> _strokes = [];
  final List<String> _activity = [];
  RoomRealtimeService? _realtime;
  List<Map<String, dynamic>> _players = [];
  int? _myUserId;
  int? _drawerId;
  int _round = 0;
  int _wordLength = 0;
  String? _word;
  String? _roundEndedWord;
  String _phase = 'connecting';
  String? _error;
  Color _selectedColor = _palette.first;
  String? _activeStrokeId;
  bool _connecting = true;

  bool get _isDrawer => _myUserId != null && _myUserId == _drawerId;
  bool get _canDraw => _phase == 'drawing' && _isDrawer;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    try {
      final user = await AuthService.currentUser();
      _myUserId = (user?['userId'] as num?)?.toInt();
      if (_myUserId == null) throw Exception('Please sign in again');
      final realtime = await RoomRealtimeService.connect(
        listeners: {
          'scribble:state': _onGameState,
          'scribble:stroke': _onStroke,
          'scribble:clear': (_) => _clearBoard(),
          'scribble:guess': _onGuess,
          'scribble:round-ended': _onRoundEnded,
        },
      );
      final joined = await realtime.emitWithAck('scribble:join', {
        'roomId': widget.room.id,
      });
      if (joined['ok'] != true) {
        realtime.dispose();
        throw Exception(joined['error'] ?? 'Could not join the room game');
      }
      if (!mounted) {
        realtime.dispose();
        return;
      }
      setState(() {
        _realtime = realtime;
        _connecting = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Map<String, dynamic> _asMap(dynamic value) =>
      Map<String, dynamic>.from(value as Map);

  void _onGameState(dynamic raw) {
    if (raw is! Map || !mounted) return;
    final data = Map<String, dynamic>.from(raw);
    final players = (data['players'] as List? ?? const [])
        .map((player) => Map<String, dynamic>.from(player as Map))
        .toList();
    final strokes = (data['strokes'] as List? ?? const [])
        .map((stroke) => _ScribbleStroke.fromJson(_asMap(stroke)))
        .toList();
    setState(() {
      _phase = data['phase']?.toString() ?? 'waiting';
      _round = (data['round'] as num?)?.toInt() ?? 0;
      _drawerId = (data['drawerId'] as num?)?.toInt();
      _word = data['word'] as String?;
      _wordLength = (data['wordLength'] as num?)?.toInt() ?? 0;
      _players = players;
      _strokes
        ..clear()
        ..addAll(strokes);
      if (_phase == 'drawing') _roundEndedWord = null;
      _connecting = false;
    });
  }

  void _onStroke(dynamic raw) {
    if (raw is! Map || !mounted) return;
    final stroke = _ScribbleStroke.fromJson(_asMap(raw));
    setState(() {
      final index = _strokes.indexWhere((item) => item.id == stroke.id);
      if (index < 0) {
        _strokes.add(stroke);
      } else {
        _strokes[index] = stroke;
      }
    });
  }

  void _clearBoard() {
    if (!mounted) return;
    setState(_strokes.clear);
  }

  void _onGuess(dynamic raw) {
    if (raw is! Map || !mounted) return;
    final data = Map<String, dynamic>.from(raw);
    final name = data['displayName']?.toString() ?? 'A player';
    final message = data['correct'] == true
        ? '$name guessed the word! +10 points'
        : '$name: ${data['guess'] ?? ''}';
    setState(() {
      _activity.insert(0, message);
      if (_activity.length > 12) _activity.removeLast();
    });
  }

  void _onRoundEnded(dynamic raw) {
    if (raw is! Map || !mounted) return;
    final word = raw['word']?.toString();
    setState(() {
      _roundEndedWord = word;
      _phase = 'reveal';
    });
  }

  Future<void> _startGame() async {
    try {
      final response = await _realtime?.emitWithAck('scribble:start', {
        'roomId': widget.room.id,
      });
      if (response?['ok'] != true) {
        _showNotice(response?['error']?.toString() ?? 'Could not start game');
      }
    } catch (error) {
      _showNotice(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _sendStroke(Size size) {
    final id = _activeStrokeId;
    if (!_canDraw || id == null || size.width <= 0 || size.height <= 0) return;
    _ScribbleStroke? stroke;
    for (final candidate in _strokes) {
      if (candidate.id == id) {
        stroke = candidate;
        break;
      }
    }
    if (stroke == null) return;
    _realtime?.emit('scribble:stroke', {
      'roomId': widget.room.id,
      'strokeId': id,
      'color': '#${stroke.color.toARGB32().toRadixString(16).substring(2)}',
      'width': stroke.width,
      'points': stroke.points
          .map(
            (point) => {
              'x': point.dx.clamp(0.0, 1.0),
              'y': point.dy.clamp(0.0, 1.0),
            },
          )
          .toList(),
    });
  }

  void _beginStroke(Offset point, Size size) {
    if (!_canDraw) return;
    _activeStrokeId = DateTime.now().microsecondsSinceEpoch.toString();
    setState(() {
      _strokes.add(
        _ScribbleStroke(
          id: _activeStrokeId!,
          color: _selectedColor,
          width: 5,
          points: [Offset(point.dx / size.width, point.dy / size.height)],
        ),
      );
    });
    _sendStroke(size);
  }

  void _continueStroke(Offset point, Size size) {
    if (!_canDraw || _activeStrokeId == null) return;
    setState(() {
      final stroke = _strokes.firstWhere((item) => item.id == _activeStrokeId);
      stroke.points.add(Offset(point.dx / size.width, point.dy / size.height));
    });
    _sendStroke(size);
  }

  void _finishStroke() => _activeStrokeId = null;

  void _clearDrawing() {
    _realtime?.emit('scribble:clear', {'roomId': widget.room.id});
    _clearBoard();
  }

  Future<void> _sendGuess() async {
    final guess = _guessController.text.trim();
    if (guess.isEmpty || _isDrawer || _phase != 'drawing') return;
    try {
      final result = await _realtime?.emitWithAck('scribble:guess', {
        'roomId': widget.room.id,
        'guess': guess,
      });
      if (result?['ok'] == true) _guessController.clear();
    } catch (error) {
      _showNotice(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _showNotice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    _realtime?.emit('scribble:leave', {});
    _realtime?.dispose();
    _guessController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drawerMatches = _players.where(
      (player) => (player['userId'] as num?)?.toInt() == _drawerId,
    );
    final drawerName = drawerMatches.isEmpty
        ? null
        : drawerMatches.first['displayName']?.toString() ?? 'Room member';
    return Scaffold(
      backgroundColor: const Color(0xFFF7F1FB),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF7F1FB),
        foregroundColor: _ink,
        title: Text('Scribble · ${widget.room.name}'),
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.draw_rounded, size: 42, color: _purple),
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _connect,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : _connecting
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                child: Column(
                  children: [
                    _buildGameHeader(drawerName),
                    const SizedBox(height: 8),
                    _buildScoreboard(),
                    const SizedBox(height: 8),
                    Expanded(child: _buildCanvas()),
                    if (_canDraw) _buildDrawingTools(),
                    const SizedBox(height: 6),
                    _buildActivity(),
                    const SizedBox(height: 6),
                    _buildGuessInput(),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildGameHeader(String? drawerName) {
    final waiting = _phase == 'waiting' || _phase == 'connecting';
    return Card(
      elevation: 0,
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.timer_outlined, color: _purple),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    waiting
                        ? 'Waiting for room players'
                        : _phase == 'reveal'
                        ? 'Round ended · ${_roundEndedWord ?? ''}'
                        : 'Round $_round · ${_isDrawer ? 'Your turn to draw' : '${drawerName ?? 'Room member'} is drawing'}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _isDrawer && _word != null
                        ? 'Your word: $_word'
                        : _phase == 'drawing'
                        ? 'Guess the $_wordLength-letter word'
                        : 'Join with another member to start a round',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
            if (waiting)
              FilledButton.tonalIcon(
                onPressed: _players.length >= 2 ? _startGame : null,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildScoreboard() {
    return SizedBox(
      height: 62,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _players.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final player = _players[index];
          final id = (player['userId'] as num?)?.toInt();
          final name = player['displayName']?.toString() ?? 'Player';
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: id == _drawerId ? _purple : Colors.transparent,
                width: 2,
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: const Color(0xFFE9DDF3),
                  child: Text(
                    name.isEmpty ? 'H' : name[0].toUpperCase(),
                    style: const TextStyle(color: _ink),
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      id == _myUserId ? 'You' : name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _ink,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      '${player['score'] ?? 0} pts',
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCanvas() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          onPanStart: _canDraw
              ? (event) => _beginStroke(event.localPosition, size)
              : null,
          onPanUpdate: _canDraw
              ? (event) => _continueStroke(event.localPosition, size)
              : null,
          onPanEnd: _canDraw ? (_) => _finishStroke() : null,
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: _canvasBackground,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE5D8EF)),
            ),
            clipBehavior: Clip.antiAlias,
            child: CustomPaint(
              painter: _ScribblePainter(_strokes),
              child: Center(
                child: _phase == 'drawing' && !_canDraw && _strokes.isEmpty
                    ? const Text(
                        'The drawing will appear here',
                        style: TextStyle(color: Colors.black38),
                      )
                    : null,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDrawingTools() {
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Row(
        children: [
          ..._palette.map(
            (color) => GestureDetector(
              onTap: () => setState(() => _selectedColor = color),
              child: Container(
                width: 28,
                height: 28,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _selectedColor == color ? _purple : Colors.white,
                    width: 3,
                  ),
                ),
              ),
            ),
          ),
          const Spacer(),
          IconButton.filledTonal(
            tooltip: 'Clear drawing',
            onPressed: _clearDrawing,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
    );
  }

  Widget _buildActivity() {
    return SizedBox(
      height: 50,
      child: _activity.isEmpty
          ? const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Guesses and scores show here',
                style: TextStyle(color: Colors.black45, fontSize: 12),
              ),
            )
          : ListView.builder(
              itemCount: _activity.length,
              itemBuilder: (_, index) => Text(
                _activity[index],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: _ink),
              ),
            ),
    );
  }

  Widget _buildGuessInput() {
    final enabled = _phase == 'drawing' && !_isDrawer;
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _guessController,
            enabled: enabled,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _sendGuess(),
            decoration: InputDecoration(
              hintText: enabled
                  ? 'Type your guess'
                  : 'Wait for your turn to guess',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 15,
                vertical: 12,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          onPressed: enabled ? _sendGuess : null,
          icon: const Icon(Icons.send_rounded),
        ),
      ],
    );
  }
}

class _ScribbleStroke {
  final String id;
  final Color color;
  final double width;
  final List<Offset> points;

  _ScribbleStroke({
    required this.id,
    required this.color,
    required this.width,
    required this.points,
  });

  factory _ScribbleStroke.fromJson(Map<String, dynamic> json) {
    final rawColor = json['color']?.toString() ?? '#2D1A45';
    final colorValue =
        int.tryParse(rawColor.replaceFirst('#', ''), radix: 16) ?? 0xFF2D1A45;
    final points = (json['points'] as List? ?? const []).map((point) {
      final data = Map<String, dynamic>.from(point as Map);
      return Offset(
        (data['x'] as num).toDouble(),
        (data['y'] as num).toDouble(),
      );
    }).toList();
    return _ScribbleStroke(
      id: json['strokeId']?.toString() ?? '',
      color: Color(0xFF000000 | colorValue),
      width: ((json['width'] as num?)?.toDouble() ?? 4).clamp(1, 18),
      points: points,
    );
  }
}

class _ScribblePainter extends CustomPainter {
  final List<_ScribbleStroke> strokes;

  const _ScribblePainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      if (stroke.points.length == 1) {
        final point = stroke.points.first;
        canvas.drawCircle(
          Offset(point.dx * size.width, point.dy * size.height),
          stroke.width / 2,
          paint..style = PaintingStyle.fill,
        );
      } else {
        final path = Path()
          ..moveTo(
            stroke.points.first.dx * size.width,
            stroke.points.first.dy * size.height,
          );
        for (final point in stroke.points.skip(1)) {
          path.lineTo(point.dx * size.width, point.dy * size.height);
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ScribblePainter oldDelegate) => true;
}
