import 'dart:convert';

import 'sha256.dart';

const List<String> safetyGuidelines = <String>[
  'Use AeroVerse chat only when the airline and cabin crew allow it. Crew instructions always come first.',
  'In an emergency, speak to the cabin crew. AeroVerse is not an emergency or safety channel.',
  'Chat only with people who joined the same conversation with its name and code. AeroVerse does not offer messaging with strangers.',
  'Share a private conversation code only with the person you want to talk to, and approve that person only after comparing key fingerprints.',
  'Do not send threats, harassment, hate, sexual content, or messages that encourage violence or other unlawful activity.',
  'Do not impersonate crew, airline staff, or another passenger.',
  'Do not flood a conversation with repeated messages.',
  'Do not share another person\'s private information without their permission.',
  'If a message worries you, report it, block the sender, and tell the cabin crew.',
  'Reports stay on this device until you choose to export them and give them to the cabin crew or the authorities.',
];

const List<String> reportReasons = <String>[
  'Harassment or bullying',
  'Threat or violence',
  'Sexual content',
  'Hate speech',
  'Spam or flooding',
  'Impersonation',
  'Suspected unlawful activity',
  'Other',
];

class SafetyReport {
  SafetyReport({
    required this.id,
    required this.createdAt,
    required this.reason,
    required this.details,
    required this.chatId,
    required this.chatTitle,
    required this.chatKind,
    required this.roomId,
    required this.messageId,
    required this.relayMessageId,
    required this.senderId,
    required this.senderName,
    required this.messageTime,
    required this.messageText,
    required this.context,
    required this.blockedSender,
    this.senderPublicKey = '',
    this.signature = '',
    this.signedBytes = '',
    this.signedText = '',
    this.signatureVerified = false,
  });

  final String senderPublicKey;
  final String signature;
  final String signedBytes;
  final String signedText;
  final bool signatureVerified;

  final String id;
  final DateTime createdAt;
  final String reason;
  final String details;
  final String chatId;
  final String chatTitle;
  final String chatKind;
  final String roomId;
  final String messageId;
  final String relayMessageId;
  final String senderId;
  final String senderName;
  final DateTime messageTime;
  final String messageText;
  final List<String> context;
  final bool blockedSender;

  /// Evidence content covered by the digest. The digest lets a recipient check that the exported text was not changed.
  String evidenceBody() {
    final buffer = StringBuffer()
      ..writeln('Report id: $id')
      ..writeln('Reported at (UTC): ${createdAt.toUtc().toIso8601String()}')
      ..writeln('Reason: $reason')
      ..writeln('Details: ${details.isEmpty ? 'None' : details}')
      ..writeln('Conversation: $chatTitle')
      ..writeln('Conversation type: ${chatKind == 'direct' ? 'Individual conversation' : 'Group chat'}')
      ..writeln('Conversation id: $chatId')
      ..writeln('Relay room id: ${roomId.isEmpty ? 'Not a relay conversation' : roomId}')
      ..writeln('Message id on this device: $messageId')
      ..writeln('Relay message id: ${relayMessageId.isEmpty ? 'None' : relayMessageId}')
      ..writeln('Sender device id: ${senderId.isEmpty ? 'Not recorded' : senderId}')
      ..writeln('Sender name shown: ${senderName.isEmpty ? 'Not recorded' : senderName}')
      ..writeln('Sender signing public key (Ed25519): ${senderPublicKey.isEmpty ? 'Not recorded' : senderPublicKey}')
      ..writeln('Sender signature (Ed25519): ${signature.isEmpty ? 'Not recorded' : signature}')
      ..writeln('Signed content (hex): ${signedBytes.isEmpty ? 'Not recorded' : signedBytes}')
      ..writeln('Text as signed: ${signedText.isEmpty ? 'Not recorded' : signedText}')
      ..writeln(
        'Signature check on the reporting device: ${signature.isEmpty ? 'No signature recorded' : signatureVerified ? 'Verified when the message was received or created' : 'Not verified'}',
      )
      ..writeln('Message time (UTC): ${messageTime.toUtc().toIso8601String()}')
      ..writeln('Sender blocked after report: ${blockedSender ? 'Yes' : 'No'}')
      ..writeln('Message:')
      ..writeln(messageText);
    if (context.isNotEmpty) {
      buffer.writeln('Messages around the reported message:');
      for (final line in context) {
        buffer.writeln(line);
      }
    }
    return buffer.toString();
  }

