import 'package:flutter/material.dart';

import 'package:neon_flap1_game/core/di/service_locator.dart';
import 'package:neon_flap1_game/core/theme/app_theme.dart';
import 'package:neon_flap1_game/firebase/firebase_service.dart';
import 'package:neon_flap1_game/widgets/neon_button.dart';

/// First-launch prompt that lets the player choose a display name instead of
/// the default `Player_<uid>`. The chosen name is shown on the leaderboard and
/// stored in the player profile.
Future<void> showUsernameDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _UsernameDialog(),
  );
}

class _UsernameDialog extends StatefulWidget {
  const _UsernameDialog();

  @override
  State<_UsernameDialog> createState() => _UsernameDialogState();
}

class _UsernameDialogState extends State<_UsernameDialog> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    await sl<FirebaseService>().setUsername(_controller.text.trim());
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: NeonPalette.backgroundDark,
          border: Border.all(color: NeonPalette.cyan.withOpacity(0.5)),
          boxShadow: [
            BoxShadow(
              color: NeonPalette.cyan.withOpacity(0.25),
              blurRadius: 28,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('CHOOSE YOUR CALLSIGN',
                style: NeonTextStyle.heading),
            const SizedBox(height: 8),
            const Text(
              'This name appears on the leaderboard. You can change it later in Settings.',
              style: NeonTextStyle.body,
            ),
            const SizedBox(height: 20),
            Form(
              key: _formKey,
              child: TextFormField(
                controller: _controller,
                autofocus: true,
                maxLength: 16,
                textCapitalization: TextCapitalization.words,
                style: NeonTextStyle.heading.copyWith(fontSize: 18),
                decoration: InputDecoration(
                  hintText: 'e.g. NeonFlyer',
                  hintStyle: NeonTextStyle.label,
                  filled: true,
                  fillColor: NeonPalette.backgroundDeep,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                        color: NeonPalette.cyan.withOpacity(0.5)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: NeonPalette.cyan),
                  ),
                  counterStyle: NeonTextStyle.label,
                ),
                validator: (value) {
                  final v = value?.trim() ?? '';
                  if (v.isEmpty) return 'Please enter a name';
                  if (v.length < 2) return 'At least 2 characters';
                  return null;
                },
                onFieldSubmitted: (_) => _save(),
              ),
            ),
            const SizedBox(height: 20),
            NeonButton(
              label: _saving ? 'SAVING...' : 'SAVE',
              color: NeonPalette.green,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
