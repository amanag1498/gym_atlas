import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_member_picker.dart';
import 'gym_media_manager.dart';

Map<String, dynamic> _trainerMap(Object? value) =>
    Map<String, dynamic>.from(value as Map? ?? const {});

int? _trainerId(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

const List<String> _kCommonSpecialties = <String>[
  'Strength',
  'Conditioning',
  'Weight Loss',
  'Mobility',
  'HIIT',
  'Nutrition',
];

Future<bool?> showTrainerFormSheet(
  BuildContext context, {
  required AppUser appUser,
  required AdminRepository repository,
  List<Map<String, dynamic>>? branches,
  Map<String, dynamic> prefill = const {},
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: false,
  enableDrag: false,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) => _TrainerFormSheet(
    appUser: appUser,
    repository: repository,
    initialBranches: branches,
    prefill: prefill,
  ),
);

class _TrainerFormSheet extends StatefulWidget {
  const _TrainerFormSheet({
    required this.appUser,
    required this.repository,
    required this.initialBranches,
    required this.prefill,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final List<Map<String, dynamic>>? initialBranches;
  final Map<String, dynamic> prefill;

  @override
  State<_TrainerFormSheet> createState() => _TrainerFormSheetState();
}

class _TrainerFormSheetState extends State<_TrainerFormSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _photoUrlController;
  late final TextEditingController _primarySpecController;
  late final TextEditingController _extraSpecsController;
  late final TextEditingController _experienceController;
  late final TextEditingController _certificationsController;
  late final TextEditingController _bioController;
  late final TextEditingController _lookupController;

  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _eligibleUsers = const [];
  Map<String, dynamic>? _selectedEligibleUser;

  late String _userMode;
  late String _status;
  int? _selectedBranchId;
  Uint8List? _pickedPhotoBytes;
  bool _loadingBranches = true;
  String? _branchesError;
  bool _lookupBusy = false;
  bool _saving = false;
  String? _lookupError;
  String? _submitError;

  bool get _isEditing => _trainerId(widget.prefill['id']) != null;

  bool get _isGymWideRole => const [
    'gym_owner',
    'platform_admin',
  ].contains(widget.appUser.activeRole);

  @override
  void initState() {
    super.initState();
    final profile = _trainerMap(
      widget.prefill['trainer_profile'] ??
          widget.prefill['managed_trainer_profile'],
    );
    final assignedBranch = _trainerMap(
      profile['assigned_branch'] ?? profile['branch'],
    );

    _userMode = _isEditing
        ? 'new'
        : (widget.prefill['existing_user_id'] != null ? 'existing' : 'new');

    final rawStatus = profile['status']?.toString();
    _status = rawStatus == 'inactive' || profile['is_active'] == false
        ? 'inactive'
        : 'active';

    _selectedBranchId =
        _trainerId(profile['branch_id']) ??
        _trainerId(assignedBranch['id']) ??
        _trainerId(widget.prefill['branch_id']) ??
        (_isEditing ? null : widget.repository.activeBranchId);

    _nameController = TextEditingController(
      text: widget.prefill['name']?.toString() ?? '',
    );
    _emailController = TextEditingController(
      text: widget.prefill['email']?.toString() ?? '',
    );
    _phoneController = TextEditingController(
      text: widget.prefill['phone']?.toString() ?? '',
    );
    _photoUrlController = TextEditingController(
      text:
          (profile['profile_photo_url'] ??
                  widget.prefill['avatar'] ??
                  widget.prefill['profile_photo_url'])
              ?.toString() ??
          '',
    );

    final primarySpec =
        profile['primary_specialization']?.toString().trim() ??
        profile['specialization']?.toString().trim() ??
        '';
    final extraSpecs = (profile['specializations'] as List<dynamic>? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty && e != primarySpec)
        .toList();
    _primarySpecController = TextEditingController(text: primarySpec);
    _extraSpecsController = TextEditingController(text: extraSpecs.join(', '));

    _experienceController = TextEditingController(
      text: (profile['experience_years'] ?? 0).toString(),
    );
    final certifications =
        (profile['certifications'] as List<dynamic>? ?? const [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
    _certificationsController = TextEditingController(
      text: certifications.join(', '),
    );
    _bioController = TextEditingController(
      text: profile['bio']?.toString() ?? '',
    );
    _lookupController = TextEditingController();

    final providedBranches = widget.initialBranches;
    if (providedBranches != null && providedBranches.isNotEmpty) {
      _branches = providedBranches;
      _loadingBranches = false;
      _reconcileBranchSelection();
    } else {
      _loadBranches();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _photoUrlController.dispose();
    _primarySpecController.dispose();
    _extraSpecsController.dispose();
    _experienceController.dispose();
    _certificationsController.dispose();
    _bioController.dispose();
    _lookupController.dispose();
    super.dispose();
  }

  void _reconcileBranchSelection() {
    final validIds = _branches
        .map((b) => _trainerId(b['id']))
        .whereType<int>()
        .toSet();
    if (_selectedBranchId != null && !validIds.contains(_selectedBranchId)) {
      _selectedBranchId = null;
    }
    if (_selectedBranchId == null && !_isGymWideRole && validIds.length == 1) {
      _selectedBranchId = validIds.first;
    }
  }

  Future<void> _loadBranches() async {
    setState(() {
      _loadingBranches = true;
      _branchesError = null;
    });
    try {
      final response = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      if (!mounted) return;
      setState(() {
        _branches = response.items;
        _reconcileBranchSelection();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _branchesError = userFacingError(error));
    } finally {
      if (mounted) setState(() => _loadingBranches = false);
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
        targetType: 'trainer',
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

  void _toggleQuickSpecialty(String label) {
    final primary = _primarySpecController.text.trim();
    final extras = _extraSpecsController.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    setState(() {
      if (primary.isEmpty) {
        _primarySpecController.text = label;
      } else if (primary.toLowerCase() == label.toLowerCase()) {
        if (extras.isNotEmpty) {
          _primarySpecController.text = extras.removeAt(0);
          _extraSpecsController.text = extras.join(', ');
        } else {
          _primarySpecController.clear();
        }
      } else if (extras.any((e) => e.toLowerCase() == label.toLowerCase())) {
        extras.removeWhere((e) => e.toLowerCase() == label.toLowerCase());
        _extraSpecsController.text = extras.join(', ');
      } else {
        extras.add(label);
        _extraSpecsController.text = extras.join(', ');
      }
    });
  }

  bool _hasSpecialty(String label) {
    final lower = label.toLowerCase();
    if (_primarySpecController.text.trim().toLowerCase() == lower) return true;
    return _extraSpecsController.text
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .contains(lower);
  }

  Future<void> _submit() async {
    if (_saving || _loadingBranches || _branchesError != null) return;
    setState(() => _submitError = null);

    if (_userMode == 'existing' && !_isEditing) {
      if (_trainerId(_selectedEligibleUser?['id']) == null) {
        setState(
          () => _submitError =
              'Search and select an existing Gym Atlas user to continue.',
        );
        return;
      }
    } else if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    if (!_isGymWideRole && _selectedBranchId == null) {
      setState(() => _submitError = 'Select a branch for this trainer.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final trainerId = _trainerId(widget.prefill['id']);
      final primarySpec = _primarySpecController.text.trim();
      final specializations = <String>{
        if (primarySpec.isNotEmpty) primarySpec,
        ..._extraSpecsController.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty),
      }.toList();
      final photo = _userMode == 'existing' && !_isEditing
          ? null
          : _pickedPhotoBytes;

      final payload = <String, dynamic>{
        'branch_id': _selectedBranchId ?? (photo == null ? null : ''),
        'profile_photo_url': _photoUrlController.text.trim(),
        'bio': _bioController.text.trim(),
        'specialization': primarySpec,
        'specializations': specializations,
        'experience_years':
            int.tryParse(_experienceController.text.trim()) ?? 0,
        'certifications': _certificationsController.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        'status': _status,
      };

      if (_userMode == 'existing' && !_isEditing) {
        payload['existing_user_id'] = _trainerId(_selectedEligibleUser!['id']);
      } else {
        payload['name'] = _nameController.text.trim();
        payload['email'] = _emailController.text.trim();
        if (_isEditing || _phoneController.text.trim().isNotEmpty) {
          payload['phone'] = _phoneController.text.trim();
        }
      }

      if (trainerId == null) {
        await widget.repository.createTrainer(payload, profilePhotoBytes: photo);
      } else {
        await widget.repository.updateTrainer(
          trainerId,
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
            label: 'trainer photo',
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
            validator: (value) => (value ?? '').trim().isEmpty
                ? 'Trainer name is required'
                : null,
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
    const options = [
      (
        value: 'active',
        title: 'Active trainer',
        subtitle: 'Visible on floor roster and open for member assignments',
        icon: Icons.verified_user_rounded,
      ),
      (
        value: 'inactive',
        title: 'Inactive trainer',
        subtitle: 'Paused from new assignments while keeping history',
        icon: Icons.pause_circle_outline_rounded,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Roster status', style: theme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Control whether this coach can currently be assigned to members.',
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
                      color: selected
                          ? AppColors.primary
                          : AppColors.strokeStrong,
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

  Widget _buildBranchSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final validBranches = _branches
        .where((branch) => _trainerId(branch['id']) != null)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Branch scope', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          _isGymWideRole
              ? 'Assign a specific branch or keep gym-wide access'
              : 'Select the primary branch for this trainer',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (_loadingBranches && validBranches.isEmpty)
          const LoadingState(label: 'Loading branches…')
        else if (_branchesError != null)
          ErrorState(message: _branchesError!, onRetry: _loadBranches)
        else if (validBranches.isEmpty && !_isGymWideRole)
          Text(
            'No branches configured yet for this gym.',
            style: theme.bodySmall,
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_isGymWideRole)
                _branchPill(
                  theme,
                  label: 'All gym branches',
                  selected: _selectedBranchId == null,
                  icon: Icons.apartment_rounded,
                  onTap: () => setState(() => _selectedBranchId = null),
                ),
              for (final branch in validBranches)
                () {
                  final id = _trainerId(branch['id'])!;
                  return _branchPill(
                    theme,
                    label: branch['name']?.toString() ?? 'Branch',
                    selected: _selectedBranchId == id,
                    icon: Icons.storefront_outlined,
                    onTap: () => setState(() => _selectedBranchId = id),
                  );
                }(),
            ],
          ),
      ],
    );
  }

  Widget _branchPill(
    TextTheme theme, {
    required String label,
    required bool selected,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: _saving ? null : onTap,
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
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.labelLarge?.copyWith(
                  color: selected ? AppColors.primary : AppColors.textPrimary,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoachingSection(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Coaching profile', style: theme.titleMedium),
        const SizedBox(height: 2),
        Text(
          'Highlight specialties, experience, and credentials for members.',
          style: theme.bodySmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final spec in _kCommonSpecialties)
              () {
                final selected = _hasSpecialty(spec);
                return InkWell(
                  onTap: _saving ? null : () => _toggleQuickSpecialty(spec),
                  borderRadius: BorderRadius.circular(999),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColors.primary.withValues(alpha: 0.10)
                          : AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected ? AppColors.primary : AppColors.stroke,
                        width: selected ? 1.3 : 1,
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
                          spec,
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
        const SizedBox(height: 14),
        TextFormField(
          controller: _primarySpecController,
          enabled: !_saving,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Primary specialization',
            prefixIcon: Icon(Icons.fitness_center_rounded),
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _extraSpecsController,
          enabled: !_saving,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Additional specializations (comma separated)',
            prefixIcon: Icon(Icons.style_outlined),
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _experienceController,
          enabled: !_saving,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Experience (years)',
            prefixIcon: Icon(Icons.timeline_rounded),
          ),
          validator: (value) {
            final text = (value ?? '').trim();
            if (text.isEmpty) return null;
            final years = int.tryParse(text);
            if (years == null || years < 0 || years > 80) {
              return 'Enter a number from 0 to 80';
            }
            return null;
          },
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _certificationsController,
          enabled: !_saving,
          decoration: const InputDecoration(
            labelText: 'Certifications (comma separated)',
            prefixIcon: Icon(Icons.workspace_premium_outlined),
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _bioController,
          enabled: !_saving,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Bio (optional)',
            prefixIcon: Icon(Icons.notes_rounded),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final sheetTitle = _isEditing ? 'Edit trainer' : 'Add trainer';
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
                    _buildBranchSection(context),
                    const SizedBox(height: 20),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 20),
                    _buildCoachingSection(context),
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
                label: _saving
                    ? 'Saving…'
                    : (_isEditing ? 'Save changes' : 'Send invitation'),
                icon: _isEditing
                    ? Icons.check_rounded
                    : Icons.person_add_alt_1_rounded,
                expanded: true,
                loading: _saving,
                onPressed: _saving || _loadingBranches || _branchesError != null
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
