class ChatMessage {
  ChatMessage({
    required this.id,
    required this.text,
    required this.direction,
    required this.time,
    required this.status,
    this.replyToId,
    this.replyPreview,
    this.starred = false,
    this.pinned = false,
    this.deleted = false,
    this.reaction,
    this.edited = false,
    this.attachmentName,
    this.forwardedFrom,
  });

  final String id;
  String text;
  final String direction;
  final DateTime time;
  String status;
  String? replyToId;
  String? replyPreview;
  bool starred;
  bool pinned;
  bool deleted;
  String? reaction;
  bool edited;
  String? attachmentName;
  String? forwardedFrom;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'text': text,
      'direction': direction,
      'time': time.toUtc().toIso8601String(),
      'status': status,
      'replyToId': replyToId,
      'replyPreview': replyPreview,
      'starred': starred,
      'pinned': pinned,
      'deleted': deleted,
      'reaction': reaction,
      'edited': edited,
      'attachmentName': attachmentName,
      'forwardedFrom': forwardedFrom,
    };
  }

  static ChatMessage fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final text = json['text'];
    final direction = json['direction'];
    final time = json['time'];
    final status = json['status'];
    if (id is! String || text is! String || direction is! String || time is! String || status is! String) {
      throw const FormatException('chat message rejected');
    }
    return ChatMessage(
      id: id,
      text: text,
      direction: direction,
      time: DateTime.parse(time).toUtc(),
      status: status,
      replyToId: json['replyToId'] is String ? json['replyToId'] as String : null,
      replyPreview: json['replyPreview'] is String ? json['replyPreview'] as String : null,
      starred: json['starred'] == true,
      pinned: json['pinned'] == true,
      deleted: json['deleted'] == true,
      reaction: json['reaction'] is String ? json['reaction'] as String : null,
      edited: json['edited'] == true,
      attachmentName: json['attachmentName'] is String ? json['attachmentName'] as String : null,
      forwardedFrom: json['forwardedFrom'] is String ? json['forwardedFrom'] as String : null,
    );
  }
}

class ChatThread {
  ChatThread({
    required this.id,
    required this.title,
    required this.kind,
    required this.updated,
    this.pinned = false,
    this.muted = false,
    this.archived = false,
    this.unread = 0,
    this.draft = '',
    this.autoDeleteDays = 0,
    List<String>? members,
    List<ChatMessage>? messages,
  })  : members = members ?? <String>[],
        messages = messages ?? <ChatMessage>[];

  final String id;
  String title;
  final String kind;
  DateTime updated;
  bool pinned;
  bool muted;
  bool archived;
  int unread;
  String draft;
  int autoDeleteDays;
  final List<String> members;
  final List<ChatMessage> messages;

  String get preview {
    if (draft.trim().isNotEmpty) {
      return 'Draft: ${draft.trim()}';
    }
    if (messages.isEmpty) {
      return 'No messages yet.';
    }
    final last = messages.last;
    if (last.deleted) {
      return 'This message was deleted';
    }
    return last.text;
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'title': title,
      'kind': kind,
      'updated': updated.toUtc().toIso8601String(),
      'pinned': pinned,
      'muted': muted,
      'archived': archived,
      'unread': unread,
      'draft': draft,
      'autoDeleteDays': autoDeleteDays,
      'members': members,
      'messages': messages.map((message) => message.toJson()).toList(),
    };
  }

  static ChatThread fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final title = json['title'];
    final kind = json['kind'];
    final updated = json['updated'];
    if (id is! String || title is! String || kind is! String || updated is! String) {
      throw const FormatException('chat rejected');
    }
    final members = <String>[];
    final rawMembers = json['members'];
    if (rawMembers is List) {
      for (final member in rawMembers) {
        if (member is! String) {
          throw const FormatException('chat rejected');
        }
        members.add(member);
      }
    }
    final messages = <ChatMessage>[];
    final rawMessages = json['messages'];
    if (rawMessages is List) {
      for (final item in rawMessages) {
        if (item is! Map) {
          throw const FormatException('chat rejected');
        }
        messages.add(ChatMessage.fromJson(item.map((key, value) => MapEntry(key.toString(), value))));
      }
    }
    final unread = json['unread'];
    final autoDeleteDays = json['autoDeleteDays'];
    return ChatThread(
      id: id,
      title: title,
      kind: kind,
      updated: DateTime.parse(updated).toUtc(),
      pinned: json['pinned'] == true,
      muted: json['muted'] == true,
      archived: json['archived'] == true,
      unread: unread is int && unread >= 0 ? unread : 0,
      draft: json['draft'] is String ? json['draft'] as String : '',
      autoDeleteDays: autoDeleteDays is int && autoDeleteDays >= 0 ? autoDeleteDays : 0,
      members: members,
      messages: messages,
    );
  }
}

class ChatBook {
  final List<ChatThread> chats = <ChatThread>[];
  String status = 'No chats yet.';
  String query = '';
  String filter = 'all';
  String? replyChatId;
  String? replyMessageId;
  String? openChatId;

  ChatThread? byId(String id) {
    for (final chat in chats) {
      if (chat.id == id) {
        return chat;
      }
    }
    return null;
  }

  ChatMessage? messageById(ChatThread chat, String id) {
    for (final message in chat.messages) {
      if (message.id == id) {
        return message;
      }
    }
    return null;
  }

  List<ChatThread> visible() {
    final needle = query.trim().toLowerCase();
    final shown = chats.where((chat) {
      if (filter == 'archived') {
        if (!chat.archived) {
          return false;
        }
      } else if (chat.archived) {
        return false;
      }
      if (filter == 'unread' && chat.unread == 0) {
        return false;
      }
      if (filter == 'groups' && chat.kind != 'group') {
        return false;
      }
      if (filter == 'starred') {
        if (!chat.messages.any((message) => message.starred && !message.deleted)) {
          return false;
        }
      }
      if (needle.isEmpty) {
        return true;
      }
      if (chat.title.toLowerCase().contains(needle)) {
        return true;
      }
      return chat.messages.any((message) => !message.deleted && message.text.toLowerCase().contains(needle));
    }).toList();
    shown.sort((a, b) {
      if (a.pinned != b.pinned) {
        return a.pinned ? -1 : 1;
      }
      return b.updated.compareTo(a.updated);
    });
    return shown;
  }

  void applyAutoDelete(DateTime now) {
    for (final chat in chats) {
      if (chat.autoDeleteDays <= 0) {
        continue;
      }
      final cutoff = now.toUtc().subtract(Duration(days: chat.autoDeleteDays));
      chat.messages.removeWhere((message) => message.time.isBefore(cutoff));
    }
  }

  List<Map<String, Object?>> toJson() => chats.map((chat) => chat.toJson()).toList();

  void load(Object? decoded) {
    chats.clear();
    if (decoded is! List) {
      throw const FormatException('chats rejected');
    }
    for (final item in decoded) {
      if (item is! Map) {
        throw const FormatException('chats rejected');
      }
      chats.add(ChatThread.fromJson(item.map((key, value) => MapEntry(key.toString(), value))));
    }
    status = chats.isEmpty ? 'No chats yet.' : 'Chats restored.';
  }
}