  String get digest => sha256Hex(utf8.encode(evidenceBody()));

  String exportText() {
    return 'AeroVerse safety report\n'
        '${evidenceBody()}'
        'SHA-256 checksum of the evidence above: $digest\n'
        'The checksum shows whether the text changed only when it is compared with a copy kept separately. Anyone who edits the text can also recompute the checksum.\n'
        'The sender device id is derived from the sender signing key. It links messages signed by the same key. '
        'It does not by itself prove who used that device, and a person can create a new key.\n'
        'The signature can be checked against the signing public key and the signed content.\n'
        'This report was created on the reporting device. Give it to the cabin crew or to the authorities if you choose.\n';
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'reason': reason,
        'details': details,
        'chatId': chatId,
        'chatTitle': chatTitle,
        'chatKind': chatKind,
        'roomId': roomId,
        'messageId': messageId,
        'relayMessageId': relayMessageId,
        'senderId': senderId,
        'senderName': senderName,
        'messageTime': messageTime.toUtc().toIso8601String(),
        'messageText': messageText,
        'context': context,
        'blockedSender': blockedSender,
        'senderPublicKey': senderPublicKey,
        'signature': signature,
        'signedBytes': signedBytes,
        'signedText': signedText,
        'signatureVerified': signatureVerified,
      };

  static SafetyReport? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    String text(String key) => value[key] is String ? value[key] as String : '';
    final created = DateTime.tryParse(text('createdAt'));
    final messageTime = DateTime.tryParse(text('messageTime'));
    if (text('id').isEmpty || created == null || messageTime == null) {
      return null;
    }
    final context = value['context'];
    return SafetyReport(
      id: text('id'),
      createdAt: created.toUtc(),
      reason: text('reason'),
      details: text('details'),
      chatId: text('chatId'),
      chatTitle: text('chatTitle'),
      chatKind: text('chatKind'),
      roomId: text('roomId'),
      messageId: text('messageId'),
      relayMessageId: text('relayMessageId'),
      senderId: text('senderId'),
      senderName: text('senderName'),
      messageTime: messageTime.toUtc(),
      messageText: text('messageText'),
      context: context is List ? context.whereType<String>().toList() : <String>[],
      blockedSender: value['blockedSender'] == true,
      senderPublicKey: text('senderPublicKey'),
      signature: text('signature'),
      signedBytes: text('signedBytes'),
      signedText: text('signedText'),
      signatureVerified: value['signatureVerified'] == true,
    );
  }
}

class MessageSender {
  MessageSender({
    required this.senderId,
    required this.senderName,
    required this.roomId,
    this.publicKey = '',
    this.signature = '',
    this.signedBytes = '',
    this.signedText = '',
    this.relayMessageId = '',
    this.signatureVerified = false,
  });

  final String senderId;
  final String senderName;
  final String roomId;

  /// Hex Ed25519 public key that signed the relay message.
  final String publicKey;

  /// Hex Ed25519 signature.
  final String signature;

  /// Hex of the exact bytes covered by the signature.
  final String signedBytes;

  /// Text exactly as it was signed, before any local display prefix.
  final String signedText;
  final String relayMessageId;

  /// True when this device verified the signature when the message arrived or was created.
  final bool signatureVerified;

  Map<String, Object?> toJson() => <String, Object?>{
        'senderId': senderId,
        'senderName': senderName,
        'roomId': roomId,
        'publicKey': publicKey,
        'signature': signature,
        'signedBytes': signedBytes,
        'signedText': signedText,
        'relayMessageId': relayMessageId,
        'signatureVerified': signatureVerified,
      };

  static MessageSender? fromJson(Object? value) {
    if (value is! Map || value['senderId'] is! String) {
      return null;
    }
    String text(String key) => value[key] is String ? value[key] as String : '';
    return MessageSender(
      senderId: value['senderId'] as String,
      senderName: text('senderName'),
      roomId: text('roomId'),
      publicKey: text('publicKey'),
      signature: text('signature'),
      signedBytes: text('signedBytes'),
      signedText: text('signedText'),
      relayMessageId: text('relayMessageId'),
      signatureVerified: value['signatureVerified'] == true,
    );
  }
}
