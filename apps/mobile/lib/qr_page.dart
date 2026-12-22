import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'cabin_session.dart';
import 'chat_ui.dart';
import 'file_picker.dart';
import 'qr_invite.dart';
import 'relay_protocol.dart';
import 'safety_page.dart';
import 'theme.dart';

class QrCodeView extends StatelessWidget {
  const QrCodeView({super.key, required this.data, required this.label, this.size = 220});

  final String data;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: QrImageView(
          data: data,
          size: size,
          backgroundColor: Colors.white,
          errorCorrectionLevel: QrErrorCorrectLevel.M,
          semanticsLabel: label,
          errorStateBuilder: (context, error) => SizedBox(
            width: size,
            height: size,
            child: const Center(
              child: Text(
                'This QR code could not be drawn.',
                style: TextStyle(color: Colors.black),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
  }
}

Future<void> showQrDialog(
  BuildContext context, {
  required String title,
  required String data,
  required String label,
  required String description,
  List<Widget> details = const <Widget>[],
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      child: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              Center(child: QrCodeView(data: data, label: label, size: 240)),
              const SizedBox(height: 12),
              ...details,
              Text(description, style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary, height: 1.4)),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> showRoomQr(BuildContext context, CabinSession session, RelayRoom room) {
  final direct = session.relay.isDirectRoom(room.roomHex);
  if (room.code.isEmpty) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('QR code for ${room.name}'),
        content: const Text(
          'This room was joined before codes were kept for QR codes. Enter its name and code again under Join a conversation to save the code. The room and its chat stay as they are.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }
  return showQrDialog(
    context,
    title: 'QR code for ${room.name}',
    data: roomQrPayload(room, direct: direct),
    label: 'QR code for ${direct ? 'individual conversation' : 'room'} ${room.name}',
    details: [
      Text(direct ? 'Individual conversation' : 'Group chat', style: const TextStyle(color: AeroColors.textSecondary)),
      const SizedBox(height: 4),
      SelectableText('Room code: ${room.code}', style: const TextStyle(color: AeroColors.textPrimary)),
      const SizedBox(height: 8),
    ],
    description: direct
        ? 'This QR code contains the conversation name and code. Show it only to the person you want to talk to. After they scan it, a notification lets you accept or decline them after comparing key fingerprints.'
        : 'This QR code contains the room name and code. Anyone who scans it can join this conversation and read its messages, so show it only to the participants who should join.',
  );
}

/// Asks before joining the conversation in [invite], then joins it.
Future<RelayRoom?> confirmAndJoinQr(BuildContext context, CabinSession session, QrInvite invite) async {
  if (!session.guidelinesAccepted) {
    session.relay.status = 'Accept the safety guidelines before joining a conversation.';
    session.safetyStatus = session.relay.status;
    await Navigator.of(context).push(AeroPageRoute<void>(builder: (_) => SafetyPage(session: session)));
    if (!session.guidelinesAccepted || !context.mounted) {
      return null;
    }
  }
  final ownKey = invite.personal && invite.publicKey == session.relay.signingPublicKeyHex;
  final title = invite.personal
      ? 'Start an individual conversation with ${invite.personName}?'
      : invite.kind == 'direct'
          ? 'Join individual conversation ${invite.roomName}?'
          : 'Join ${invite.roomName}?';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Conversation: ${invite.roomName}'),
            Text(invite.personal || invite.kind == 'direct' ? 'Type: Individual conversation' : 'Type: Group chat'),
            if (invite.personal) ...[
              const SizedBox(height: 8),
              Text('Key fingerprint: ${invite.fingerprint}'),
              const SizedBox(height: 4),
              const Text(
                'Compare this fingerprint with the one shown on that person\'s card before you approve them in the conversation.',
                style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
              ),
            ],
            if (ownKey) ...[
              const SizedBox(height: 8),
              const Text('This is your own personal QR code.'),
            ],
            const SizedBox(height: 8),
            const Text(
              'Accept only if you trust where this QR code came from. Accepting turns on chat settings for local Wi-Fi and sends a chat request. The other person gets a notification and can accept or decline. '
              'Both phones need to be on the same local Wi-Fi network, and crew permission is required. AeroVerse does not turn Wi-Fi on.',
              style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Decline')),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Accept'),
        ),
      ],
    ),
  );
  if (confirmed != true) {
    session.relay.status = 'The scanned QR code was declined. No conversation was joined.';
    return null;
  }
  return session.joinFromQr(invite);
}

class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key, required this.session});

  final CabinSession session;

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _handling = false;
  bool _readingImage = false;
  String _status = 'Point the camera at an AeroVerse room QR code or personal QR code.';
  RelayRoom? _joined;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleText(String? text) async {
    if (_handling || !mounted) {
      return;
    }
    if (text == null || text.trim().isEmpty) {
      setState(() => _status = 'The QR code could not be read. Try again.');
      return;
    }
    final invite = parseQrInvite(text);
    if (invite == null) {
      setState(() => _status = 'This QR code is not an AeroVerse room code or personal code. Nothing was joined.');
      return;
    }
    _handling = true;
    try {
      await _controller.stop();
    } catch (_) {
      // The camera may already be stopped.
    }
    if (!mounted) {
      return;
    }
    final room = await confirmAndJoinQr(context, widget.session, invite);
    if (!mounted) {
      return;
    }
    setState(() {
      _joined = room;
      _status = room == null ? widget.session.relay.status : widget.session.relay.status;
    });
    if (room == null) {
      _handling = false;
      try {
        await _controller.start();
      } catch (_) {
        if (mounted) {
          setState(() => _status = '$_status The camera could not restart. Use Scan QR code from image.');
        }
      }
    }
  }

  Future<void> _scanImage() async {
    if (_readingImage || _handling) {
      return;
    }
    setState(() => _readingImage = true);
    File? file;
    try {
      final picked = await pickDeviceFile(maxBytes: 15 * 1024 * 1024, imagesOnly: true);
      if (picked == null) {
        if (mounted) {
          setState(() => _status = 'No image was chosen.');
        }
        return;
      }
      file = File('${Directory.systemTemp.path}${Platform.pathSeparator}aeroverse-qr-scan-${DateTime.now().microsecondsSinceEpoch}.img');
      await file.writeAsBytes(picked.bytes, flush: true);
      final capture = await _controller.analyzeImage(file.path, formats: const <BarcodeFormat>[BarcodeFormat.qrCode]);
      final value = capture == null || capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
      if (value == null) {
        if (mounted) {
          setState(() => _status = 'No QR code was found in that image.');
        }
        return;
      }
      await _handleText(value);
    } on PickedFileTooLarge {
      if (mounted) {
        setState(() => _status = 'Choose an image smaller than 15 MB.');
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _status = error.message ?? 'The image could not be read.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'The image could not be checked for a QR code.');
      }
    } finally {
      try {
        if (file != null && await file.exists()) {
          await file.delete();
        }
      } catch (_) {
        // A temporary file that cannot be removed is overwritten by the system temp cleanup.
      }
      if (mounted) {
        setState(() => _readingImage = false);
      }
    }
  }

  void _openJoined() {
    final room = _joined;
    if (room == null) {
      return;
    }
    final chat = widget.session.chats.byId(room.chatId);
    if (chat == null) {
      setState(() => _status = 'The chat for ${room.name} was not found.');
      return;
    }
    Navigator.of(context).push(
      AeroPageRoute<void>(builder: (_) => ChatThreadPage(session: widget.session, chatId: chat.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final joined = _joined;
    return Scaffold(
      appBar: AppBar(title: const Text('Scan QR code')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (joined == null)
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 360,
                child: MobileScanner(
                  controller: _controller,
                  onDetect: (capture) {
                    if (capture.barcodes.isEmpty) {
                      return;
                    }
                    _handleText(capture.barcodes.first.rawValue);
                  },
                  errorBuilder: (context, error) => Container(
                    color: AeroColors.surfaceCard,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      error.errorCode == MobileScannerErrorCode.permissionDenied
                          ? 'Camera permission was not given. Allow camera access to scan with the camera, or use Scan QR code from image.'
                          : 'The camera is not available. Use Scan QR code from image.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AeroColors.textSecondary),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Text(_status, style: const TextStyle(fontSize: 14, color: AeroColors.textSecondary, height: 1.4)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (joined == null)
                OutlinedButton.icon(
                  onPressed: _readingImage ? null : _scanImage,
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: Text(_readingImage ? 'Reading image' : 'Scan QR code from image'),
                ),
              if (joined != null)
                FilledButton(
                  onPressed: _openJoined,
                  child: Text('Open ${joined.name}'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Scanning reads AeroVerse QR codes only. The camera is used while this page is open, and scanned images are not kept.',
            style: TextStyle(fontSize: 12, color: AeroColors.textTertiary, height: 1.4),
          ),
        ],
      ),
    );
  }
}
