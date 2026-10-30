import 'package:flutter/material.dart';

import '../../core/models/session_models.dart';
import '../../core/widgets/common_widgets.dart';
import '../../core/user_facing_error.dart';
import 'admin_repository.dart';

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

/// Owner-facing operational screens whose API contracts already exist.
class GymOperationsWorkspace extends StatefulWidget {
  const GymOperationsWorkspace({
    super.key,
    required this.title,
    required this.appUser,
    required this.repository,
  });

  final String title;
  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<GymOperationsWorkspace> createState() => _GymOperationsWorkspaceState();
}

class _GymOperationsWorkspaceState extends State<GymOperationsWorkspace> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _branches = const [];
  Map<String, dynamic> _deviceData = const {};

  int? get _gymId {
    final branchIds = _branches
        .map((branch) => (branch['gym_id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    if (branchIds.length == 1) return branchIds.single;
    return (widget.appUser.gyms.firstOrNull?['id'] as num?)?.toInt();
  }

  String _localDateTimeValue(Object? value) {
    final text = value?.toString() ?? '';
    return text.length >= 16 ? text.substring(0, 16) : text;
  }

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
      final branchPage = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      List<Map<String, dynamic>> items = const [];
      var deviceData = const <String, dynamic>{};
      if (widget.title == 'Events') {
        items = (await widget.repository.fetchGymEvents()).items;
      } else if (widget.title == 'Biometric Devices') {
        deviceData = await widget.repository.fetchBiometricDevices();
        items = (deviceData['devices'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } else {
        final response = await widget.repository.fetchSmartAttendanceHubs();
        items = (response['hubs'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _branches = branchPage.items;
        _items = items;
        _deviceData = deviceData;
      });
    } catch (e) {
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create() async {
    if (widget.title == 'Events') return _editEvent();
    if (widget.title == 'Biometric Devices') return _editDevice();
    return _editHub();
  }

  Future<void> _editEvent([Map<String, dynamic>? event]) async {
    final title = TextEditingController(
      text: event?['title']?.toString() ?? '',
    );
    final starts = TextEditingController(
      text: _localDateTimeValue(event?['starts_at']),
    );
    final ends = TextEditingController(
      text: _localDateTimeValue(event?['ends_at']),
    );
    final category = TextEditingController(
      text: event?['category']?.toString() ?? '',
    );
    final location = TextEditingController(
      text: event?['location_name']?.toString() ?? '',
    );
    final description = TextEditingController(
      text: event?['description']?.toString() ?? '',
    );
    final capacity = TextEditingController(
      text: event?['capacity']?.toString() ?? '',
    );
    var branchId = (event?['branch_id'] as num?)?.toInt();
    var priceType = event?['pricing_type']?.toString() ?? 'free';
    var audience = event?['booking_audience']?.toString() ?? 'gym_members';
    var status = event?['status']?.toString() ?? 'published';
    var waitlist = event?['waitlist_enabled'] == true;
    final ok = await _formDialog(
      'Event details',
      (context, setDialog) => [
        TextField(
          controller: title,
          decoration: const InputDecoration(labelText: 'Event name *'),
        ),
        TextField(
          controller: category,
          decoration: const InputDecoration(labelText: 'Category'),
        ),
        TextField(
          controller: starts,
          decoration: const InputDecoration(
            labelText: 'Starts (YYYY-MM-DDTHH:mm) *',
          ),
        ),
        TextField(
          controller: ends,
          decoration: const InputDecoration(
            labelText: 'Ends (YYYY-MM-DDTHH:mm) *',
          ),
        ),
        TextField(
          controller: location,
          decoration: const InputDecoration(labelText: 'Location'),
        ),
        if (event == null)
          DropdownButtonFormField<int?>(
            initialValue: branchId,
            decoration: const InputDecoration(labelText: 'Branch'),
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('All gym branches'),
              ),
              ..._branches.map(
                (branch) => DropdownMenuItem(
                  value: (branch['id'] as num).toInt(),
                  child: Text(branch['name']?.toString() ?? 'Branch'),
                ),
              ),
            ],
            onChanged: (value) => setDialog(() => branchId = value),
          ),
        TextField(
          controller: capacity,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Capacity (optional)'),
        ),
        DropdownButtonFormField<String>(
          initialValue: priceType,
          decoration: const InputDecoration(labelText: 'Price'),
          items: const [
            DropdownMenuItem(value: 'free', child: Text('Free')),
            DropdownMenuItem(
              value: 'pay_at_venue',
              child: Text('Pay at venue'),
            ),
          ],
          onChanged: (v) => setDialog(() => priceType = v ?? 'free'),
        ),
        DropdownButtonFormField<String>(
          initialValue: audience,
          decoration: const InputDecoration(labelText: 'Who can book'),
          items: const [
            DropdownMenuItem(value: 'gym_members', child: Text('Gym members')),
            DropdownMenuItem(
              value: 'atlas_members',
              child: Text('Atlas members'),
            ),
            DropdownMenuItem(
              value: 'anyone',
              child: Text('Anyone with the link'),
            ),
          ],
          onChanged: (v) => setDialog(() => audience = v ?? 'gym_members'),
        ),
        DropdownButtonFormField<String>(
          initialValue: status,
          decoration: const InputDecoration(labelText: 'Status'),
          items: const [
            DropdownMenuItem(value: 'draft', child: Text('Draft')),
            DropdownMenuItem(value: 'published', child: Text('Published')),
          ],
          onChanged: (v) => setDialog(() => status = v ?? 'published'),
        ),
        SwitchListTile(
          title: const Text('Enable waitlist'),
          value: waitlist,
          onChanged: (v) => setDialog(() => waitlist = v),
        ),
        TextField(
          controller: description,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Description'),
        ),
      ],
    );
    if (ok != true) return;
    final payload = <String, dynamic>{
      'title': title.text.trim(),
      'category': category.text.trim(),
      'starts_at': starts.text.trim(),
      'ends_at': ends.text.trim(),
      'timezone': 'Asia/Kolkata',
      if (event == null && branchId != null) 'branch_id': branchId,
      'location_name': location.text.trim(),
      'capacity': int.tryParse(capacity.text.trim()),
      'pricing_type': priceType,
      'booking_audience': audience,
      'app_visibility': 'hosting_gym',
      'public_booking_enabled': audience == 'anyone',
      'status': status,
      'waitlist_enabled': waitlist,
      'description': description.text.trim(),
    };
    if (priceType == 'pay_at_venue') payload['price_amount'] = 0;
    await _mutate(() async {
      if (event == null) {
        await widget.repository.createGymEvent(payload);
      } else {
        await widget.repository.updateGymEvent(
          (event['id'] as num).toInt(),
          payload,
        );
      }
    });
  }

  Future<void> _editDevice([Map<String, dynamic>? device]) async {
    final adapters =
        (_deviceData['adapters'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final name = TextEditingController(text: device?['name']?.toString() ?? '');
    final serial = TextEditingController(
      text: device?['serial_number']?.toString() ?? '',
    );
    var branchId =
        (device?['branch_id'] as num?)?.toInt() ??
        (_branches.firstOrNull?['id'] as num?)?.toInt();
    var adapter =
        device?['adapter_key']?.toString() ??
        adapters.keys.firstOrNull ??
        'generic_manual';
    final modalities = <String>{
      ...(device?['modalities'] as List? ?? const []).map((e) => e.toString()),
    };
    if (modalities.isEmpty) modalities.add('fingerprint');
    final ok = await _formDialog(
      'Biometric device',
      (context, setDialog) => [
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Device name *'),
        ),
        TextField(
          controller: serial,
          decoration: const InputDecoration(labelText: 'Serial number'),
        ),
        DropdownButtonFormField<int>(
          initialValue: branchId,
          decoration: const InputDecoration(labelText: 'Branch *'),
          items: _branches
              .map(
                (b) => DropdownMenuItem(
                  value: (b['id'] as num).toInt(),
                  child: Text(b['name'].toString()),
                ),
              )
              .toList(),
          onChanged: (v) => setDialog(() => branchId = v),
        ),
        DropdownButtonFormField<String>(
          initialValue: adapters.containsKey(adapter)
              ? adapter
              : adapters.keys.firstOrNull,
          decoration: const InputDecoration(labelText: 'Connector'),
          items: adapters.entries
              .map(
                (e) => DropdownMenuItem(
                  value: e.key,
                  child: Text((e.value as Map)['label']?.toString() ?? e.key),
                ),
              )
              .toList(),
          onChanged: (v) => setDialog(() => adapter = v ?? adapter),
        ),
        Wrap(
          spacing: 8,
          children: ['face', 'fingerprint', 'palm', 'card']
              .map(
                (m) => FilterChip(
                  label: Text(m),
                  selected: modalities.contains(m),
                  onSelected: (v) => setDialog(() {
                    if (v) {
                      modalities.add(m);
                    } else {
                      modalities.remove(m);
                    }
                  }),
                ),
              )
              .toList(),
        ),
      ],
    );
    if (ok != true || branchId == null) return;
    final payload = <String, dynamic>{
      'name': name.text.trim(),
      'branch_id': branchId,
      'serial_number': serial.text.trim(),
      'adapter_key': adapter,
      'modalities': modalities.toList(),
    };
    if (device == null) payload['gym_id'] = _gymId;
    await _mutate(() async {
      if (device == null) {
        final result = await widget.repository.createBiometricDevice(payload);
        await _showSecret(
          result['device_secret']?.toString(),
          'Save this device secret',
        );
      } else {
        await widget.repository.updateBiometricDevice(
          (device['id'] as num).toInt(),
          payload,
        );
      }
    });
  }

  Future<void> _editHub([Map<String, dynamic>? hub]) async {
    final name = TextEditingController(text: hub?['name']?.toString() ?? '');
    final firmware = TextEditingController(
      text: hub?['firmware_version']?.toString() ?? '',
    );
    var branchId = (hub?['branch_id'] as num?)?.toInt();
    var platform = hub?['platform']?.toString() ?? 'android';
    final ok = await _formDialog(
      'Smart Attendance hub',
      (context, setDialog) => [
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Hub name *'),
        ),
        TextField(
          controller: firmware,
          decoration: const InputDecoration(labelText: 'Firmware version'),
        ),
        DropdownButtonFormField<int?>(
          initialValue: branchId,
          decoration: const InputDecoration(labelText: 'Branch'),
          items: [
            const DropdownMenuItem(value: null, child: Text('All branches')),
            ..._branches.map(
              (b) => DropdownMenuItem(
                value: (b['id'] as num).toInt(),
                child: Text(b['name'].toString()),
              ),
            ),
          ],
          onChanged: (v) => setDialog(() => branchId = v),
        ),
        DropdownButtonFormField<String>(
          initialValue: platform,
          decoration: const InputDecoration(labelText: 'Platform'),
          items: const [
            DropdownMenuItem(value: 'android', child: Text('Android')),
            DropdownMenuItem(value: 'esp32', child: Text('ESP32')),
            DropdownMenuItem(
              value: 'ble_hardware',
              child: Text('BLE hardware'),
            ),
          ],
          onChanged: (v) => setDialog(() => platform = v ?? 'android'),
        ),
      ],
    );
    if (ok != true) return;
    final payload = {
      'name': name.text.trim(),
      'branch_id': branchId,
      'platform': platform,
      'firmware_version': firmware.text.trim(),
    };
    await _mutate(() async {
      if (hub == null) {
        final result = await widget.repository.createSmartAttendanceHub(
          payload,
        );
        await _showSecret(
          result['device_secret']?.toString(),
          'Save this hub secret',
        );
      } else {
        await widget.repository.updateSmartAttendanceHub(
          (hub['id'] as num).toInt(),
          payload,
        );
      }
    });
  }

  Future<bool?> _formDialog(
    String title,
    List<Widget> Function(BuildContext, StateSetter) fields,
  ) => showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialog) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: fields(context, setDialog)
                  .map(
                    (w) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: w,
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );

  Future<void> _showSecret(String? secret, String title) async {
    if (secret == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SelectableText(secret),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _mutate(Future<void> Function() action) async {
    setState(() => _saving = true);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        PremiumCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _description,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _create,
                icon: const Icon(Icons.add),
                label: const Text('New'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: AsyncStateView(
            isLoading: _loading,
            error: _error,
            onRetry: _load,
            isEmpty: !_loading && _items.isEmpty,
            emptyTitle: 'Nothing here yet',
            emptyMessage: 'Add the first ${widget.title.toLowerCase()} record.',
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                itemCount: _items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) => _recordCard(_items[index]),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String get _description => switch (widget.title) {
    'Events' => 'Create gym events and manage reservations.',
    'Biometric Devices' => 'Connect and maintain member check-in terminals.',
    _ => 'Manage attendance hubs assigned to your branches.',
  };

  Widget _recordCard(Map<String, dynamic> item) {
    final subtitle = widget.title == 'Events'
        ? '${item['starts_at'] ?? ''} · ${item['reserved_count'] ?? 0} booked'
        : '${item['branch_name'] ?? item['branch']?['name'] ?? 'All branches'} · ${item['status'] ?? (item['is_active'] == true ? 'Active' : 'Disabled')}';
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item['title']?.toString() ??
                      item['name']?.toString() ??
                      'Record',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (action) => _handleAction(action, item),
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (widget.title == 'Events')
                    const PopupMenuItem(
                      value: 'roster',
                      child: Text('View bookings'),
                    ),
                  if (widget.title == 'Events' && item['status'] == 'published')
                    const PopupMenuItem(
                      value: 'cancel',
                      child: Text('Cancel event'),
                    ),
                  if (widget.title == 'Smart Attendance')
                    const PopupMenuItem(
                      value: 'toggle',
                      child: Text('Enable / disable'),
                    ),
                  if (widget.title == 'Smart Attendance')
                    const PopupMenuItem(
                      value: 'rotate',
                      child: Text('Rotate secret'),
                    ),
                  if (widget.title == 'Biometric Devices')
                    const PopupMenuItem(
                      value: 'toggle',
                      child: Text('Enable / disable'),
                    ),
                  if (widget.title == 'Biometric Devices')
                    const PopupMenuItem(
                      value: 'test',
                      child: Text('Test connection'),
                    ),
                  if (widget.title == 'Biometric Devices')
                    const PopupMenuItem(
                      value: 'rotate',
                      child: Text('Rotate secret'),
                    ),
                ],
              ),
            ],
          ),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          if (widget.title == 'Events' && item['description'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                item['description'].toString(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (widget.title == 'Smart Attendance' &&
              item['last_seen_at'] != null)
            Text(
              'Last seen ${item['last_seen_at']}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
        ],
      ),
    );
  }

  Future<void> _handleAction(String action, Map<String, dynamic> item) async {
    final id = (item['id'] as num?)?.toInt();
    if (id == null) {
      return;
    }
    if (action == 'edit') {
      return widget.title == 'Events'
          ? _editEvent(item)
          : widget.title == 'Biometric Devices'
          ? _editDevice(item)
          : _editHub(item);
    }
    if (action == 'roster') return _showRoster(id);
    if (action == 'cancel') {
      final reason = TextEditingController();
      final ok = await _formDialog(
        'Cancel event',
        (context, _) => [
          TextField(
            controller: reason,
            decoration: const InputDecoration(labelText: 'Reason *'),
          ),
        ],
      );
      if (ok == true) {
        await _mutate(
          () =>
              widget.repository.cancelGymEvent(id, reason: reason.text.trim()),
        );
      }
    }
    if (action == 'toggle') {
      await _mutate(
        () => widget.title == 'Smart Attendance'
            ? widget.repository.toggleSmartAttendanceHub(id)
            : widget.repository.toggleBiometricDevice(id),
      );
    }
    if (action == 'rotate') {
      await _mutate(() async {
        final result = widget.title == 'Smart Attendance'
            ? await widget.repository.rotateSmartAttendanceHubSecret(id)
            : await widget.repository.rotateBiometricDeviceSecret(id);
        await _showSecret(
          result['device_secret']?.toString(),
          'Save the new device secret',
        );
      });
    }
    if (action == 'test') {
      await _mutate(() async {
        final result = await widget.repository.testBiometricDeviceConnection(
          id,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                result['message']?.toString() ?? 'Connection test finished.',
              ),
            ),
          );
        }
      });
    }
  }

  Future<void> _showRoster(int eventId) async {
    try {
      final roster = await widget.repository.fetchGymEventRoster(eventId);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Event bookings',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              ...roster.map(
                (booking) => ListTile(
                  title: Text(
                    booking['attendee_name']?.toString() ?? 'Attendee',
                  ),
                  subtitle: Text(booking['status']?.toString() ?? ''),
                  trailing: PopupMenuButton<String>(
                    onSelected: (status) => _mutate(
                      () => widget.repository.updateGymEventAttendance(
                        eventId,
                        (booking['id'] as num).toInt(),
                        status: status,
                      ),
                    ),
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'attended',
                        child: Text('Mark attended'),
                      ),
                      PopupMenuItem(
                        value: 'no_show',
                        child: Text('Mark no-show'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
      }
    }
  }
}
