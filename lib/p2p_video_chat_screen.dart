import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class P2pVideoChatScreen extends StatefulWidget {
  final RTCVideoRenderer localRenderer;
  final RTCVideoRenderer remoteRenderer;
  final RTCDataChannel? dataChannel;

  const P2pVideoChatScreen({
    super.key,
    required this.localRenderer,
    required this.remoteRenderer,
    this.dataChannel, required RTCPeerConnection peerConnection,
  });

  @override
  State<P2pVideoChatScreen> createState() => _P2pVideoChatScreenState();
}

class _P2pVideoChatScreenState extends State<P2pVideoChatScreen> {
  final _controller = TextEditingController();
  final List<String> _messages = [];

  @override
  void initState() {
    super.initState();
    widget.dataChannel?.onMessage = (RTCDataChannelMessage message) {
      if (mounted) {
        setState(() {
          _messages.add(message.text);
        });
      }
    };
  }

  void _sendMessage() {
    if (_controller.text.isNotEmpty) {
      widget.dataChannel?.send(RTCDataChannelMessage(_controller.text));
      setState(() {
        _messages.add("You: ${_controller.text}");
      });
      _controller.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('P2P Video Chat')),
      body: Stack(
        children: [
          // Remote User's Video (Full Screen)
          Positioned.fill(
            child: RTCVideoView(widget.remoteRenderer, mirror: true),
          ),
          // Local User's Video (Small, in the corner)
          Positioned(
            top: 20,
            right: 20,
            child: SizedBox(
              width: 120,
              height: 160,
              child: RTCVideoView(widget.localRenderer, mirror: true),
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              color: Colors.black54,
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      decoration: const InputDecoration(labelText: 'Send message...'),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send, color: Colors.white),
                    onPressed: _sendMessage,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
