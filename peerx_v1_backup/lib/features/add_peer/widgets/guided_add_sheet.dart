import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/identity/identity_service.dart';
import '../../../core/relay/relay_service.dart';
import '../../../core/settings/settings_service.dart';
import '../../../shared/theme/app_theme.dart';

/// Three-step flow for adding someone: paste their ID, name them, send.
class GuidedAddSheet extends StatefulWidget {
  const GuidedAddSheet({super.key});

  @override
  State<GuidedAddSheet> createState() => _GuidedAddSheetState();
}

class _GuidedAddSheetState extends State<GuidedAddSheet> {
  final _idCtrl   = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _meCtrl   = TextEditingController(text: SettingsService().displayName);

  int     _step    = 0;
  bool    _sending = false;
  String? _error;

  static final _hex32 = RegExp(r'^[0-9a-f]{32}$');

  String get _peerId => _idCtrl.text.trim().toLowerCase();
  bool   get _needsMyName => SettingsService().displayName.isEmpty;

  @override
  void dispose() {
    _idCtrl.dispose();
    _nameCtrl.dispose();
    _meCtrl.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) {
      setState(() {
        _idCtrl.text = data!.text!.trim();
        _error = null;
      });
    }
  }

  void _toNameStep() {
    if (_peerId == IdentityService().deviceId) {
      setState(() => _error = 'That\'s your own ID');
      return;
    }
    if (!_hex32.hasMatch(_peerId)) {
      setState(() => _error = 'An ID is 32 letters and numbers. Check it and try again.');
      return;
    }
    setState(() {
      _error = null;
      _step  = 1;
    });
  }

  Future<void> _send() async {
    final relay = RelayService();
    if (!relay.isConnected) {
      setState(() => _error = 'You\'re offline. Check your connection and try again.');
      return;
    }
    setState(() {
      _sending = true;
      _error   = null;
    });

    if (_needsMyName && _meCtrl.text.trim().isNotEmpty) {
      await SettingsService().setDisplayName(_meCtrl.text);
    }
    await SettingsService().setPendingNickname(_peerId, _nameCtrl.text);
    await relay.sendAddRequest(_peerId);

    if (mounted) {
      setState(() {
        _sending = false;
        _step    = 2;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom +
        MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        color:        AppTheme.menu,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(24, 12, 24, bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width:      40,
            height:     4,
            decoration: BoxDecoration(
              color:        AppTheme.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 20),
          _Dots(step: _step),
          const SizedBox(height: 24),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: switch (_step) {
              0 => _stepId(),
              1 => _stepName(),
              _ => _stepDone(),
            },
          ),
        ],
      ),
    );
  }

  Widget _stepId() => Column(
        key: const ValueKey(0),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Title('Add someone'),
          const SizedBox(height: 20),
          TextField(
            controller: _idCtrl,
            autofocus:  true,
            maxLength:  32,
            onChanged:  (_) => setState(() => _error = null),
            style:      const TextStyle(
              color: Colors.white, fontSize: 14, fontFamily: 'monospace',
            ),
            decoration: InputDecoration(
              hintText:    'Paste their ID',
              counterText: '',
              prefixIcon:  const Icon(Icons.person_search_rounded,
                  color: AppTheme.textMuted),
              suffixIcon:  IconButton(
                icon:      const Icon(Icons.content_paste_rounded, size: 18),
                color:     AppTheme.textSecondary,
                onPressed: _paste,
                tooltip:   'Paste',
              ),
            ),
          ),
          _ErrorText(_error),
          const SizedBox(height: 20),
          _PrimaryButton(
            label:     'Continue',
            onPressed: _idCtrl.text.trim().isEmpty ? null : _toNameStep,
          ),
        ],
      );

  Widget _stepName() => Column(
        key: const ValueKey(1),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Title('Name them'),
          const SizedBox(height: 20),
          TextField(
            controller:         _nameCtrl,
            autofocus:          true,
            maxLength:          40,
            textCapitalization: TextCapitalization.words,
            style:              const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              labelText:   'Their name',
              counterText: '',
              prefixIcon:  Icon(Icons.badge_outlined, color: AppTheme.textMuted),
            ),
          ),
          if (_needsMyName) ...[
            const SizedBox(height: 12),
            TextField(
              controller:         _meCtrl,
              maxLength:          40,
              textCapitalization: TextCapitalization.words,
              style:              const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText:   'Your name',
                counterText: '',
                prefixIcon:  Icon(Icons.person_outline_rounded,
                    color: AppTheme.textMuted),
              ),
            ),
          ],
          _ErrorText(_error),
          const SizedBox(height: 20),
          _PrimaryButton(
            label:     'Send request',
            busy:      _sending,
            onPressed: _sending ? null : _send,
          ),
          TextButton(
            onPressed: _sending ? null : () => setState(() => _step = 0),
            child:     const Text('Back'),
          ),
        ],
      );

  Widget _stepDone() {
    return Column(
      key: const ValueKey(2),
      children: [
        Container(
          width:      72,
          height:     72,
          decoration: BoxDecoration(
            color:        AppTheme.online.withOpacity(0.15),
            borderRadius: BorderRadius.circular(22),
          ),
          child: const Icon(Icons.check_rounded, color: AppTheme.online, size: 36),
        ),
        const SizedBox(height: 20),
        const Text('Request sent',
            style: TextStyle(
                fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white)),
        const SizedBox(height: 24),
        _PrimaryButton(label: 'Done', onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}

class _Dots extends StatelessWidget {
  final int step;
  const _Dots({required this.step});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(3, (i) {
          final active = i <= step;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin:   const EdgeInsets.symmetric(horizontal: 3),
            width:    i == step ? 22 : 8,
            height:   8,
            decoration: BoxDecoration(
              color:        active ? AppTheme.primary : AppTheme.border,
              borderRadius: BorderRadius.circular(4),
            ),
          );
        }),
      );
}

class _Title extends StatelessWidget {
  final String title;
  const _Title(this.title);

  @override
  Widget build(BuildContext context) => Text(
        title,
        style: const TextStyle(
            fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white),
      );
}

class _ErrorText extends StatelessWidget {
  final String? message;
  const _ErrorText(this.message);

  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(message!,
              style: const TextStyle(fontSize: 12, color: Colors.redAccent)),
        );
}

class _PrimaryButton extends StatelessWidget {
  final String        label;
  final VoidCallback? onPressed;
  final bool          busy;
  const _PrimaryButton({required this.label, this.onPressed, this.busy = false});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor:         AppTheme.button,
            disabledBackgroundColor: AppTheme.primaryDim,
            padding:                 const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          child: busy
              ? const SizedBox(
                  width: 20, height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(label,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
      );
}
