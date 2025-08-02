// lib/providers/chat_provider.dart
import 'package:flutter/foundation.dart';
import '../message_model.dart';

class ChatProvider with ChangeNotifier {
  List<Message> _messages = [];
  List<String> _onlineUsers = [];
  int? _currentConversationId; // To track the active chat

  List<Message> get messages => _messages;
  List<String> get onlineUsers => _onlineUsers;
  int? get currentConversationId => _currentConversationId;

  void setMessages(List<Message> messages) {
    _messages = messages;
    notifyListeners();
  }

  void addMessage(Message message) {
    _messages.add(message);
    notifyListeners();
  }

  void addOrUpdateMessage(Message newMessage) {
    final index = _messages.indexWhere((msg) => msg.id == newMessage.id);

    if (index != -1) {
      _messages[index] = newMessage;
      print('DEBUG: ChatProvider updated message with ID: ${newMessage.id}');
    } else {
      _messages.add(newMessage);
      print('DEBUG: ChatProvider added new message with ID: ${newMessage.id}');
    }
    notifyListeners();
  }

  /// Replaces the temporary message (identified by its negative temporaryId)
  /// with the final message received from the server.
  void replaceTemporaryMessage(int temporaryId, Message finalMessage) {
    final index = _messages.indexWhere((msg) => msg.id == temporaryId);
    if (index != -1) {
      _messages[index] = finalMessage;
      print('DEBUG: ChatProvider replaced temporary message ID $temporaryId with final message ID ${finalMessage.id}');
    } else {
      // Fallback: if the temporary message isn't found for some reason,
      // just add the new one to avoid losing the message.
      _messages.add(finalMessage);
      print('DEBUG: ChatProvider could not find temp message ID $temporaryId, added final message ID ${finalMessage.id} instead.');
    }
    notifyListeners();
  }

  void removeMessage(int id) {
    _messages.removeWhere((msg) => msg.id == id);
    notifyListeners();
  }

  void setOnlineUsers(List<String> users) {
    _onlineUsers = users;
    notifyListeners();
  }

  // A function to tell the provider which chat is open
  void setCurrentConversationId(int? id) {
    _currentConversationId = id;
  }
}
