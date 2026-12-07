import 'package:flutter/material.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:intl/intl.dart';

import 'account_settings_widgets.dart';

const _requestTypes = <String, String>{
  'access': 'Get a copy of my information',
  'correction': 'Correct my information',
  'erasure': 'Request account deletion',
  'grievance': 'Raise a privacy concern',
};

class PrivacyRequestsPage extends StatefulWidget {
  const PrivacyRequestsPage({
    super.key,
    required this.fetchRequests,
    required this.submitRequest,
  });

  final Future<List<Map<String, dynamic>>> Function() fetchRequests;
  final Future<void> Function(String type, String? details) submitRequest;

  @override
  State<PrivacyRequestsPage> createState() => _PrivacyRequestsPageState();
}

class _PrivacyRequestsPageState extends State<PrivacyRequestsPage> {
  late Future<List<Map<String, dynamic>>> _requests;

  @override
  void initState() {
    super.initState();
    _requests = widget.fetchRequests();
  }

  Future<void> _createRequest() async {
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _PrivacyRequestForm(submit: widget.submitRequest),
      ),
    );
    if (!mounted || sent != true) return;
    _reload();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Privacy request sent.')));
  }

  void _reload() {
    final requests = widget.fetchRequests();
    setState(() {
      _requests = requests;
    });
  }

  @override
  Widget build(BuildContext context) => AccountPageScaffold(
    title: 'Your privacy requests',
    closeLabel: 'Close privacy requests',
    children: [
      FutureBuilder<List<Map<String, dynamic>>>(
        future: _requests,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Loading privacy requests',
              ),
            );
          }
          if (snapshot.hasError) {
            return AccountSection(
              children: [
                AccountRow(
                  icon: Icons.error_outline_rounded,
                  title: 'Could not load requests',
                  subtitle: 'Try again',
                  onTap: _reload,
                ),
              ],
            );
          }
          final items = snapshot.data ?? const [];
          if (items.isEmpty) {
            return const AccountSection(
              children: [
                AccountRow(
                  icon: Icons.inbox_outlined,
                  title: 'No requests yet',
                ),
              ],
            );
          }
          return AccountSection(
            title: 'Request history',
            children: [for (final item in items) _RequestRow(item: item)],
          );
        },
      ),
    ],
    footer: FilledButton.icon(
      onPressed: _createRequest,
      icon: const Icon(Icons.add_rounded),
      label: const Text('New request'),
    ),
  );
}

class _PrivacyRequestForm extends StatefulWidget {
  const _PrivacyRequestForm({required this.submit});

  final Future<void> Function(String, String?) submit;

  @override
  State<_PrivacyRequestForm> createState() => _PrivacyRequestFormState();
}

class _PrivacyRequestFormState extends State<_PrivacyRequestForm> {
  final _formKey = GlobalKey<FormState>();
  final _details = TextEditingController();
  String _type = 'access';
  bool _saving = false;
  String? _error;

  bool get _detailsRequired => _type == 'correction' || _type == 'grievance';

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final details = _details.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.submit(_type, details.isEmpty ? null : details);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not send your request. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AccountPageScaffold(
    title: 'New privacy request',
    busy: _saving,
    children: [
      AccountSection(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _type,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Request type',
                    ),
                    items: [
                      for (final entry in _requestTypes.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(
                            entry.value,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value != null)
                              setState(() {
                                _type = value;
                                _error = null;
                              });
                          },
                  ),
                  if (_type == 'erasure')
                    const Text(
                      'Gym Atlas reviews deletion requests and may ask you to verify your identity.',
                    ),
                  TextFormField(
                    controller: _details,
                    enabled: !_saving,
                    minLines: 3,
                    maxLines: 5,
                    maxLength: 2000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: _detailsRequired
                          ? 'Request details'
                          : 'Note (optional)',
                      alignLabelWithHint: true,
                    ),
                    validator: (value) =>
                        _detailsRequired && (value?.trim().isEmpty ?? true)
                        ? 'Please add a short explanation.'
                        : null,
                  ),
                  if (_error case final error?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ],
    footer: FilledButton(
      onPressed: _saving ? null : _send,
      child: Text(_saving ? 'Sending…' : 'Send request'),
    ),
  );
}

class _RequestRow extends StatelessWidget {
  const _RequestRow({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final status = switch (item['status']) {
      'fulfilled' || 'completed' => 'Completed',
      'processing' || 'in_progress' => 'In progress',
      'rejected' || 'cancelled' => 'Closed',
      _ => 'Pending',
    };
    final date = tryParseIndiaDate(item['created_at']?.toString() ?? '');
    final icon = switch (item['type']) {
      'access' => Icons.download_outlined,
      'correction' => Icons.edit_note_rounded,
      'erasure' => Icons.delete_outline_rounded,
      'grievance' => Icons.support_agent_rounded,
      _ => Icons.privacy_tip_outlined,
    };
    return AccountRow(
      icon: icon,
      title: _requestTypes[item['type']] ?? 'Privacy request',
      subtitle: [
        status,
        if (date != null) DateFormat('d MMM yyyy').format(date),
      ].join(' · '),
    );
  }
}
