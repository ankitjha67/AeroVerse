import 'dart:async';

import 'package:flutter/material.dart';

import 'cabin_session.dart';
import 'relay_protocol.dart';
import 'theme.dart';

final GlobalKey<NavigatorState> aeroverseNavigatorKey =
    GlobalKey<NavigatorState>();

/// Shows an Accept or Decline dialog when someone asks to chat, and applies
/// Accept or Decline chosen from the Android notification.
class ChatRequestHost extends StatefulWidget {
  const ChatRequestHost(
      {super.key, required this.session, required this.child});

  final CabinSession session;
  final Widget child;

  @override
  State<ChatRequestHost> createState() => _ChatRequestHostState();
}

class _ChatRequestHostState extends State<ChatRequestHost> {
  Timer? _timer;
  bool _dialogOpen = false;
  String? _dialogKey;
  Route<dynamic>? _dialogRoute;
  final Set<String> _shown = <String>{};
  String _response = '';
  bool _reposted = false;

  CabinSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    session.relay.addListener(_changed);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  void _changed() {
    _showNext();
  }

  Future<void> _poll() async {
    if (!mounted) {
      return;
    }
    if (session.guidelinesAccepted &&
        !session.guidelinesDeclined &&
        !session.relay.enabled) {
      await session.relay.startRequestListener();
    }
    final action = await session.messageNotifications.takeRequestAction();
    if (!mounted) {
      return;
    }
    if (action != null &&
        session.guidelinesAccepted &&
        !session.guidelinesDeclined) {
      final roomHex = action['roomHex']!;
      final senderId = action['senderId']!;
      if (action['action'] == 'accept') {
        await session.acceptChatRequest(roomHex, senderId);
      } else if (action['action'] == 'decline') {
        await session.declineChatRequest(roomHex, senderId);
      } else {
        _shown.remove('$roomHex|$senderId');
      }
    }
    _closeHandledDialog();
    await _repostWaitingRequests();
    await _cancelStaleRequestNotifications();
    if (!mounted) {
      return;
    }
    final status = session.relay.chatRequestStatus;
    if (status != _response &&
        (status.contains('accepted your chat request') ||
            status.contains('declined your chat request'))) {
      _response = status;
      final context = aeroverseNavigatorKey.currentContext;
      if (context != null && context.mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(status)));
      }
    }
    await _showNext();
  }

  /// Removes chat request notifications whose request was handled, or whose conversation was deleted.
  Future<void> _cancelStaleRequestNotifications() async {
    final active = await session.messageNotifications.activeChatRequests();
    if (active.isEmpty || !mounted) {
      return;
    }
    final waitingIds = <int>{};
    if (session.guidelinesAccepted && !session.guidelinesDeclined) {
      for (final item in session.relay.waitingRequests()) {
        waitingIds.add(
          ('request|${item.room.roomHex}|${item.peer.senderId}'.hashCode) & 0x7fffffff,
        );
      }
    }
    for (final notification in active) {
      final id = notification['id'];
      if (id is int && !waitingIds.contains(id)) {
        final tag = notification['tag'];
        if (tag is String && tag.isNotEmpty) {
          await session.messageNotifications.cancelTagged(id, tag);
        } else {
          await session.messageNotifications.cancel(id);
        }
      }
    }
  }

  /// Posts notifications again for chat requests that are still waiting after the app starts.
  Future<void> _repostWaitingRequests() async {
    if (_reposted || !session.guidelinesAccepted || session.guidelinesDeclined) {
      return;
    }
    _reposted = true;
    if (!session.notifications.notificationsEnabled) {
      return;
    }
    for (final item in session.relay.waitingRequests()) {
      await session.messageNotifications.showChatRequest(
        id: ('request|${item.room.roomHex}|${item.peer.senderId}'.hashCode) & 0x7fffffff,
        title: '${item.peer.name} wants to chat',
        body: 'Conversation: ${item.room.name}. Key fingerprint: ${item.peer.fingerprint}. Accept or decline.',
        sound: session.notifications.sound,
        roomHex: item.room.roomHex,
        senderId: item.peer.senderId,
      );
    }
  }

  /// Closes the request dialog when that request was already accepted or declined
  /// from the notification, so the same request is not offered again.
  void _closeHandledDialog() {
    final key = _dialogKey;
    final route = _dialogRoute;
    if (!_dialogOpen || key == null || route == null || !route.isActive) {
      return;
    }
    final stillWaiting = session.relay.waitingRequests().any(
          (item) => '${item.room.roomHex}|${item.peer.senderId}' == key,
        );
    if (stillWaiting &&
        session.guidelinesAccepted &&
        !session.guidelinesDeclined) {
      return;
    }
    route.navigator?.removeRoute(route);
  }

  Future<void> _showNext() async {
    if (_dialogOpen ||
        !mounted ||
        !session.guidelinesAccepted ||
        session.guidelinesDeclined) {
      return;
    }
    final waiting = session.relay.waitingRequests();
    ({RelayRoom room, PendingPeer peer})? next;
    for (final item in waiting) {
      if (!_shown.contains('${item.room.roomHex}|${item.peer.senderId}')) {
        next = item;
        break;
      }
    }
    if (next == null) {
      return;
    }
    final navigator = aeroverseNavigatorKey.currentState;
    if (navigator == null) {
      return;
    }
    final request = next;
    final key = '${request.room.roomHex}|${request.peer.senderId}';
    _shown.add(key);
    _dialogOpen = true;
    _dialogKey = key;
    final choice = await showDialog<String>(
      context: navigator.context,
      barrierDismissible: false,
      builder: (context) {
        _dialogRoute = ModalRoute.of(context);
        return AlertDialog(
          title: Text('${request.peer.name} wants to chat'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Conversation: ${request.room.name}'),
                const SizedBox(height: 8),
                Text('Key fingerprint: ${request.peer.fingerprint}'),
                const SizedBox(height: 8),
                const Text(
                  'Compare this fingerprint with the one shown on that person\'s phone. '
                  'Accepting turns on chat settings for local Wi-Fi so you can chat. Declining keeps this person out of the conversation.',
                  style:
                      TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, 'decline'),
                child: const Text('Decline')),
            FilledButton(
                onPressed: () => Navigator.pop(context, 'accept'),
                child: const Text('Accept')),
          ],
        );
      },
    );
    _dialogOpen = false;
    _dialogKey = null;
    _dialogRoute = null;
    if (choice == 'accept') {
      await session.acceptChatRequest(
          request.room.roomHex, request.peer.senderId);
    } else if (choice == 'decline') {
      await session.declineChatRequest(
          request.room.roomHex, request.peer.senderId);
    }
    if (mounted) {
      await _showNext();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    session.relay.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
