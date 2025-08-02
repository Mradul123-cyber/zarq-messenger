// lib/p2p_call_setup_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'p2p_chat_screen.dart';
import 'providers/chat_provider.dart';

// This enum will help manage the state of the P2P connection process
enum P2pState {
  // Initial state where user selects a friend
  readyToCall,
  // State when an offer has been sent to a friend
  calling,
  // State when a call is coming in from a friend
  incomingCall,
  // State when the call is successfully connected
  connected,
  // State when an error has occurred
  failed,
}

class P2pCallSetupScreen extends StatefulWidget {
  final WebSocketChannel channel;

  const P2pCallSetupScreen({super.key, required this.channel});

  @override
  State<P2pCallSetupScreen> createState() => _P2pCallSetupScreenState();
}

class _P2pCallSetupScreenState extends State<P2pCallSetupScreen> {
  // WebRTC objects
  RTCPeerConnection? _peerConnection;
  RTCDataChannel? _dataChannel;
  // State management for the screen
  P2pState _p2pState = P2pState.readyToCall;
  String _statusMessage = "Select a friend to start a P2P chat.";
  String? _targetUsername; // The username of the friend we are calling or receiving from
  String? _currentUser; // The username of the current user

  @override
  void initState() {
    super.initState();
    _initUser();
    // Listen for signaling messages from our WebSocket channel
    _listenForP2pSignals();
  }

  @override
  void dispose() {
    // Close the connection when the screen is disposed
    _peerConnection?.close();
    _dataChannel?.close();
    super.dispose();
  }

