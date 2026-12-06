import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_file_export.dart';
import 'admin_repository.dart';
import 'gym_media_manager.dart';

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

  DateTime? _parseEventWallTime(Object? raw, {String? timezone}) {
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty) return null;
    final parsed = DateTime.tryParse(text);
    if (parsed == null) return null;
    final tz = (timezone ?? 'Asia/Kolkata').trim();
    if (parsed.isUtc) {
      final adjusted = tz == 'Asia/Kolkata'
          ? parsed.add(const Duration(hours: 5, minutes: 30))
          : parsed.toLocal();
      return DateTime(
        adjusted.year,
        adjusted.month,
        adjusted.day,
        adjusted.hour,
        adjusted.minute,
      );
    }
    return DateTime(
      parsed.year,
      parsed.month,
      parsed.day,
      parsed.hour,
      parsed.minute,
    );
  }

  String _localDateTimeValue(Object? value, {String? timezone}) {
    final wall = _parseEventWallTime(value, timezone: timezone);
    if (wall == null) return '';
    return DateFormat("yyyy-MM-dd'T'HH:mm").format(wall);
  }

  Future<void> _pickEventDateTime(
    BuildContext context,
    TextEditingController controller,
    StateSetter setSheet, {
    DateTime? minDate,
  }) async {
    final now = DateTime.now();
    final existing = DateTime.tryParse(controller.text.trim());
    final firstDate = minDate != null
        ? DateTime(minDate.year, minDate.month, minDate.day)
        : DateTime(2020, 1, 1);
    final rawInitial = existing ?? minDate ?? now.add(const Duration(hours: 1));
    final initialDate = rawInitial.isBefore(firstDate) ? firstDate : rawInitial;
    final pickedDate = await showDatePicker(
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
    final combined = DateTime(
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
      _load();
    }
  }

  Future<void> _load({bool reset = true}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _eventPage = 1;
        _eventLastPage = 1;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final branchPage = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      List<Map<String, dynamic>> items = const [];
      var deviceData = const <String, dynamic>{};
      var eventHosts = _eventHosts;
      var eventSummary = _eventSummary;
      var currentPage = _eventPage;
      var lastPage = _eventLastPage;

      if (widget.title == 'Events') {
        final response = await widget.repository.fetchGymEventsWithMeta(
          page: _eventPage,
        );
        final page = response['page'] as PaginatedResponse<Map<String, dynamic>>;
        items = reset ? page.items : [..._items, ...page.items];
        currentPage = page.currentPage;
        lastPage = page.lastPage;
        eventHosts = (response['hosts'] as List<Map<String, dynamic>>? ?? const []);
        eventSummary = Map<String, dynamic>.from(
          response['summary'] as Map? ?? const {},
        );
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
        _eventHosts = eventHosts;
        _eventSummary = eventSummary;
        _eventPage = currentPage;
        _eventLastPage = lastPage;
      });
    } catch (e) {
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) {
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
    final eventTimezone = event?['timezone']?.toString() ?? 'Asia/Kolkata';
    final title = TextEditingController(
      text: event?['title']?.toString() ?? '',
    );
    final starts = TextEditingController(
      text: _localDateTimeValue(event?['starts_at'], timezone: eventTimezone),
    );
    final ends = TextEditingController(
      text: _localDateTimeValue(event?['ends_at'], timezone: eventTimezone),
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
    var appVisibility =
        event?['app_visibility']?.toString() ?? 'hosting_gym';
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
      'Configure schedule, cover banner, host trainer, visibility, and pricing.',
      Icons.event_available_rounded,
      (context, setSheet) => [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Event cover image (optional)',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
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
              minDate: DateTime.tryParse(starts.text.trim()),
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
                  minDate: DateTime.tryParse(starts.text.trim()),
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
              ..._eventHosts
                  .map((host) {
                    final uid = _asInt(host['user_id'] ?? host['id']);
                    if (uid == null) return null;
                    return DropdownMenuItem<int?>(
                      value: uid,
                      child: Text(host['name']?.toString() ?? 'Trainer'),
                    );
                  })
                  .whereType<DropdownMenuItem<int?>>(),
            ],
            onChanged: (value) => setSheet(() => hostUserId = value),
          ),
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
          TextField(
            controller: description,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
        ],
        validate: () {
          if (title.text.trim().isEmpty) {
            return 'Enter an event name.';
          }
          final startDt = DateTime.tryParse(starts.text.trim());
          if (startDt == null) {
            return 'Select a valid start date and time.';
          }
          final endDt = DateTime.tryParse(ends.text.trim());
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
          await widget.repository.createGymEvent(
            payload,
            coverBytes: coverBytes,
          );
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
      'Configure terminal serial, branch scope, connector, and modalities.',
      Icons.fingerprint_rounded,
      (context, setSheet) {
          final allowedModalities = allowedModalitiesFor(adapter);
          return [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Device name *'),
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
            if (adapter == 'essl_ebioserver') ...[
              TextField(
                controller: serverUrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'eBioServer HTTPS URL *',
                  hintText: 'https://ebio.example.com/iclock/Webservice.asmx',
                ),
              ),
              TextField(
                controller: username,
                decoration: const InputDecoration(
                  labelText: 'eBioServer username *',
                ),
              ),
              TextField(
                controller: password,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: device == null
                      ? 'eBioServer password *'
                      : 'eBioServer password (leave blank to keep current)',
                ),
              ),
              TextField(
                controller: locationCode,
                decoration: const InputDecoration(
                  labelText: 'eBioServer location code *',
                ),
              ),
            ],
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
          if (adapter == 'essl_ebioserver') {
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
        controllers: [
          name,
          serial,
          serverUrl,
          username,
          password,
          locationCode,
        ],
      );
      if (ok != true || branchId == null) return;
      final resolvedVendor = [
        device?['vendor'],
        (adapters[adapter] as Map?)?['vendor'],
      ].map((v) => v?.toString().trim() ?? '').firstWhere(
            (v) => v.isNotEmpty,
            orElse: () => 'Generic',
          );
      final payload = <String, dynamic>{
        'name': name.text.trim(),
        'vendor': resolvedVendor,
        'branch_id': branchId,
        'serial_number': serial.text.trim().isEmpty ? null : serial.text.trim(),
        'adapter_key': adapter,
        'modalities': modalities.toList(),
        if (adapter == 'essl_ebioserver')
          'configuration': <String, dynamic>{
            'server_url': serverUrl.text.trim(),
            'username': username.text.trim(),
            if (password.text.trim().isNotEmpty)
              'password': password.text.trim(),
            'location_code': locationCode.text.trim(),
          },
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
    List<ChangeNotifier> controllers = const [],
  }) {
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
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: AppColors.error),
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
    if (eventId == null) return;

    List<Map<String, dynamic>> members = const [];
    var loadingMembers = true;
    String? fetchError;
    int? selectedMemberId;
    var search = '';
    var resolving = false;

    final mapped = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        var initiated = false;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            if (!initiated) {
              initiated = true;
              final branchId = _asInt(event['branch_id']);
              widget.repository
                  .fetchCollection(
                    '/gym/members',
                    perPage: 100,
                    queryParameters: {
                      if (branchId != null) 'branch_id': branchId,
                    },
                  )
                  .then((page) {
                    if (!context.mounted) return;
                    setSheetState(() {
                      members = page.items;
                      selectedMemberId = _asInt(members.firstOrNull?['id']);
                      loadingMembers = false;
                    });
                  })
                  .catchError((Object err) {
                    if (!context.mounted) return;
                    setSheetState(() {
                      fetchError = userFacingError(err);
                      loadingMembers = false;
                    });
                  });
            }

            final filtered = members.where((member) {
              if (search.trim().isEmpty) return true;
              final q = search.trim().toLowerCase();
              return '${member['name'] ?? ''} ${member['email'] ?? ''} ${member['phone'] ?? ''}'
                  .toLowerCase()
                  .contains(q);
            }).toList();

            return FitModalSurface(
              title: 'Map Biometric Scan to Member',
              subtitle:
                  'Identifier: ${event['external_user_id'] ?? event['biometric_id'] ?? event['device_user_id'] ?? '--'}',
              icon: Icons.person_search_rounded,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.78,
                ),
                child: loadingMembers
                    ? const SizedBox(
                        height: 200,
                        child: LoadingState(label: 'Loading gym members...'),
                      )
                    : fetchError != null
                    ? ErrorState(
                        message: fetchError!,
                        onRetry: () {
                          setSheetState(() {
                            loadingMembers = true;
                            fetchError = null;
                            initiated = false;
                          });
                        },
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            decoration: const InputDecoration(
                              labelText: 'Search member by name, email, or phone',
                              prefixIcon: Icon(Icons.search_rounded),
                              isDense: true,
                            ),
                            onChanged: (value) =>
                                setSheetState(() => search = value),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Flexible(
                            child: filtered.isEmpty
                                ? const Center(
                                    child: Padding(
                                      padding: EdgeInsets.all(AppSpacing.lg),
                                      child: Text('No matching members found.'),
                                    ),
                                  )
                                : ListView.builder(
                                    shrinkWrap: true,
                                    itemCount: filtered.length,
                                    itemBuilder: (context, index) {
                                      final member = filtered[index];
                                      final id = _asInt(member['id']);
                                      final selected =
                                          id != null && id == selectedMemberId;
                                      return ListTile(
                                        selected: selected,
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(
                                          selected
                                              ? Icons.radio_button_checked
                                              : Icons.radio_button_unchecked,
                                        ),
                                        title: Text(
                                          member['name']?.toString() ??
                                              'Member',
                                        ),
                                        subtitle: Text(
                                          [
                                            member['phone'],
                                            member['email'],
                                          ]
                                              .whereType<String>()
                                              .where((s) => s.isNotEmpty)
                                              .join(' · '),
                                        ),
                                        onTap: id == null
                                            ? null
                                            : () => setSheetState(
                                                () => selectedMemberId = id,
                                              ),
                                      );
                                    },
                                  ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          GradientButton(
                            label: resolving ? 'Mapping...' : 'Map to Member',
                            icon: Icons.link_rounded,
                            loading: resolving,
                            expanded: true,
                            onPressed: resolving || selectedMemberId == null
                                ? null
                                : () async {
                                    setSheetState(() => resolving = true);
                                    try {
                                      await widget.repository
                                          .resolveBiometricDeviceEvent(
                                            eventId,
                                            memberId: selectedMemberId!,
                                          );
                                      if (context.mounted) {
                                        Navigator.pop(context, true);
                                      }
                                    } catch (err) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(userFacingError(err)),
                                          ),
                                        );
                                        setSheetState(() => resolving = false);
                                      }
                                    }
                                  },
                          ),
                        ],
                      ),
              ),
            );
          },
        );
      },
    );

    if (mapped == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Biometric scan mapped to member.')),
      );
      await _load();
    }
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

  Widget _buildEventSummaryCards() {
    if (widget.title != 'Events' || _eventSummary.isEmpty) {
      return const SizedBox.shrink();
    }
    final total =
        _eventSummary['total'] ?? _eventSummary['total_events'] ?? _items.length;
    final upcoming =
        _eventSummary['upcoming'] ?? _eventSummary['published'] ?? 0;
    final bookings =
        _eventSummary['bookings'] ??
        _eventSummary['total_bookings'] ??
        _eventSummary['reserved_count'] ??
        0;

    final cards = <Widget>[
      StatCard(
        label: 'Total Events',
        value: '$total',
        icon: Icons.event_rounded,
        color: AppColors.primary,
      ),
      StatCard(
        label: 'Upcoming / Published',
        value: '$upcoming',
        icon: Icons.upcoming_rounded,
        color: AppColors.success,
      ),
      StatCard(
        label: 'Reservations',
        value: '$bookings',
        icon: Icons.confirmation_number_rounded,
        color: AppColors.accentPurple,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 760
              ? 3
              : constraints.maxWidth >= 480
              ? 2
              : 1;
          final width =
              (constraints.maxWidth - (columns - 1) * AppSpacing.sm) / columns;
          return Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: cards
                .map((card) => SizedBox(width: width, child: card))
                .toList(),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recentScans = _recentBiometricEvents;
    final isEmpty =
        !_loading &&
        _items.isEmpty &&
        !(widget.title == 'Biometric Devices' && recentScans.isNotEmpty);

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
                        _description,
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
            emptyMessage:
                'Add the first ${widget.title.toLowerCase()} record.',
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: AppSpacing.xl),
                children: [
                  _buildEventSummaryCards(),
                  ..._items.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: _recordCard(item),
                    ),
                  ),
                  if (_hasMoreEvents)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                      ),
                      child: Center(
                        child: OutlinedButton.icon(
                          onPressed: _loadingMore
                              ? null
                              : () {
                                  _eventPage += 1;
                                  _load(reset: false);
                                },
                          icon: _loadingMore
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.expand_more_rounded),
                          label: const Text('Load more'),
                        ),
                      ),
                    ),
                  if (widget.title == 'Biometric Devices') ...[
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Recent & Unmatched Biometric Scans (${recentScans.length})',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    if (recentScans.isEmpty)
                      const EmptyState(
                        title: 'No biometric scans recorded yet',
                        message:
                            'Incoming terminal scans and unmatched biometric IDs will appear here.',
                        icon: Icons.fingerprint_rounded,
                      )
                    else
                      ...recentScans.map(
                        (scan) => Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                          child: _buildBiometricScanCard(context, scan),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBiometricScanCard(
    BuildContext context,
    Map<String, dynamic> scan,
  ) {
    final memberMap = scan['member'] as Map?;
    final deviceMap = scan['device'] as Map?;
    final status =
        (scan['status']?.toString() ??
                (memberMap == null && scan['member_id'] == null
                    ? 'unmatched'
                    : 'matched'))
            .toLowerCase();
    final isUnmatched =
        status == 'unmatched' ||
        (memberMap == null &&
            scan['member_id'] == null &&
            scan['member_name'] == null);
    final memberName =
        scan['member_name']?.toString() ?? memberMap?['name']?.toString();
    final deviceName =
        scan['device_name']?.toString() ??
        deviceMap?['name']?.toString() ??
        'Biometric terminal';
    final externalId =
        scan['external_user_id'] ??
        scan['biometric_id'] ??
        scan['device_user_id'] ??
        scan['identifier'] ??
        '--';
    final modality = scan['modality']?.toString();
    final timestamp = prettyDateTime(
      scan['occurred_at_device'] ??
          scan['received_at'] ??
          scan['scanned_at'] ??
          scan['occurred_at'] ??
          scan['created_at'],
    );

    final infoColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isUnmatched
              ? 'Unmatched ID: $externalId'
              : '${memberName ?? 'Member'} (ID: $externalId)',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          [
            deviceName,
            if (modality != null && modality.isNotEmpty) modality,
            timestamp,
          ].join(' · '),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );

    final actionWidget = isUnmatched
        ? FilledButton.icon(
            onPressed: _saving
                ? null
                : () => _mapBiometricEventToMember(scan),
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
            label: const Text('Map to Member'),
          )
        : StatusBadge(label: status);

    return PremiumCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 400) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                infoColumn,
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [actionWidget],
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: infoColumn),
              const SizedBox(width: AppSpacing.xs),
              actionWidget,
            ],
          );
        },
      ),
    );
  }

  String get _description => switch (widget.title) {
    'Events' =>
      'Create gym events, assign hosts, share QR posters, and manage bookings.',
    'Biometric Devices' =>
      'Connect member check-in terminals and resolve unmatched scans.',
    _ => 'Manage attendance hubs assigned to your branches.',
  };

  Widget _recordCard(Map<String, dynamic> item) {
    final hostName =
        item['host_name']?.toString() ??
        (item['host'] as Map?)?['name']?.toString();
    final statusLabel =
        item['status']?.toString() ??
        (item['is_active'] == true ? 'Active' : 'Disabled');
    final eventStatus = (item['status']?.toString() ?? '').toLowerCase();
    final eventAudience =
        (item['booking_audience']?.toString() ?? 'gym_members').toLowerCase();
    final canEditEvent =
        !const {'cancelled', 'completed'}.contains(eventStatus);
    final canShareEventPublicly =
        eventStatus == 'published' && eventAudience != 'gym_members';
    final canCancelEvent =
        eventStatus == 'draft' || eventStatus == 'published';
    final coverUrl = widget.title == 'Events'
        ? (item['cover_image_url'] ?? item['cover_url'] ?? '')
              .toString()
              .trim()
        : '';

    final subtitle = widget.title == 'Events'
        ? [
            prettyDateTime(item['starts_at']),
            '${item['reserved_count'] ?? 0} booked',
            if (hostName != null && hostName.isNotEmpty) 'Host: $hostName',
            if (item['pricing_type'] == 'pay_at_venue')
              'Rs ${item['price_amount'] ?? 0} at venue'
            else
              'Free',
          ].join(' · ')
        : '${item['branch_name'] ?? item['branch']?['name'] ?? 'All branches'} · $statusLabel';

    final menuItems = <PopupMenuEntry<String>>[
      if (widget.title != 'Events' || canEditEvent)
        const PopupMenuItem(value: 'edit', child: Text('Edit')),
      if (widget.title == 'Events')
        const PopupMenuItem(
          value: 'roster',
          child: Text('View bookings'),
        ),
      if (widget.title == 'Events' && canShareEventPublicly)
        const PopupMenuItem(
          value: 'share_qr_poster',
          child: Text('Share QR Poster'),
        ),
      if (widget.title == 'Events' && canShareEventPublicly)
        const PopupMenuItem(
          value: 'copy_public_link',
          child: Text('Copy Public Link'),
        ),
      if (widget.title == 'Events' && canCancelEvent)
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
      if (widget.title == 'Biometric Devices' &&
          item['adapter_key'] == 'essl_ebioserver')
        const PopupMenuItem(
          value: 'test',
          child: Text('Test connection'),
        ),
      if (widget.title == 'Biometric Devices')
        const PopupMenuItem(
          value: 'rotate',
          child: Text('Rotate secret'),
        ),
    ];

    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (coverUrl.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 112,
                width: double.infinity,
                child: CachedNetworkImage(
                  imageUrl: coverUrl,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) => Container(
                    color: AppColors.surfaceMuted,
                    alignment: Alignment.center,
                    child: const Icon(Icons.broken_image_outlined),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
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
          if (widget.title == 'Events' &&
              (item['description']?.toString() ?? '').trim().isNotEmpty)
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
              'Last seen ${prettyDateTime(item['last_seen_at'])}',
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
      await _mutate(
        () => widget.title == 'Smart Attendance'
            ? widget.repository.toggleSmartAttendanceHub(id)
            : widget.repository.toggleBiometricDevice(id),
      );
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
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => FitModalSurface(
          title: 'Event Bookings (${roster.length})',
          subtitle: 'Mark attendees as attended or no-show.',
          icon: Icons.people_alt_rounded,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
            ),
            child: roster.isEmpty
                ? const EmptyState(
                    title: 'No bookings yet',
                    message: 'Reservations for this event will appear here.',
                    icon: Icons.event_seat_rounded,
                  )
                : ListView(
                    shrinkWrap: true,
                    children: roster
                        .map(
                          (booking) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              booking['attendee_name']?.toString() ??
                                  'Attendee',
                            ),
                            subtitle: Text(booking['status']?.toString() ?? ''),
                            trailing: PopupMenuButton<String>(
                              onSelected: (status) async {
                                Navigator.pop(sheetContext);
                                await _mutate(
                                  () => widget.repository
                                      .updateGymEventAttendance(
                                        eventId,
                                        (booking['id'] as num).toInt(),
                                        status: status,
                                      ),
                                );
                              },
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
                        )
                        .toList(),
                  ),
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
