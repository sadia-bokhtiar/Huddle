import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as IO;

import 'auth_service.dart';

/// Authenticated Socket.IO connection used by room watch and call screens.
class RoomRealtimeService {
  RoomRealtimeService._(this._socket);

  final IO.Socket _socket;

  bool get isConnected => _socket.connected;

  static Future<RoomRealtimeService> connect() async {
    final token = await AuthService.getToken();
    if (token == null) throw Exception('Please sign in again');

    final socket = IO.io(AuthService.baseUrl, <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': false,
      'forceNew': true,
      'auth': {'token': token},
    });
    final ready = Completer<void>();
    socket.onConnect((_) {
      if (!ready.isCompleted) ready.complete();
    });
    socket.onConnectError((error) {
      if (!ready.isCompleted) {
        ready.completeError(
          Exception('Could not connect to Huddle live service: $error'),
        );
      }
    });
    socket.connect();

    try {
      await ready.future.timeout(const Duration(seconds: 15));
      return RoomRealtimeService._(socket);
    } catch (_) {
      socket.disconnect();
      socket.dispose();
      rethrow;
    }
  }

  void on(String event, void Function(dynamic data) handler) {
    _socket.on(event, handler);
  }

  void emit(String event, Map<String, dynamic> data) {
    if (_socket.connected) _socket.emit(event, data);
  }

  void dispose() {
    _socket.disconnect();
    _socket.dispose();
  }
}
