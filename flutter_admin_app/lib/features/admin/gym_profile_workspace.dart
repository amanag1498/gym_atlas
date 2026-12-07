import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:gym_flutter_core/india_time.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_metric_strip.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'gym_media_manager.dart';
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

class GymProfileWorkspace extends StatefulWidget {
  const GymProfileWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
    this.onOpenSection,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final ValueChanged<String>? onOpenSection;

  @override
  State<GymProfileWorkspace> createState() => _GymProfileWorkspaceState();
}

class _GymProfileWorkspaceState extends State<GymProfileWorkspace> {
  int _tab = 0;
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _profile = const {};

  bool get _canEdit =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.hasAnyPermission(const [
        'gym.profile.manage',
        'gym.manage',
        'manage_settings',
      ]);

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
      final profile = await widget.repository.fetchGymProfile();
      if (!mounted) return;
      setState(() => _profile = profile);
    } catch (error) {
      if (mounted) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<List<Map<String, dynamic>>> _safeLoadFacilities() async {
    try {
      final page = await widget.repository.fetchCollection(
        '/facilities',
        perPage: 100,
      );
      if (page.items.isNotEmpty) return page.items;
    } catch (_) {
      // Fall back to facilities already attached to the gym profile.
    }
    return (_profile['facilities'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  List<_ProfileChecklistItem> get _checklist {
    final name = _pText(_profile['name']);
    final desc = _pText(_profile['description']);
    final phone = _pText(_profile['contact_number']);
    final city = _pText(_profile['city']);
    final addr =
        _pText(_profile['address_line']) ?? _pText(_profile['address']);
    final open = _normalizeTime(_profile['opening_time']);
    final close = _normalizeTime(_profile['closing_time']);
    final hasMedia =
        _pText(_profile['logo_url']) != null ||
        _pText(_profile['cover_image_url']) != null;
    final facilities =
        (_profile['facilities'] as List<dynamic>? ?? const []).isNotEmpty;

    return [
      _ProfileChecklistItem(
        label: 'Gym brand name',
        done: name != null,
        actionTab: null,
      ),
      _ProfileChecklistItem(
        label: 'Add gym description',
        done: desc != null,
        actionTab: null,
      ),
      _ProfileChecklistItem(
        label: 'Add contact number',
        done: phone != null,
        actionTab: null,
      ),
      _ProfileChecklistItem(
        label: 'Set address & city',
        done: city != null && addr != null,
        actionTab: null,
      ),
      _ProfileChecklistItem(
        label: 'Set opening & closing hours',
        done: open.isNotEmpty && close.isNotEmpty,
        actionTab: null,
      ),
      _ProfileChecklistItem(
        label: 'Upload logo or cover photo',
        done: hasMedia,
        actionTab: 1,
      ),
      _ProfileChecklistItem(
        label: 'Map gym facilities',
        done: facilities,
        actionTab: null,
      ),
    ];
  }

  int get _completionPercent {
    final items = _checklist;
    if (items.isEmpty) return 0;
    final doneCount = items.where((item) => item.done).length;
    return ((doneCount / items.length) * 100).round();
  }

  Future<void> _copyValue(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$label copied to clipboard.')));
  }

  Future<void> _openEditSheet() async {
    final catalog = await _safeLoadFacilities();
    if (!mounted) return;

    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: _pText(_profile['name']) ?? '');
    final descCtrl = TextEditingController(
      text: _pText(_profile['description']) ?? '',
    );
    final phoneCtrl = TextEditingController(
      text: _pText(_profile['contact_number']) ?? '',
    );
    final instaCtrl = TextEditingController(
      text: _pText(_profile['instagram_profile']) ?? '',
    );
    final addressCtrl = TextEditingController(
      text:
          _pText(_profile['address_line']) ??
          _pText(_profile['address']) ??
          '',
    );
    final cityCtrl = TextEditingController(text: _pText(_profile['city']) ?? '');
    final stateCtrl = TextEditingController(
      text: _pText(_profile['state']) ?? '',
    );
    final countryCtrl = TextEditingController(
      text: _pText(_profile['country']) ?? 'India',
    );
    final pincodeCtrl = TextEditingController(
      text: _pText(_profile['pincode']) ?? '',
    );
    final latCtrl = TextEditingController(
      text: _pText(_profile['latitude']) ?? '',
    );
    final lngCtrl = TextEditingController(
      text: _pText(_profile['longitude']) ?? '',
    );
    final openCtrl = TextEditingController(
      text: _normalizeTime(_profile['opening_time']),
    );
    final closeCtrl = TextEditingController(
      text: _normalizeTime(_profile['closing_time']),
    );

    var audience = _profile['women_only'] == true
        ? 'women_only'
        : (_profile['women_friendly'] == true ? 'women_friendly' : 'all');
    final selectedWeeklyOff = (_profile['weekly_off'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().toLowerCase())
        .where(_weekDays.contains)
        .toSet();
    final selectedFacilityIds = <int>{
      for (final entry in (_profile['facilities'] as List<dynamic>? ?? const []))
        if (_pInt(_pMap(entry)['id'] ?? entry) case final id?) id,
    };

    var saving = false;
    String? sheetError;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [
          nameCtrl,
          descCtrl,
          phoneCtrl,
          instaCtrl,
          addressCtrl,
          cityCtrl,
          stateCtrl,
          countryCtrl,
          pincodeCtrl,
          latCtrl,
          lngCtrl,
          openCtrl,
          closeCtrl,
        ],
        child: StatefulBuilder(
          builder: (context, setSheet) {
            Future<void> pickTime(TextEditingController target) async {
              final existing = _parseTimeOfDay(target.text);
              final picked = await showTimePicker(
                context: context,
                initialTime: existing ?? const TimeOfDay(hour: 6, minute: 0),
                builder: (pickerContext, child) => MediaQuery(
                  data: MediaQuery.of(
                    pickerContext,
                  ).copyWith(alwaysUse24HourFormat: true),
                  child: child!,
                ),
              );
              if (picked != null) {
                setSheet(() {
                  final hh = picked.hour.toString().padLeft(2, '0');
                  final mm = picked.minute.toString().padLeft(2, '0');
                  target.text = '$hh:$mm';
                });
              }
            }

            return MemberTaskSheet(
              title: 'Edit gym profile',
              formKey: formKey,
              busy: saving,
              sections: [
                MemberSheetPanel(
                  title: 'Brand & contact',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      TextFormField(
                        controller: nameCtrl,
                        maxLength: 160,
                        decoration: const InputDecoration(
                          labelText: 'Gym name *',
                          prefixIcon: Icon(Icons.storefront_outlined),
                          counterText: '',
                        ),
                        validator: (v) {
                          final text = v?.trim() ?? '';
                          if (text.isEmpty) return 'Enter your gym name.';
                          if (text.length > 160) {
                            return 'Gym name must be under 160 characters.';
                          }
                          return null;
                        },
                      ),
                      TextFormField(
                        controller: descCtrl,
                        minLines: 3,
                        maxLines: 5,
                        maxLength: 5000,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                          hintText:
                              'Describe training zones, coaching quality, and equipment highlights.',
                        ),
                        validator: (v) {
                          if ((v?.length ?? 0) > 5000) {
                            return 'Description must be 5,000 characters or fewer.';
                          }
                          return null;
                        },
                      ),
                      TextFormField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        maxLength: 40,
                        decoration: const InputDecoration(
                          labelText: 'Contact number',
                          hintText: '+91 98765 43210',
                          prefixIcon: Icon(Icons.call_outlined),
                          counterText: '',
                        ),
                        validator: (v) {
                          final text = v?.trim() ?? '';
                          if (text.isEmpty) return null;
                          if (!RegExp(r'^[0-9+\-\s()]+$').hasMatch(text)) {
                            return 'Enter a valid phone number.';
                          }
                          final digits = text.replaceAll(RegExp(r'\D'), '');
                          if (digits.length < 7 || digits.length > 15) {
                            return 'Phone number must have 7 to 15 digits.';
                          }
                          return null;
                        },
                      ),
                      TextFormField(
                        controller: instaCtrl,
                        maxLength: 255,
                        decoration: const InputDecoration(
                          labelText: 'Instagram profile / handle',
                          hintText: '@gymatlas',
                          prefixIcon: Icon(Icons.alternate_email_rounded),
                          counterText: '',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                MemberSheetPanel(
                  title: 'Location & coordinates',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      TextFormField(
                        controller: addressCtrl,
                        maxLength: 255,
                        decoration: const InputDecoration(
                          labelText: 'Street address',
                          prefixIcon: Icon(Icons.location_on_outlined),
                          counterText: '',
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: cityCtrl,
                              maxLength: 120,
                              decoration: const InputDecoration(
                                labelText: 'City *',
                                counterText: '',
                              ),
                              validator: (v) {
                                final text = v?.trim() ?? '';
                                if (text.isEmpty) return 'City is required.';
                                if (text.length > 120) {
                                  return 'City is too long.';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: stateCtrl,
                              maxLength: 120,
                              decoration: const InputDecoration(
                                labelText: 'State',
                                counterText: '',
                              ),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: countryCtrl,
                              maxLength: 120,
                              decoration: const InputDecoration(
                                labelText: 'Country',
                                counterText: '',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: pincodeCtrl,
                              maxLength: 20,
                              keyboardType: TextInputType.text,
                              decoration: const InputDecoration(
                                labelText: 'Pincode',
                                counterText: '',
                              ),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: latCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    signed: true,
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Latitude',
                                hintText: '28.6139',
                              ),
                              validator: (v) {
                                final latText = v?.trim() ?? '';
                                final lngText = lngCtrl.text.trim();
                                if (latText.isEmpty && lngText.isEmpty) {
                                  return null;
                                }
                                if (latText.isEmpty) {
                                  return 'Required with longitude.';
                                }
                                final parsed = double.tryParse(latText);
                                if (parsed == null ||
                                    parsed < -90 ||
                                    parsed > 90) {
                                  return 'Must be -90 to 90.';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: lngCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    signed: true,
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Longitude',
                                hintText: '77.2090',
                              ),
                              validator: (v) {
                                final lngText = v?.trim() ?? '';
                                final latText = latCtrl.text.trim();
                                if (latText.isEmpty && lngText.isEmpty) {
                                  return null;
                                }
                                if (lngText.isEmpty) {
                                  return 'Required with latitude.';
                                }
                                final parsed = double.tryParse(lngText);
                                if (parsed == null ||
                                    parsed < -180 ||
                                    parsed > 180) {
                                  return 'Must be -180 to 180.';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                MemberSheetPanel(
                  title: 'Operating hours & schedule',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: openCtrl,
                              readOnly: true,
                              onTap: () => pickTime(openCtrl),
                              decoration: InputDecoration(
                                labelText: 'Opening (HH:MM)',
                                prefixIcon: const Icon(
                                  Icons.schedule_rounded,
                                  size: 18,
                                ),
                                suffixIcon: openCtrl.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Clear opening time',
                                        onPressed: () =>
                                            setSheet(openCtrl.clear),
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                        ),
                                      ),
                              ),
                              validator: (v) =>
                                  _validateTimeFormat(v, allowEmpty: true),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: closeCtrl,
                              readOnly: true,
                              onTap: () => pickTime(closeCtrl),
                              decoration: InputDecoration(
                                labelText: 'Closing (HH:MM)',
                                prefixIcon: const Icon(
                                  Icons.schedule_rounded,
                                  size: 18,
                                ),
                                suffixIcon: closeCtrl.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Clear closing time',
                                        onPressed: () =>
                                            setSheet(closeCtrl.clear),
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                        ),
                                      ),
                              ),
                              validator: (v) {
                                final fmt = _validateTimeFormat(
                                  v,
                                  allowEmpty: true,
                                );
                                if (fmt != null) return fmt;
                                final open = _parseTimeOfDay(openCtrl.text);
                                final close = _parseTimeOfDay(v ?? '');
                                if (open != null && close != null) {
                                  final openMin = open.hour * 60 + open.minute;
                                  final closeMin =
                                      close.hour * 60 + close.minute;
                                  if (closeMin <= openMin) {
                                    return 'Closing must be after opening.';
                                  }
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'Audience preference',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final option in const [
                            ('all', 'Open to all'),
                            ('women_friendly', 'Women-friendly'),
                            ('women_only', 'Women-only'),
                          ])
                            _ChoicePill(
                              label: option.$2,
                              selected: audience == option.$1,
                              onTap: () =>
                                  setSheet(() => audience = option.$1),
                            ),
                        ],
                      ),
                      Text(
                        'Weekly off days',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final day in _weekDays)
                            _ChoicePill(
                              label: _pLabel(day),
                              selected: selectedWeeklyOff.contains(day),
                              onTap: () => setSheet(() {
                                if (selectedWeeklyOff.contains(day)) {
                                  selectedWeeklyOff.remove(day);
                                } else {
                                  selectedWeeklyOff.add(day);
                                }
                              }),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (catalog.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  MemberSheetPanel(
                    title: 'Facilities (${selectedFacilityIds.length} selected)',
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in catalog)
                          if (_pInt(item['id']) case final fid?)
                            _ChoicePill(
                              label: _pText(item['name']) ?? 'Facility #$fid',
                              selected: selectedFacilityIds.contains(fid),
                              onTap: () => setSheet(() {
                                if (selectedFacilityIds.contains(fid)) {
                                  selectedFacilityIds.remove(fid);
                                } else {
                                  selectedFacilityIds.add(fid);
                                }
                              }),
                            ),
                      ],
                    ),
                  ),
                ],
              ],
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (sheetError != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        sheetError!,
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ),
                  GradientButton(
                    label: saving ? 'Saving...' : 'Save gym profile',
                    icon: Icons.check_rounded,
                    loading: saving,
                    expanded: true,
                    onPressed: saving
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) return;
                            setSheet(() {
                              saving = true;
                              sheetError = null;
                            });
                            final open = _normalizeTime(openCtrl.text);
                            final close = _normalizeTime(closeCtrl.text);
                            final lat = double.tryParse(latCtrl.text.trim());
                            final lng = double.tryParse(lngCtrl.text.trim());

                            try {
                              await widget.repository.updateGymProfile({
                                'name': nameCtrl.text.trim(),
                                'description': descCtrl.text.trim(),
                                'contact_number': phoneCtrl.text.trim(),
                                'instagram_profile': instaCtrl.text.trim(),
                                'women_friendly':
                                    audience == 'women_friendly' ||
                                    audience == 'women_only',
                                'women_only': audience == 'women_only',
                                'address_line': addressCtrl.text.trim(),
                                'city': cityCtrl.text.trim(),
                                'state': stateCtrl.text.trim(),
                                'country': countryCtrl.text.trim().isEmpty
                                    ? 'India'
                                    : countryCtrl.text.trim(),
                                'pincode': pincodeCtrl.text.trim(),
                                'latitude': lat,
                                'longitude': lng,
                                'timezone': indiaTimeZone,
                                'opening_time': open.isEmpty ? null : open,
                                'closing_time': close.isEmpty ? null : close,
                                'weekly_off': selectedWeeklyOff.toList(),
                                'facility_ids': selectedFacilityIds.toList(),
                              });
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop(true);
                              }
                            } catch (error) {
                              if (sheetContext.mounted) {
                                setSheet(() {
                                  saving = false;
                                  sheetError = userFacingError(error);
                                });
                              }
                            }
                          },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Gym profile updated.')));
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _loading && _profile.isEmpty;
    final branches = (_profile['branches'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final facilities = (_profile['facilities'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final approval =
        (_pText(_profile['approval_status']) ??
                _pText(_profile['public_listing_approval_status']) ??
                'pending')
            .toLowerCase();
    final isPublic = _profile['public_listing_enabled'] == true;
    final logoUrl = _pText(_profile['logo_url']);
    final coverUrl = _pText(_profile['cover_image_url']);
    final score = _completionPercent;
    final missingItems = _checklist.where((item) => !item.done).toList();
    final theme = Theme.of(context).textTheme;

    return SafeArea(
      top: false,
      child: AsyncStateView(
        isLoading: waiting,
        error: _error,
        onRetry: _load,
        loadingChild: const LoadingState(label: 'Loading gym profile...'),
        child: RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MemberSheetPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: AspectRatio(
                              aspectRatio: 16 / 6,
                              child: coverUrl != null
                                  ? Image.network(
                                      coverUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          _coverPlaceholder(),
                                    )
                                  : _coverPlaceholder(),
                            ),
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 28,
                                backgroundColor: AppColors.primary.withValues(
                                  alpha: 0.12,
                                ),
                                backgroundImage: logoUrl != null
                                    ? NetworkImage(logoUrl)
                                    : null,
                                child: logoUrl != null
                                    ? null
                                    : const Icon(
                                        Icons.storefront_rounded,
                                        color: AppColors.primary,
                                      ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 4,
                                  children: [
                                    Text(
                                      _pText(_profile['name']) ?? 'Gym Profile',
                                      style: theme.titleLarge,
                                    ),
                                    Text(
                                      [
                                        _pText(_profile['city']),
                                        _pText(_profile['state']),
                                        _pText(_profile['pincode']),
                                      ].whereType<String>().join(' · '),
                                      style: theme.bodySmall,
                                    ),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        StatusBadge(
                                          label: _pLabel(approval),
                                          color: approval == 'approved'
                                              ? AppColors.success
                                              : AppColors.warning,
                                        ),
                                        StatusBadge(
                                          label: isPublic
                                              ? 'Public listing on'
                                              : 'Private',
                                          color: isPublic
                                              ? AppColors.info
                                              : AppColors.textMuted,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TeamRosterSummary(
                      metrics: {
                        'Profile': '$score%',
                        'Branches': branches.length,
                        'Facilities': facilities.length,
                      },
                    ),
                    const Divider(height: 1, color: AppColors.stroke),
                    if (_canEdit) ...[
                      const SizedBox(height: 12),
                      GradientButton(
                        label: 'Edit gym profile',
                        icon: Icons.edit_outlined,
                        expanded: true,
                        onPressed: _openEditSheet,
                      ),
                    ],
                    const SizedBox(height: 12),
                    AtlasPillTabBar(
                      surface: AppColors.surfaceOverlay,
                      borderColor: AppColors.stroke,
                      expand: true,
                      children: [
                        AtlasPillTab(
                          label: 'Overview',
                          icon: Icons.storefront_outlined,
                          active: _tab == 0,
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () => setState(() => _tab = 0),
                        ),
                        AtlasPillTab(
                          label: 'Media',
                          icon: Icons.photo_library_outlined,
                          active: _tab == 1,
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () => setState(() => _tab = 1),
                        ),
                        AtlasPillTab(
                          label: 'Branches',
                          icon: Icons.location_city_rounded,
                          active: _tab == 2,
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () => setState(() => _tab = 2),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                ),
              ),
              if (_tab == 0)
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      if (missingItems.isNotEmpty)
                        MemberSheetPanel(
                          title: 'Profile checklist ($score% complete)',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 8,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: score / 100,
                                  minHeight: 6,
                                  backgroundColor: AppColors.surfaceMuted,
                                  color: score >= 80
                                      ? AppColors.success
                                      : AppColors.primary,
                                ),
                              ),
                              for (final item in missingItems)
                                InkWell(
                                  onTap: () {
                                    if (item.actionTab != null) {
                                      setState(() => _tab = item.actionTab!);
                                    } else if (_canEdit) {
                                      _openEditSheet();
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(10),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.radio_button_unchecked_rounded,
                                          size: 16,
                                          color: AppColors.warning,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            item.label,
                                            style: theme.bodyMedium,
                                          ),
                                        ),
                                        const Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: AppColors.textMuted,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      MemberSheetPanel(
                        title: 'Identity & contact',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: [
                            Text(
                              _pText(_profile['description']) ??
                                  'Add a short overview of your gym floor, coaching style, and amenities.',
                              style: theme.bodyMedium,
                            ),
                            const Divider(height: 4, color: AppColors.stroke),
                            _profileInfoLine(
                              context,
                              'Contact',
                              _pText(_profile['contact_number']) ?? 'Not set',
                              onCopy: _pText(_profile['contact_number']) == null
                                  ? null
                                  : () => _copyValue(
                                      'Contact number',
                                      _pText(_profile['contact_number'])!,
                                    ),
                            ),
                            _profileInfoLine(
                              context,
                              'Instagram',
                              _pText(_profile['instagram_profile']) ?? 'Not set',
                            ),
                            _profileInfoLine(
                              context,
                              'Audience',
                              _profile['women_only'] == true
                                  ? 'Women-only'
                                  : (_profile['women_friendly'] == true
                                        ? 'Women-friendly'
                                        : 'Open to all'),
                            ),
                            if (_pText(_profile['slug']) case final slug?)
                              _profileInfoLine(
                                context,
                                'Listing slug',
                                slug,
                                onCopy: () => _copyValue('Listing slug', slug),
                              ),
                          ],
                        ),
                      ),
                      MemberSheetPanel(
                        title: 'Hours & location',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: [
                            AdminMetricStrip(
                              metrics: [
                                (
                                  label: 'Opening',
                                  value:
                                      _normalizeTime(_profile['opening_time'])
                                          .isEmpty
                                      ? '--'
                                      : _normalizeTime(
                                          _profile['opening_time'],
                                        ),
                                ),
                                (
                                  label: 'Closing',
                                  value:
                                      _normalizeTime(_profile['closing_time'])
                                          .isEmpty
                                      ? '--'
                                      : _normalizeTime(
                                          _profile['closing_time'],
                                        ),
                                ),
                                (
                                  label: 'Timezone',
                                  value:
                                      _pText(_profile['timezone']) ??
                                      indiaTimeZone,
                                ),
                              ],
                            ),
                            if ((_profile['weekly_off'] as List<dynamic>? ??
                                    const [])
                                .isNotEmpty) ...[
                              const Divider(height: 4, color: AppColors.stroke),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final day
                                      in (_profile['weekly_off']
                                              as List<dynamic>? ??
                                          const []))
                                    StatusBadge(
                                      label: 'Off: ${_pLabel(day)}',
                                      color: AppColors.warning,
                                    ),
                                ],
                              ),
                            ],
                            const Divider(height: 4, color: AppColors.stroke),
                            _profileInfoLine(
                              context,
                              'Address',
                              [
                                    _pText(_profile['address_line']) ??
                                        _pText(_profile['address']),
                                    _pText(_profile['city']),
                                    _pText(_profile['state']),
                                    _pText(_profile['country']),
                                    _pText(_profile['pincode']),
                                  ].whereType<String>().join(', ').isEmpty
                                  ? 'Location details not added yet'
                                  : [
                                      _pText(_profile['address_line']) ??
                                          _pText(_profile['address']),
                                      _pText(_profile['city']),
                                      _pText(_profile['state']),
                                      _pText(_profile['country']),
                                      _pText(_profile['pincode']),
                                    ].whereType<String>().join(', '),
                            ),
                            if (_profile['latitude'] != null &&
                                _profile['longitude'] != null)
                              _profileInfoLine(
                                context,
                                'Coordinates',
                                '${_profile['latitude']}, ${_profile['longitude']}',
                              ),
                          ],
                        ),
                      ),
                      MemberSheetPanel(
                        title: 'Facilities (${facilities.length})',
                        child: facilities.isEmpty
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 8,
                                children: [
                                  Text(
                                    'No facilities mapped yet. Select gym facilities so members see accurate amenities.',
                                    style: theme.bodySmall,
                                  ),
                                  if (_canEdit)
                                    TextButton.icon(
                                      onPressed: _openEditSheet,
                                      icon: const Icon(
                                        Icons.add_circle_outline_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('Map facilities'),
                                    ),
                                ],
                              )
                            : Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final facility in facilities)
                                    StatusBadge(
                                      label:
                                          _pText(facility['name']) ??
                                          'Facility',
                                      color: AppColors.primary,
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ),
                )
              else if (_tab == 1)
                SliverToBoxAdapter(
                  child: GymMediaManager(
                    repository: widget.repository,
                    profile: _profile,
                    canEdit: _canEdit,
                    onUpdated: (updated) => setState(() => _profile = updated),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      if (branches.isEmpty)
                        const EmptyState(
                          title: 'No branches listed',
                          message: 'Create a branch in Branches setup.',
                          icon: Icons.location_city_rounded,
                        )
                      else
                        for (final branch in branches)
                          AttendanceEntryCard(
                            icon: Icons.location_city_rounded,
                            title: _pText(branch['name']) ?? 'Branch',
                            subtitle:
                                [
                                  _pText(branch['address_line']) ??
                                      _pText(branch['address']),
                                  _pText(branch['city']),
                                ].whereType<String>().join(' · '),
                            badge: StatusBadge(
                              label: branch['is_active'] == false
                                  ? 'Inactive'
                                  : 'Active',
                              color: branch['is_active'] == false
                                  ? AppColors.textMuted
                                  : AppColors.success,
                            ),
                            details: AdminMetricStrip(
                              metrics: [
                                (
                                  label: 'City',
                                  value: _pText(branch['city']) ?? '--',
                                ),
                                (
                                  label: 'Facilities',
                                  value:
                                      '${(branch['facilities'] as List? ?? const []).length}',
                                ),
                              ],
                            ),
                          ),
                      if (widget.onOpenSection != null)
                        GradientButton(
                          label: 'Manage branches',
                          icon: Icons.open_in_new_rounded,
                          variant: GradientButtonVariant.secondary,
                          expanded: true,
                          onPressed: () => widget.onOpenSection!('Branches'),
                        ),
                    ],
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _coverPlaceholder() => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          AppColors.primary.withValues(alpha: 0.16),
          AppColors.info.withValues(alpha: 0.10),
        ],
      ),
    ),
    child: const Center(
      child: Icon(
        Icons.storefront_rounded,
        size: 36,
        color: AppColors.primary,
      ),
    ),
  );

  Widget _profileInfoLine(
    BuildContext context,
    String label,
    String value, {
    VoidCallback? onCopy,
  }) {
    final theme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: theme.bodySmall?.copyWith(color: AppColors.textMuted),
          ),
        ),
        Expanded(child: Text(value, style: theme.bodyMedium)),
        if (onCopy != null)
          IconButton(
            tooltip: 'Copy $label',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded, size: 16),
          ),
      ],
    );
  }
}

class _ProfileChecklistItem {
  const _ProfileChecklistItem({
    required this.label,
    required this.done,
    required this.actionTab,
  });

  final String label;
  final bool done;
  final int? actionTab;
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.12)
          : AppColors.surfaceSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.stroke,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: selected ? AppColors.primary : AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

const List<String> _weekDays = <String>[
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

Map<String, dynamic> _pMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

int? _pInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

String? _pText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String _pLabel(Object? value) {
  final words = (value?.toString() ?? '').replaceAll('_', ' ').trim();
  return words.isEmpty ? '' : '${words[0].toUpperCase()}${words.substring(1)}';
}

String _normalizeTime(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  if (text.isEmpty) return '';
  final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(text);
  if (match == null) return text;
  final hour = int.tryParse(match.group(1)!);
  final min = int.tryParse(match.group(2)!);
  if (hour == null || min == null || hour > 23 || min > 59) return text;
  return '${hour.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
}

TimeOfDay? _parseTimeOfDay(String raw) {
  final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(raw.trim());
  if (match == null) return null;
  final hour = int.tryParse(match.group(1)!);
  final min = int.tryParse(match.group(2)!);
  if (hour == null || min == null || hour > 23 || min > 59) return null;
  return TimeOfDay(hour: hour, minute: min);
}

String? _validateTimeFormat(String? raw, {bool allowEmpty = false}) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return allowEmpty ? null : 'Enter time as HH:MM.';
  if (_parseTimeOfDay(text) == null) return 'Use 24h HH:MM format.';
  return null;
}
