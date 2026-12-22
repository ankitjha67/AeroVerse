import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cabin_session.dart';
import 'file_picker.dart';
import 'safety.dart';
import 'theme.dart';

class SafetyPage extends StatefulWidget {
  const SafetyPage({super.key, required this.session});

  final CabinSession session;

  @override
  State<SafetyPage> createState() => _SafetyPageState();
}

class _SafetyPageState extends State<SafetyPage> {
  CabinSession get session => widget.session;
  bool _exporting = false;

  void _refresh(VoidCallback action) => setState(action);

  Future<void> _exportAll() async {
    if (_exporting) {
      return;
    }
    setState(() => _exporting = true);
    final now = DateTime.now().toUtc();
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    try {
      final name = await saveDeviceTextFile(
        name: 'aeroverse-data-$stamp.txt',
        text: session.exportAllData(),
      );
      session.safetyStatus = name == null
          ? 'Data was not saved.'
          : 'Data saved as $name. This file stays in the chosen location if AeroVerse is uninstalled. It contains your conversations, so share it only with people who should see them.';
    } on PlatformException {
      session.safetyStatus = 'The data could not be saved to the chosen location.';
    } on MissingPluginException {
      session.safetyStatus = 'Saving to a file is not available on this device.';
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  Future<void> _showReport(SafetyReport report) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(report.reason),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(child: SelectableText(report.exportText())),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: report.exportText()));
              if (context.mounted) {
                Navigator.pop(context);
              }
              _refresh(() => session.safetyStatus = 'Report copied.');
            },
            child: const Text('Copy report'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              try {
                final name = await saveDeviceTextFile(
                  name: 'safety-report-${report.id}.txt',
                  text: report.exportText(),
                );
                _refresh(() {
                  session.safetyStatus = name == null
                      ? 'Report was not saved.'
                      : 'Report saved as $name. Give it to the cabin crew or the authorities if you choose.';
                });
              } on PlatformException {
                _refresh(() {
                  session.safetyStatus = 'The report could not be saved to the chosen location. You can copy the report text instead.';
                });
              }
            },
            child: const Text('Save report to file'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              final confirmed = await showDialog<bool>(
                context: this.context,
                builder: (context) => AlertDialog(
                  title: const Text('Delete this report?'),
                  content: const Text('The saved evidence for this report is removed from this device.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                    TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete report')),
                  ],
                ),
              );
              if (confirmed == true && mounted) {
                _refresh(() => session.deleteSafetyReport(report.id));
              }
            },
            child: const Text('Delete report', style: TextStyle(color: AeroColors.error)),
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Safety and reports')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          const SectionHeader('Safety guidelines'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < safetyGuidelines.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 24,
                            child: Text('${i + 1}.', style: const TextStyle(color: AeroColors.textTertiary)),
                          ),
                          Expanded(
                            child: Text(
                              safetyGuidelines[i],
                              style: const TextStyle(fontSize: 14, color: AeroColors.textPrimary, height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 4),
                  const Text(
                    'Messages are encrypted between devices in a joined conversation. AeroVerse does not read conversations in the background and does not send reports anywhere by itself. '
                    'Each relay message is signed by the sending device. A sender device id links messages signed by the same key, but it does not prove the identity of the person using it, and a person can create a new key. '
                    'Requests from authorities are handled under the laws that apply to them.',
                    style: TextStyle(fontSize: 12, color: AeroColors.textTertiary, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (!session.guidelinesAccepted) ...[
            FilledButton(
              onPressed: () => _refresh(session.acceptGuidelines),
              child: const Text('I accept the safety guidelines'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => _refresh(session.declineGuidelines),
              child: const Text('Decline the safety guidelines'),
            ),
          ] else
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('You accepted the safety guidelines.', style: TextStyle(color: AeroColors.success)),
                TextButton(
                  onPressed: () => _refresh(session.withdrawGuidelines),
                  child: const Text('Withdraw acceptance'),
                ),
                TextButton(
                  onPressed: () => _refresh(session.declineGuidelines),
                  child: const Text('Decline the safety guidelines'),
                ),
              ],
            ),
          if (session.safetyStatus.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(session.safetyStatus, style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
            ),
          const SectionHeader('Keep a copy outside the app'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Uninstalling AeroVerse removes the chats, safety reports, and other data stored inside the app. '
                    'Android does not keep a backup of this data, and the app cannot export it after it has been uninstalled.\n'
                    'Before uninstalling, save a copy to a location outside the app, such as Downloads. '
                    'A file saved there stays on the phone after uninstalling, unless you delete it. '
                    'Updating AeroVerse without uninstalling it keeps the data stored inside the app.',
                    style: TextStyle(fontSize: 13, color: AeroColors.textSecondary, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _exporting ? null : _exportAll,
                    icon: const Icon(Icons.save_alt),
                    label: Text(_exporting ? 'Saving data' : 'Export all chats and reports'),
                  ),
                ],
              ),
            ),
          ),
          const SectionHeader('Reports'),
          if (session.safetyReports.isEmpty)
            const Text(
              'No reports. Press and hold a message in a conversation and choose Report message.',
              style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
            ),
          for (final report in session.safetyReports.reversed)
            Card(
              child: ListTile(
                title: Text(report.reason),
                subtitle: Text(
                  '${report.chatTitle}\n${report.messageText}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right, color: AeroColors.textTertiary),
                onTap: () => _showReport(report),
              ),
            ),
          const SectionHeader('Blocked senders'),
          if (session.blockedSenders.isEmpty)
            const Text('No blocked senders.', style: TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
          for (final entry in session.blockedSenders.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(entry.value),
              subtitle: Text('Device ${entry.key.substring(0, entry.key.length < 8 ? entry.key.length : 8)}'),
              trailing: TextButton(
                onPressed: () => _refresh(() => session.unblockSender(entry.key)),
                child: const Text('Unblock'),
              ),
            ),
          const SectionHeader('Muted senders'),
          if (session.mutedSenders.isEmpty)
            const Text('No muted senders.', style: TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
          for (final entry in session.mutedSenders.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(entry.value),
              subtitle: Text('Device ${entry.key.substring(0, entry.key.length < 8 ? entry.key.length : 8)}'),
              trailing: TextButton(
                onPressed: () => _refresh(() => session.setSenderMuted(entry.key, entry.value, false)),
                child: const Text('Unmute'),
              ),
            ),
          const SectionHeader('Blocked conversations'),
          if (session.blockedChats.isEmpty)
            const Text('No blocked conversations.', style: TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
          for (final chatId in session.blockedChats)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(session.chats.byId(chatId)?.title ?? 'Deleted conversation'),
              trailing: TextButton(
                onPressed: () => _refresh(() => session.setChatBlocked(chatId, false)),
                child: const Text('Unblock'),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> showReportDialog(
  BuildContext context,
  CabinSession session,
  String chatId,
  ChatMessageForReport message,
) async {
  var reason = reportReasons.first;
  var block = message.canBlock;
  final details = TextEditingController();
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Report message'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message.text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AeroColors.textSecondary),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: reason,
                decoration: const InputDecoration(labelText: 'Reason'),
                items: [
                  for (final item in reportReasons) DropdownMenuItem(value: item, child: Text(item)),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => reason = value);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: details,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Details (optional)'),
              ),
              if (message.canBlock)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Block this sender'),
                  value: block,
                  onChanged: (value) => setDialogState(() => block = value ?? false),
                ),
              const Text(
                'The report saves a copy of this message, nearby messages, and the sender device id on this device. It is not sent anywhere unless you export or copy it.',
                style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save report')),
        ],
      ),
    ),
  );
  if (saved == true) {
    session.reportMessage(
      chatId,
      message.id,
      reason: reason,
      details: details.text,
      blockSenderToo: block && message.canBlock,
    );
  }
  details.dispose();
}

class ChatMessageForReport {
  const ChatMessageForReport({required this.id, required this.text, required this.canBlock});

  final String id;
  final String text;
  final bool canBlock;
}
