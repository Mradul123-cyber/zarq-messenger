// lib/services/websocket_service.dart
import 'package:firebase_auth/firebase_auth.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class WebSocketService {
  WebSocketChannel? _channel;
  Stream<dynamic>? _broadcastStream;

  // Track the number of reconnection attempts to implement exponential backoff
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;
  bool _isConnecting = false;

  // Public getter for the channel
  WebSocketChannel? get channel => _channel;

  // Public getter for the broadcast stream
  Stream<dynamic>? get stream => _broadcastStream;

  // Public getter for the sink to send messages
  WebSocketSink? get sink => _channel?.sink;

  // A controller to expose the connection status
  final _connectionStatusController = StreamController<bool>.broadcast();
  Stream<bool> get connectionStatus => _connectionStatusController.stream;

  // This method connects to the WebSocket if a connection doesn't exist.
  Future<void> connect() async {
    if (_isConnecting || _channel != null) return;
    _isConnecting = true;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _isConnecting = false;
      return;
    }

    try {
      final token = await user.getIdToken();
      if (token == null) {
        _isConnecting = false;
        return;
      }

      print('Connecting to WebSocket...');
      _channel = WebSocketChannel.connect(
        Uri.parse('ws://127.0.0.1:8080/ws?token=$token'),
      );
      
      // Convert the stream to a broadcast stream to allow multiple listeners.
      _broadcastStream = _channel!.stream.asBroadcastStream();

      // Listen for a successful connection.
      _broadcastStream!.listen(
        (message) {
          // This block is for general message handling.
          // Your HomeScreen's listener will pick this up.
        },
        onError: (error) {
          print('WebSocket error: $error');
        },
        onDone: () {
          print('WebSocket connection closed.');
          _connectionStatusController.add(false);
          // Try to reconnect if the closure was not intentional (e.g., from `disconnect()` call).
          if (_channel != null) {
            _handleDisconnection();
          }
        },
        cancelOnError: true,
      );

      _connectionStatusController.add(true);
      _reconnectAttempts = 0; // Reset attempts on successful connection
      print('WebSocket connected successfully.');
    } catch (e) {
      print('WebSocket connection failed: $e');
      _connectionStatusController.add(false);
      _handleDisconnection();
    } finally {
      _isConnecting = false;
    }
  }

  // Handle a disconnection, including a reconnect attempt.
  void _handleDisconnection() {
    // Clear the current channel object to signal a disconnection
    _channel?.sink.close(status.goingAway);
    _channel = null;
    _broadcastStream = null;
    
    // Stop any existing reconnect timer to avoid duplicates
    _reconnectTimer?.cancel();
    _reconnectAttempts++;

    // Exponential backoff logic
    // Wait longer with each failed attempt (e.g., 1s, 2s, 4s, 8s, up to 60s)
    final delay = Duration(
      seconds: (1 * (_reconnectAttempts > 6 ? 64 : (1 << _reconnectAttempts)))
    );

    print('Attempting to reconnect in $delay...');
    _reconnectTimer = Timer(delay, () {
      connect();
    });
  }

  // Closes the WebSocket connection gracefully.
  void disconnect() {
    // Set _channel to null before closing to prevent `_handleDisconnection` from triggering
    final oldChannel = _channel;
    _channel = null;
    _broadcastStream = null;
    oldChannel?.sink.close(status.normalClosure);
    _reconnectTimer?.cancel();
    _connectionStatusController.add(false);
    print('WebSocket disconnected gracefully.');
  }

  // Disposes the service.
  void dispose() {
    _reconnectTimer?.cancel();
    _connectionStatusController.close();
    disconnect();
  }
}
