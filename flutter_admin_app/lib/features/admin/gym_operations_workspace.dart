import 'package:gym_flutter_core/india_time.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_file_export.dart';
import 'admin_metric_strip.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'biometric_enrollment_sheet.dart';
import 'gym_media_manager.dart';
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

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
  bool _loadingMore = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _branches = const [];
  Map<String, dynamic> _deviceData = const {};
  List<Map<String, dynamic>> _eventHosts = const [];
  Map<String, dynamic> _eventSummary = const {};
  int _eventPage = 1;
  int _eventLastPage = 1;
  int? _eventTotal;
  final _search = TextEditingController();
  int _tab = 0;
  int _loadRequest = 0;

  int? _asInt(Object? raw) {
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  int? get _gymId {
    if (widget.repository.activeGymId != null) {
      return widget.repository.activeGymId;
    }
    final branchIds = _branches
        .map((branch) => (branch['gym_id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    if (branchIds.length == 1) return branchIds.single;
    return (widget.appUser.gyms.firstOrNull?['id'] as num?)?.toInt();
  }

  bool get _hasMoreEvents =>
      widget.title == 'Events' && _eventPage < _eventLastPage;

  List<Map<String, dynamic>> get _recentBiometricEvents =>
      (_deviceData['recent_events'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();

  String _localDateTimeValue(Object? value) {
    final wall = tryParseIndiaDate(value?.toString() ?? '');
    return wall == null ? '' : DateFormat("yyyy-MM-dd'T'HH:mm").format(wall);
  }

  Future<void> _pickEventDateTime(
    BuildContext context,
    TextEditingController controller,
    StateSetter setSheet, {
    DateTime? minDate,
  }) async {
    final now = indiaNow();
    final existing = tryParseIndiaDate(controller.text.trim());
    final firstDate = minDate != null
        ? DateTime(minDate.year, minDate.month, minDate.day)
        : DateTime(2020, 1, 1);
    final rawInitial = existing ?? minDate ?? now.add(const Duration(hours: 1));
    final initialDate = rawInitial.isBefore(firstDate) ? firstDate : rawInitial;
    final pickedDate = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: DateTime(now.year + 5, 12, 31),
    );
    if (pickedDate == null || !context.mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(rawInitial),
    );
    if (pickedTime == null || !context.mounted) return;
    final combined = indiaDateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    setSheet(() {
      controller.text = DateFormat("yyyy-MM-dd'T'HH:mm").format(combined);
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant GymOperationsWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title) {
      _eventPage = 1;
      _eventLastPage = 1;
      _eventTotal = null;
      _tab = 0;
      _search.clear();
      _items = const [];
      _deviceData = const {};
      _eventSummary = const {};
      _load();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = true}) async {
    if (!reset && (_loading || _loadingMore || !_hasMoreEvents)) return;
    final request = ++_loadRequest;
    final requestedPage = reset ? 1 : _eventPage + 1;
    final title = widget.title;
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _loadingMore = false;
      });
    } else {
      setState(() {
        _loadingMore = true;
        _error = null;
      });
    }
    try {
      final branchPage = reset
          ? await widget.repository.fetchCollection(
              '/gym/branches',
              perPage: 100,
            )
          : null;
      List<Map<String, dynamic>> items = const [];
      var deviceData = const <String, dynamic>{};
      var eventHosts = _eventHosts;
      var eventSummary = _eventSummary;
      var eventTotal = _eventTotal;
      var currentPage = _eventPage;
      var lastPage = _eventLastPage;

      if (title == 'Events') {
        final response = await widget.repository.fetchGymEventsWithMeta(
          page: requestedPage,
        );
        final page =
            response['page'] as PaginatedResponse<Map<String, dynamic>>;
        items = reset ? page.items : [..._items, ...page.items];
        currentPage = page.currentPage;
        eventTotal = page.total;
        lastPage = page.lastPage;
        eventHosts =
            (response['hosts'] as List<Map<String, dynamic>>? ?? const []);
        eventSummary = Map<String, dynamic>.from(
          response['summary'] as Map? ?? const {},
        );
      } else if (title == 'Biometric Devices') {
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
      if (!mounted || request != _loadRequest) return;
      setState(() {
        if (branchPage != null) _branches = branchPage.items;
        _items = items;
        _deviceData = deviceData;
        _eventHosts = eventHosts;
        _eventSummary = eventSummary;
        _eventPage = currentPage;
        _eventTotal = eventTotal;
        _eventLastPage = lastPage;
      });
    } catch (e) {
      if (mounted && request == _loadRequest) {
        setState(() => _error = userFacingError(e));
      }
    } finally {
      if (mounted && request == _loadRequest) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _create() async {
    if (widget.title == 'Events') return _editEvent();
    if (widget.title == 'Biometric Devices') return _editDevice();
    return _editHub();
  }

  Future<void> _editEvent([Map<String, dynamic>? event]) async {
    final eventTimezone = indiaTimeZone;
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
    final priceAmount = TextEditingController(
      text: event?['price_amount']?.toString() ?? '',
    );
    var branchId = _asInt(
      event?['branch_id'] ?? (event?['branch'] as Map?)?['id'],
    );
    var hostUserId = _asInt(
      event?['host_user_id'] ?? (event?['host'] as Map?)?['id'],
    );
    var priceType = event?['pricing_type']?.toString() ?? 'free';
    var audience = event?['booking_audience']?.toString() ?? 'gym_members';
    var appVisibility = event?['app_visibility']?.toString() ?? 'hosting_gym';
    if (!const {'hosting_gym', 'link_only'}.contains(appVisibility)) {
      appVisibility = 'hosting_gym';
    }
    if (appVisibility == 'link_only' && audience == 'gym_members') {
      audience = 'atlas_members';
    }
    final isAlreadyPublished =
        (event?['status']?.toString() ?? '').toLowerCase() == 'published';
    var status = isAlreadyPublished
        ? 'published'
        : (event?['status']?.toString() ?? 'published');
    if (!const {'draft', 'published'}.contains(status)) {
      status = 'published';
    }
    var waitlist = event?['waitlist_enabled'] == true;
    final existingCoverUrl =
        (event?['cover_image_url'] ?? event?['cover_url'] ?? '')
            .toString()
            .trim();
    Uint8List? coverBytes;
    var removeCoverImage = false;
    final photoPicker = AdminPhotoPicker();

    final ok = await _formSheet(
      event == null ? 'Create Event' : 'Edit Event',
      '',
      Icons.event_available_rounded,
      (context, setSheet) => [
        _operationSection('Event details', [
          TextField(
            controller: title,
            decoration: const InputDecoration(labelText: 'Event name *'),
          ),
          TextField(
            controller: category,
            decoration: const InputDecoration(labelText: 'Category'),
          ),
          TextField(
            controller: description,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
        ]),
        _operationSection('Schedule and venue', [
          TextField(
            controller: starts,
            readOnly: true,
            onTap: () => _pickEventDateTime(context, starts, setSheet),
            decoration: InputDecoration(
              labelText: 'Starts ($eventTimezone) *',
              hintText: 'Tap to choose date & time',
              suffixIcon: IconButton(
                tooltip: 'Pick start date & time',
                icon: const Icon(Icons.schedule_rounded),
                onPressed: () => _pickEventDateTime(context, starts, setSheet),
              ),
            ),
          ),
          TextField(
            controller: ends,
            readOnly: true,
            onTap: () => _pickEventDateTime(
              context,
              ends,
              setSheet,
              minDate: tryParseIndiaDate(starts.text.trim()),
            ),
            decoration: InputDecoration(
              labelText: 'Ends ($eventTimezone) *',
              hintText: 'Tap to choose date & time',
              suffixIcon: IconButton(
                tooltip: 'Pick end date & time',
                icon: const Icon(Icons.event_rounded),
                onPressed: () => _pickEventDateTime(
                  context,
                  ends,
                  setSheet,
                  minDate: tryParseIndiaDate(starts.text.trim()),
                ),
              ),
            ),
          ),
          TextField(
            controller: location,
            decoration: const InputDecoration(labelText: 'Location'),
          ),
          DropdownButtonFormField<int?>(
            initialValue: _branches.any((b) => _asInt(b['id']) == branchId)
                ? branchId
                : null,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: event != null ? 'Branch (locked)' : 'Branch',
            ),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('All gym branches'),
              ),
              ..._branches.map(
                (branch) => DropdownMenuItem<int?>(
                  value: (branch['id'] as num).toInt(),
                  child: Text(branch['name']?.toString() ?? 'Branch'),
                ),
              ),
            ],
            onChanged: event != null
                ? null
                : (value) => setSheet(() => branchId = value),
          ),
          DropdownButtonFormField<int?>(
            initialValue:
                _eventHosts.any(
                  (h) => _asInt(h['user_id'] ?? h['id']) == hostUserId,
                )
                ? hostUserId
                : null,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Host trainer (optional)',
            ),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('No specific host'),
              ),
              ..._eventHosts.map((host) {
                final uid = _asInt(host['user_id'] ?? host['id']);
                if (uid == null) return null;
                return DropdownMenuItem<int?>(
                  value: uid,
                  child: Text(host['name']?.toString() ?? 'Trainer'),
                );
              }).whereType<DropdownMenuItem<int?>>(),
            ],
            onChanged: (value) => setSheet(() => hostUserId = value),
          ),
        ]),
        _operationSection('Bookings and visibility', [
          TextField(
            controller: capacity,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Capacity (optional)'),
          ),
          DropdownButtonFormField<String>(
            initialValue: priceType,
            decoration: const InputDecoration(labelText: 'Pricing'),
            items: const [
              DropdownMenuItem(value: 'free', child: Text('Free')),
              DropdownMenuItem(
                value: 'pay_at_venue',
                child: Text('Pay at venue'),
              ),
            ],
            onChanged: (v) => setSheet(() => priceType = v ?? 'free'),
          ),
          if (priceType == 'pay_at_venue')
            TextField(
              controller: priceAmount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Venue price amount (Rs) *',
              ),
            ),
          DropdownButtonFormField<String>(
            key: ValueKey<String>('event_audience_$audience'),
            initialValue: audience,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Who can book'),
            items: const [
              DropdownMenuItem(
                value: 'gym_members',
                child: Text('Gym members'),
              ),
              DropdownMenuItem(
                value: 'atlas_members',
                child: Text('Atlas members'),
              ),
              DropdownMenuItem(
                value: 'anyone',
                child: Text('Anyone with the link'),
              ),
            ],
            onChanged: (v) => setSheet(() {
              audience = v ?? 'gym_members';
              if (appVisibility == 'link_only' && audience == 'gym_members') {
                audience = 'atlas_members';
              }
            }),
          ),
          DropdownButtonFormField<String>(
            key: ValueKey<String>('event_visibility_$appVisibility'),
            initialValue: appVisibility,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'App visibility'),
            items: const [
              DropdownMenuItem(
                value: 'hosting_gym',
                child: Text('Hosting gym members'),
              ),
              DropdownMenuItem(
                value: 'link_only',
                child: Text('Link / QR only'),
              ),
            ],
            onChanged: (v) => setSheet(() {
              appVisibility = v ?? 'hosting_gym';
              if (appVisibility == 'link_only' && audience == 'gym_members') {
                audience = 'atlas_members';
              }
            }),
          ),
          DropdownButtonFormField<String>(
            initialValue: status,
            decoration: InputDecoration(
              labelText: isAlreadyPublished ? 'Status (published)' : 'Status',
            ),
            items: [
              if (!isAlreadyPublished)
                const DropdownMenuItem(value: 'draft', child: Text('Draft')),
              const DropdownMenuItem(
                value: 'published',
                child: Text('Published'),
              ),
            ],
            onChanged: isAlreadyPublished
                ? null
                : (v) => setSheet(() => status = v ?? 'published'),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable waitlist'),
            value: waitlist,
            onChanged: (v) => setSheet(() => waitlist = v),
          ),
        ]),
        _operationSection('Cover photo', [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 136,
                  width: double.infinity,
                  color: AppColors.surfaceMuted,
                  child: coverBytes != null
                      ? Image.memory(coverBytes!, fit: BoxFit.cover)
                      : (existingCoverUrl.isNotEmpty && !removeCoverImage)
                      ? CachedNetworkImage(
                          imageUrl: existingCoverUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined),
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.image_outlined,
                              size: 28,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Landscape cover photo (min 600x300)',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await photoPicker.pickOne(
                        source: ImageSource.gallery,
                        maxDimension: 1800,
                      );
                      if (picked == null || !context.mounted) return;
                      setSheet(() {
                        coverBytes = picked;
                        removeCoverImage = false;
                      });
                    },
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: Text(
                      coverBytes != null || existingCoverUrl.isNotEmpty
                          ? 'Change cover'
                          : 'Upload cover',
                    ),
                  ),
                  if (coverBytes != null)
                    TextButton.icon(
                      onPressed: () => setSheet(() => coverBytes = null),
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      label: const Text('Clear selection'),
                    ),
                ],
              ),
              if (event != null &&
                  existingCoverUrl.isNotEmpty &&
                  coverBytes == null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remove cover image'),
                  value: removeCoverImage,
                  onChanged: (v) =>
                      setSheet(() => removeCoverImage = v ?? false),
                ),
            ],
          ),
        ]),
      ],
      validate: () {
        if (title.text.trim().isEmpty) {
          return 'Enter an event name.';
        }
        final startDt = tryParseIndiaDate(starts.text.trim());
        if (startDt == null) {
          return 'Select a valid start date and time.';
        }
        final endDt = tryParseIndiaDate(ends.text.trim());
        if (endDt == null) {
          return 'Select a valid end date and time.';
        }
        if (!endDt.isAfter(startDt)) {
          return 'End date and time must be after the start time.';
        }
        final capText = capacity.text.trim();
        if (capText.isNotEmpty) {
          final parsedCap = int.tryParse(capText);
          if (parsedCap == null || parsedCap < 1 || parsedCap > 100000) {
            return 'Capacity must be a whole number between 1 and 100,000.';
          }
        }
        if (priceType == 'pay_at_venue') {
          final parsedPrice = double.tryParse(priceAmount.text.trim());
          if (parsedPrice == null || parsedPrice < 0) {
            return 'Enter a valid venue price amount (0 or greater).';
          }
        }
        return null;
      },
      saveLabel: event == null ? 'Create event' : 'Save changes',
      controllers: [
        title,
        starts,
        ends,
        category,
        location,
        description,
        capacity,
        priceAmount,
      ],
    );
    if (ok != true) return;
    final payload = <String, dynamic>{
      'title': title.text.trim(),
      'category': category.text.trim(),
      'starts_at': starts.text.trim(),
      'ends_at': ends.text.trim(),
      'timezone': eventTimezone,
      'branch_id': branchId,
      'host_user_id': hostUserId,
      'location_name': location.text.trim(),
      'capacity': int.tryParse(capacity.text.trim()),
      'pricing_type': priceType,
      'booking_audience': audience,
      'app_visibility': appVisibility,
      'public_booking_enabled': audience == 'anyone',
      'status': status,
      'waitlist_enabled': waitlist,
      'description': description.text.trim(),
    };
    if (priceType == 'pay_at_venue') {
      payload['price_amount'] = double.parse(priceAmount.text.trim());
    }
    await _mutate(() async {
      if (event == null) {
        await widget.repository.createGymEvent(payload, coverBytes: coverBytes);
      } else {
        await widget.repository.updateGymEvent(
          (event['id'] as num).toInt(),
          payload,
          coverBytes: coverBytes,
          removeCoverImage: coverBytes == null && removeCoverImage,
        );
      }
    });
  }

  Future<void> _editDevice([Map<String, dynamic>? device]) async {
    final adapters =
        (_deviceData['adapters'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    List<String> allowedModalitiesFor(String adapterKey) {
      final raw = (adapters[adapterKey] as Map?)?['modalities'];
      if (raw is List) {
        final list = raw
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (list.isNotEmpty) return list;
      }
      return const ['face', 'fingerprint', 'palm', 'card'];
    }

    final existingConfig = Map<String, dynamic>.from(
      device?['configuration'] as Map? ?? const {},
    );
    final vendor = TextEditingController(text: device?['vendor']?.toString());
    final model = TextEditingController(text: device?['model']?.toString());
    final firmware = TextEditingController(
      text: device?['firmware_version']?.toString(),
    );
    final host = TextEditingController(
      text: existingConfig['host']?.toString(),
    );
    final port = TextEditingController(
      text: existingConfig['port']?.toString(),
    );
    final webhookPassword = TextEditingController();
    var encrypted =
        device == null || existingConfig['webhook_encryption_enabled'] == true;
    var credentials = <String, dynamic>{};
    final name = TextEditingController(text: device?['name']?.toString() ?? '');
    final serial = TextEditingController(
      text: device?['serial_number']?.toString() ?? '',
    );
    final serverUrl = TextEditingController(
      text: existingConfig['server_url']?.toString() ?? '',
    );
    final username = TextEditingController(
      text: existingConfig['username']?.toString() ?? '',
    );
    final password = TextEditingController();
    final locationCode = TextEditingController(
      text: existingConfig['location_code']?.toString() ?? '',
    );
    var branchId =
        (device?['branch_id'] as num?)?.toInt() ??
        (_branches.firstOrNull?['id'] as num?)?.toInt();
    var adapter =
        device?['adapter_key']?.toString() ??
        (adapters.containsKey('generic_manual')
            ? 'generic_manual'
            : (adapters.keys.firstOrNull ?? 'generic_manual'));
    final modalities = <String>{
      ...(device?['modalities'] as List? ?? const []).map((e) => e.toString()),
    };
    final initialAllowed = allowedModalitiesFor(adapter);
    modalities.removeWhere((m) => !initialAllowed.contains(m));
    if (modalities.isEmpty) {
      modalities.add(
        initialAllowed.contains('fingerprint')
            ? 'fingerprint'
            : initialAllowed.first,
      );
    }

    final ok = await _formSheet(
      device == null ? 'Connect Biometric Device' : 'Edit Biometric Device',
      'Register the terminal, then configure its connector using the setup details.',
      Icons.fingerprint_rounded,
      (context, setSheet) {
        final allowedModalities = allowedModalitiesFor(adapter);
        return [
          _operationSection('Device details', [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Device name *'),
            ),
            TextField(
              controller: vendor,
              decoration: const InputDecoration(labelText: 'Vendor override'),
            ),
            TextField(
              controller: model,
              decoration: const InputDecoration(labelText: 'Exact model'),
            ),
            TextField(
              controller: firmware,
              decoration: const InputDecoration(labelText: 'Firmware version'),
            ),
            TextField(
              controller: serial,
              decoration: InputDecoration(
                labelText: adapter == 'essl_ebioserver'
                    ? 'Serial number *'
                    : 'Serial number',
              ),
            ),
            DropdownButtonFormField<int>(
              initialValue: _branches.any((b) => _asInt(b['id']) == branchId)
                  ? branchId
                  : null,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: device != null ? 'Branch (locked)' : 'Branch *',
              ),
              items: _branches
                  .map(
                    (b) => DropdownMenuItem(
                      value: (b['id'] as num).toInt(),
                      child: Text(b['name'].toString()),
                    ),
                  )
                  .toList(),
              onChanged: device != null
                  ? null
                  : (v) => setSheet(() => branchId = v),
            ),
          ]),
          _operationSection('Connection settings', [
            if (adapters.isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: adapters.containsKey(adapter)
                    ? adapter
                    : (adapters.containsKey('generic_manual')
                          ? 'generic_manual'
                          : adapters.keys.firstOrNull),
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: device != null
                      ? 'Connector (locked)'
                      : 'Connector',
                ),
                items: adapters.entries
                    .map(
                      (e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(
                          (e.value as Map)['label']?.toString() ?? e.key,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: device != null
                    ? null
                    : (v) => setSheet(() {
                        adapter = v ?? adapter;
                        final nextAllowed = allowedModalitiesFor(adapter);
                        modalities.removeWhere((m) => !nextAllowed.contains(m));
                        if (modalities.isEmpty) {
                          modalities.add(nextAllowed.first);
                        }
                      }),
              ),
            if ((adapters[adapter] as Map?)?['instructions']
                case final String instructions)
              Text(instructions),
            if (adapter != 'essl_ebioserver') ...[
              TextField(
                controller: host,
                decoration: const InputDecoration(labelText: 'LAN host or IP'),
              ),
              TextField(
                controller: port,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Port'),
              ),
            ],
            TextField(
              controller: serverUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Connector server URL',
                hintText: 'https://vendor.example.com/Webservice.asmx',
              ),
            ),
            TextField(
              controller: username,
              decoration: const InputDecoration(labelText: 'API username'),
            ),
            TextField(
              controller: password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: device == null
                    ? 'API password'
                    : 'API password (leave blank to keep current)',
              ),
            ),
            if (adapter == 'essl_ebioserver') ...[
              TextField(
                controller: locationCode,
                decoration: const InputDecoration(
                  labelText: 'eBioServer location code *',
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Encrypt webhook payloads'),
                value: encrypted,
                onChanged: (value) => setSheet(() => encrypted = value),
              ),
              if (encrypted)
                TextField(
                  controller: webhookPassword,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Webhook AES password',
                    helperText: device == null
                        ? 'Leave blank to generate one'
                        : 'Leave blank to keep the saved password',
                  ),
                ),
            ],
          ]),
          _operationSection('Scan types', [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: allowedModalities
                  .map(
                    (m) => FilterChip(
                      label: Text(m),
                      selected: modalities.contains(m),
                      onSelected: (v) => setSheet(() {
                        if (v) {
                          modalities.add(m);
                        } else if (modalities.length > 1) {
                          modalities.remove(m);
                        }
                      }),
                    ),
                  )
                  .toList(),
            ),
          ]),
        ];
      },
      validate: () {
        if (name.text.trim().isEmpty) {
          return 'Enter a device name.';
        }
        if (branchId == null) {
          return 'Select a branch.';
        }
        if (modalities.isEmpty) {
          return 'Select at least one modality.';
        }
        final portNumber = int.tryParse(port.text.trim());
        if (adapter != 'essl_ebioserver' &&
            port.text.trim().isNotEmpty &&
            (portNumber == null || portNumber < 1 || portNumber > 65535)) {
          return 'Enter a port from 1 to 65535.';
        }
        if (adapter == 'essl_ebioserver') {
          if (encrypted &&
              webhookPassword.text.isNotEmpty &&
              webhookPassword.text.length != 32) {
            return 'Enter a 32-character webhook AES password.';
          }
          if (serial.text.trim().isEmpty) {
            return 'Serial number is required for eSSL eBioServer.';
          }
          final url = serverUrl.text.trim();
          if (url.isEmpty || !url.toLowerCase().startsWith('https://')) {
            return 'Enter a public HTTPS eBioServer URL.';
          }
          if (username.text.trim().isEmpty) {
            return 'eBioServer username is required.';
          }
          if (device == null && password.text.trim().isEmpty) {
            return 'eBioServer password is required.';
          }
          if (locationCode.text.trim().isEmpty) {
            return 'eBioServer location code is required.';
          }
        }
        return null;
      },
      saveLabel: device == null ? 'Connect device' : 'Save changes',
      controllers: [
        name,
        vendor,
        model,
        firmware,
        serial,
        host,
        port,
        serverUrl,
        username,
        password,
        locationCode,
        webhookPassword,
      ],
      onSave: () async {
        final resolvedVendor = [
          vendor.text.trim(),
          (adapters[adapter] as Map?)?['vendor']?.toString() ?? '',
          'Generic',
        ].firstWhere((value) => value.isNotEmpty);
        final payload = <String, dynamic>{
          'name': name.text.trim(),
          'vendor': resolvedVendor,
          'model': model.text.trim().isEmpty ? null : model.text.trim(),
          'firmware_version': firmware.text.trim().isEmpty
              ? null
              : firmware.text.trim(),
          'serial_number': serial.text.trim().isEmpty
              ? null
              : serial.text.trim(),
          'modalities': modalities.toList(),
          'configuration': <String, dynamic>{
            if (host.text.trim().isNotEmpty && adapter != 'essl_ebioserver')
              'host': host.text.trim(),
            if (port.text.trim().isNotEmpty && adapter != 'essl_ebioserver')
              'port': int.parse(port.text.trim()),
            if (serverUrl.text.trim().isNotEmpty)
              'server_url': serverUrl.text.trim(),
            if (username.text.trim().isNotEmpty)
              'username': username.text.trim(),
            if (password.text.isNotEmpty) 'password': password.text,
            if (adapter == 'essl_ebioserver') ...{
              'location_code': locationCode.text.trim(),
              'webhook_encryption_enabled': encrypted,
              if (encrypted && webhookPassword.text.isNotEmpty)
                'webhook_encryption_password': webhookPassword.text,
            },
          },
        };
        if (device == null) {
          credentials = await widget.repository.createBiometricDevice({
            ...payload,
            'gym_id': _gymId,
            'branch_id': branchId,
            'adapter_key': adapter,
          });
        } else {
          await widget.repository.updateBiometricDevice(
            _asInt(device['id'])!,
            payload,
          );
        }
      },
    );
    if (ok != true || !mounted) return;
    if (device == null) await _showDeviceSetup(credentials);
    if (mounted) await _load();
  }

  Future<void> _showDeviceSetup(Map<String, dynamic> data) async {
    final device = Map<String, dynamic>.from(data['device'] as Map? ?? data);
    final setup = Map<String, dynamic>.from(
      device['setup'] as Map? ?? const {},
    );
    final instructions = _deviceData['device_instructions'] as Map?;
    final adapter =
        (_deviceData['adapters'] as Map?)?[device['adapter_key']] as Map?;
    final guide = instructions?['${device['id']}'] ?? adapter?['instructions'];
    final secret = data['device_secret'];
    final webhook = data['ebioserver_webhook_url'];
    final fields = <String, Object?>{
      if (webhook != null) 'eBioServer webhook URL': webhook,
      if (webhook == null) 'Device token (X-GymAtlas-Device-Token)': secret,
      'Webhook AES password': data['ebioserver_webhook_encryption_password'],
      if (webhook == null)
        'Webhook URL template': setup['webhook_url_template'],
      'Event endpoint':
          setup['event_endpoint'] ??
          (webhook == null ? data['event_endpoint'] : null),
      'Heartbeat endpoint': setup['heartbeat_endpoint'],
      'Commands endpoint': setup['commands_endpoint'],
      'Device UUID': device['uuid'],
    };
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => MemberTaskSheet(
        title: 'Device setup',
        sections: [
          if (secret != null)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Copy the credentials now. They are shown only once.',
              ),
            ),
          if (guide != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(guide.toString()),
            ),
          for (final field in fields.entries.where(
            (field) => field.value != null,
          ))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MemberSheetPanel(
                title: field.key,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(field.value.toString()),
                    TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: field.value.toString()),
                        );
                        if (sheetContext.mounted) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            SnackBar(content: Text('${field.key} copied.')),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy_outlined),
                      label: Text('Copy ${field.key}'),
                    ),
                  ],
                ),
              ),
            ),
        ],
        footer: GradientButton(
          label: 'Done',
          onPressed: () => Navigator.pop(sheetContext),
        ),
      ),
    );
  }

  Future<void> _selectMemberForDevice(Map<String, dynamic> device) async {
    final deviceId = _asInt(device['id']);
    if (deviceId == null) return;
    Future<PaginatedResponse<AttendanceMember>> load() =>
        widget.repository.fetchCollection(
          '/gym/members',
          perPage: 100,
          queryParameters: {'branch_id': _asInt(device['branch_id'])},
        );
    var request = load();
    final memberId = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => AttendanceSheetFrame(
          title: 'Select member for terminal',
          child: FutureBuilder<PaginatedResponse<AttendanceMember>>(
            future: request,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LoadingState(label: 'Loading branch members…');
              }
              if (snapshot.hasError) {
                return ErrorState(
                  message: userFacingError(snapshot.error!),
                  onRetry: () => update(() => request = load()),
                );
              }
              return AttendanceMemberList(
                members: snapshot.data?.items ?? const [],
                onSelected: (member) => Navigator.pop(
                  sheetContext,
                  attendanceRecordId(member['id']),
                ),
              );
            },
          ),
        ),
      ),
    );
    if (!mounted || memberId == null) return;
    await showMemberBiometricEnrollment(
      context,
      repository: widget.repository,
      memberId: memberId,
      deviceId: deviceId,
    );
    if (mounted) await _load();
  }

  Future<void> _editHub([Map<String, dynamic>? hub]) async {
    final name = TextEditingController(text: hub?['name']?.toString() ?? '');
    final firmware = TextEditingController(
      text: hub?['firmware_version']?.toString() ?? '',
    );
    var branchId = (hub?['branch_id'] as num?)?.toInt();
    var platform = hub?['platform']?.toString() ?? 'android';
    final ok = await _formSheet(
      hub == null ? 'New Smart Attendance Hub' : 'Edit Smart Attendance Hub',
      'Register BLE or kiosk check-in hardware for your branches.',
      Icons.hub_rounded,
      (context, setSheet) => [
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Hub name *'),
        ),
        TextField(
          controller: firmware,
          decoration: const InputDecoration(labelText: 'Firmware version'),
        ),
        DropdownButtonFormField<int?>(
          initialValue: _branches.any((b) => _asInt(b['id']) == branchId)
              ? branchId
              : null,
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
          onChanged: (v) => setSheet(() => branchId = v),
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
          onChanged: (v) => setSheet(() => platform = v ?? 'android'),
        ),
      ],
      validate: () => name.text.trim().isEmpty ? 'Enter a hub name.' : null,
      controllers: [name, firmware],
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

  Future<bool?> _formSheet(
    String title,
    String subtitle,
    IconData icon,
    List<Widget> Function(BuildContext, StateSetter) fields, {
    String? Function()? validate,
    String saveLabel = 'Save changes',
    List<ChangeNotifier> controllers = const [],
    Future<void> Function()? onSave,
  }) {
    if (_isEvents || _isDevices) {
      return _operationTaskSheet(
        title,
        subtitle,
        fields,
        validate,
        controllers,
        saveLabel,
        onSave,
      );
    }
    String? validationError;
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: controllers,
        child: StatefulBuilder(
          builder: (context, setSheet) => FitModalSurface(
            title: title,
            subtitle: subtitle,
            icon: icon,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.80,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ...fields(context, setSheet).map(
                      (w) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: w,
                      ),
                    ),
                    if (validationError != null) ...[
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.error.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          validationError!,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppColors.error),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(sheetContext, false),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: GradientButton(
                            label: 'Save',
                            icon: Icons.check_rounded,
                            onPressed: () {
                              final err = validate?.call();
                              if (err != null) {
                                setSheet(() => validationError = err);
                                return;
                              }
                              Navigator.pop(sheetContext, true);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _operationSection(String title, List<Widget> fields) =>
      MemberSheetPanel(
        title: title,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: fields,
          ),
        ),
      );

  Future<bool?> _operationTaskSheet(
    String title,
    String subtitle,
    List<Widget> Function(BuildContext, StateSetter) fields,
    String? Function()? validate,
    List<ChangeNotifier> controllers,
    String saveLabel,
    Future<void> Function()? onSave,
  ) {
    String? error;
    var saving = false;
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      isDismissible: onSave == null,
      enableDrag: onSave == null,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: controllers,
        child: StatefulBuilder(
          builder: (context, update) => MemberTaskSheet(
            title: title,
            busy: saving,
            sections: [
              if (subtitle.isNotEmpty) ...[
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 12),
              ],
              ...fields(context, update).map(
                (field) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AbsorbPointer(absorbing: saving, child: field),
                ),
              ),
            ],
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (error case final message?)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                GradientButton(
                  label: saveLabel,
                  icon: Icons.check_rounded,
                  expanded: true,
                  loading: saving,
                  onPressed: saving
                      ? null
                      : () async {
                          final issue = validate?.call();
                          if (issue != null) {
                            update(() => error = issue);
                            return;
                          }
                          update(() {
                            error = null;
                            saving = true;
                          });
                          try {
                            await onSave?.call();
                            if (sheetContext.mounted) {
                              Navigator.pop(sheetContext, true);
                            }
                          } catch (failure) {
                            if (sheetContext.mounted) {
                              update(() {
                                saving = false;
                                error = userFacingError(failure);
                              });
                            }
                          }
                        },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showSecret(String? secret, String title) async {
    if (secret == null || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => FitModalSurface(
        title: title,
        subtitle:
            'Copy this secret now. For security, it will not be shown in full again.',
        icon: Icons.vpn_key_rounded,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.stroke),
              ),
              child: SelectableText(
                secret,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: secret));
                      if (sheetContext.mounted) {
                        ScaffoldMessenger.of(sheetContext).showSnackBar(
                          const SnackBar(content: Text('Secret copied.')),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: GradientButton(
                    label: 'Done',
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _mapBiometricEventToMember(Map<String, dynamic> event) async {
    final eventId = _asInt(event['id']);
    if (eventId == null || _saving) return;

    final branchId = _asInt(event['branch_id']);
    Future<PaginatedResponse<Map<String, dynamic>>> loadMembers() =>
        widget.repository.fetchCollection(
          '/gym/members',
          perPage: 100,
          queryParameters: {if (branchId != null) 'branch_id': branchId},
        );

    var members = loadMembers();
    int? memberId;
    var resolving = false;
    String? error;
    final mapped = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !resolving,
          child: AttendanceSheetFrame(
            title: 'Map scan to member',
            busy: resolving,
            dividerColor: AppColors.stroke,
            child: FutureBuilder<PaginatedResponse<Map<String, dynamic>>>(
              future: members,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LoadingState(label: 'Loading members…');
                }
                if (snapshot.hasError) {
                  return ErrorState(
                    message: userFacingError(snapshot.error!),
                    onRetry: () => update(() => members = loadMembers()),
                  );
                }
                return Column(
                  children: [
                    Expanded(
                      child: AttendanceMemberList(
                        members: snapshot.data?.items ?? const [],
                        selectedId: memberId,
                        enabled: !resolving,
                        branchField: MemberSheetPanel(
                          title: 'Device user ID ${_scanIdentifier(event)}',
                          child: Text(_scanDevice(event)),
                        ),
                        onSelected: (member) => update(() {
                          memberId = _asInt(member['id']);
                          error = null;
                        }),
                      ),
                    ),
                    const Divider(height: 1, color: AppColors.stroke),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          if (error case final message?)
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                message,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          GradientButton(
                            label: resolving ? 'Mapping…' : 'Map to member',
                            icon: Icons.link_rounded,
                            expanded: true,
                            loading: resolving,
                            onPressed: resolving || memberId == null
                                ? null
                                : () async {
                                    final selected = memberId!;
                                    update(() {
                                      resolving = true;
                                      error = null;
                                    });
                                    try {
                                      final result = await widget.repository
                                          .resolveBiometricDeviceEvent(
                                            eventId,
                                            memberId: selected,
                                          );
                                      if (sheetContext.mounted) {
                                        Navigator.pop(sheetContext, result);
                                      }
                                    } catch (failure) {
                                      if (sheetContext.mounted) {
                                        update(() {
                                          resolving = false;
                                          error = userFacingError(failure);
                                        });
                                      }
                                    }
                                  },
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    if (mapped != null && mounted) {
      final status = mapped['status']?.toString();
      final message = status == 'accepted'
          ? 'Member linked and attendance recorded.'
          : (status == null
                ? 'Biometric scan mapped to member.'
                : 'Member linked. Attendance result: ${_label(status)}.');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      await _load();
    }
  }

  Future<void> _mutate(Future<void> Function() action) async {
    if (!mounted || _saving) return;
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

  bool get _isEvents => widget.title == 'Events';
  bool get _isDevices => widget.title == 'Biometric Devices';
  bool get _canManageEvents =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.hasPermission('event.manage');
  bool get _canViewBookings =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.hasPermission('event_booking.view');
  bool get _canMarkAttendance =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.hasPermission('event.check_in');

  bool _isUnmatchedScan(Map<String, dynamic> scan) =>
      scan['status']?.toString().toLowerCase() == 'unmatched' ||
      (scan['status'] == null &&
          scan['member'] == null &&
          scan['member_id'] == null &&
          scan['member_name'] == null);

  String _branchName(Map<String, dynamic> item) =>
      (item['branch_name'] ??
              (item['branch'] as Map?)?['name'] ??
              'All branches')
          .toString();

  String _hostName(Map<String, dynamic> item) =>
      (item['host_name'] ?? (item['host'] as Map?)?['name'] ?? '').toString();

  String _scanMember(Map<String, dynamic> item) =>
      (item['member_name'] ?? (item['member'] as Map?)?['name'] ?? '')
          .toString();

  String _scanDevice(Map<String, dynamic> item) =>
      (item['device_name'] ??
              (item['device'] as Map?)?['name'] ??
              'Biometric terminal')
          .toString();

  String _scanIdentifier(Map<String, dynamic> item) =>
      (item['external_user_id'] ??
              item['biometric_id'] ??
              item['device_user_id'] ??
              item['identifier'] ??
              'Unknown')
          .toString();

  String _connector(Map<String, dynamic> item) {
    final adapters = _deviceData['adapters'] as Map?;
    final adapter = adapters?[item['adapter_key']] as Map?;
    return (adapter?['label'] ??
            item['vendor'] ??
            item['adapter_key'] ??
            'Connector unavailable')
        .toString();
  }

  String _label(Object? value) {
    final words = (value?.toString() ?? '').replaceAll('_', ' ').trim();
    return words.isEmpty
        ? ''
        : '${words[0].toUpperCase()}${words.substring(1)}';
  }

  @override
  Widget build(BuildContext context) {
    if (!_isEvents && !_isDevices) return _buildHubWorkspace(context);
    final theme = Theme.of(context).textTheme;
    final scans = _recentBiometricEvents;
    final scanTab = _isDevices && _tab > 0;
    final tabSpecs = _isEvents
        ? [
            ('All', Icons.event_outlined),
            ('Upcoming', Icons.upcoming_outlined),
            ('Drafts', Icons.edit_note_rounded),
          ]
        : [
            ('Devices', Icons.fingerprint_rounded),
            ('Recent scans', Icons.history_rounded),
            ('Unmatched', Icons.person_search_outlined),
          ];
    final summary = _isEvents
        ? <String, Object?>{
            'Total events':
                _eventSummary['total'] ??
                _eventSummary['total_events'] ??
                _eventTotal,
            'Upcoming': _eventSummary['upcoming'],
            'Reservations':
                _eventSummary['bookings'] ?? _eventSummary['total_bookings'],
          }
        : {
            'Devices': _loading ? null : _items.length,
            'Enabled': _loading
                ? null
                : _items.where((item) => item['is_active'] == true).length,
            'Unmatched scans': _loading
                ? null
                : scans.where(_isUnmatchedScan).length,
          };
    final title = _isEvents
        ? ['Event schedule', 'Upcoming events', 'Draft events'][_tab]
        : ['Device roster', 'Recent scans', 'Unmatched scans'][_tab];
    final query = _search.text.trim().toLowerCase();
    final visible = (scanTab ? scans : _items).where((item) {
      if (_isEvents && _tab == 1) {
        final start = tryParseIndiaDate(item['starts_at']?.toString() ?? '');
        if (item['status'] != 'published' ||
            start == null ||
            start.isBefore(indiaNow())) {
          return false;
        }
      }
      if (_isEvents && _tab == 2 && item['status'] != 'draft') return false;
      if (_isDevices && _tab == 2 && !_isUnmatchedScan(item)) return false;
      if (query.isEmpty) return true;
      final searchFields = _isEvents
          ? [
              item['title'],
              item['location_name'],
              _hostName(item),
              _branchName(item),
            ]
          : scanTab
          ? [
              _scanIdentifier(item),
              _scanMember(item),
              _scanDevice(item),
              _branchName(item),
            ]
          : [
              item['name'],
              item['serial_number'],
              _branchName(item),
              _connector(item),
            ];
      return searchFields.whereType<Object>().any(
        (entry) => entry.toString().toLowerCase().contains(query),
      );
    }).toList();

    return SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TeamRosterSummary(metrics: summary),
                  const Divider(height: 1, color: AppColors.stroke),
                  const SizedBox(height: 12),
                  if (!_isEvents || _canManageEvents) ...[
                    GradientButton(
                      label: _isEvents ? 'Create event' : 'Connect device',
                      icon: _isEvents
                          ? Icons.event_available_outlined
                          : Icons.add_link_rounded,
                      expanded: true,
                      onPressed: _saving || _loading ? null : _create,
                    ),
                    const SizedBox(height: 12),
                  ],
                  AtlasPillTabBar(
                    surface: AppColors.surfaceOverlay,
                    borderColor: AppColors.stroke,
                    expand: true,
                    children: [
                      for (var index = 0; index < tabSpecs.length; index++)
                        AtlasPillTab(
                          label: tabSpecs[index].$1,
                          icon: _isEvents ? tabSpecs[index].$2 : null,
                          active: _tab == index,
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () {
                            if (_tab == index) return;
                            setState(() {
                              _tab = index;
                              _search.clear();
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text(title, style: theme.titleLarge),
                  ),
                  if (scanTab) ...[
                    const SizedBox(height: 4),
                    Text('From the latest 30 scans', style: theme.bodySmall),
                  ],
                  const SizedBox(height: 8),
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      labelText: _isEvents
                          ? 'Search events'
                          : scanTab
                          ? 'Search scans'
                          : 'Search devices',
                      isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => setState(_search.clear),
                              icon: const Icon(Icons.close_rounded),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            if (_loading)
              SliverToBoxAdapter(
                child: LoadingState(
                  label: _isEvents ? 'Loading events…' : 'Loading devices…',
                ),
              )
            else ...[
              if (_error case final error?)
                SliverToBoxAdapter(
                  child: ErrorState(message: error, onRetry: _load),
                ),
              if (visible.isEmpty && _error == null)
                SliverToBoxAdapter(
                  child: EmptyState(
                    title: query.isNotEmpty
                        ? 'No matching records'
                        : _isEvents
                        ? 'No events in this view'
                        : scanTab
                        ? (_tab == 2 ? 'No unmatched scans' : 'No recent scans')
                        : 'No devices connected',
                    message: _hasMoreEvents
                        ? 'Load more events to continue browsing.'
                        : query.isNotEmpty
                        ? 'Try a different search.'
                        : _isEvents
                        ? 'Events will appear here when available.'
                        : scanTab
                        ? 'Incoming scans will appear here when received.'
                        : 'Connect a biometric terminal to record scans.',
                    icon: _isEvents
                        ? Icons.event_outlined
                        : Icons.fingerprint_rounded,
                  ),
                ),
              SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: scanTab
                      ? _buildBiometricScanCard(visible[index])
                      : _isEvents
                      ? _eventCard(visible[index])
                      : _deviceCard(visible[index]),
                ),
              ),
              if (_hasMoreEvents)
                SliverToBoxAdapter(
                  child: Center(
                    child: GradientButton(
                      label: 'Load more events',
                      icon: Icons.expand_more_rounded,
                      variant: GradientButtonVariant.secondary,
                      loading: _loadingMore,
                      onPressed: _loadingMore
                          ? null
                          : () => _load(reset: false),
                    ),
                  ),
                ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  Widget _eventCard(Map<String, dynamic> item) {
    final title = item['title']?.toString() ?? 'Event';
    final status = item['status']?.toString() ?? '';
    final id = _asInt(item['id']);
    final location = item['location_name']?.toString().trim() ?? '';
    final host = _hostName(item);
    final description = item['description']?.toString().trim() ?? '';
    final cover = (item['cover_image_url'] ?? item['cover_url'] ?? '')
        .toString()
        .trim();
    final menu = <PopupMenuEntry<String>>[
      if (_canManageEvents && !{'cancelled', 'completed'}.contains(status))
        const PopupMenuItem(value: 'edit', child: Text('Edit event')),
      if (status == 'published' &&
          item['booking_audience'] != null &&
          item['booking_audience'] != 'gym_members') ...[
        const PopupMenuItem(
          value: 'share_qr_poster',
          child: Text('Share QR poster'),
        ),
        const PopupMenuItem(
          value: 'copy_public_link',
          child: Text('Copy public link'),
        ),
      ],
      if (_canManageEvents && {'draft', 'published'}.contains(status))
        const PopupMenuItem(value: 'cancel', child: Text('Cancel event')),
    ];
    const fallback = AttendanceEntryIcon(icon: Icons.event_outlined);
    final date = tryParseIndiaDate(item['starts_at']?.toString() ?? '');
    return AttendanceEntryCard(
      title: title,
      icon: Icons.event_outlined,
      subtitle: date == null
          ? null
          : DateFormat('d MMM yyyy · h:mm a').format(date),
      leading: cover.isEmpty
          ? fallback
          : ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: CachedNetworkImage(
                imageUrl: cover,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => fallback,
              ),
            ),
      badge: StatusBadge(label: status.isEmpty ? 'Unknown' : _label(status)),
      onTap: _canViewBookings && id != null
          ? () => _showRoster(id, title)
          : null,
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          AdminMetricStrip(
            metrics: [
              (
                label: 'Venue',
                value: location.isEmpty ? _branchName(item) : location,
              ),
              if (item['reserved_count'] case final count?)
                (label: 'Reservations', value: '$count'),
              (
                label: 'Entry',
                value: item['pricing_type'] == 'pay_at_venue'
                    ? (item['price_amount'] == null
                          ? 'Pay at venue'
                          : 'Rs ${item['price_amount']} at venue')
                    : 'Free',
              ),
            ],
          ),
          if (host.isNotEmpty || description.isNotEmpty) ...[
            const Divider(height: 8, color: AppColors.stroke),
            if (host.isNotEmpty) Text('Host: $host'),
            if (description.isNotEmpty)
              Text(
                description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ],
      ),
      actions: id == null || (!_canViewBookings && menu.isEmpty)
          ? null
          : Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_canViewBookings)
                  TextButton(
                    onPressed: () => _showRoster(id, title),
                    child: const Text('View bookings'),
                  ),
                if (menu.isNotEmpty) _actions(title, item, menu),
              ],
            ),
    );
  }

  Widget _deviceCard(Map<String, dynamic> item) {
    final title = item['name']?.toString() ?? 'Biometric device';
    final status =
        item['status'] ?? (item['is_active'] == true ? 'Enabled' : 'Disabled');
    final modalities = (item['modalities'] as List? ?? const [])
        .map(_label)
        .join(', ');
    final lastSeen = item['last_seen_at'];
    return AttendanceEntryCard(
      title: title,
      icon: Icons.fingerprint_rounded,
      subtitle: _branchName(item),
      badge: StatusBadge(
        label: _label(status),
        color: switch (status.toString().toLowerCase()) {
          'online' => AppColors.success,
          'offline' => AppColors.warning,
          'disabled' => AppColors.textSecondary,
          _ => null,
        },
      ),
      details: AdminMetricStrip(
        metrics: [
          (label: 'Connector', value: _connector(item)),
          if (modalities.isNotEmpty) (label: 'Scan types', value: modalities),
          if (item['serial_number'] case final serial?)
            (label: 'Serial number', value: '$serial'),
          if (item['member_links_count'] case final count?)
            (label: 'Linked members', value: '$count'),
          if (item['model'] case final model?)
            (label: 'Model', value: '$model'),
          if (item['firmware_version'] case final firmware?)
            (label: 'Firmware', value: '$firmware'),
          if (lastSeen != null)
            (label: 'Last seen', value: prettyDateTime(lastSeen)),
          if (item['last_error'] case final error?)
            (label: 'Connection error', value: '$error'),
        ],
      ),
      actions: _asInt(item['id']) == null
          ? null
          : Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => _showDeviceSetup(item),
                  child: const Text('Setup'),
                ),
                TextButton(
                  onPressed: _saving ? null : () => _editDevice(item),
                  child: const Text('Edit device'),
                ),
                _actions(title, item, [
                  PopupMenuItem(
                    value: 'toggle',
                    child: Text(
                      item['is_active'] == true
                          ? 'Disable device'
                          : 'Enable device',
                    ),
                  ),
                  if (item['adapter_key'] == 'essl_ebioserver')
                    const PopupMenuItem(
                      value: 'test',
                      child: Text('Test connection'),
                    ),
                  if (item['is_active'] == true)
                    const PopupMenuItem(
                      value: 'enroll',
                      child: Text('Manage member enrollment'),
                    ),
                  const PopupMenuItem(
                    value: 'rotate',
                    child: Text('Rotate secret'),
                  ),
                ]),
              ],
            ),
    );
  }

  Widget _actions(
    String name,
    Map<String, dynamic> item,
    List<PopupMenuEntry<String>> actions,
  ) => PopupMenuButton<String>(
    tooltip: 'Actions for $name',
    enabled: !_saving,
    icon: const Icon(Icons.more_vert_rounded),
    onSelected: (action) => _handleAction(action, item),
    itemBuilder: (_) => actions,
  );

  Widget _buildBiometricScanCard(Map<String, dynamic> scan) {
    final unmatched = _isUnmatchedScan(scan);
    final member = _scanMember(scan);
    final identifier = _scanIdentifier(scan);
    final timestamp =
        scan['occurred_at_device'] ??
        scan['received_at'] ??
        scan['scanned_at'] ??
        scan['occurred_at'] ??
        scan['created_at'];
    return AttendanceEntryCard(
      title: unmatched
          ? 'Unmatched scan'
          : (member.isEmpty ? 'Member scan' : member),
      subtitle: _scanDevice(scan),
      icon: unmatched
          ? Icons.person_search_outlined
          : Icons.fingerprint_rounded,
      badge: StatusBadge(
        label: unmatched ? 'Unmatched' : _label(scan['status'] ?? 'Matched'),
      ),
      details: AdminMetricStrip(
        metrics: [
          (label: 'Device user ID', value: identifier),
          if (scan['modality'] != null)
            (label: 'Scan type', value: _label(scan['modality'])),
          if (timestamp != null)
            (label: 'Scanned', value: prettyDateTime(timestamp)),
        ],
      ),
      actions: unmatched && _asInt(scan['id']) != null
          ? Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: _saving
                    ? null
                    : () => _mapBiometricEventToMember(scan),
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('Map to member'),
              ),
            )
          : null,
    );
  }

  Widget _buildHubWorkspace(BuildContext context) {
    final isEmpty = !_loading && _items.isEmpty;

    return Column(
      children: [
        PremiumCard(
          child: LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth >= 480
                        ? constraints.maxWidth - 170
                        : constraints.maxWidth,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Manage attendance hubs assigned to your branches.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      onPressed: _loading ? null : () => _load(),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    GradientButton(
                      label: 'New',
                      icon: Icons.add_rounded,
                      onPressed: _saving ? null : _create,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: AsyncStateView(
            isLoading: _loading,
            error: _error,
            onRetry: _load,
            isEmpty: isEmpty,
            emptyTitle: 'Nothing here yet',
            emptyMessage: 'Add the first ${widget.title.toLowerCase()} record.',
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: AppSpacing.xl),
                children: [
                  ..._items.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: _recordCard(item),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _recordCard(Map<String, dynamic> item) {
    final statusLabel =
        item['status']?.toString() ??
        (item['is_active'] == true ? 'Active' : 'Disabled');
    final subtitle = '${_branchName(item)} · $statusLabel';
    const menuItems = <PopupMenuEntry<String>>[
      PopupMenuItem(value: 'edit', child: Text('Edit')),
      PopupMenuItem(value: 'toggle', child: Text('Enable / disable')),
      PopupMenuItem(value: 'rotate', child: Text('Rotate secret')),
    ];

    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['title']?.toString() ??
                          item['name']?.toString() ??
                          'Record',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    StatusBadge(label: statusLabel),
                  ],
                ),
              ),
              if (menuItems.isNotEmpty)
                PopupMenuButton<String>(
                  onSelected: (action) => _handleAction(action, item),
                  itemBuilder: (context) => menuItems,
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          if (item['last_seen_at'] != null)
            Text(
              'Last seen ${prettyDateTime(item['last_seen_at'])}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
        ],
      ),
    );
  }

  Future<void> _handleAction(String action, Map<String, dynamic> item) async {
    final id = _asInt(item['id']);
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
    if (action == 'share_qr_poster') {
      try {
        final bytes = await widget.repository.fetchGymEventQrSvgBytes(
          id,
          download: true,
        );
        await shareAdminExport(
          bytes: bytes,
          fileName: 'gym-event-$id-poster.svg',
          mimeType: 'image/svg+xml',
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
        }
      }
      return;
    }
    if (action == 'copy_public_link') {
      try {
        final detail = await widget.repository.fetchGymEventDetail(id);
        final url =
            (detail['public_url'] ??
                    detail['booking_url'] ??
                    detail['share_url'] ??
                    item['public_url'] ??
                    '')
                .toString()
                .trim();
        if (url.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('No public link is available for this event.'),
              ),
            );
          }
          return;
        }
        await Clipboard.setData(ClipboardData(text: url));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Event public link copied to clipboard.'),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(userFacingError(e))));
        }
      }
      return;
    }
    if (action == 'cancel') {
      final reason = TextEditingController();
      final ok = await _formSheet(
        'Cancel Event',
        'Booked attendees will be notified of the cancellation.',
        Icons.event_busy_rounded,
        (context, _) => [
          TextField(
            controller: reason,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Reason *'),
          ),
        ],
        validate: () => reason.text.trim().isEmpty
            ? 'Enter a reason for cancelling the event.'
            : null,
        saveLabel: 'Cancel event',
        controllers: [reason],
      );
      final reasonText = reason.text.trim();
      if (ok == true && reasonText.isNotEmpty) {
        await _mutate(
          () => widget.repository.cancelGymEvent(id, reason: reasonText),
        );
      }
      return;
    }
    if (action == 'toggle') {
      if (_isDevices && item['is_active'] == true) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => const ConfirmationDialog(
            title: 'Disable this device?',
            message:
                'New scans from this terminal will be rejected until it is enabled again.',
            confirmLabel: 'Disable device',
            isDestructive: true,
          ),
        );
        if (!mounted || confirmed != true) return;
      }
      await _mutate(
        () => widget.title == 'Smart Attendance'
            ? widget.repository.toggleSmartAttendanceHub(id)
            : widget.repository.toggleBiometricDevice(id),
      );
      return;
    }
    if (action == 'enroll') {
      await _selectMemberForDevice(item);
      return;
    }
    if (action == 'rotate') {
      if (!mounted) return;
      final isHub = widget.title == 'Smart Attendance';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => ConfirmationDialog(
          title: isHub ? 'Rotate hub secret?' : 'Rotate device secret?',
          message: isHub
              ? 'Hardware hubs configured with the current secret will stop authenticating until updated with the new secret.'
              : 'Terminals or connectors configured with the current secret will stop authenticating until updated with the new secret.',
          confirmLabel: 'Rotate Secret',
        ),
      );
      if (confirmed != true) return;
      await _mutate(() async {
        final result = isHub
            ? await widget.repository.rotateSmartAttendanceHubSecret(id)
            : await widget.repository.rotateBiometricDeviceSecret(id);
        if (!mounted) return;
        if (isHub) {
          await _showSecret(
            result['device_secret']?.toString(),
            'Save the new device secret',
          );
        } else {
          await _showDeviceSetup(result);
        }
      });
    }
    if (action == 'test') {
      await _mutate(() async {
        try {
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
        } catch (error) {
          if (mounted) await _load();
          rethrow;
        }
      });
    }
  }

  Future<void> _showRoster(int eventId, String eventName) async {
    var request = widget.repository.fetchGymEventRoster(eventId);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => FutureBuilder<List<Map<String, dynamic>>>(
          future: request,
          builder: (context, snapshot) => MemberTaskSheet(
            title: 'Event bookings',
            sections: [
              MemberSheetPanel(
                title: eventName,
                child: Text(
                  snapshot.connectionState == ConnectionState.done &&
                          snapshot.hasData
                      ? '${snapshot.data!.length} bookings'
                      : 'Booking roster',
                ),
              ),
              const SizedBox(height: 12),
              if (snapshot.connectionState != ConnectionState.done)
                const LoadingState(label: 'Loading bookings…')
              else if (snapshot.hasError)
                ErrorState(
                  message: userFacingError(snapshot.error!),
                  onRetry: () => update(
                    () => request = widget.repository.fetchGymEventRoster(
                      eventId,
                    ),
                  ),
                )
              else if (snapshot.data?.isEmpty ?? true)
                const EmptyState(
                  title: 'No bookings yet',
                  message: 'Reservations for this event will appear here.',
                  icon: Icons.event_seat_outlined,
                )
              else
                for (final booking in snapshot.data!) ...[
                  _bookingCard(sheetContext, eventId, booking),
                  const SizedBox(height: 12),
                ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _bookingCard(
    BuildContext sheetContext,
    int eventId,
    Map<String, dynamic> booking,
  ) {
    final attendee = booking['attendee_name']?.toString() ?? 'Attendee';
    final status = _label(booking['status']);
    final bookingId = _asInt(booking['id']);
    return AttendanceEntryCard(
      title: attendee,
      icon: Icons.person_outline_rounded,
      leading: AttendanceMemberAvatar(
        member: Map<String, dynamic>.from(
          booking['member'] as Map? ?? const {},
        ),
        name: attendee,
      ),
      badge: StatusBadge(label: status.isEmpty ? 'Unknown' : status),
      details: Text(
        booking['attendee_email']?.toString() ??
            booking['attendee_phone']?.toString() ??
            'Event attendee',
      ),
      actions: !_canMarkAttendance || bookingId == null
          ? null
          : Align(
              alignment: AlignmentDirectional.centerEnd,
              child: PopupMenuButton<String>(
                tooltip: 'Attendance for $attendee',
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (status) async {
                  Navigator.pop(sheetContext);
                  await _mutate(
                    () => widget.repository.updateGymEventAttendance(
                      eventId,
                      bookingId,
                      status: status,
                    ),
                  );
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'attended',
                    child: Text('Mark attended'),
                  ),
                  PopupMenuItem(value: 'no_show', child: Text('Mark no-show')),
                ],
              ),
            ),
    );
  }
}