  void _initUser() {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null && user.displayName != null) {
      _currentUser = user.displayName;
    }
  }

  void _listenForP2pSignals() {
    widget.channel.stream.listen((message) async {
      final dynamic data = json.decode(message);
      final String? type = data['type'] as String?;
      final String? payloadString = data['payload'] as String?;
      final String? sender = data['sender'] as String?;

      if (sender == _currentUser) {
        // Ignore messages sent by ourselves.
        return;
      }
      if (type == 'p2p_signal' && payloadString != null) {
        final payload = json.decode(payloadString);
        switch (payload['type']) {
          case 'offer':
            // We received a call offer from another user
            if (_p2pState == P2pState.readyToCall) {
              _targetUsername = sender;
              _p2pState = P2pState.incomingCall;
              setState(() {
                _statusMessage = "Incoming call from $sender";
              });
              await _createAnswer(payload['sdp']);
            }
            break;
          case 'answer':
            // We received an answer to our offer
            await _peerConnection?.setRemoteDescription(RTCSessionDescription(payload['sdp'], payload['type']));
            setState(() {
              _statusMessage = "Peer answered. Connection establishing...";
            });
            break;
          case 'candidate':
            // We received an ICE candidate
            final candidate = RTCIceCandidate(payload['candidate'], payload['sdpMid'], payload['sdpMLineIndex']);
            await _peerConnection?.addCandidate(candidate);
            break;
        }
      }
    });
  }

  // Creates the PeerConnection object and sets up listeners
  Future<void> _createPeerConnection() async {
    // STUN and TURN server configuration. STUN is for finding public IP, TURN for relaying.
    // This is a public STUN server. In production, you might need a private TURN server.
    final Map<String, dynamic> configuration = {
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
      ],
    };

    _peerConnection = await createPeerConnection(configuration);

    // Create a data channel to send messages
    // FIX: Wrap the map with the RTCDataChannelInit class
    _dataChannel = await _peerConnection?.createDataChannel(
      "p2p_chat",
      RTCDataChannelInit()
        ..ordered = true
        ..maxRetransmits = -1
    );
    
    // Set up listeners for the PeerConnection
    _peerConnection?.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate == null) return;
      _sendP2pSignal({
        'type': 'candidate',
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
        'candidate': candidate.candidate,
      });
    };
    _peerConnection?.onIceGatheringState = (RTCIceGatheringState state) {
      print('ICE Gathering State: $state');
    };
    _peerConnection?.onConnectionState = (RTCPeerConnectionState state) {
      print('PeerConnection State: $state');
      // FIX: Corrected constant name to RTCDataChannelOpen
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        if (mounted && _dataChannel?.state == RTCDataChannelState.RTCDataChannelOpen) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (context) => P2pChatScreen(
                dataChannel: _dataChannel!,
                peerConnection: _peerConnection!,
              ),
            ),
          );
        }
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        setState(() {
          _p2pState = P2pState.failed;
          _statusMessage = "Connection failed. Please try again.";
        });
      }
    };
    
    // For the offerer, we must manually create and set up the data channel.
    // For the answerer, the data channel is received via onDataChannel.
    _peerConnection?.onDataChannel = (RTCDataChannel channel) {
      _dataChannel = channel;
      _dataChannel?.onMessage = (RTCDataChannelMessage message) {
        print("DEBUG: Received message on data channel: ${message.text}");
      };
      _dataChannel?.onDataChannelState = (RTCDataChannelState state) {
        print("DEBUG: Received Data Channel State Changed: $state");
        // FIX: Corrected constant name to RTCDataChannelOpen
        if (state == RTCDataChannelState.RTCDataChannelOpen) {
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (context) => P2pChatScreen(
                  dataChannel: _dataChannel!,
                  peerConnection: _peerConnection!,
                ),
              ),
            );
          }
        }
      };
    };
  }

  // Sends an SDP offer to the selected friend via WebSocket
  Future<void> _createOffer() async {
    if (_targetUsername == null) return;
    await _createPeerConnection();

    final offer = await _peerConnection?.createOffer({});
    await _peerConnection?.setLocalDescription(offer!);
    
    _sendP2pSignal({'type': 'offer', 'sdp': offer!.sdp});

    setState(() {
      _p2pState = P2pState.calling;
      _statusMessage = "Calling $_targetUsername...";
    });
  }

  // Creates an answer to an incoming SDP offer
  Future<void> _createAnswer(String offerSdp) async {
    await _createPeerConnection();

    await _peerConnection?.setRemoteDescription(RTCSessionDescription(offerSdp, 'offer'));
    final answer = await _peerConnection?.createAnswer({});
    await _peerConnection?.setLocalDescription(answer!);

    _sendP2pSignal({'type': 'answer', 'sdp': answer!.sdp});

    setState(() {
      _p2pState = P2pState.connected;
      _statusMessage = "Connected to $_targetUsername!";
    });
  }

  // A helper function to send P2p signaling messages via our central WebSocket
  void _sendP2pSignal(Map<String, dynamic> payload) {
    if (_targetUsername == null) {
      print("ERROR: No target user selected for P2p signaling.");
      return;
    }
    final signalMessage = {
      "type": "p2p_signal",
      "target": _targetUsername,
      "sender": _currentUser,
      "payload": json.encode(payload),
    };
    widget.channel.sink.add(json.encode(signalMessage));
  }

  Widget _buildFriendList() {
    final onlineUsers = Provider.of<ChatProvider>(context).onlineUsers;
    final otherUsers = onlineUsers.where((u) => u != _currentUser).toList();

    return Column(
      children: [
        if (otherUsers.isEmpty)
          const Expanded(
            child: Center(
              child: Text("No other users are currently online.", style: TextStyle(color: Colors.grey)),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              itemCount: otherUsers.length,
              itemBuilder: (context, index) {
                final friend = otherUsers[index];
                return Card(
                  child: ListTile(
                    title: Text(friend),
                    trailing: IconButton(
                      icon: const Icon(Icons.call, color: Colors.green),
                      onPressed: () {
                        // Start the P2P connection process
                        setState(() {
                          _targetUsername = friend;
                          _p2pState = P2pState.calling;
                        });
                        _createOffer();
                      },
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildCallingScreen() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 20),
          // Fix: Replaced headline6 with titleLarge
          Text(_statusMessage, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: () {
              // Hang up the call
              _peerConnection?.close();
              setState(() {
                _p2pState = P2pState.readyToCall;
                _statusMessage = "Call cancelled. Select a friend to start a P2p chat.";
              });
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Cancel Call'),
          ),
        ],
      ),
    );
  }
  
  Widget _buildIncomingCallScreen() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Fix: Replaced headline6 with titleLarge
          Text("Incoming call from $_targetUsername", style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ElevatedButton(
                onPressed: () async {
                  // Accept call by creating an answer
                  setState(() {
                    _statusMessage = "Accepting call...";
                  });
                  // _createAnswer is already called in _listenForP2pSignals
                },
                style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
                child: const Icon(Icons.call),
              ),
              const SizedBox(width: 20),
              ElevatedButton(
                onPressed: () {
                  // Decline call
                  _peerConnection?.close();
                  setState(() {
                    _p2pState = P2pState.readyToCall;
                    _statusMessage = "Call declined.";
                  });
                },
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                child: const Icon(Icons.call_end),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('P2P Chat Setup'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Status: $_statusMessage", style: Theme.of(context).textTheme.titleMedium),
            const Divider(),
            Expanded(
              child: Builder(
                builder: (BuildContext context) {
                  switch (_p2pState) {
                    case P2pState.readyToCall:
                      return _buildFriendList();
                    case P2pState.calling:
                      return _buildCallingScreen();
                    case P2pState.incomingCall:
                      return _buildIncomingCallScreen();
                    case P2pState.connected:
                      // Fix: Added navigation here to avoid a blank screen
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                           Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (context) => P2pChatScreen(
                                dataChannel: _dataChannel!,
                                peerConnection: _peerConnection!,
                              ),
                            ),
                          );
                        }
                      });
                      return const Center(child: Text("Connected! Navigating to chat..."));
                    case P2pState.failed:
                      return Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(_statusMessage, style: const TextStyle(color: Colors.red)),
                            ElevatedButton(
                              onPressed: () {
                                setState(() {
                                  _p2pState = P2pState.readyToCall;
                                  _statusMessage = "Select a friend to start a P2p chat.";
                                });
                              },
                              child: const Text('Try Again'),
                            ),
                          ],
                        ),
                      );
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
