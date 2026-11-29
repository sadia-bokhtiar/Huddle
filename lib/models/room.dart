class RoomData {
  final int id;
  final String name;
  final String type;
  final String description;
  final String role; // 'host' or 'member'
  final int memberCount;
  final String creatorName;

  const RoomData({
    required this.id,
    required this.name,
    required this.type,
    required this.description,
    required this.role,
    required this.memberCount,
    required this.creatorName,
  });

  bool get isHost => role == 'host';

  factory RoomData.fromJson(Map<String, dynamic> json) {
    return RoomData(
      id: (json['roomId'] as num).toInt(),
      name: json['roomName'] as String,
      type: json['roomType'] as String,
      description: (json['description'] as String?) ?? '',
      role: (json['role'] as String?) ?? 'member',
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 1,
      creatorName: (json['creatorName'] as String?) ?? '',
    );
  }
}

class RoomMessage {
  final int id;
  final String text;
  final DateTime createdAt;
  final int senderId;
  final String senderName;
  final String senderHuddleId;

  const RoomMessage({
    required this.id,
    required this.text,
    required this.createdAt,
    required this.senderId,
    required this.senderName,
    required this.senderHuddleId,
  });

  factory RoomMessage.fromJson(Map<String, dynamic> json) {
    final sender = json['sender'] as Map<String, dynamic>;

    return RoomMessage(
      id: (json['messageId'] as num).toInt(),
      text: json['message'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
      senderId: (sender['userId'] as num).toInt(),
      senderName: sender['displayName'] as String,
      senderHuddleId: sender['huddleId'] as String,
    );
  }
}

/// One page of messages (oldest first) plus the cursor for older ones.
class MessagePage {
  final List<RoomMessage> messages;
  final bool hasMore;
  final int? nextCursor;

  const MessagePage({
    required this.messages,
    required this.hasMore,
    required this.nextCursor,
  });
}

class RoomMember {
  final int userId;
  final String displayName;
  final String huddleId;
  final String role;

  const RoomMember({
    required this.userId,
    required this.displayName,
    required this.huddleId,
    required this.role,
  });

  bool get isHost => role == 'host';

  factory RoomMember.fromJson(Map<String, dynamic> json) {
    return RoomMember(
      userId: (json['userId'] as num).toInt(),
      displayName: json['displayName'] as String,
      huddleId: json['huddleId'] as String,
      role: (json['role'] as String?) ?? 'member',
    );
  }
}