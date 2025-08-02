// lib/message_model.dart
import 'package:intl/intl.dart';

class Message {
  final int id;
  final String username;
  final String content;
  final DateTime timestamp;
  final String? senderUid; // New, permanent user ID

  Message({
    required this.id,
    required this.username,
    required this.content,
    required this.timestamp,
    this.senderUid, // Added to constructor
  });

  factory Message.fromJson(Map<String, dynamic> json) {
    print('DEBUG: Message.fromJson received JSON: $json');

    final int parsedId = json['id'] as int;

    final dynamic usernameValue = json['username'];
    final String parsedUsername = (usernameValue is String) ? usernameValue : 'Unknown User';
    if (usernameValue == null) {
      print('WARNING: Message.fromJson - "username" is null for message ID $parsedId. Using "Unknown User".');
    } else if (usernameValue is! String) {
      print('WARNING: Message.fromJson - "username" is not a String for message ID $parsedId. Value: $usernameValue. Using "Unknown User".');
    }

    final dynamic contentValue = json['content'];
    final String parsedContent = (contentValue is String) ? contentValue : '--- Invalid Content ---';
    if (contentValue == null) {
      print('WARNING: Message.fromJson - "content" is null for message ID $parsedId. Using "--- Invalid Content ---".');
    } else if (contentValue is! String) {
      print('WARNING: Message.fromJson - "content" is not a String for message ID $parsedId. Value: $contentValue. Using "--- Invalid Content ---".');
    }

    final dynamic timestampValue = json['timestamp'];
    DateTime parsedTimestamp;
    if (timestampValue is String) {
      try {
        parsedTimestamp = DateTime.parse(timestampValue);
      } catch (e) {
        print("WARNING: Message.fromJson - Invalid timestamp format for message ID $parsedId: $timestampValue. Using current time. Error: $e");
        parsedTimestamp = DateTime.now();
      }
    } else {
      print("WARNING: Message.fromJson - 'timestamp' is null or not a String for message ID $parsedId. Value: $timestampValue. Using current time.");
      parsedTimestamp = DateTime.now();
    }

    // --- Start of New Code ---
    // Safely parse the new senderUid field
    final String? parsedSenderUid = json['senderUid'] as String?;
    if (parsedSenderUid == null) {
      print('WARNING: Message.fromJson - "senderUid" is missing for message ID $parsedId.');
    }
    // --- End of New Code ---

    return Message(
      id: parsedId,
      username: parsedUsername,
      content: parsedContent,
      timestamp: parsedTimestamp,
      senderUid: parsedSenderUid, // Pass the new field
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'content': content,
      'timestamp': timestamp.toIso8601String(),
      'senderUid': senderUid, // Include in toJson for completeness
    };
  }
}
