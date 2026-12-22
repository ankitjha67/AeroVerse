import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cabin_session.dart';
import 'safety.dart';
import 'theme.dart';

/// Shows the safety guidelines instead of the app until the user accepts them.
/// Withdrawing acceptance returns to this screen. Declining keeps every feature
/// unavailable until AeroVerse is closed and opened again.
class GuidelinesGate extends StatefulWidget {
  const GuidelinesGate({super.key, required this.session, required this.child});

  final CabinSession session;
  final Widget child;

  @override
  State<GuidelinesGate> createState() => _GuidelinesGateState();
}

class _GuidelinesGateState extends State<GuidelinesGate> {
  Timer? _timer;
  late bool _accepted;
  late bool _declined;

  @override
  void initState() {
    super.initState();
    _accepted = widget.session.guidelinesAccepted;
    _declined = widget.session.guidelinesDeclined;
    widget.session.relay.addListener(_check);
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) => _check());
  }

  void _check() {
    final accepted = widget.session.guidelinesAccepted;
    final declined = widget.session.guidelinesDeclined;
    if ((accepted != _accepted || declined != _declined) && mounted) {
      setState(() {
        _accepted = accepted;
        _declined = declined;
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.session.relay.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_declined) {
      return const GuidelinesDeclinedPage();
    }
    if (_accepted) {
      return widget.child;
    }
    return GuidelinesRequiredPage(session: widget.session, onAccepted: _check);
  }
}

class GuidelinesRequiredPage extends StatelessWidget {
  const GuidelinesRequiredPage({super.key, required this.session, required this.onAccepted});

  final CabinSession session;
  final VoidCallback onAccepted;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Safety guidelines')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          const Text(
            'Accept the safety guidelines to use AeroVerse. Until you accept them, the other features of the app stay unavailable.',
            style: TextStyle(fontSize: 15, color: AeroColors.textPrimary, height: 1.4),
          ),
          const SizedBox(height: 12),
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
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'In an emergency, speak to the cabin crew. AeroVerse is not an emergency or safety channel.',
            style: TextStyle(fontSize: 13, color: AeroColors.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              session.acceptGuidelines();
              onAccepted();
            },
            child: const Text('I accept the safety guidelines'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () {
              session.declineGuidelines();
              onAccepted();
            },
            child: const Text('Decline the safety guidelines'),
          ),
          const SizedBox(height: 8),
          const Text(
            'If you decline, nothing in AeroVerse works. Close AeroVerse and open it again to accept the safety guidelines.',
            style: TextStyle(fontSize: 13, color: AeroColors.textSecondary, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class GuidelinesDeclinedPage extends StatelessWidget {
  const GuidelinesDeclinedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(title: const Text('Safety guidelines declined')),
        body: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'You declined the safety guidelines.',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AeroColors.textPrimary),
              ),
              const SizedBox(height: 12),
              const Text(
                'Nothing in AeroVerse is available. Chat, relay, settings, and the other features stay unavailable. '
                'Close AeroVerse and open it again. Then accept the safety guidelines before using the app.',
                style: TextStyle(fontSize: 15, color: AeroColors.textPrimary, height: 1.4),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => SystemNavigator.pop(),
                child: const Text('Close AeroVerse'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
