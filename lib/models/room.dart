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

class RoomMediaItem {
  final int id;
  final int roomId;
  final String title;
  final String mediaType;
  final String sourceType;
  final int uploaderId;
  final String fileUrl;
  final String originalName;
  final int fileSize;
  final String uploaderName;
  final String uploaderHuddleId;
  final DateTime createdAt;

  const RoomMediaItem({
    required this.id,
    required this.roomId,
    required this.title,
    required this.mediaType,
    required this.sourceType,
    required this.uploaderId,
    required this.fileUrl,
    required this.originalName,
    required this.fileSize,
    required this.uploaderName,
    required this.uploaderHuddleId,
    required this.createdAt,
  });

  bool get isVideo => mediaType == 'video';
  bool get isImage => mediaType == 'image';
  bool get isFile => mediaType == 'file';

  factory RoomMediaItem.fromJson(Map<String, dynamic> json) {
    final uploader = json['uploader'] as Map<String, dynamic>? ?? const {};
    return RoomMediaItem(
      id: (json['mediaId'] as num).toInt(),
      roomId: (json['roomId'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? 'Room media',
      mediaType: json['mediaType'] as String? ?? 'video',
      sourceType: json['sourceType'] as String? ?? 'upload',
      uploaderId: (uploader['userId'] as num?)?.toInt() ?? 0,
      fileUrl: json['fileUrl'] as String? ?? '',
      originalName: json['originalName'] as String? ?? '',
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      uploaderName: uploader['displayName'] as String? ?? '',
      uploaderHuddleId: uploader['huddleId'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}

class WatchSessionData {
  final int id;
  final int roomId;
  final int mediaId;
  final int startedBy;
  final int currentPositionMs;
  final String playbackStatus;

  const WatchSessionData({
    required this.id,
    required this.roomId,
    required this.mediaId,
    required this.startedBy,
    required this.currentPositionMs,
    required this.playbackStatus,
  });

  factory WatchSessionData.fromJson(Map<String, dynamic> json) {
    return WatchSessionData(
      id: (json['sessionId'] as num).toInt(),
      roomId: (json['roomId'] as num).toInt(),
      mediaId: (json['mediaId'] as num).toInt(),
      startedBy: (json['startedBy'] as num).toInt(),
      currentPositionMs: (json['currentPositionMs'] as num?)?.toInt() ?? 0,
      playbackStatus: json['playbackStatus'] as String? ?? 'paused',
    );
  }
}
