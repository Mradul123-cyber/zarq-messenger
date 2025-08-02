// lib/chat_screen.dart
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'dart:async'; // Add this import

import 'message_model.dart';
import 'encryption_service.dart';
import 'chat_background.dart';
import 'providers/chat_provider.dart';
import 'home_screen.dart';
import 'services/websocket_service.dart';

class ChatScreen extends StatefulWidget {
  final WebSocketChannel channel;
  final int conversationId;
  final String chatTitle;
  final String? creatorUid;

  const ChatScreen({
    super.key,
    required this.channel,
    required this.conversationId,
    required this.chatTitle,
    this.creatorUid,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _currentUser = "";
  String? _currentUserUid;

  bool _isSelectionMode = false;
  final Set<int> _selectedMessageIds = {};

  ConversationInfo? _currentConversationInfo;
  late Future<void> _initializationFuture;
  late StreamSubscription _channelSubscription;

  @override
  void initState() {
    super.initState();
    Provider.of<ChatProvider>(context, listen: false).setCurrentConversationId(widget.conversationId);
    _initializationFuture = _initializeChat();
    
    final websocketService = Provider.of<WebSocketService>(context, listen: false);
    _channelSubscription = websocketService.stream!.listen((message) {
      if (mounted) {
        _handleWebSocketMessage(message);
      }
    });
  }

  Future<void> _initializeChat() async {
    await _getCurrentUser();
    await _fetchConversationDetails();
    await _loadInitialMessages();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  void _handleWebSocketMessage(dynamic message) {
    try {
      final decoded = json.decode(message);
      final chatProvider = Provider.of<ChatProvider>(context, listen: false);
      final conversationId = decoded['conversationId'] as int?;
      final clientId = decoded['clientId'] as int?;

      if (decoded is Map<String, dynamic> && decoded['type'] == 'new_message' && conversationId == widget.conversationId) {
        final messageData = decoded['message'] as Map<String, dynamic>;
        final serverMessage = Message.fromJson(messageData);

        if (clientId != null && clientId < 0) {
          // This is the real message replacing a temporary one
          chatProvider.replaceTemporaryMessage(clientId, serverMessage);
        } else {
          // This is a new message from another user
          chatProvider.addOrUpdateMessage(serverMessage);
        }
        _scrollToBottom();
      } else if (decoded is Map<String, dynamic> && decoded['type'] == 'delete') {
        final messageId = decoded['id'] as int;
        chatProvider.removeMessage(messageId);
      }
    } catch (e) {
      print('Failed to parse WebSocket message in ChatScreen: $e');
    }
  }

  @override
  void dispose() {
    _channelSubscription.cancel();
    Provider.of<ChatProvider>(context, listen: false).setCurrentConversationId(null);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _getCurrentUser() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null && user.displayName != null) {
      _currentUser = user.displayName!;
      _currentUserUid = user.uid;
    } else {
      _currentUser = user?.email ?? "Anonymous User";
      _currentUserUid = user?.uid;
    }
  }

  Future<void> _loadInitialMessages() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final token = await user.getIdToken();

    try {
      final url = Uri.parse('http://127.0.0.1:8080/messages/${widget.conversationId}');
      final response = await http.get(
        url,
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200 && mounted) {
        final List<dynamic> loadedJson = json.decode(response.body);
        final messages = loadedJson.map((json) => Message.fromJson(json)).toList();
        Provider.of<ChatProvider>(context, listen: false).setMessages(messages);
      }
    } catch (e) {
      print("Failed to load messages: $e");
    }
  }

  Future<void> _fetchConversationDetails() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final token = await user.getIdToken();

    try {
      final url = Uri.parse('http://127.0.0.1:8080/conversations');
      final response = await http.get(
        url,
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200 && mounted) {
        final List<dynamic> convosFromServer = json.decode(response.body);
        if (convosFromServer.isNotEmpty) {
          final convoData = convosFromServer.firstWhere(
            (c) => c['conversationId'] == widget.conversationId,
            orElse: () => null,
          );
          if (convoData != null) {
            setState(() {
              _currentConversationInfo = ConversationInfo.fromJson(convoData);
            });
            print('DEBUG_CHAT: Fetched creator UID from /conversations: ${_currentConversationInfo?.creatorUid}');
          }
        }
      }
    } catch (e) {
      print("Failed to fetch conversation details: $e");
    }
  }

