import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class P2pChatScreen extends StatefulWidget {
  final RTCDataChannel dataChannel;
  final RTCPeerConnection peerConnection;
  const P2pChatScreen({super.key, required this.dataChannel, required this.peerConnection});

  @override
  State<P2pChatScreen> createState() => _P2pChatScreenState();
}

class _P2pChatScreenState extends State<P2pChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final List<String> _messages = [];
  RTCPeerConnectionState _connectionState = RTCPeerConnectionState.RTCPeerConnectionStateNew;
  RTCDataChannelState _dataChannelState = RTCDataChannelState.RTCDataChannelConnecting;

  @override
  void initState() {
    super.initState();
    
    widget.dataChannel.onMessage = (RTCDataChannelMessage message) {
      print("DEBUG: Message received: ${message.text}");
      if (mounted) {
        setState(() {
          _messages.add(message.text);
        });
      }
    };

    // Listen for changes in the data channel's state
    widget.dataChannel.onDataChannelState = (RTCDataChannelState state) {
      print("DEBUG: Data Channel State Changed: $state");
      if (mounted) {
        setState(() {
          _dataChannelState = state;
        });
      }
    };



    widget.peerConnection.onConnectionState = (RTCPeerConnectionState state) {
      if (mounted) {
        setState(() {
          _connectionState = state;
        });
      }
    };    _connectionState = widget.peerConnection.connectionState!;
    _dataChannelState = widget.dataChannel.state!;
  }

  void _sendMessage() {
    if (_controller.text.isNotEmpty) {
      print("DEBUG: Sending message: ${_controller.text}");
      widget.dataChannel.send(RTCDataChannelMessage(_controller.text));
      setState(() {
        _messages.add("You: ${_controller.text}");
      });
      _controller.clear();
    }
  }

  String _getConnectionStatusText() {
    if (_dataChannelState == RTCDataChannelState.RTCDataChannelOpen) {
      return "Connected (P2P)";
    }
    return "Connecting...";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_getConnectionStatusText()),
      ),
      body: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  return Card(child: ListTile(title: Text(_messages[index])));
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(labelText: 'Send a P2P message'),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: _sendMessage,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
