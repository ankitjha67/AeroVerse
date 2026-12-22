import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'below_page.dart';
import 'checklist_page.dart';
import 'emergency_page.dart';
import 'file_picker.dart';
import 'offline_pack.dart';
import 'cabin_session.dart';
import 'chat_request_host.dart';
import 'chat_ui.dart';
import 'flight_page.dart';
import 'guidelines_gate.dart';
import 'settings_page.dart';
import 'store_location.dart';
import 'theme.dart';

CabinSession openCabinSession() {
  final dir = aeroverseStoreDirectory();
  final session = CabinSession(storeDir: dir);
  session.restore();
  return session;
}

void main() {
  runApp(AeroVerseApp(session: openCabinSession()));
}

class AeroVerseApp extends StatelessWidget {
  const AeroVerseApp({super.key, this.session});

  final CabinSession? session;

  @override
  Widget build(BuildContext context) {
    final active = session ?? openCabinSession();
    return MaterialApp(
      title: 'AeroVerse',
      debugShowCheckedModeBanner: false,
      navigatorKey: aeroverseNavigatorKey,
      theme: AeroTheme.light(),
      builder: (context, child) => GuidelinesGate(
        session: active,
        child: ChatRequestHost(
          session: active,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: ChatHomePage(
        session: active,
        cabinBuilder: (_) => CabinPage(session: active),
      ),
    );
  }
}

class CabinPage extends StatefulWidget {
  const CabinPage({super.key, required this.session});

  final CabinSession session;

  @override
  State<CabinPage> createState() => _CabinPageState();
}

class _CabinPageState extends State<CabinPage> with SingleTickerProviderStateMixin {
  late final AnimationController _enterController;
  late final Animation<double> _fadeIn;
  final TextEditingController _draft = TextEditingController();
  final TextEditingController _origin = TextEditingController();
  final TextEditingController _destination = TextEditingController();
  final TextEditingController _safety = TextEditingController();
  final TextEditingController _serverEpoch = TextEditingController(text: '0');
  final TextEditingController _latitude = TextEditingController();
  final TextEditingController _longitude = TextEditingController();
  final TextEditingController _accuracy = TextEditingController();

  DateTime? _journeyStart;
  Timer? _journeyTimer;
  Duration _journeyElapsed = Duration.zero;

  CabinSession get session => widget.session;

  @override
  void initState() {
    super.initState();
    _enterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _fadeIn = CurvedAnimation(parent: _enterController, curve: Curves.easeOut);
    _enterController.forward();
  }

  @override
  void dispose() {
    _journeyTimer?.cancel();
    _enterController.dispose();
    _draft.dispose();
    _origin.dispose();
    _destination.dispose();
    _safety.dispose();
    _serverEpoch.dispose();
    _latitude.dispose();
    _longitude.dispose();
    _accuracy.dispose();
    super.dispose();
  }

  void _refresh(VoidCallback action) {
    setState(action);
  }

  bool _pickingPack = false;

  Future<void> _choosePackFile() async {
    if (_pickingPack) {
      return;
    }
    _pickingPack = true;
    try {
      final picked = await pickDeviceFile(maxBytes: maxPackFileBytes);
      if (!mounted) {
        return;
      }
      if (picked == null) {
        _refresh(() => widget.session.packStatus = 'No pack file was chosen.');
        return;
      }
      _refresh(() => widget.session.loadPickedPack(picked.name, picked.bytes));
    } on PickedFileTooLarge {
      if (mounted) {
        _refresh(() => widget.session.packStatus = widget.session.lastValidPack == null
            ? 'Pack file rejected. No pack installed.'
            : 'Pack file rejected. Last valid pack remains.');
      }
    } on PlatformException catch (error) {
      if (mounted) {
        _refresh(() => widget.session.packStatus = error.message ?? 'The selected file could not be read.');
      }
    } on MissingPluginException {
      if (mounted) {
        _refresh(() => widget.session.packStatus = 'File picker is not available on this device.');
      }
    } finally {
      _pickingPack = false;
    }
  }

  Widget _statusCard(String text) {
    final isError = text.contains('denied') || text.contains('rejected') || text.contains('Crew stop');
    final isSuccess = text.contains('Authorized') || text.contains('ready') || text.contains('applied');
    final glowColor = isError ? AeroColors.warning : isSuccess ? AeroColors.success : AeroColors.sky500;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: Semantics(
        key: ValueKey(text),
        label: text,
        excludeSemantics: true,
        child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isError
              ? AeroColors.errorSoft
              : isSuccess
                  ? AeroColors.successSoft
                  : AeroColors.sky50,
          borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: glowColor.withValues(alpha: 0.3),
          width: 0.5,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.warning_amber_rounded : isSuccess ? Icons.check_circle_outline : Icons.info_outline,
            size: 18,
            color: glowColor,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: glowColor,
              ),
            ),
          ),
        ],
      ),
    ),
      ),
    );
  }

  void _toggleJourney() {
    if (_journeyStart == null) {
      setState(() {
        _journeyStart = DateTime.now();
        _journeyElapsed = Duration.zero;
      });
      _journeyTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _journeyElapsed = DateTime.now().difference(_journeyStart!));
      });
    } else {
      _journeyTimer?.cancel();
      setState(() => _journeyStart = null);
    }
  }

  String _formatDuration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Widget _journeyTimerCard() {
    final running = _journeyStart != null;
    return AeroCard(
      glowColor: running ? AeroColors.sky500 : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(running ? Icons.timer : Icons.timer_outlined, size: 28,
              color: running ? AeroColors.sky400 : AeroColors.textTertiary),
            const SizedBox(width: 14),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(running ? 'Journey in progress' : 'Journey timer',
                  style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
                const SizedBox(height: 2),
                Text(_formatDuration(_journeyElapsed),
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w300,
                    color: running ? AeroColors.textPrimary : AeroColors.textTertiary,
                    fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            )),
            FilledButton(onPressed: _toggleJourney, child: Text(running ? 'Stop' : 'Start')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cabin controls'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AeroColors.appBarGradient),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: AeroColors.surfaceGradient),
        child: FadeTransition(
        opacity: _fadeIn,
        child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
          Wrap(
            spacing: 4,
            runSpacing: 4,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.checklist, size: 18),
                  label: const Text('Packing checklist'),
                  onPressed: () => Navigator.of(context).push(
                    AeroPageRoute<void>(builder: (_) => const ChecklistPage()),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.emergency_outlined, size: 18),
                  label: const Text('Emergency info'),
                  onPressed: () => Navigator.of(context).push(
                    AeroPageRoute<void>(builder: (_) => const EmergencyPage()),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.flight, size: 18),
                  label: const Text('Flight tracker'),
                  onPressed: () => Navigator.of(context).push(
                    AeroPageRoute<void>(builder: (_) => FlightTrackerPage(session: session)),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('Settings'),
                  onPressed: () async {
                    await Navigator.of(context).push(
                      AeroPageRoute<void>(builder: (_) => SettingsPage(session: session)),
                    );
                    if (mounted) {
                      setState(() {});
                    }
                  },
                ),
                TextButton.icon(
                  icon: const Icon(Icons.chat_outlined, size: 18),
                  label: const Text('Cabin chat'),
                  onPressed: () => Navigator.of(context).push(
                    AeroPageRoute<void>(
                      builder: (_) => ChatHomePage(
                        session: session,
                        cabinBuilder: (ctx) => CabinPage(session: session),
                      ),
                    ),
                  ),
                ),
              ],
          ),
          const SizedBox(height: 8),
          if (session.status.isNotEmpty) ...[
            _statusCard(session.status),
            const SizedBox(height: 8),
          ],
          _journeyTimerCard(),
          const SizedBox(height: 8),
          // Draft and send
          const SectionHeader('Send', icon: Icons.send_outlined),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _draft,
                decoration: const InputDecoration(labelText: 'Draft'),
                minLines: 2,
                maxLines: 4,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              FilledButton(
                onPressed: () => _refresh(() => session.saveDraft(_draft.text)),
                child: const Text('Save draft'),
              ),
              FilledButton(
                onPressed: () => _refresh(() => session.requestSend(session.selectedTransport)),
                child: const Text('Request send'),
              ),
              OutlinedButton(
                onPressed: () => _refresh(session.crewStop),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AeroColors.error,
                  side: BorderSide(color: AeroColors.error.withValues(alpha: 0.5)),
                ),
                child: const Text('Crew stop'),
              ),
            ],
          ),
          // Retained drafts
          if (session.drafts.isNotEmpty) ...[
            const SectionHeader('Retained drafts', icon: Icons.drafts_outlined),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final draft in session.drafts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(draft.text, key: Key('draft-${draft.id}')),
                      ),
                  ],
                ),
              ),
            ),
          ],

          // SkyQueue
          const SectionHeader('SkyQueue', icon: Icons.queue_outlined),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: session.queue.isEmpty
                  ? const Text('Queue is empty.', style: TextStyle(color: AeroColors.textTertiary, fontSize: 13))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final id in session.queue)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text('Queue ${session.queueState[id] ?? 'queued'} $id'),
                          ),
                      ],
                    ),
            ),
          ),

          // Flight estimate
          const SectionHeader('Flight estimate', icon: Icons.flight_takeoff),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Estimates are labeled. They are not observed GNSS fixes.',
                    style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _origin,
                    decoration: const InputDecoration(labelText: 'Origin airport'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _destination,
                    decoration: const InputDecoration(labelText: 'Destination airport'),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => _refresh(() => session.showEstimate(_origin.text, _destination.text)),
                        child: const Text('Show estimate'),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          await Navigator.of(context).push(
                            AeroPageRoute<void>(builder: (_) => BelowPage(session: session)),
                          );
                          if (mounted) {
                            setState(() {});
                          }
                        },
                        child: const Text('What\'s below'),
                      ),
                    ],
                  ),
                  if (session.flightStatus.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(session.flightStatus, style: const TextStyle(fontSize: 13)),
                  ],
                ],
              ),
            ),
          ),

          // Position export
          const SectionHeader('Position export', icon: Icons.gps_fixed),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('I consent to export this position'),
                    value: session.exportConsent,
                    onChanged: (value) => _refresh(() => session.exportConsent = value),
                  ),
                  OutlinedButton(
                    onPressed: () => _refresh(() => session.exportPosition(_origin.text, _destination.text)),
                    child: const Text('Export position'),
                  ),
                  if (session.exportStatus.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(session.exportStatus, style: const TextStyle(fontSize: 13)),
                  ],
                ],
              ),
            ),
          ),

          // Observed position
          const SectionHeader('Observed position', icon: Icons.my_location),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter a fix you already have. This app does not invent an observed position.',
                    style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _latitude,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: const InputDecoration(labelText: 'Latitude'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _longitude,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: const InputDecoration(labelText: 'Longitude'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _accuracy,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Accuracy in meters'),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      OutlinedButton(
                        onPressed: () => _refresh(
                          () => session.recordObservedPosition(_latitude.text, _longitude.text, _accuracy.text),
                        ),
                        child: const Text('Record observed position'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(() => session.showCurrentPosition(_origin.text, _destination.text)),
                        child: const Text('Show current position'),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          await session.useDeviceLocation();
                          if (mounted) {
                            setState(() {});
                          }
                        },
                        child: const Text('Use device location'),
                      ),
                    ],
                  ),
                  if (session.observedStatus.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(session.observedStatus, style: const TextStyle(fontSize: 13)),
                  ],
                ],
              ),
            ),
          ),

          // Offline pack
          const SectionHeader('Offline pack', icon: Icons.cloud_download_outlined),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      OutlinedButton(
                        onPressed: () => _refresh(session.installSignedPack),
                        child: const Text('Install signed pack'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(session.rejectBadSignature),
                        child: const Text('Try bad signature'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(session.rejectCorruptAsset),
                        child: const Text('Try corrupt asset'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(session.loadIncomingPack),
                        child: const Text('Load pack file'),
                      ),
                      OutlinedButton(
                        onPressed: _choosePackFile,
                        child: const Text('Choose pack file'),
                      ),
                    ],
                  ),
                  if (session.packStatus.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _statusCard(session.packStatus),
                  ],
                ],
              ),
            ),
          ),

          // Nearby room
          const SectionHeader('Nearby room', icon: Icons.sensor_door_outlined),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'A nearby room uses one local ordering authority. Creating it does not start a scan.',
                    style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      OutlinedButton(
                        onPressed: () => _refresh(session.createNearbyRoom),
                        child: const Text('Create nearby room'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(() => session.confirmParticipant(_safety.text)),
                        child: const Text('Confirm participant'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(session.applyLocalCommit),
                        child: const Text('Apply local commit'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(session.markCoordinatorLost),
                        child: const Text('Mark coordinator lost'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(session.removeParticipant),
                        child: const Text('Remove participant'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(session.closeNearbyRoom),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AeroColors.error,
                          side: BorderSide(color: AeroColors.error.withValues(alpha: 0.5)),
                        ),
                        child: const Text('Close nearby room'),
                      ),
                    ],
                  ),
                  if (session.nearby != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Safety number: ${session.nearby!.pendingSafetyNumber}',
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextField(
                    controller: _safety,
                    decoration: const InputDecoration(labelText: 'Confirmed safety number'),
                  ),
                  if (session.roomStatus.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _statusCard(session.roomStatus),
                  ],
                ],
              ),
            ),
          ),

          // Persistent room
          const SectionHeader('Persistent room', icon: Icons.meeting_room_outlined),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      OutlinedButton(
                        onPressed: () => _refresh(session.createPersistentRoom),
                        child: const Text('Create persistent room'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(session.queuePersistentDraft),
                        child: const Text('Queue persistent draft'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(session.advancePersistentEpoch),
                        child: const Text('Advance persistent epoch'),
                      ),
                      OutlinedButton(
                        onPressed: () => _refresh(() => session.sendPersistent(_serverEpoch.text, session.selectedTransport)),
                        child: const Text('Send persistent draft'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _serverEpoch,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Current room epoch'),
                  ),
                  if (session.persistentStatus.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _statusCard(session.persistentStatus),
                  ],
                ],
              ),
            ),
          ),

          // Discovery
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton(
                    onPressed: () => _refresh(session.prepareDiscoveryToken),
                    child: const Text('Prepare discovery token'),
                  ),
                  if (session.discoveryStatus.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(session.discoveryStatus, style: const TextStyle(fontSize: 13)),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 32),
          ],
        ),
      ),
      ),
      ),
    );
  }
}
