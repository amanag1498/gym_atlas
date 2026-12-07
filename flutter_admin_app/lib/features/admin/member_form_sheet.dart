import 'package:gym_flutter_core/india_time.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_member_picker.dart';
import 'gym_media_manager.dart';

Map<String, dynamic> _memberMap(Object? value) =>
    Map<String, dynamic>.from(value as Map? ?? const {});

int? _memberId(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

String _memberText(Object? value) => value?.toString().trim() ?? '';

const List<String> _kGoalSuggestions = <String>[
  'Fat loss',
  'Muscle gain',
  'Strength',
  'Endurance',
  'Mobility',
  'General fitness',
];

const List<(String value, String label, IconData icon)> _kGenderOptions = [
  ('male', 'Male', Icons.male_rounded),
  ('female', 'Female', Icons.female_rounded),
  ('non_binary', 'Non-binary', Icons.transgender_rounded),
  ('prefer_not_to_say', 'Prefer not to say', Icons.shield_outlined),
];

/// Opens the redesigned Add / Edit Member bottom sheet matching Staff and Trainer sheets.
Future<bool?> showMemberFormSheet(
  BuildContext context, {
  required AppUser appUser,
  required AdminRepository repository,
  List<Map<String, dynamic>>? branches,
  List<Map<String, dynamic>>? trainers,
  Map<String, dynamic> prefill = const {},
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: false,
  enableDrag: false,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) => _MemberFormSheet(
    appUser: appUser,
    repository: repository,
    initialBranches: branches,
    initialTrainers: trainers,
    prefill: prefill,
  ),
);

class _MemberFormSheet extends StatefulWidget {
  const _MemberFormSheet({
    required this.appUser,
    required this.repository,
    required this.initialBranches,
    required this.initialTrainers,
    required this.prefill,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final List<Map<String, dynamic>>? initialBranches;
  final List<Map<String, dynamic>>? initialTrainers;
  final Map<String, dynamic> prefill;

  @override
  State<_MemberFormSheet> createState() => _MemberFormSheetState();
}

class _MemberFormSheetState extends State<_MemberFormSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _photoUrlController;
  late final TextEditingController _dobController;
  late final TextEditingController _fitnessGoalController;
  late final TextEditingController _heightController;
  late final TextEditingController _weightController;
  late final TextEditingController _medicalNotesController;
  late final TextEditingController _injuryNotesController;
  late final TextEditingController _emergencyNameController;
  late final TextEditingController _emergencyPhoneController;
  late final TextEditingController _lookupController;

  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _trainers = const [];
  List<Map<String, dynamic>> _eligibleUsers = const [];
  Map<String, dynamic>? _selectedEligibleUser;

  late String _userMode;
  late String _status;
  late String _experienceLevel;
  String? _gender;
  int? _selectedBranchId;
  int? _selectedTrainerId;
  Uint8List? _pickedPhotoBytes;

  bool _loadingOptions = true;
  String? _optionsError;
  bool _lookupBusy = false;
  bool _saving = false;
  String? _lookupError;
  String? _submitError;

  bool get _isEditing => _memberId(widget.prefill['id']) != null;

  bool get _isGymWideRole => const [
    'gym_owner',
    'platform_admin',
  ].contains(widget.appUser.activeRole);

  @override
  void initState() {
    super.initState();
    final prefill = widget.prefill;
    final profile = _memberMap(prefill['member_profile']);
    final assignedBranch = _memberMap(
      profile['assigned_branch'] ?? profile['branch'] ?? prefill['branch'],
    );

    _userMode = _isEditing
        ? 'new'
        : (prefill['existing_user_id'] != null ? 'existing' : 'new');

    final existingUserId = _memberId(prefill['existing_user_id']);
    if (existingUserId != null && !_isEditing) {
      _selectedEligibleUser = {
        'id': existingUserId,
        'name': _memberText(prefill['name']),
        'email': _memberText(prefill['email']),
        'phone': _memberText(prefill['phone']),
      };
    }

    final rawStatus =
        (profile['membership_status'] ?? prefill['membership_status'] ?? prefill['status'])
            ?.toString()
            .trim()
            .toLowerCase();
    _status = const ['active', 'inactive', 'expired'].contains(rawStatus)
        ? rawStatus!
        : ((profile['is_active'] == false || prefill['is_active'] == false)
              ? 'inactive'
              : 'active');

    final rawExperience =
        (profile['experience_level'] ?? prefill['experience_level'])
            ?.toString()
            .trim()
            .toLowerCase();
    _experienceLevel = const [
      'beginner',
      'intermediate',
      'advanced',
    ].contains(rawExperience)
        ? rawExperience!
        : 'beginner';

    final rawGender = (profile['gender'] ?? prefill['gender'])
        ?.toString()
        .trim()
        .toLowerCase();
    _gender = const [
      'male',
      'female',
      'non_binary',
      'prefer_not_to_say',
    ].contains(rawGender)
        ? rawGender
        : null;

    _selectedBranchId =
        _memberId(profile['branch_id']) ??
        _memberId(assignedBranch['id']) ??
        _memberId(prefill['branch_id']) ??
        (_isEditing ? null : widget.repository.activeBranchId);

    _selectedTrainerId =
        _memberId(profile['assigned_trainer_user_id']) ??
        _memberId(prefill['assigned_trainer_user_id']) ??
        _memberId(_memberMap(prefill['assigned_trainer'])['id']);

    _nameController = TextEditingController(text: _memberText(prefill['name']));
    _emailController = TextEditingController(
      text: _memberText(prefill['email']),
    );
    _phoneController = TextEditingController(
      text: _memberText(prefill['phone']),
    );
    _photoUrlController = TextEditingController(
      text: _memberText(
        prefill['avatar'] ??
            profile['avatar'] ??
            prefill['profile_photo_url'],
      ),
    );

    final rawDob = _memberText(prefill['date_of_birth'] ?? profile['date_of_birth']);
    final parsedDob = tryParseIndiaDate(rawDob);
    _dobController = TextEditingController(
      text: parsedDob != null
          ? DateFormat('yyyy-MM-dd').format(parsedDob)
          : rawDob,
    );

    _fitnessGoalController = TextEditingController(
      text: _memberText(profile['fitness_goal'] ?? prefill['fitness_goal']),
    );
    _heightController = TextEditingController(
      text: _memberText(profile['height_cm'] ?? prefill['height_cm']),
    );
    _weightController = TextEditingController(
      text: _memberText(profile['weight_kg'] ?? prefill['weight_kg']),
    );
    _medicalNotesController = TextEditingController(
      text: _memberText(profile['medical_notes'] ?? prefill['medical_notes']),
    );
    _injuryNotesController = TextEditingController(
      text: _memberText(profile['injury_notes'] ?? prefill['injury_notes']),
    );
    _emergencyNameController = TextEditingController(
      text: _memberText(
        profile['emergency_contact_name'] ?? prefill['emergency_contact_name'],
      ),
    );
    _emergencyPhoneController = TextEditingController(
      text: _memberText(
        profile['emergency_contact_phone'] ?? prefill['emergency_contact_phone'],
      ),
    );
    _lookupController = TextEditingController();

    if (widget.initialBranches != null && widget.initialTrainers != null) {
      _branches = widget.initialBranches!;
      _trainers = widget.initialTrainers!;
      _loadingOptions = false;
      _reconcileSelections();
    } else {
      _loadOptions();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _photoUrlController.dispose();
    _dobController.dispose();
    _fitnessGoalController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _medicalNotesController.dispose();
    _injuryNotesController.dispose();
    _emergencyNameController.dispose();
    _emergencyPhoneController.dispose();
    _lookupController.dispose();
    super.dispose();
  }

  void _reconcileSelections() {
    final validBranchIds =
        _branches.map((b) => _memberId(b['id'])).whereType<int>().toSet();
    if (_selectedBranchId != null && !validBranchIds.contains(_selectedBranchId)) {
      _selectedBranchId = null;
    }
    if (_selectedBranchId == null && validBranchIds.length == 1) {
      _selectedBranchId = validBranchIds.first;
    }

    final validTrainerIds =
        _trainers.map((t) => _memberId(t['id'])).whereType<int>().toSet();
    if (_selectedTrainerId != null &&
        !validTrainerIds.contains(_selectedTrainerId)) {
      _selectedTrainerId = null;
    }
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _optionsError = null;
    });
    try {
      final results = await Future.wait<PaginatedResponse<Map<String, dynamic>>>(
        [
          if (widget.initialBranches != null)
            Future.value(
              PaginatedResponse(
                items: widget.initialBranches!,
                currentPage: 1,
                lastPage: 1,
                total: widget.initialBranches!.length,
              ),
            )
          else
            widget.repository.fetchCollection('/gym/branches', perPage: 100),
          if (widget.initialTrainers != null)
            Future.value(
              PaginatedResponse(
                items: widget.initialTrainers!,
                currentPage: 1,
                lastPage: 1,
                total: widget.initialTrainers!.length,
              ),
            )
          else
            widget.repository.fetchCollection('/gym/trainers', perPage: 100),
        ],
      );
      if (!mounted) return;
      setState(() {
        _branches = results[0].items;
        _trainers = results[1].items;
        _reconcileSelections();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _optionsError = userFacingError(error));
    } finally {
      if (mounted) {
        setState(() => _loadingOptions = false);
      }
    }
  }

  Future<void> _searchExistingUsers() async {
    final query = _lookupController.text.trim();
    if (query.length < 2) {
      setState(
        () => _lookupError =
            'Enter at least 2 characters (name, email, or phone) to search.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _lookupBusy = true;
      _lookupError = null;
    });
    try {
      final users = await widget.repository.searchEligibleUsers(
        targetType: 'member',
        query: query,
      );
      if (!mounted) return;
      setState(() {
        _eligibleUsers = users;
        if (users.isEmpty) {
          _lookupError = 'No eligible Gym Atlas users matched "$query".';
        } else if (users.length == 1) {
          _selectedEligibleUser = users.first;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _lookupError = userFacingError(error));
    } finally {
      if (mounted) setState(() => _lookupBusy = false);
    }
  }

  Future<void> _pickDob() async {
    if (_saving) return;
    final parsed = tryParseIndiaDate(_dobController.text.trim());
    final now = indiaNow();
    final initial = parsed != null && !parsed.isAfter(now)
        ? parsed
        : DateTime(now.year - 25, now.month, now.day);
    final picked = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: initial,
      firstDate: DateTime(1920),
      lastDate: now,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dobController.text = DateFormat('yyyy-MM-dd').format(picked);
    });
  }

  Future<void> _submit() async {
    if (_saving || _loadingOptions || _optionsError != null) return;
    setState(() => _submitError = null);

    if (_userMode == 'existing' && !_isEditing) {
      if (_memberId(_selectedEligibleUser?['id']) == null) {
        setState(
          () => _submitError =
              'Search and select an existing Gym Atlas user to continue.',
        );
        return;
      }
      if (!(_formKey.currentState?.validate() ?? false)) {
        return;
      }
    } else if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);

    try {
      final memberId = _memberId(widget.prefill['id']);
      final photo =
          _userMode == 'existing' && !_isEditing ? null : _pickedPhotoBytes;
      final dobText = _dobController.text.trim();
      final heightText = _heightController.text.trim();
      final weightText = _weightController.text.trim();

      final payload = <String, dynamic>{
        'avatar': _photoUrlController.text.trim(),
        'branch_id': _selectedBranchId ?? (photo == null ? null : ''),
        'assigned_trainer_user_id':
            _selectedTrainerId ?? (photo == null ? null : ''),
        'fitness_goal': _fitnessGoalController.text.trim(),
        'gender': _gender ?? (photo == null ? null : ''),
        if (dobText.isNotEmpty) 'date_of_birth': dobText,
        'height_cm': heightText.isEmpty ? null : double.tryParse(heightText),
        'weight_kg': weightText.isEmpty ? null : double.tryParse(weightText),
        'experience_level': _experienceLevel,
        'medical_notes': _medicalNotesController.text.trim(),
        'injury_notes': _injuryNotesController.text.trim(),
        'emergency_contact_name': _emergencyNameController.text.trim(),
        'emergency_contact_phone': _emergencyPhoneController.text.trim(),
        'status': _status,
      };

      if (_userMode == 'existing' && !_isEditing) {
        payload['existing_user_id'] = _memberId(_selectedEligibleUser!['id']);
      } else {
        payload['name'] = _nameController.text.trim();
        payload['email'] = _emailController.text.trim();
        if (_isEditing || _phoneController.text.trim().isNotEmpty) {
          payload['phone'] = _phoneController.text.trim();
        }
      }

      if (memberId == null) {
        await widget.repository.createMember(
          payload,
          profilePhotoBytes: photo,
        );
      } else {
        await widget.repository.updateMember(
          memberId,
          payload,
          profilePhotoBytes: photo,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitError = userFacingError(error);
        _saving = false;
      });
    }
  }

  Widget _buildIdentitySection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_isEditing) ...[
          AtlasPillTabBar(
            surface: AppColors.surfaceSoft,
            borderColor: AppColors.stroke,
            expand: true,
            children: [
              AtlasPillTab(
                label: 'New account',
                icon: Icons.person_add_alt_1_rounded,
                active: _userMode == 'new',
                activeColor: AppColors.primary,
                activeBorderColor: AppColors.primaryBright,
                inactiveColor: AppColors.textSecondary,
                compact: true,
                onTap: _saving
                    ? () {}
                    : () => setState(() {
                        _userMode = 'new';
                        _lookupError = null;
                      }),
              ),
              AtlasPillTab(
                label: 'Existing user',
                icon: Icons.person_search_rounded,
                active: _userMode == 'existing',
                activeColor: AppColors.primary,
                activeBorderColor: AppColors.primaryBright,
                inactiveColor: AppColors.textSecondary,
                compact: true,
                onTap: _saving
                    ? () {}
                    : () => setState(() {
                        _userMode = 'existing';
                        _submitError = null;
                      }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.mail_outline_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _userMode == 'existing'
                        ? 'Link an existing Gym Atlas user to this gym without creating a duplicate account.'
                        : 'An enrollment invite email will be sent so this member sets their password and checks in.',
                    style: theme.bodySmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_userMode == 'existing' && !_isEditing) ...[
          if (_selectedEligibleUser != null)
            Material(
              color: AppColors.primary.withValues(alpha: 0.06),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: AppColors.primary.withValues(alpha: 0.30),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: AttendanceMemberTile(
                member: _selectedEligibleUser!,
                selected: true,
                trailing: TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() => _selectedEligibleUser = null),
                  child: const Text('Change'),
                ),
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _lookupController,
                    enabled: !_saving && !_lookupBusy,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _searchExistingUsers(),
                    decoration: const InputDecoration(
                      labelText: 'Find existing Gym Atlas user',
                      hintText: 'Name, email, or phone',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AdminHeaderActionButton(
                  icon: _lookupBusy
                      ? Icons.hourglass_top_rounded
                      : Icons.arrow_forward_rounded,
                  tooltip: 'Search eligible users',
                  onTap: _lookupBusy ? () {} : _searchExistingUsers,
                ),
              ],
            ),
            if (_lookupError != null) ...[
              const SizedBox(height: 8),
              Text(
                _lookupError!,
                style: theme.bodySmall?.copyWith(color: AppColors.error),
              ),
            ],
            if (_eligibleUsers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Material(
                color: AppColors.surfaceSoft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppColors.stroke),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < _eligibleUsers.length; i++) ...[
                      AttendanceMemberTile(
                        member: _eligibleUsers[i],
                        onTap: () => setState(() {
                          _selectedEligibleUser = _eligibleUsers[i];
                          _submitError = null;
                        }),
                      ),
                      if (i < _eligibleUsers.length - 1)
                        const Divider(height: 1, color: AppColors.stroke),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ] else ...[
          AdminProfilePhotoField(
            label: 'member photo',
            selectedBytes: _pickedPhotoBytes,
            existingUrl: _photoUrlController.text.trim(),
            onPicked: (bytes) => setState(() => _pickedPhotoBytes = bytes),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _nameController,
            enabled: !_saving,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Full name',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? 'Member name is required' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _emailController,
            enabled: !_saving,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email address',
              prefixIcon: Icon(Icons.alternate_email_rounded),
            ),
            validator: (value) {
              final text = (value ?? '').trim();
              if (text.isEmpty) return 'Email address is required';
              if (!text.contains('@')) return 'Enter a valid email address';
              return null;
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _phoneController,
            enabled: !_saving,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Phone (optional)',
              prefixIcon: Icon(Icons.phone_outlined),
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _photoUrlController,
            enabled: !_saving,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Photo URL (optional)',
              prefixIcon: Icon(Icons.link_rounded),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStatusSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final options = [
      (
        value: 'active',
        title: 'Active member',
        subtitle: 'Cleared for attendance check-ins and active memberships',
        icon: Icons.verified_user_rounded,
      ),
      (
        value: 'inactive',
        title: 'Inactive member',
        subtitle: 'Access paused while keeping member profile and history',
        icon: Icons.pause_circle_outline_rounded,
      ),
      if (_isEditing || _status == 'expired')
        (
          value: 'expired',
          title: 'Expired',
          subtitle: 'Membership term has lapsed pending renewal',
          icon: Icons.event_busy_rounded,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Membership status', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          'Control whether this member can currently check in at the desk.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < options.length; i++) ...[
          () {
            final option = options[i];
            final selected = _status == option.value;
            return InkWell(
              onTap: _saving ? null : () => setState(() => _status = option.value),
              borderRadius: BorderRadius.circular(16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.primary.withValues(alpha: 0.07)
                      : AppColors.surfaceSoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected ? AppColors.primary : AppColors.stroke,
                    width: selected ? 1.4 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.primary.withValues(alpha: 0.14)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? AppColors.primary.withValues(alpha: 0.24)
                              : AppColors.stroke,
                        ),
                      ),
                      child: Icon(
                        option.icon,
                        size: 19,
                        color: selected
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            option.title,
                            style: theme.titleSmall?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(option.subtitle, style: theme.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color:
                          selected ? AppColors.primary : AppColors.strokeStrong,
                    ),
                  ],
                ),
              ),
            );
          }(),
          if (i < options.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildBranchAndTrainerSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final validBranches =
        _branches.where((b) => _memberId(b['id']) != null).toList();
    final validTrainers =
        _trainers.where((t) => _memberId(t['id']) != null).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Branch & coaching', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          'Assign a home branch and optional primary trainer.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (_loadingOptions && validBranches.isEmpty)
          const LoadingState(label: 'Loading branches & trainers…')
        else if (_optionsError != null)
          ErrorState(message: _optionsError!, onRetry: _loadOptions)
        else ...[
          Text('Home branch', style: theme.labelLarge),
          const SizedBox(height: 8),
          if (validBranches.isEmpty)
            Text(
              'No branches configured yet — defaults to gym-wide.',
              style: theme.bodySmall,
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_isGymWideRole && validBranches.length > 1)
                  _MemberChoicePill(
                    theme: theme,
                    label: 'Unassigned',
                    icon: Icons.apartment_rounded,
                    selected: _selectedBranchId == null,
                    enabled: !_saving,
                    onTap: () => setState(() => _selectedBranchId = null),
                  ),
                for (final branch in validBranches)
                  () {
                    final id = _memberId(branch['id'])!;
                    return _MemberChoicePill(
                      theme: theme,
                      label: branch['name']?.toString() ?? 'Branch',
                      icon: Icons.storefront_outlined,
                      selected: _selectedBranchId == id,
                      enabled: !_saving,
                      onTap: () => setState(() => _selectedBranchId = id),
                    );
                  }(),
              ],
            ),
          const SizedBox(height: 16),
          Text('Assigned trainer (optional)', style: theme.labelLarge),
          const SizedBox(height: 8),
          if (validTrainers.isEmpty)
            Text(
              'No trainers available yet.',
              style: theme.bodySmall,
            )
          else if (validTrainers.length <= 8)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _MemberChoicePill(
                  theme: theme,
                  label: 'No trainer',
                  icon: Icons.person_off_outlined,
                  selected: _selectedTrainerId == null,
                  enabled: !_saving,
                  onTap: () => setState(() => _selectedTrainerId = null),
                ),
                for (final trainer in validTrainers)
                  () {
                    final id = _memberId(trainer['id'])!;
                    return _MemberChoicePill(
                      theme: theme,
                      label: trainer['name']?.toString() ?? 'Trainer',
                      icon: Icons.fitness_center_rounded,
                      selected: _selectedTrainerId == id,
                      enabled: !_saving,
                      onTap: () => setState(() => _selectedTrainerId = id),
                    );
                  }(),
              ],
            )
          else
            DropdownButtonFormField<int?>(
              initialValue: _selectedTrainerId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Assigned trainer',
                prefixIcon: Icon(Icons.fitness_center_rounded),
              ),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('No trainer assigned'),
                ),
                for (final trainer in validTrainers)
                  DropdownMenuItem<int?>(
                    value: _memberId(trainer['id']),
                    child: Text(
                      trainer['name']?.toString() ?? 'Trainer',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _selectedTrainerId = value),
            ),
        ],
      ],
    );
  }

  Widget _buildFitnessProfileSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Fitness & personal details', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          'Body metrics, experience level, and training focus.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        Text('Experience level', style: theme.labelLarge),
        const SizedBox(height: 8),
        AtlasPillTabBar(
          surface: AppColors.surfaceSoft,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            AtlasPillTab(
              label: 'Beginner',
              icon: Icons.looks_one_outlined,
              active: _experienceLevel == 'beginner',
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: _saving
                  ? () {}
                  : () => setState(() => _experienceLevel = 'beginner'),
            ),
            AtlasPillTab(
              label: 'Intermediate',
              icon: Icons.trending_up_rounded,
              active: _experienceLevel == 'intermediate',
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: _saving
                  ? () {}
                  : () => setState(() => _experienceLevel = 'intermediate'),
            ),
            AtlasPillTab(
              label: 'Advanced',
              icon: Icons.bolt_rounded,
              active: _experienceLevel == 'advanced',
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: _saving
                  ? () {}
                  : () => setState(() => _experienceLevel = 'advanced'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text('Gender (optional)', style: theme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _MemberChoicePill(
              theme: theme,
              label: 'Not specified',
              icon: Icons.remove_circle_outline_rounded,
              selected: _gender == null,
              enabled: !_saving,
              onTap: () => setState(() => _gender = null),
            ),
            for (final option in _kGenderOptions)
              _MemberChoicePill(
                theme: theme,
                label: option.$2,
                icon: option.$3,
                selected: _gender == option.$1,
                enabled: !_saving,
                onTap: () => setState(() => _gender = option.$1),
              ),
          ],
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _dobController,
          enabled: !_saving,
          readOnly: true,
          onTap: _pickDob,
          decoration: InputDecoration(
            labelText: 'Date of birth (optional)',
            hintText: 'YYYY-MM-DD',
            prefixIcon: const Icon(Icons.cake_outlined),
            suffixIcon: _dobController.text.isEmpty
                ? const Icon(Icons.calendar_today_outlined, size: 18)
                : IconButton(
                    tooltip: 'Clear date of birth',
                    onPressed: _saving
                        ? null
                        : () => setState(() => _dobController.clear()),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
          ),
        ),
        const SizedBox(height: 14),
        Text('Quick fitness goals', style: theme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final goal in _kGoalSuggestions)
              () {
                final selected =
                    _fitnessGoalController.text.trim().toLowerCase() ==
                    goal.toLowerCase();
                return InkWell(
                  onTap: _saving
                      ? null
                      : () => setState(() {
                          if (selected) {
                            _fitnessGoalController.clear();
                          } else {
                            _fitnessGoalController.text = goal;
                          }
                        }),
                  borderRadius: BorderRadius.circular(14),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    constraints: const BoxConstraints(minHeight: 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.primary.withValues(alpha: 0.10)
                          : AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected ? AppColors.primary : AppColors.stroke,
                        width: selected ? 1.4 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          selected
                              ? Icons.check_circle_rounded
                              : Icons.add_circle_outline_rounded,
                          size: 15,
                          color: selected
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          goal,
                          style: theme.labelMedium?.copyWith(
                            color: selected
                                ? AppColors.primary
                                : AppColors.textPrimary,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }(),
          ],
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _fitnessGoalController,
          enabled: !_saving,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Fitness goal (optional)',
            hintText: 'e.g., Lose 5 kg and build upper-body strength',
            prefixIcon: Icon(Icons.flag_outlined),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: _heightController,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Height (cm)',
                  prefixIcon: Icon(Icons.height_rounded),
                ),
                validator: (value) {
                  final text = (value ?? '').trim();
                  if (text.isEmpty) return null;
                  final numVal = double.tryParse(text);
                  if (numVal == null || numVal < 0 || numVal > 500) {
                    return '0 to 500';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _weightController,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Weight (kg)',
                  prefixIcon: Icon(Icons.monitor_weight_outlined),
                ),
                validator: (value) {
                  final text = (value ?? '').trim();
                  if (text.isEmpty) return null;
                  final numVal = double.tryParse(text);
                  if (numVal == null || numVal < 0 || numVal > 1000) {
                    return '0 to 1000';
                  }
                  return null;
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildHealthAndEmergencySection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Health & emergency contact', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          'Optional medical context and desk emergency contact.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _medicalNotesController,
          enabled: !_saving,
          minLines: 2,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Medical notes (optional)',
            prefixIcon: Icon(Icons.medical_information_outlined),
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _injuryNotesController,
          enabled: !_saving,
          minLines: 2,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Injury notes (optional)',
            prefixIcon: Icon(Icons.healing_outlined),
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _emergencyNameController,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Emergency contact name (optional)',
            prefixIcon: Icon(Icons.contact_emergency_outlined),
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _emergencyPhoneController,
          enabled: !_saving,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Emergency contact phone (optional)',
            prefixIcon: Icon(Icons.phone_in_talk_outlined),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final sheetTitle = _isEditing ? 'Edit member' : 'Add member';
    final submitLabel = _saving
        ? 'Saving…'
        : (_isEditing
              ? 'Save changes'
              : (_userMode == 'existing'
                    ? 'Link member account'
                    : 'Send invitation'));

    return PopScope(
      canPop: !_saving,
      child: AttendanceSheetFrame(
        title: sheetTitle,
        busy: _saving,
        child: Column(
          children: [
            Expanded(
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  children: [
                    _buildIdentitySection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildStatusSection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildBranchAndTrainerSection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildFitnessProfileSection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildHealthAndEmergencySection(context),
                    if (_submitError != null) ...[
                      const SizedBox(height: 16),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _submitError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: AppColors.stroke),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: GradientButton(
                label: submitLabel,
                icon: _isEditing
                    ? Icons.check_rounded
                    : Icons.person_add_alt_1_rounded,
                expanded: true,
                loading: _saving,
                onPressed: _saving || _loadingOptions || _optionsError != null
                    ? null
                    : _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberChoicePill extends StatelessWidget {
  const _MemberChoicePill({
    required this.theme,
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final TextTheme theme;
  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.10)
              : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.stroke,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected ? Icons.check_circle_rounded : icon,
              size: 16,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.labelLarge?.copyWith(
                color: selected ? AppColors.primary : AppColors.textPrimary,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
