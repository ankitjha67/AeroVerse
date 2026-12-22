import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cabin_session.dart';
import 'chat_ui.dart';
import 'file_picker.dart';
import 'flight_group_page.dart';
import 'profile_photo.dart';
import 'qr_invite.dart';
import 'qr_page.dart';
import 'relay_page.dart';
import 'safety_page.dart';
import 'theme.dart';
import 'user_profile.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.session});

  final CabinSession session;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final Map<String, TextEditingController> _fields;
  final FocusNode _nameFocus = FocusNode();
  final GlobalKey _nameFieldKey = GlobalKey();
  bool _showQrStatus = false;
  bool _preparingQr = false;
  late String _status;
  String? _roomHex;
  bool _choosingPhoto = false;

  CabinSession get session => widget.session;

  Future<void> _showPersonalQr({bool renew = false}) async {
    if (_preparingQr) {
      return;
    }
    setState(() => _showQrStatus = true);
    if (_value('name').trim().isEmpty) {
      setState(() {
        session.profileStatus = 'Enter the name shown on your card, then tap Show my personal QR code.';
      });
      final enterName = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Add your name first'),
          content: const Text(
            'Your personal QR code uses the name shown on your card. Enter that name, then tap Show my personal QR code.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Enter name')),
          ],
        ),
      );
      if (enterName != true || !mounted) {
        return;
      }
      final fieldContext = _nameFieldKey.currentContext;
      if (fieldContext != null) {
        await Scrollable.ensureVisible(
          fieldContext,
          duration: const Duration(milliseconds: 250),
          alignment: 0.2,
        );
      }
      if (mounted) {
        _nameFocus.requestFocus();
      }
      return;
    }
    if (!session.saveProfile(_draft())) {
      setState(() {});
      return;
    }
    if (renew) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Create a new personal QR code?'),
          content: const Text(
            'The new code opens a new individual conversation. The earlier code still opens the earlier conversation while you remain in it. Cards already shared keep the earlier code.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create new code')),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
    }
    setState(() => _preparingQr = true);
    QrInvite? invite;
    try {
      invite = await session.preparePersonalQr(renew: renew);
    } catch (_) {
      session.profileStatus = 'The personal QR code could not be created. Try again.';
    } finally {
      _preparingQr = false;
    }
    if (!mounted) {
      return;
    }
    setState(() {});
    if (invite == null && !session.guidelinesAccepted) {
      await Navigator.of(context).push(AeroPageRoute<void>(builder: (_) => SafetyPage(session: session)));
      if (mounted) {
        setState(() {});
      }
      return;
    }
    if (invite == null) {
      return;
    }
    final shown = invite;
    final label = 'Personal QR code for ${shown.personName}';
    await showQrDialog(
      context,
      title: label,
      data: shown.encode(),
      label: label,
      details: [
        Text('Key fingerprint: ${shown.fingerprint}', style: const TextStyle(color: AeroColors.textPrimary)),
        const SizedBox(height: 4),
        Text('Conversation: ${shown.roomName}', style: const TextStyle(color: AeroColors.textSecondary)),
        const SizedBox(height: 8),
      ],
      description:
          'Anyone who scans this code can ask to start an individual conversation with you. You approve the person after comparing key fingerprints. Show it only to people you want to talk to.\n'
          'This code is also shown on your card.',
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _scan() async {
    await Navigator.of(context).push(AeroPageRoute<void>(builder: (_) => QrScanPage(session: session)));
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _startFromCard(QrInvite invite) async {
    final room = await confirmAndJoinQr(context, session, invite);
    if (!mounted) {
      return;
    }
    setState(() {});
    if (room != null) {
      final chat = session.chats.byId(room.chatId);
      if (chat != null) {
        await Navigator.of(context).push(
          AeroPageRoute<void>(builder: (_) => ChatThreadPage(session: session, chatId: chat.id)),
        );
      }
    }
  }

  Future<void> _choosePhoto() async {
    if (_choosingPhoto) {
      return;
    }
    setState(() => _choosingPhoto = true);
    try {
      final picked = await pickDeviceFile(maxBytes: profilePhotoSourceMaxBytes, imagesOnly: true);
      if (picked == null) {
        if (mounted) {
          setState(() => session.profileStatus = 'No photo was chosen. Your profile photo is unchanged.');
        }
        return;
      }
      final jpeg = await prepareProfilePhoto(picked.bytes);
      if (mounted) {
        setState(() => session.saveProfilePhoto(jpeg));
      }
    } on PickedFileTooLarge {
      if (mounted) {
        setState(() => session.profileStatus = 'Choose an image smaller than 15 MB.');
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          session.profileStatus = error.message ?? 'The selected file could not be used as a profile photo.';
        });
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => session.profileStatus = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _choosingPhoto = false);
      }
    }
  }

  Future<void> _removePhoto() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove profile photo?'),
        content: const Text('The saved profile photo is removed from this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove photo')),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(session.removeProfilePhoto);
    }
  }

  void _viewPhoto() {
    final photo = session.profilePhoto;
    if (photo == null) {
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: 'Profile photo',
              image: true,
              child: Image.memory(photo, fit: BoxFit.contain),
            ),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    final p = session.profile;
    _fields = <String, TextEditingController>{
      'name': TextEditingController(text: p.name),
      'bio': TextEditingController(text: p.bio),
      'seat': TextEditingController(text: p.seat),
      'flightNumber': TextEditingController(text: p.flightNumber),
      'origin': TextEditingController(text: p.origin),
      'destination': TextEditingController(text: p.destination),
      'languages': TextEditingController(text: p.languages),
      'interests': TextEditingController(text: p.interests),
      'homeCity': TextEditingController(text: p.homeCity),
      'travelPurpose': TextEditingController(text: p.travelPurpose),
      'mealPreference': TextEditingController(text: p.mealPreference),
      'privateNote': TextEditingController(text: p.privateNote),
    };
    _status = cabinStatuses.contains(p.status) ? p.status : cabinStatuses.first;
    session.relay.addListener(_changed);
  }

  void _changed() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    session.relay.removeListener(_changed);
    _nameFocus.dispose();
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _value(String key) => _fields[key]!.text;

  UserProfile _draft() => UserProfile(
        name: _value('name'),
        bio: _value('bio'),
        seat: _value('seat'),
        flightNumber: _value('flightNumber'),
        origin: _value('origin'),
        destination: _value('destination'),
        languages: _value('languages'),
        interests: _value('interests'),
        homeCity: _value('homeCity'),
        status: _status,
        travelPurpose: _value('travelPurpose'),
        mealPreference: _value('mealPreference'),
        privateNote: _value('privateNote'),
      );

  Widget _field(
    String key,
    String label, {
    int maxLines = 1,
    String? helper,
    TextCapitalization capitalization = TextCapitalization.sentences,
    FocusNode? focusNode,
    Key? fieldKey,
  }) {
    return Padding(
      key: fieldKey,
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _fields[key],
        focusNode: focusNode,
        maxLines: maxLines,
        textCapitalization: capitalization,
        decoration: InputDecoration(labelText: label, helperText: helper),
        onChanged: (_) => setState(() {}),
      ),
    );
  }

  void _save() {
    setState(() {
      if (session.saveProfile(_draft())) {
        final saved = session.profile;
        _fields['seat']!.text = saved.seat;
        _fields['flightNumber']!.text = saved.flightNumber;
        _fields['origin']!.text = saved.origin;
        _fields['destination']!.text = saved.destination;
      }
    });
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear your profile?'),
        content: const Text('Your profile, profile photo, personal QR code, and private note are removed from this device. Cards already shared in a room stay in that room chat.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Clear profile')),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() {
      session.clearProfile();
      for (final controller in _fields.values) {
        controller.clear();
      }
      _status = cabinStatuses.first;
    });
  }

  void _share() {
    setState(() {
      if (!session.saveProfile(_draft())) {
        return;
      }
      final rooms = session.relay.rooms;
      final selected = _roomHex ?? (rooms.length == 1 ? rooms.single.roomHex : null);
      if (selected == null) {
        session.profileStatus = rooms.isEmpty
            ? 'Join a relay room before sharing your card.'
            : 'Choose the joined room that should receive your card.';
        return;
      }
      session.shareProfileCard(selected);
    });
  }

  @override
  Widget build(BuildContext context) {
    final rooms = session.relay.rooms;
    final selectedRoom = rooms.any((room) => room.roomHex == _roomHex)
        ? _roomHex
        : (rooms.length == 1 ? rooms.single.roomHex : null);
    final preview = normalizedProfile(_draft());
    final cards = session.sharedProfileCards();
    return Scaffold(
      appBar: AppBar(title: const Text('Profile and user cards')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          UserCard(
            profile: preview,
            caption: 'Your card',
            photo: session.profilePhoto,
            onPhotoTap: session.profilePhoto == null ? null : _viewPhoto,
            qr: session.personalInvite == null
                ? null
                : PersonalQrOnCard(invite: session.personalInvite!, owner: true),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _preparingQr ? null : () => _showPersonalQr(),
                icon: const Icon(Icons.qr_code_2, size: 18),
                label: Text(_preparingQr ? 'Preparing personal QR code' : 'Show my personal QR code'),
              ),
              if (session.personalInvite != null)
                TextButton(
                  onPressed: () => _showPersonalQr(renew: true),
                  child: const Text('Create new personal QR code'),
                ),
              OutlinedButton.icon(
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner, size: 18),
                label: const Text('Scan QR code'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Your personal QR code lets someone start an individual conversation with you. It is included in cards you share with a room. You approve the person after comparing key fingerprints.',
            style: TextStyle(fontSize: 12, color: AeroColors.textTertiary, height: 1.4),
          ),
          if (_showQrStatus && session.profileStatus.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  session.profileStatus,
                  style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary, height: 1.4),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _choosingPhoto ? null : _choosePhoto,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: Text(
                  _choosingPhoto
                      ? 'Opening photos'
                      : session.profilePhoto == null
                          ? 'Upload profile photo'
                          : 'Change profile photo',
                ),
              ),
              if (session.profilePhoto != null)
                TextButton(onPressed: _removePhoto, child: const Text('Remove profile photo')),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'The photo is resized and saved encrypted on this device. It is not included in cards shared with a room.',
            style: TextStyle(fontSize: 12, color: AeroColors.textTertiary, height: 1.4),
          ),
          const SizedBox(height: 8),
          const Text(
            'Your profile is saved encrypted on this device. It is shared only when you send your card to a relay room you joined.',
            style: TextStyle(fontSize: 13, color: AeroColors.textSecondary, height: 1.4),
          ),
          const SectionHeader('Edit profile'),
          _field('name', 'Name shown on your card', focusNode: _nameFocus, fieldKey: _nameFieldKey),
          _field('bio', 'Bio', maxLines: 3, helper: 'Up to 240 characters'),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Cabin status'),
            items: [
              for (final status in cabinStatuses) DropdownMenuItem(value: status, child: Text(status)),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() => _status = value);
              }
            },
          ),
          const SizedBox(height: 12),
          _field('languages', 'Languages', helper: 'Separate with commas'),
          _field('interests', 'Interests', helper: 'Separate with commas'),
          _field('homeCity', 'Home city'),
          _field('travelPurpose', 'Travel purpose'),
          _field('mealPreference', 'Meal preference'),
          const SectionHeader('This flight'),
          _field('seat', 'Seat number', helper: 'For example 12A. Change it if you move seats.', capitalization: TextCapitalization.characters),
          _field('flightNumber', 'Flight number', helper: 'For example AI 101', capitalization: TextCapitalization.characters),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(
                  AeroPageRoute<void>(builder: (_) => FlightGroupPage(session: session)),
                );
                if (mounted) {
                  setState(() {});
                }
              },
              icon: const Icon(Icons.groups_outlined, size: 18),
              label: const Text('Flight group chat'),
            ),
          ),
          Row(
            children: [
              Expanded(child: _field('origin', 'From airport', capitalization: TextCapitalization.characters)),
              const SizedBox(width: 12),
              Expanded(child: _field('destination', 'To airport', capitalization: TextCapitalization.characters)),
            ],
          ),
          const SectionHeader('Private note'),
          _field('privateNote', 'Private note', maxLines: 3, helper: 'Stays on this device and is never included in a shared card.'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(onPressed: _save, child: const Text('Save profile')),
              OutlinedButton(onPressed: _clear, child: const Text('Clear profile')),
            ],
          ),
          const SectionHeader('Share your card'),
          if (rooms.isEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Cards are shared only with participants of a relay room you joined with its name and code.',
                  style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await Navigator.of(context).push(AeroPageRoute<void>(builder: (_) => RelayPage(session: session)));
                    if (mounted) {
                      setState(() {});
                    }
                  },
                  child: const Text('Open Nearby relay'),
                ),
              ],
            )
          else ...[
            DropdownButtonFormField<String>(
              initialValue: selectedRoom,
              decoration: const InputDecoration(labelText: 'Joined room'),
              items: [
                for (final room in rooms) DropdownMenuItem(value: room.roomHex, child: Text(room.name)),
              ],
              onChanged: (value) => setState(() => _roomHex = value),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _share, child: const Text('Share card with room')),
            const SizedBox(height: 8),
            const Text(
              'Sharing saves the details above and sends the card. The private note is not sent. Sharing follows the relay radio policy.',
              style: TextStyle(fontSize: 12, color: AeroColors.textTertiary),
            ),
          ],
          if (session.profileStatus.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(session.profileStatus, style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
            ),
          const SectionHeader('Cards from joined rooms'),
          if (cards.isEmpty)
            const Text(
              'No cards received yet. Cards shared by other participants in your joined rooms appear here, ordered by seat.',
              style: TextStyle(fontSize: 13, color: AeroColors.textSecondary),
            ),
          for (final card in cards) ...[
            UserCard(
              profile: card.profile,
              caption: 'Shared in ${card.roomName}',
              common: commonInterests(session.profile, card.profile),
              qr: card.personalQr == null
                  ? null
                  : PersonalQrOnCard(
                      invite: card.personalQr!,
                      owner: false,
                      onStart: () => _startFromCard(card.personalQr!),
                    ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  onPressed: () async {
                    session.openChat(card.chatId);
                    await Navigator.of(context).push(
                      AeroPageRoute<void>(builder: (_) => ChatThreadPage(session: session, chatId: card.chatId)),
                    );
                    if (mounted) {
                      setState(() {});
                    }
                  },
                  child: const Text('Open room chat'),
                ),
                if (card.profile.seat.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => session.requestSeatSwap(card)),
                    child: const Text('Request seat swap'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (cards.any((card) => card.profile.seat.isNotEmpty)) ...[
            const SectionHeader('Seats shared in joined rooms'),
            Card(
              child: Column(
                children: [
                  if (session.profile.seat.isNotEmpty)
                    ListTile(
                      leading: SeatLabel(seat: session.profile.seat),
                      title: Text(session.profile.name.isEmpty ? 'You' : '${session.profile.name} (you)'),
                      subtitle: Text(session.profile.status),
                    ),
                  for (final card in cards.where((card) => card.profile.seat.isNotEmpty))
                    ListTile(
                      leading: SeatLabel(seat: card.profile.seat),
                      title: Text(card.profile.name),
                      subtitle: Text('${card.profile.status}, ${card.roomName}'),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class SeatLabel extends StatelessWidget {
  const SeatLabel({super.key, required this.seat});

  final String seat;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AeroColors.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        seat,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AeroColors.accent),
      ),
    );
  }
}

class UserCard extends StatelessWidget {
  const UserCard({
    super.key,
    required this.profile,
    this.caption,
    this.common = const <String>[],
    this.compact = false,
    this.photo,
    this.onPhotoTap,
    this.qr,
  });

  final UserProfile profile;

  /// Personal QR code shown on the card.
  final Widget? qr;
  final String? caption;
  final List<String> common;
  final bool compact;
  final Uint8List? photo;
  final VoidCallback? onPhotoTap;

  @override
  Widget build(BuildContext context) {
    final name = profile.name.trim().isEmpty ? 'Your name' : profile.name.trim();
    final initial = profile.name.trim().isEmpty ? '?' : profile.name.trim()[0].toUpperCase();
    final details = <(String, String)>[
      if (profile.flightNumber.isNotEmpty) ('Flight', profile.flightNumber),
      if (profile.route.isNotEmpty) ('Route', profile.route),
      if (profile.languages.isNotEmpty) ('Languages', profile.languages),
      if (profile.interests.isNotEmpty) ('Interests', profile.interests),
      if (profile.homeCity.isNotEmpty) ('Home city', profile.homeCity),
      if (profile.travelPurpose.isNotEmpty) ('Travel purpose', profile.travelPurpose),
      if (profile.mealPreference.isNotEmpty) ('Meal preference', profile.mealPreference),
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AeroColors.surfaceCard,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (caption != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(caption!, style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary)),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                label: photo == null ? 'Profile initial $initial' : 'Profile photo',
                image: photo != null,
                button: onPhotoTap != null,
                child: GestureDetector(
                  onTap: onPhotoTap,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      color: AeroColors.surfaceRaised,
                      child: photo == null
                          ? Text(
                              initial,
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: AeroColors.textSecondary),
                            )
                          : Image.memory(
                              photo!,
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              errorBuilder: (context, error, stackTrace) => Text(
                                initial,
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: AeroColors.textSecondary),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: AeroColors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      profile.status,
                      style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (profile.seat.isNotEmpty) SeatLabel(seat: profile.seat),
            ],
          ),
          if (profile.bio.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                profile.bio,
                style: const TextStyle(fontSize: 14, color: AeroColors.textPrimary, height: 1.4),
              ),
            ),
          if (!compact && details.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                children: [
                  for (final detail in details)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 116,
                            child: Text(detail.$1, style: const TextStyle(fontSize: 13, color: AeroColors.textTertiary)),
                          ),
                          Expanded(
                            child: Text(detail.$2, style: const TextStyle(fontSize: 13, color: AeroColors.textPrimary)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (compact && profile.interests.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Interests: ${profile.interests}', style: const TextStyle(fontSize: 13, color: AeroColors.textSecondary)),
            ),
          if (common.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Shared interests: ${common.join(', ')}',
                style: const TextStyle(fontSize: 13, color: AeroColors.accent),
              ),
            ),
          if (qr != null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: qr!,
            ),
        ],
      ),
    );
  }
}

/// Personal QR code placed on a user card. Tapping it opens a larger copy.
class PersonalQrOnCard extends StatelessWidget {
  const PersonalQrOnCard({
    super.key,
    required this.invite,
    required this.owner,
    this.onStart,
    this.size = 112,
  });

  final QrInvite invite;
  final bool owner;
  final VoidCallback? onStart;
  final double size;

  @override
  Widget build(BuildContext context) {
    final label = 'Personal QR code for ${invite.personName}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () => showQrDialog(
            context,
            title: label,
            data: invite.encode(),
            label: label,
            details: [
              Text('Key fingerprint: ${invite.fingerprint}', style: const TextStyle(color: AeroColors.textPrimary)),
              const SizedBox(height: 8),
            ],
            description: owner
                ? 'Anyone who scans this code can ask to start an individual conversation with you. You approve the person after comparing key fingerprints. Show it only to people you want to talk to.'
                : 'Scan this code with AeroVerse to start an individual conversation with ${invite.personName}. Compare the key fingerprint before approving them.',
          ),
          child: QrCodeView(data: invite.encode(), label: label, size: size),
        ),
        const SizedBox(height: 6),
        Text(
          'Personal QR code. Key fingerprint: ${invite.fingerprint}',
          style: const TextStyle(fontSize: 12, color: AeroColors.textTertiary),
        ),
        if (onStart != null)
          TextButton(
            onPressed: onStart,
            child: Text('Start individual conversation with ${invite.personName}'),
          ),
      ],
    );
  }
}
