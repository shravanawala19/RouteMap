import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../../data/cloud/live_location_service.dart';

/// Prompts the signed-in user to choose a unique `@username` so friends can
/// easily find them for live location requests.
class UsernameSetupScreen extends ConsumerStatefulWidget {
  const UsernameSetupScreen({super.key, this.initialUsername});
  final String? initialUsername;

  @override
  ConsumerState<UsernameSetupScreen> createState() =>
      _UsernameSetupScreenState();
}

class _UsernameSetupScreenState extends ConsumerState<UsernameSetupScreen> {
  late final TextEditingController _ctrl;
  bool _checking = false;
  bool _saving = false;
  bool? _available;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialUsername ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _onChanged(String val) async {
    final clean = LiveLocationService.normalizeUsername(val);
    if (!LiveLocationService.isValidUsername(clean)) {
      setState(() {
        _available = null;
        _error = clean.isEmpty
            ? null
            : 'Use 3–20 lowercase letters, numbers, or underscores';
      });
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
    });
    final ok =
        await ref.read(liveLocationServiceProvider).isUsernameAvailable(clean);
    if (mounted && LiveLocationService.normalizeUsername(_ctrl.text) == clean) {
      setState(() {
        _checking = false;
        _available = ok;
        _error = ok ? null : '@$clean is already taken';
      });
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final err =
        await ref.read(liveLocationServiceProvider).claimUsername(_ctrl.text);
    if (err == null) {
      if (mounted) Navigator.of(context).pop(true);
    } else if (mounted) {
      setState(() {
        _saving = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final clean = LiveLocationService.normalizeUsername(_ctrl.text);
    final valid = LiveLocationService.isValidUsername(clean);

    return Scaffold(
      backgroundColor: RmTokens.bg,
      appBar: AppBar(title: const Text('Choose your username')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Pick a unique @username',
                    style: TextStyle(
                      color: RmTokens.textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Every RouteMap user has a unique username so friends can find you easily without needing your email.',
                    style: TextStyle(
                      color: RmTokens.textSecondary,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _ctrl,
                    autofocus: true,
                    autocorrect: false,
                    onChanged: _onChanged,
                    decoration: InputDecoration(
                      labelText: 'Username',
                      hintText: 'shravan_19',
                      prefixText: '@',
                      suffixIcon: _checking
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : _available == true
                              ? const Icon(
                                  CupertinoIcons.checkmark_circle_fill,
                                  color: RmTokens.ok,
                                )
                              : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_error != null)
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: RmTokens.danger,
                        fontSize: 13,
                      ),
                    )
                  else if (_available == true)
                    Text(
                      '@$clean is available',
                      style: const TextStyle(
                        color: RmTokens.ok,
                        fontSize: 13,
                      ),
                    ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: (!valid || _saving) ? null : _save,
                      child: Text(_saving ? 'Saving…' : 'Claim @username'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
