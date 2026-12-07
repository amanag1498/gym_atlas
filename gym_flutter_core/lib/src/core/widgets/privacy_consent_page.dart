import 'package:flutter/material.dart';

import 'account_settings_widgets.dart';

class PrivacyConsentPage extends StatefulWidget {
  const PrivacyConsentPage({
    super.key,
    required this.appName,
    required this.items,
    required this.onGrant,
    required this.onWithdraw,
  });

  final String appName;
  final List<Map<String, dynamic>> items;
  final Future<void> Function(String purpose) onGrant;
  final Future<void> Function(String purpose) onWithdraw;

  @override
  State<PrivacyConsentPage> createState() => _PrivacyConsentPageState();
}

class _PrivacyConsentPageState extends State<PrivacyConsentPage> {
  late final _items = widget.items.map(Map<String, dynamic>.from).toList();
  String? _savingPurpose;
  String? _error;

  Future<void> _setConsent(Map<String, dynamic> item, bool value) async {
    final purpose = item['purpose']?.toString() ?? '';
    if (purpose.isEmpty || _savingPurpose != null) return;

    final required = item['required'] == true;
    if (required && !value) {
      final confirmed = await confirmAccountAction(
        context,
        title: 'Stop using this account?',
        message:
            '${widget.appName} features will become unavailable on this account. You can agree again when you next sign in.',
        confirm: 'Withdraw consent',
        cancel: 'Keep account active',
        destructive: true,
      );
      if (!confirmed || !mounted || _savingPurpose != null) return;
    }
    setState(() {
      _savingPurpose = purpose;
      _error = null;
    });

    try {
      await (value ? widget.onGrant(purpose) : widget.onWithdraw(purpose));
      if (!mounted) return;
      if (required && !value) {
        Navigator.pop(context, true);
      } else {
        setState(() => item['granted'] = value);
      }
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Could not save that change. Try again.');
    } finally {
      if (mounted) setState(() => _savingPurpose = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final required = _items.where((item) => item['required'] == true);
    final optional = _items.where((item) => item['required'] != true);
    final colors = Theme.of(context).colorScheme;
    final busy = _savingPurpose != null;
    return AccountPageScaffold(
      title: 'Privacy & consent',
      closeLabel: 'Close privacy settings',
      busy: busy,
      children: [
        if (busy) const LinearProgressIndicator(),
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(error, style: TextStyle(color: colors.error)),
          ),
        if (required.isNotEmpty)
          AccountSection(
            title: 'Required for account access',
            children: [
              for (final item in required)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Text(
                        item['title']?.toString() ?? 'Account services',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        item['granted'] == true
                            ? 'Active'
                            : 'Account access paused',
                      ),
                      if (item['description'] case final description?)
                        Text(
                          description.toString(),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      if (item['granted'] == true)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => _setConsent(item, false),
                          style: TextButton.styleFrom(
                            foregroundColor: colors.error,
                          ),
                          child: const Text('Withdraw account consent'),
                        )
                      else
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () => _setConsent(item, true),
                          child: const Text('Enable account access'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        if (optional.isNotEmpty)
          AccountSection(
            title: 'Optional features',
            children: [
              for (final item in optional)
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  title: Text(item['title']?.toString() ?? 'Optional feature'),
                  subtitle: item['description'] == null
                      ? null
                      : Text(item['description'].toString()),
                  value: item['granted'] == true,
                  onChanged: busy ? null : (value) => _setConsent(item, value),
                ),
            ],
          ),
        if (_items.isEmpty) const Text('No consent choices are available.'),
      ],
    );
  }
}