  void _sendMessage() {
    if (_controller.text.isNotEmpty) {
      final String originalContent = _controller.text;
      final String encryptedContent = EncryptionService.encrypt(originalContent);
      final int tempMessageId = -1 * DateTime.now().millisecondsSinceEpoch;

      final tempMessage = Message(
        id: tempMessageId,
        username: _currentUser,
        content: originalContent,
        timestamp: DateTime.now(),
        senderUid: _currentUserUid,
      );
      
      Provider.of<ChatProvider>(context, listen: false).addOrUpdateMessage(tempMessage);

      final messagePayload = {
        "conversationId": widget.conversationId,
        "content": encryptedContent,
        "clientId": tempMessageId,
      };
      
      widget.channel.sink.add(json.encode(messagePayload));
      _controller.clear();
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _deleteMessages(Set<int> idsToDelete) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final token = await user.getIdToken();

    // Use a Set to track messages we've successfully deleted from the server
    final Set<int> successfullyDeleted = {};

    for (int id in idsToDelete) {
      try {
        final url = Uri.parse('http://127.0.0.1:8080/messages/$id');
        final response = await http.delete(
          url,
          headers: { 'Authorization': 'Bearer $token' },
        );
        if (mounted) {
          if (response.statusCode == 200) {
            // Remove the message from the UI immediately
            Provider.of<ChatProvider>(context, listen: false).removeMessage(id);
            // Broadcast the deletion to other clients
            final deletePayload = {'type': 'delete', 'id': id};
            widget.channel.sink.add(json.encode(deletePayload));
            successfullyDeleted.add(id);
            print("Message $id deleted successfully on backend.");
          } else {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Delete Failed for message $id: ${response.body}'), backgroundColor: Colors.red));
          }
        }
      } catch (e) {
        print('An error occurred while deleting message $id: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error deleting message $id: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
    // Update the UI state to remove the selected messages
    if (mounted) {
      setState(() {
        _selectedMessageIds.removeWhere((id) => successfullyDeleted.contains(id));
        if (_selectedMessageIds.isEmpty) {
          _isSelectionMode = false;
        }
      });
    }
  }

  void _toggleSelection(int messageId) {
    setState(() {
      if (_selectedMessageIds.contains(messageId)) {
        _selectedMessageIds.remove(messageId);
        if (_selectedMessageIds.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedMessageIds.add(messageId);
        _isSelectionMode = true;
      }
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedMessageIds.clear();
      _isSelectionMode = false;
    });
  }

  Future<void> _showGroupActionDialog(int conversationId, bool isGroup, String chatTitle, String? creatorUid, {required String action}) async {
    final bool isCreator = _currentUserUid == creatorUid;
    final bool canDelete = isGroup && isCreator;
    final bool canLeave = isGroup;

    String title = '';
    String content = '';
    
    if (action == 'delete' && canDelete) {
      title = 'Delete Group?';
      content = 'Are you sure you want to permanently delete "$chatTitle"? This action cannot be undone.';
    } else if (action == 'leave' && canLeave) {
      title = 'Leave Group?';
      content = 'Are you sure you want to leave "$chatTitle"? You will no longer receive messages from this group.';
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot perform this action.'), backgroundColor: Colors.red),
      );
      return;
    }

    return showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(title),
          content: Text(content),
          actions: <Widget>[
            TextButton(
              child: const Text('Cancel'),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
            TextButton(
              child: Text(title.contains('Delete') ? 'Delete' : 'Leave', style: TextStyle(color: title.contains('Delete') ? Colors.red : Colors.orange)),
              onPressed: () async {
                Navigator.of(context).pop();
                if (action == 'delete') {
                  await _deleteGroup(conversationId);
                } else if (action == 'leave') {
                  await _leaveGroup(conversationId);
                }
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _deleteGroup(int conversationId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final token = await user.getIdToken();

    try {
      final url = Uri.parse('http://127.0.0.1:8080/groups/delete/$conversationId');
      final response = await http.delete(
        url,
        headers: {'Authorization': 'Bearer $token'},
      );
      if (mounted) {
        if (response.statusCode == 200) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Group deleted successfully!')),
          );
          Navigator.of(context).pop();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to delete group: ${response.body}'), backgroundColor: Colors.red),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error deleting group: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _leaveGroup(int conversationId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final token = await user.getIdToken();

    try {
      final url = Uri.parse('http://127.0.0.1:8080/groups/leave/$conversationId');
      final response = await http.post(
        url,
        headers: {'Authorization': 'Bearer $token'},
      );
      if (mounted) {
        if (response.statusCode == 200) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Successfully left group!')),
          );
          Navigator.of(context).pop();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to leave group: ${response.body}'), backgroundColor: Colors.red),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error leaving group: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

    Future<void> _showDeleteConfirmationDialog(Set<int> messageIds) async {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Delete Messages?'),
          content: Text(
            'Are you sure you want to permanently delete these ${_selectedMessageIds.length} messages?',
          ),
          actions: <Widget>[
            TextButton(
              child: const Text('Cancel'),
              onPressed: () => Navigator.of(context).pop(),
            ),
            TextButton(
              child: const Text('Delete', style: TextStyle(color: Colors.red)),
              onPressed: () {
                _deleteMessages(Set.from(messageIds));
                setState(() {
                  _isSelectionMode = false;
                  _selectedMessageIds.clear();
                });
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatProvider = Provider.of<ChatProvider>(context);
    final messages = chatProvider.messages.toList()
                      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final bool isGroupChat = _currentConversationInfo?.isGroup ?? false;
    final bool isCurrentUserAdmin = isGroupChat && (_currentUserUid != null && _currentUserUid == _currentConversationInfo?.creatorUid);

    return ChatBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            decoration: BoxDecoration(
              gradient: _isSelectionMode
                  ? const LinearGradient(
                      colors: [Colors.green, Colors.teal],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : const LinearGradient(
                      colors: [Color(0xFF1E3A8A), Color(0xFF111827)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
            ),
            child: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              leading: _isSelectionMode
                  ? IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: _clearSelection,
                    )
                  : null,
              title: Text(_isSelectionMode ? '${_selectedMessageIds.length} selected' : widget.chatTitle),
              actions: [
                if (_isSelectionMode)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                    child: GestureDetector(
                      onTap: () => _showDeleteConfirmationDialog(_selectedMessageIds),
                      child: Tooltip(
                        message: 'Delete Selected Messages',
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              colors: [Color(0xFFE57373), Color(0xFFD32F2F)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.3),
                                spreadRadius: 1,
                                blurRadius: 3,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Icon(Icons.delete_outline, color: Colors.white, size: 24),
                        ),
                      ),
                    ),
                  )
                else if (isGroupChat)
                  PopupMenuButton<String>(
                    onSelected: (String result) {
                      if (_currentConversationInfo == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Group details not loaded yet.')),
                        );
                        return;
                      }
                      if (result == 'delete_group') {
                        _showGroupActionDialog(
                          widget.conversationId,
                          isGroupChat,
                          widget.chatTitle,
                          _currentConversationInfo!.creatorUid,
                          action: 'delete',
                        );
                      } else if (result == 'leave_group') {
                        _showGroupActionDialog(
                          widget.conversationId,
                          isGroupChat,
                          widget.chatTitle,
                          _currentConversationInfo!.creatorUid,
                          action: 'leave',
                        );
                      }
                    },
                    itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                      if (isCurrentUserAdmin)
                        const PopupMenuItem<String>(
                          value: 'delete_group',
                          child: Text('Delete Group (Admin)'),
                        ),
                      const PopupMenuItem<String>(
                        value: 'leave_group',
                        child: Text('Leave Group'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        body: FutureBuilder<void>(
          future: _initializationFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            }
            return Padding(
              padding: const EdgeInsets.all(8.0),
              child: Column(
                children: [
                  Expanded(
                    child: ListView.builder(
                      controller: _scrollController,
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final message = messages[index];
                        final decryptedContent = message.id < 0
                            ? message.content
                            : EncryptionService.decrypt(message.content);
                        final isMe = message.senderUid == _currentUserUid;
                        final isSelected = _selectedMessageIds.contains(message.id);
                        final messageBubble = Align(
                          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                              padding: const EdgeInsets.all(12.0),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                color: isSelected ? Colors.lightBlue[700] : null,
                                gradient: isSelected ? null : (isMe ? const LinearGradient(colors: [Colors.deepPurple, Colors.purpleAccent]) : LinearGradient(colors: [Colors.grey[800]!, Colors.grey[900]!])),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isMe ? "You" : message.username!,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.white70),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(decryptedContent, style: const TextStyle(fontSize: 16)),
                                  const SizedBox(height: 4),
                                  Text(
                                    DateFormat('hh:mm a').format(message.timestamp),
                                    style: const TextStyle(fontSize: 10, color: Colors.white54),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );

                        return GestureDetector(
                          onLongPress: () {
                            if (message.senderUid == _currentUserUid) {
                              _toggleSelection(message.id);
                            }
                          },
                          onTap: () {
                            if (_isSelectionMode && message.senderUid == _currentUserUid) {
                              _toggleSelection(message.id);
                            }
                          },
                          child: messageBubble,
                        );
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
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                              labelText: 'Send an encrypted message',
                              labelStyle: TextStyle(color: Colors.white70),
                              filled: true,
                              fillColor: Color(0xFF1F2937),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.all(Radius.circular(25.0)),
                                borderSide: BorderSide.none,
                              ),
                            ),
                            onSubmitted: (_) => _sendMessage(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FloatingActionButton(
                          onPressed: _sendMessage,
                          backgroundColor: Colors.deepPurple,
                          child: const Icon(Icons.send, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
