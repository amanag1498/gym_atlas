import 'package:flutter/material.dart';
import 'package:gym_flutter_core/gym_flutter_core.dart'
    show AccountPageScaffold, AccountSection;

import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';

class AdminNotificationPreferencesPage extends StatefulWidget {
  const AdminNotificationPreferencesPage({
    super.key,
    required this.onLoad,
    required this.onSave,
  });

  final Future<List<Map<String, dynamic>>> Function() onLoad;
  final Future<List<Map<String, dynamic>>> Function(List<Map<String, dynamic>>)
  onSave;

  @override
  State<AdminNotificationPreferencesPage> createState() =>
      _AdminNotificationPreferencesPageState();
}

class _AdminNotificationPreferencesPageState
    extends State<AdminNotificationPreferencesPage> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _saveError;
  List<Map<String, dynamic>> _preferences = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final preferences = await widget.onLoad();
      if (mounted) {
        setState(
          () => _preferences = preferences
              .map(Map<String, dynamic>.from)
              .toList(),
        );
      }
    } catch (exception) {
      if (mounted) setState(() => _error = userFacingError(exception));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.onSave(_preferences);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notification preferences updated.')),
      );
      Navigator.pop(context, true);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = userFacingError(exception);
        });
      }
    }
  }

  void _setChannel(Map<String, dynamic> item, String channel, bool enabled) {
    setState(() {
      final channels = Map<String, dynamic>.from(
        item['channels'] as Map? ?? const {},
      );
      channels[channel] = enabled;
      if (channel == 'in_app') {
        item['is_enabled'] = enabled;
        if (!enabled) channels['whatsapp'] = false;
      }
      item['channels'] = channels;
    });
  }

  @override
  Widget build(BuildContext context) {
    final categories = <String, List<Map<String, dynamic>>>{};
    for (final item in _preferences) {
      (categories[item['category']?.toString() ?? 'General'] ??= []).add(item);
    }

    return AccountPageScaffold(
      title: 'Alert preferences',
      busy: _saving,
      footer: _loading || _error != null || categories.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (_saveError case final error?)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving…' : 'Save preferences'),
                ),
              ],
            ),
      children: [
        if (_loading)
          const LoadingState(label: 'Loading alert preferences…')
        else if (_error case final error?)
          ErrorState(message: error, onRetry: _load)
        else if (categories.isEmpty)
          const Text('No alert preferences are available.')
        else ...[
          const Text(
            'Critical billing reminders can still appear when alerts are muted.',
          ),
          for (final category in categories.entries)
            AccountSection(
              title: category.key,
              children: [for (final item in category.value) _preference(item)],
            ),
        ],
      ],
    );
  }

  Widget _preference(Map<String, dynamic> item) {
    final enabled = item['is_enabled'] == true;
    final description = item['description']?.toString();
    final channels = item['channels'] as Map?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile.adaptive(
          title: Text(item['label']?.toString() ?? 'Alert'),
          subtitle: Text(
            [
              if (description?.isNotEmpty == true) description!,
              if (item['is_critical'] == true) 'Critical billing alert',
              if (item['is_placeholder'] == true) 'Placeholder',
            ].join('\n'),
          ),
          value: enabled,
          onChanged: _saving
              ? null
              : (value) => _setChannel(item, 'in_app', value),
        ),
        if (enabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: FilterChip(
              label: const Text('WhatsApp channel'),
              selected: channels == null || channels['whatsapp'] != false,
              onSelected: _saving
                  ? null
                  : (value) => _setChannel(item, 'whatsapp', value),
            ),
          ),
      ],
    );
  }
}
