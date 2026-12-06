import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../../domain/models/live_location_session.dart';

/// Sheet for sending live location requests by email, accepting/declining
/// incoming requests, and toggling mutual live location sharing.
class LiveLocationSheet extends ConsumerStatefulWidget {
  const LiveLocationSheet({super.key});

  @override
  ConsumerState<LiveLocationSheet> createState() => _LiveLocationSheetState();
}

class _LiveLocationSheetState extends ConsumerState<LiveLocationSheet> {
  final _emailCtrl = TextEditingController();
  bool _shareMineToo = true;
  bool _sending = false;
  String? _message;
  bool _isError = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendRequest() async {
    setState(() {
      _sending = true;
      _message = null;
      _isError = false;
    });
    final err = await ref.read(liveLocationServiceProvider).sendLocationRequest(
          targetEmail: _emailCtrl.text,
          shareMineToo: _shareMineToo,
        );
    if (mounted) {
      setState(() {
        _sending = false;
        if (err == null) {
          _emailCtrl.clear();
          _message = 'Live location request sent.';
          _isError = false;
        } else {
          _message = err;
          _isError = true;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(liveSessionsProvider).valueOrNull ?? const [];
    final shareTokens =
        ref.watch(myActiveShareTokensProvider).valueOrNull ?? const [];
    final myUid = ref.watch(cloudSyncServiceProvider).currentUserId;
    final liveService = ref.read(liveLocationServiceProvider);

    final incoming = myUid == null
        ? const <LiveLocationSession>[]
        : sessions.where((s) => s.isIncomingFor(myUid)).toList();
    final activeOrOutgoing = myUid == null
        ? const <LiveLocationSession>[]
        : sessions.where((s) => !s.isIncomingFor(myUid)).toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Text(
              'Live location sharing',
              style: TextStyle(
                color: RmTokens.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Request a friend\'s live location or share yours mutually on the map.',
              style: TextStyle(color: RmTokens.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 16),

            // Send new request
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Friend\'s @username or email',
                hintText: '@alex or friend@gmail.com',
                prefixIcon: Icon(CupertinoIcons.person_add, size: 18),
              ),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Also share my live location with them',
                style: TextStyle(fontSize: 14),
              ),
              value: _shareMineToo,
              onChanged: (v) => setState(() => _shareMineToo = v),
            ),
            if (_message != null) ...[
              Text(
                _message!,
                style: TextStyle(
                  color: _isError ? RmTokens.danger : RmTokens.ok,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _sending ? null : _sendRequest,
                child: Text(_sending ? 'Sending…' : 'Send location request'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final url = await liveService.createShareLink();
                  if (url == null) {
                    setState(() {
                      _message =
                          'Sign in with Google or Apple first to create a live share link.';
                      _isError = true;
                    });
                    return;
                  }
                  await Clipboard.setData(ClipboardData(text: url));
                  if (mounted) {
                    setState(() {
                      _message = 'Live link copied: $url';
                      _isError = false;
                    });
                  }
                },
                icon: const Icon(CupertinoIcons.link, size: 16),
                label: const Text('Create & copy live location link'),
              ),
            ),

            if (shareTokens.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Active live links',
                style: TextStyle(
                  color: RmTokens.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              ...shareTokens.map((token) {
                final url = 'https://routemap-eight.vercel.app/?share=$token';
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(
                      CupertinoIcons.link_circle_fill,
                      color: RmTokens.ok,
                    ),
                    title: Text(
                      url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        IconButton(
                          tooltip: 'Copy link',
                          icon: const Icon(Icons.copy, size: 16),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: url));
                            if (mounted) {
                              setState(() {
                                _message = 'Copied $url';
                                _isError = false;
                              });
                            }
                          },
                        ),
                        TextButton(
                          onPressed: () => liveService.stopShareLink(token),
                          child: const Text(
                            'Stop',
                            style: TextStyle(color: RmTokens.danger),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],

            if (incoming.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Text(
                'Incoming requests',
                style: TextStyle(
                  color: RmTokens.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              ...incoming.map(
                (s) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s.fromName} wants to see your live location',
                          style: const TextStyle(
                            color: RmTokens.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (s.fromSharing)
                          const Text(
                            'They are also sharing their live location with you',
                            style: TextStyle(
                              color: RmTokens.ok,
                              fontSize: 12,
                            ),
                          ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: () => liveService.acceptRequest(s),
                                child: const Text('Accept & share'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => liveService.declineRequest(s),
                              child: const Text('Decline'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],

            if (activeOrOutgoing.isNotEmpty && myUid != null) ...[
              const SizedBox(height: 20),
              const Text(
                'Active & pending',
                style: TextStyle(
                  color: RmTokens.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              ...activeOrOutgoing.map((s) {
                final peer = s.peerName(myUid);
                final isPending = s.status == LiveSessionStatus.pending;
                final iShare = s.amISharing(myUid);
                final peerLoc = s.peerLocationFor(myUid);

                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: isPending
                                    ? RmTokens.warn
                                    : peerLoc != null
                                        ? RmTokens.ok
                                        : RmTokens.iosBlue,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                peer,
                                style: const TextStyle(
                                  color: RmTokens.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => liveService.endSession(s),
                              child: const Text(
                                'Stop',
                                style: TextStyle(color: RmTokens.danger),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          isPending
                              ? 'Waiting for $peer to accept…'
                              : peerLoc != null
                                  ? 'Visible on your live map'
                                  : '$peer paused sharing their location',
                          style: const TextStyle(
                            color: RmTokens.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                        if (!isPending)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: const Text(
                              'Share my live location',
                              style: TextStyle(fontSize: 13.5),
                            ),
                            value: iShare,
                            onChanged: (_) => liveService.toggleMySharing(s),
                          ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}
