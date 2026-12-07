import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:gym_flutter_core/diet_plan_meals_editor.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_metric_strip.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

enum _DietTab { all, active, inactive, templates }

class DietPlansWorkspace extends StatefulWidget {
  const DietPlansWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<DietPlansWorkspace> createState() => _DietPlansWorkspaceState();
}

class _DietPlansWorkspaceState extends State<DietPlansWorkspace> {
  final TextEditingController _searchController = TextEditingController();

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int? _gymId;
  int? _branchId;
  String? _goalFilter;
  _DietTab _selectedTab = _DietTab.all;

  List<Map<String, dynamic>> _records = const [];
  List<Map<String, dynamic>> _templates = const [];
  List<Map<String, dynamic>> _members = const [];
  List<Map<String, dynamic>> _foodCatalog = const [];
  int _page = 1;
  int _lastPage = 1;
  int? _totalCount;

  bool get _hasMore => _page < _lastPage;

  bool get _isPlatform => widget.appUser.activeRole == 'platform_admin';

  bool get _canManage =>
      _isPlatform ||
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.activeRole == 'branch_manager' ||
      widget.appUser.hasPermission('diet_plan.manage');

  String? get _statusQuery => switch (_selectedTab) {
    _DietTab.active => 'active',
    _DietTab.inactive => 'inactive',
    _ => null,
  };

  List<Map<String, dynamic>> get _gyms => widget.appUser.gyms;

  List<Map<String, dynamic>> get _branches {
    final branches = <Map<String, dynamic>>[];
    final seen = <int>{};
    for (final gym in _gyms) {
      for (final raw in gym['branches'] as List<dynamic>? ?? const []) {
        final branch = Map<String, dynamic>.from(raw as Map);
        branch['gym_id'] ??= gym['id'];
        final id = _dInt(branch['id']);
        if (id != null && seen.add(id)) {
          branches.add(branch);
        }
      }
    }
    if (branches.isEmpty) {
      for (final branch in widget.appUser.branches) {
        final id = _dInt(branch['id']);
        if (id != null && seen.add(id)) {
          branches.add(branch);
        }
      }
    }
    return branches
        .where((branch) => _gymId == null || _dInt(branch['gym_id']) == _gymId)
        .toList();
  }

  List<String> get _availableGoals {
    final source = _selectedTab == _DietTab.templates ? _templates : _records;
    final seen = <String>{};
    final goals = <String>[];
    for (final item in source) {
      final goal = _dText(item['goal']);
      if (goal != null && seen.add(goal.toLowerCase())) {
        goals.add(goal);
      }
    }
    goals.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return goals;
  }

  int get _activeFilterCount =>
      (_branchId != null ? 1 : 0) +
      (_goalFilter != null ? 1 : 0) +
      (!_isPlatform && _gyms.length > 1 && _gymId != null ? 1 : 0);

  @override
  void initState() {
    super.initState();
    if (!_isPlatform) {
      _gymId = widget.repository.activeGymId ?? _dInt(_gyms.firstOrNull?['id']);
      final activeBranch = widget.repository.activeBranchId;
      final branches = _branches;
      if (activeBranch != null &&
          branches.any((b) => _dInt(b['id']) == activeBranch)) {
        _branchId = activeBranch;
      } else if (branches.length == 1) {
        _branchId = _dInt(branches.first['id']);
      }
    }
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _safeLoadFoodCatalog({
    String? search,
  }) async {
    try {
      return await widget.repository.fetchGymFoodCatalog(
        search: search,
        isPlatform: _isPlatform,
      );
    } catch (_) {
      return const [];
    }
  }

  Future<void> _load({bool reset = true}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
        _lastPage = 1;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final nextPage = reset ? 1 : _page + 1;
      PaginatedResponse<Map<String, dynamic>> response;
      if (_isPlatform) {
        if (reset) {
          final results = await Future.wait([
            widget.repository.fetchPlatformDietTemplates(page: nextPage),
            _safeLoadFoodCatalog(),
          ]);
          response = results[0] as PaginatedResponse<Map<String, dynamic>>;
          _foodCatalog = results[1] as List<Map<String, dynamic>>;
        } else {
          response = await widget.repository.fetchPlatformDietTemplates(
            page: nextPage,
          );
        }
      } else {
        final gymId =
            _gymId ??
            widget.repository.activeGymId ??
            _dInt(_gyms.firstOrNull?['id']);
        _gymId = gymId;
        if (gymId == null) {
          throw StateError('Choose a gym to open its diet workspace.');
        }
        if (reset) {
          final results = await Future.wait([
            widget.repository.fetchGymDietPlans(
              gymId: gymId,
              branchId: _branchId,
              status: _statusQuery,
              page: nextPage,
            ),
            widget.repository.fetchGymDietTemplates(
              gymId: gymId,
              branchId: _branchId,
            ),
            widget.repository.fetchGymDietMembers(
              gymId: gymId,
              branchId: _branchId,
            ),
            _safeLoadFoodCatalog(),
          ]);
          response = results[0] as PaginatedResponse<Map<String, dynamic>>;
          _templates = results[1] as List<Map<String, dynamic>>;
          _members = results[2] as List<Map<String, dynamic>>;
          _foodCatalog = results[3] as List<Map<String, dynamic>>;
        } else {
          response = await widget.repository.fetchGymDietPlans(
            gymId: gymId,
            branchId: _branchId,
            status: _statusQuery,
            page: nextPage,
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _records = reset ? response.items : [..._records, ...response.items];
        _page = response.currentPage;
        _lastPage = response.lastPage;
        _totalCount = response.total;
      });
    } catch (error) {
      if (mounted) {
        if (reset) {
          _error = userFacingError(error);
        } else {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _selectTab(_DietTab tab) {
    if (_selectedTab == tab) return;
    final reloadNeeded =
        tab != _DietTab.templates && _selectedTab != _DietTab.templates;
    setState(() {
      _selectedTab = tab;
      _goalFilter = null;
    });
    if (reloadNeeded) {
      _load();
    }
  }

  void _clearSearchAndFilters() {
    final reloadNeeded = _branchId != null;
    setState(() {
      _searchController.clear();
      _branchId = null;
      _goalFilter = null;
    });
    if (reloadNeeded) {
      _load();
    }
  }

  List<Map<String, dynamic>> get _visibleItems {
    final query = _searchController.text.trim().toLowerCase();
    final source = _selectedTab == _DietTab.templates
        ? _templates
        : _records.where((record) {
            if (_isPlatform && _selectedTab == _DietTab.active) {
              return (record['status']?.toString().toLowerCase() ?? 'active') ==
                  'active';
            }
            if (_isPlatform && _selectedTab == _DietTab.inactive) {
              return (record['status']?.toString().toLowerCase() ?? 'active') !=
                  'active';
            }
            return true;
          }).toList();

    return source.where((item) {
      if (_goalFilter != null) {
        final goal = _dText(item['goal'])?.toLowerCase();
        if (goal != _goalFilter!.toLowerCase()) return false;
      }
      if (query.isEmpty) return true;
      final member = _dMap(item['member']);
      final trainer = _dMap(item['trainer']);
      final haystack = [
        item['name'],
        item['goal'],
        item['dietary_preferences'],
        member['name'],
        member['email'],
        trainer['name'],
      ].whereType<Object>().join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  Future<void> _openFilterSheet() async {
    var branchDraft = _branchId;
    var gymDraft = _gymId;
    var goalDraft = _goalFilter;
    final goals = _availableGoals;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, updateSheet) {
          final theme = Theme.of(context).textTheme;
          final scopedBranches = _branchesForGym(gymDraft);
          final safeBranch =
              branchDraft != null &&
                  scopedBranches.any((b) => _dInt(b['id']) == branchDraft)
              ? branchDraft
              : null;

          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                20 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Filter diet plans',
                          style: theme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const AdminSheetCloseButton(),
                    ],
                  ),
                  if (!_isPlatform && _gyms.length > 1) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: _gyms.any((g) => _dInt(g['id']) == gymDraft)
                          ? gymDraft
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Gym',
                        prefixIcon: Icon(Icons.fitness_center_outlined),
                      ),
                      items: [
                        for (final gym in _gyms)
                          if (_dInt(gym['id']) case final id?)
                            DropdownMenuItem(
                              value: id,
                              child: Text(_dText(gym['name']) ?? 'Gym'),
                            ),
                      ],
                      onChanged: (value) => updateSheet(() {
                        gymDraft = value;
                        branchDraft = null;
                      }),
                    ),
                  ],
                  if (!_isPlatform && scopedBranches.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      initialValue: safeBranch,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Branch scope',
                        prefixIcon: Icon(Icons.storefront_outlined),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('All branches'),
                        ),
                        for (final branch in scopedBranches)
                          if (_dInt(branch['id']) case final id?)
                            DropdownMenuItem<int?>(
                              value: id,
                              child: Text(_dText(branch['name']) ?? 'Branch'),
                            ),
                      ],
                      onChanged: (value) =>
                          updateSheet(() => branchDraft = value),
                    ),
                  ],
                  if (goals.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Goal', style: theme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final goal in goals)
                          _SelectablePill(
                            label: goal,
                            selected:
                                goalDraft?.toLowerCase() == goal.toLowerCase(),
                            onTap: () => updateSheet(() {
                              goalDraft =
                                  goalDraft?.toLowerCase() == goal.toLowerCase()
                                  ? null
                                  : goal;
                            }),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                          ),
                          onPressed: () => Navigator.pop(sheetContext, false),
                          child: const Text('Clear filters'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: GradientButton(
                          label: 'Apply filters',
                          icon: Icons.check_rounded,
                          expanded: true,
                          onPressed: () => Navigator.pop(sheetContext, true),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (!mounted || applied == null) return;
    final nextGym = applied ? gymDraft : _gymId;
    final nextBranch = applied ? branchDraft : null;
    final scopeChanged = nextGym != _gymId || nextBranch != _branchId;
    setState(() {
      _gymId = nextGym;
      _branchId = nextBranch;
      _goalFilter = applied ? goalDraft : null;
    });
    if (scopeChanged) {
      await _load();
    }
  }

  List<Map<String, dynamic>> _branchesForGym(int? gymId) {
    final branches = <Map<String, dynamic>>[];
    final seen = <int>{};
    for (final gym in _gyms) {
      for (final raw in gym['branches'] as List<dynamic>? ?? const []) {
        final branch = Map<String, dynamic>.from(raw as Map);
        branch['gym_id'] ??= gym['id'];
        final id = _dInt(branch['id']);
        if (id != null && seen.add(id)) {
          branches.add(branch);
        }
      }
    }
    if (branches.isEmpty) {
      branches.addAll(widget.appUser.branches);
    }
    return branches
        .where((branch) => gymId == null || _dInt(branch['gym_id']) == gymId)
        .toList();
  }

  Future<void> _openDetailSheet(
    Map<String, dynamic> item, {
    bool isTemplate = false,
  }) async {
    final member = _dMap(item['member']);
    final meals = (item['meals'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final title = _dText(item['name']) ?? 'Diet plan';
    final goal = _dText(item['goal']);
    final schedule = _formatSchedule(item['starts_on'], item['ends_on']);
    final prefs = _dText(item['dietary_preferences']);
    final allergies = _dText(item['allergies_and_restrictions']);
    final notes = _dText(item['notes']);
    final kcal = _dInt(item['daily_calorie_target']);
    final protein = _dDouble(item['protein_target_g']);
    final carbs = _dDouble(item['carbs_target_g']);
    final fats = _dDouble(item['fats_target_g']);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => MemberTaskSheet(
        title: title,
        sections: [
          if (!isTemplate && !_isPlatform && member.isNotEmpty) ...[
            MemberSheetRecipient(
              member: member,
              detail: [
                if (goal != null) goal,
                if (schedule != null) schedule,
              ].join(' · '),
            ),
            const SizedBox(height: 12),
          ],
          MemberSheetPanel(
            title: 'Nutrition targets',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            kcal != null
                                ? '${NumberFormat.decimalPattern('en_IN').format(kcal)} kcal'
                                : 'Custom calories',
                            style: Theme.of(sheetContext).textTheme.headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                          Text(
                            'Daily calorie target',
                            style: Theme.of(sheetContext).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    StatusBadge(
                      label: isTemplate && !_isPlatform
                          ? 'Template'
                          : _label(item['status'] ?? 'active'),
                      color: isTemplate && !_isPlatform
                          ? AppColors.primary
                          : (item['status']?.toString().toLowerCase() ==
                                    'active'
                                ? AppColors.success
                                : AppColors.textMuted),
                    ),
                  ],
                ),
                if (protein != null || carbs != null || fats != null) ...[
                  _MacroSplitBar(
                    protein: protein ?? 0,
                    carbs: carbs ?? 0,
                    fats: fats ?? 0,
                  ),
                  AdminMetricStrip(
                    metrics: [
                      (
                        label: 'Protein',
                        value: protein != null ? '${_fmtNum(protein)} g' : '—',
                      ),
                      (
                        label: 'Carbs',
                        value: carbs != null ? '${_fmtNum(carbs)} g' : '—',
                      ),
                      (
                        label: 'Fats',
                        value: fats != null ? '${_fmtNum(fats)} g' : '—',
                      ),
                    ],
                  ),
                ],
                if (goal != null ||
                    schedule != null ||
                    prefs != null ||
                    allergies != null ||
                    notes != null) ...[
                  const Divider(height: 4, color: AppColors.stroke),
                  if (goal != null) _detailLine(sheetContext, 'Goal', goal),
                  if (schedule != null)
                    _detailLine(sheetContext, 'Schedule', schedule),
                  if (prefs != null)
                    _detailLine(sheetContext, 'Preferences', prefs),
                  if (allergies != null)
                    _detailLine(sheetContext, 'Restrictions', allergies),
                  if (notes != null) _detailLine(sheetContext, 'Notes', notes),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          MemberSheetPanel(
            title: 'Meals (${meals.length})',
            child: meals.isEmpty
                ? Text(
                    'No structured meals added to this plan yet.',
                    style: Theme.of(sheetContext).textTheme.bodySmall,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      for (var i = 0; i < meals.length; i++)
                        _MealDetailTile(meal: meals[i], index: i),
                    ],
                  ),
          ),
        ],
        footer: !_canManage
            ? null
            : isTemplate && !_isPlatform
            ? GradientButton(
                label: 'Assign template',
                icon: Icons.person_add_alt_1_rounded,
                expanded: true,
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  _openEditor(initialTemplateId: _dInt(item['id']));
                },
              )
            : isTemplate && _isPlatform
            ? GradientButton(
                label: 'Edit template',
                icon: Icons.edit_outlined,
                expanded: true,
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  _openEditor(record: item);
                },
              )
            : Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        foregroundColor: AppColors.error,
                        side: const BorderSide(color: AppColors.error),
                      ),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _deletePlan(item);
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Delete'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: GradientButton(
                      label: 'Edit plan',
                      icon: Icons.edit_outlined,
                      expanded: true,
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _openEditor(record: item);
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _detailLine(BuildContext context, String label, String value) {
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
      ],
    );
  }

  Future<void> _openEditor({
    Map<String, dynamic>? record,
    int? initialTemplateId,
  }) async {
    final formKey = GlobalKey<FormState>();
    var details = record == null
        ? <String, dynamic>{'status': 'active'}
        : Map<String, dynamic>.from(record);
    var meals = record == null
        ? _defaultMeals()
        : (record['meals'] as List<dynamic>? ?? const [])
              .map((meal) => Map<String, dynamic>.from(meal as Map))
              .toList();
    final editMemberId = _isPlatform ? null : _dInt(record?['member_id']);
    final selectedMemberIds = <int>{if (editMemberId != null) editMemberId};
    var useTemplate =
        !_isPlatform &&
        record == null &&
        (_templates.isNotEmpty || initialTemplateId != null);
    int? templateId =
        initialTemplateId ??
        (useTemplate ? _dInt(_templates.firstOrNull?['id']) : null);
    var memberSearch = '';
    final templateName = TextEditingController();
    final startsOnCtrl = TextEditingController();
    final endsOnCtrl = TextEditingController();
    var saving = false;
    String? sheetError;
    int? savedCount;

    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [templateName, startsOnCtrl, endsOnCtrl],
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            final filteredMembers = _members.where((member) {
              if (memberSearch.trim().isEmpty) return true;
              final haystack =
                  '${member['name'] ?? ''} ${member['email'] ?? ''} ${member['phone'] ?? ''}'
                      .toLowerCase();
              return haystack.contains(memberSearch.trim().toLowerCase());
            }).toList();

            Future<void> pickDate(TextEditingController ctrl) async {
              final now = indiaNow();
              final initial =
                  tryParseIndiaDate(ctrl.text.trim()) ??
                  DateTime(now.year, now.month, now.day);
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: DateTime(now.year - 1),
                lastDate: DateTime(now.year + 5),
              );
              if (picked != null) {
                setSheetState(() {
                  ctrl.text = DateFormat('yyyy-MM-dd').format(picked);
                });
              }
            }

            return MemberTaskSheet(
              title: record == null
                  ? (_isPlatform
                        ? 'Create global template'
                        : 'Assign diet plan')
                  : (_isPlatform ? 'Edit global template' : 'Edit diet plan'),
              formKey: formKey,
              busy: saving,
              sections: [
                if (!_isPlatform) ...[
                  if (record == null) ...[
                    if (_templates.isNotEmpty) ...[
                      AtlasPillTabBar(
                        surface: AppColors.surfaceOverlay,
                        borderColor: AppColors.stroke,
                        expand: true,
                        children: [
                          AtlasPillTab(
                            label: 'From template',
                            icon: Icons.auto_awesome_mosaic_outlined,
                            active: useTemplate,
                            compact: true,
                            activeColor: AppColors.primary,
                            activeBorderColor: AppColors.primaryBright,
                            inactiveColor: AppColors.textSecondary,
                            onTap: () => setSheetState(() {
                              useTemplate = true;
                              templateId ??= _dInt(_templates.firstOrNull?['id']);
                            }),
                          ),
                          AtlasPillTab(
                            label: 'Custom plan',
                            icon: Icons.edit_note_rounded,
                            active: !useTemplate,
                            compact: true,
                            activeColor: AppColors.primary,
                            activeBorderColor: AppColors.primaryBright,
                            inactiveColor: AppColors.textSecondary,
                            onTap: () => setSheetState(() {
                              useTemplate = false;
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    MemberSheetPanel(
                      title: 'Members (${selectedMemberIds.length} selected)',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 10,
                        children: [
                          if (_members.isNotEmpty)
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'Tap members to assign this plan.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                Wrap(
                                  spacing: 4,
                                  children: [
                                    TextButton(
                                      onPressed: () => setSheetState(() {
                                        for (final m in filteredMembers) {
                                          final id = _dInt(m['id']);
                                          if (id != null) {
                                            selectedMemberIds.add(id);
                                          }
                                        }
                                      }),
                                      child: const Text('Select visible'),
                                    ),
                                    if (selectedMemberIds.isNotEmpty)
                                      TextButton(
                                        onPressed: () => setSheetState(
                                          selectedMemberIds.clear,
                                        ),
                                        child: const Text('Clear'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          if (_members.length > 4)
                            TextField(
                              decoration: const InputDecoration(
                                labelText: 'Search members',
                                prefixIcon: Icon(Icons.search_rounded),
                                isDense: true,
                              ),
                              onChanged: (value) =>
                                  setSheetState(() => memberSearch = value),
                            ),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 190),
                            child: filteredMembers.isEmpty
                                ? Text(
                                    'No matching members available.',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  )
                                : SingleChildScrollView(
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        for (final member in filteredMembers)
                                          if (_dInt(member['id']) case final id?)
                                            _SelectableMemberChip(
                                              name:
                                                  _dText(member['name']) ??
                                                  'Member #$id',
                                              selected: selectedMemberIds
                                                  .contains(id),
                                              onTap: () => setSheetState(() {
                                                if (selectedMemberIds.contains(
                                                  id,
                                                )) {
                                                  selectedMemberIds.remove(id);
                                                } else {
                                                  selectedMemberIds.add(id);
                                                }
                                              }),
                                            ),
                                      ],
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    MemberSheetRecipient(
                      member: _dMap(record['member']).isNotEmpty
                          ? _dMap(record['member'])
                          : (_members
                                    .where(
                                      (m) => _dInt(m['id']) == editMemberId,
                                    )
                                    .firstOrNull ??
                                {'name': 'Member'}),
                    ),
                  ],
                  const SizedBox(height: 12),
                ],
                if (!_isPlatform && record == null && useTemplate) ...[
                  MemberSheetPanel(
                    title: 'Choose global template',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        if (_templates.isEmpty)
                          Text(
                            'No global templates available.',
                            style: Theme.of(context).textTheme.bodySmall,
                          )
                        else
                          for (final tpl in _templates)
                            if (_dInt(tpl['id']) case final tplId?)
                              _TemplateChoiceCard(
                                template: tpl,
                                selected: templateId == tplId,
                                onTap: () =>
                                    setSheetState(() => templateId = tplId),
                              ),
                        const SizedBox(height: 4),
                        TextFormField(
                          controller: templateName,
                          decoration: const InputDecoration(
                            labelText: 'Custom plan name (optional)',
                            prefixIcon: Icon(Icons.edit_outlined),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: startsOnCtrl,
                                readOnly: true,
                                onTap: () => pickDate(startsOnCtrl),
                                decoration: const InputDecoration(
                                  labelText: 'Starts on',
                                  prefixIcon: Icon(
                                    Icons.calendar_today_outlined,
                                    size: 18,
                                  ),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: endsOnCtrl,
                                readOnly: true,
                                onTap: () => pickDate(endsOnCtrl),
                                decoration: const InputDecoration(
                                  labelText: 'Ends on',
                                  prefixIcon: Icon(
                                    Icons.event_available_outlined,
                                    size: 18,
                                  ),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'All meals, macros, and catalog foods from this blueprint are copied into each member’s plan.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  MemberSheetPanel(
                    title: 'Plan details & targets',
                    child: DietPlanDetailsEditor(
                      initialPlan: details,
                      includeStatus: _isPlatform || record != null,
                      includeSchedule: !_isPlatform,
                      onChanged: (value) => details = value,
                    ),
                  ),
                  const SizedBox(height: 12),
                  MemberSheetPanel(
                    title: 'Meals & nutrition items',
                    child: DietPlanMealsEditor(
                      initialMeals: meals,
                      foodCatalog: _foodCatalog,
                      onSearchFoodCatalog: (query) =>
                          widget.repository.fetchGymFoodCatalog(
                            search: query,
                            isPlatform: _isPlatform,
                          ),
                      onChanged: (value) => meals = value,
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
                    label: saving
                        ? 'Saving...'
                        : (record == null
                              ? (_isPlatform
                                    ? 'Create template'
                                    : 'Assign plan')
                              : 'Save changes'),
                    icon: Icons.check_rounded,
                    loading: saving,
                    expanded: true,
                    onPressed: saving
                        ? null
                        : () async {
                            if (!_isPlatform &&
                                record == null &&
                                selectedMemberIds.isEmpty) {
                              setSheetState(
                                () => sheetError = 'Select at least one member.',
                              );
                              return;
                            }
                            if (!_isPlatform &&
                                record == null &&
                                useTemplate &&
                                templateId == null) {
                              setSheetState(
                                () =>
                                    sheetError = 'Choose a template to assign.',
                              );
                              return;
                            }
                            if (!formKey.currentState!.validate()) return;
                            setSheetState(() {
                              saving = true;
                              sheetError = null;
                            });
                            try {
                              savedCount = await _saveRecord(
                                record: record,
                                selectedMemberIds: selectedMemberIds.toList(),
                                templateId: useTemplate ? templateId : null,
                                templateName: templateName.text,
                                startsOn: startsOnCtrl.text.trim(),
                                endsOn: endsOnCtrl.text.trim(),
                                details: details,
                                meals: meals,
                              );
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop(true);
                              }
                            } catch (error) {
                              if (sheetContext.mounted) {
                                setSheetState(() {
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
    if (changed == true) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                savedCount != null && savedCount! > 1
                    ? 'Assigned $savedCount diet plans.'
                    : (record == null ? 'Diet plan saved.' : 'Diet plan updated.'),
              ),
            ),
          );
      }
      await _load();
    }
  }

  Future<int> _saveRecord({
    required Map<String, dynamic>? record,
    required List<int> selectedMemberIds,
    required int? templateId,
    required String templateName,
    required String startsOn,
    required String endsOn,
    required Map<String, dynamic> details,
    required List<Map<String, dynamic>> meals,
  }) async {
    if (_isPlatform) {
      final payload = {
        ...details,
        'status': details['status'] ?? 'active',
        'meals': meals,
      };
      final id = _dInt(record?['id']);
      if (id == null) {
        await widget.repository.createPlatformDietTemplate(payload);
      } else {
        await widget.repository.updatePlatformDietTemplate(id, payload);
      }
      return 1;
    }

    final gymId = _gymId;
    if (gymId == null) {
      throw StateError('Choose a gym first.');
    }
    final id = _dInt(record?['id']);
    if (id != null) {
      await widget.repository.updateGymDietPlan(id, {
        ...details,
        'meals': meals,
      });
      return 1;
    }

    if (selectedMemberIds.isEmpty) {
      throw StateError('Select at least one member.');
    }

    if (templateId != null) {
      final assigned = await widget.repository.assignGymDietTemplate(
        templateId,
        {
          'gym_id': gymId,
          'branch_id': _branchId,
          'member_ids': selectedMemberIds,
          if (templateName.trim().isNotEmpty) 'name': templateName.trim(),
          if (startsOn.isNotEmpty) 'starts_on': startsOn,
          if (endsOn.isNotEmpty) 'ends_on': endsOn,
        },
      );
      return assigned.isNotEmpty ? assigned.length : selectedMemberIds.length;
    }

    final created = await widget.repository.createGymDietPlan({
      'gym_id': gymId,
      'branch_id': _branchId,
      'member_ids': selectedMemberIds,
      ...details,
      'meals': meals,
    });
    return created.isNotEmpty ? created.length : selectedMemberIds.length;
  }

  Future<void> _deletePlan(Map<String, dynamic> plan) async {
    final id = _dInt(plan['id']);
    if (id == null || _isPlatform) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const ConfirmationDialog(
        title: 'Delete diet plan?',
        message:
            'The assigned member will immediately lose access to this plan.',
        confirmLabel: 'Delete',
        isDestructive: true,
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.deleteGymDietPlan(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Diet plan deleted.')));
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _loading && _records.isEmpty;
    final visible = _visibleItems;
    final showingTemplates = _selectedTab == _DietTab.templates;
    final hasQueryOrFilter =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;
    final theme = Theme.of(context).textTheme;

    final Map<String, Object?> metrics;
    if (_isPlatform) {
      final activeCount = _records
          .where(
            (item) =>
                (item['status']?.toString().toLowerCase() ?? 'active') ==
                'active',
          )
          .length;
      final kcalValues = _records
          .map((item) => _dInt(item['daily_calorie_target']))
          .whereType<int>()
          .toList();
      final avgKcal = kcalValues.isEmpty
          ? '—'
          : NumberFormat.decimalPattern('en_IN').format(
              (kcalValues.reduce((a, b) => a + b) / kcalValues.length).round(),
            );
      metrics = {
        'Templates': waiting ? null : (_totalCount ?? _records.length),
        'Active': waiting ? null : activeCount,
        'Avg kcal': waiting ? null : avgKcal,
      };
    } else {
      final activeCount = _records
          .where(
            (item) =>
                (item['status']?.toString().toLowerCase() ?? 'active') ==
                'active',
          )
          .length;
      metrics = {
        'Active': waiting ? null : activeCount,
        'Total plans': waiting ? null : (_totalCount ?? _records.length),
        'Templates': waiting ? null : _templates.length,
      };
    }

    final sectionTitle = switch (_selectedTab) {
      _DietTab.all => _isPlatform ? 'Global templates' : 'Assigned plans',
      _DietTab.active => 'Active plans',
      _DietTab.inactive => 'Inactive plans',
      _DietTab.templates => 'Global templates',
    };

    return SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: () => _load(),
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TeamRosterSummary(metrics: metrics),
                  const Divider(height: 1, color: AppColors.stroke),
                  if (_canManage) ...[
                    const SizedBox(height: 12),
                    GradientButton(
                      label: _isPlatform
                          ? 'New global template'
                          : 'Assign diet plan',
                      icon: Icons.restaurant_menu_rounded,
                      expanded: true,
                      onPressed: () => _openEditor(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  AtlasPillTabBar(
                    surface: AppColors.surfaceOverlay,
                    borderColor: AppColors.stroke,
                    expand: true,
                    children: [
                      AtlasPillTab(
                        label: 'All',
                        icon: Icons.view_list_rounded,
                        active: _selectedTab == _DietTab.all,
                        compact: true,
                        activeColor: AppColors.primary,
                        activeBorderColor: AppColors.primaryBright,
                        inactiveColor: AppColors.textSecondary,
                        onTap: () => _selectTab(_DietTab.all),
                      ),
                      AtlasPillTab(
                        label: 'Active',
                        icon: Icons.check_circle_outline_rounded,
                        active: _selectedTab == _DietTab.active,
                        compact: true,
                        activeColor: AppColors.primary,
                        activeBorderColor: AppColors.primaryBright,
                        inactiveColor: AppColors.textSecondary,
                        onTap: () => _selectTab(_DietTab.active),
                      ),
                      AtlasPillTab(
                        label: 'Inactive',
                        icon: Icons.pause_circle_outline_rounded,
                        active: _selectedTab == _DietTab.inactive,
                        compact: true,
                        activeColor: AppColors.primary,
                        activeBorderColor: AppColors.primaryBright,
                        inactiveColor: AppColors.textSecondary,
                        onTap: () => _selectTab(_DietTab.inactive),
                      ),
                      if (!_isPlatform)
                        AtlasPillTab(
                          label: 'Templates',
                          icon: Icons.auto_awesome_mosaic_outlined,
                          active: _selectedTab == _DietTab.templates,
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () => _selectTab(_DietTab.templates),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(sectionTitle, style: theme.titleLarge),
                      ),
                      if (hasQueryOrFilter)
                        TextButton(
                          onPressed: _clearSearchAndFilters,
                          child: const Text('Reset'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: (_) => setState(() {}),
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: _isPlatform || showingTemplates
                                ? 'Search template, goal…'
                                : 'Search plan, member, goal…',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _searchController.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() {});
                                    },
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      if (!_isPlatform || _availableGoals.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        AdminHeaderActionButton(
                          icon: Icons.tune_rounded,
                          tooltip: 'Filter diet plans',
                          count: _activeFilterCount,
                          onTap: _openFilterSheet,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            if (_loading)
              const SliverToBoxAdapter(
                child: LoadingState(label: 'Loading diet workspace...'),
              )
            else if (_error != null)
              SliverToBoxAdapter(
                child: ErrorState(message: _error!, onRetry: _load),
              )
            else if (visible.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  title: hasQueryOrFilter
                      ? 'No matching diet plans'
                      : showingTemplates || _isPlatform
                      ? 'No global templates'
                      : 'No assigned diet plans',
                  message: hasQueryOrFilter
                      ? 'Try clearing your search or filters.'
                      : showingTemplates || _isPlatform
                      ? 'Reusable nutrition templates appear here.'
                      : 'Assign a meal and macro plan to one or more members.',
                  icon: Icons.restaurant_menu_rounded,
                ),
              )
            else ...[
              SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildPlanCard(
                    context,
                    visible[index],
                    isTemplate: showingTemplates || _isPlatform,
                  ),
                ),
              ),
              if (!showingTemplates && _hasMore)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 12),
                    child: Center(
                      child: GradientButton(
                        label: _loadingMore ? 'Loading...' : 'Load more plans',
                        icon: Icons.expand_more_rounded,
                        variant: GradientButtonVariant.secondary,
                        loading: _loadingMore,
                        onPressed: _loadingMore
                            ? null
                            : () => _load(reset: false),
                      ),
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

  Widget _buildPlanCard(
    BuildContext context,
    Map<String, dynamic> record, {
    required bool isTemplate,
  }) {
    final theme = Theme.of(context).textTheme;
    final member = _dMap(record['member']);
    final trainer = _dMap(record['trainer']);
    final meals = record['meals'] as List<dynamic>? ?? const [];
    final status = (record['status']?.toString() ?? 'active').toLowerCase();
    final memberName = _dText(member['name']) ?? 'Member';
    final goal = _dText(record['goal']);
    final prefs = _dText(record['dietary_preferences']);
    final schedule = _formatSchedule(record['starts_on'], record['ends_on']);
    final kcal = _dInt(record['daily_calorie_target']);
    final protein = _dDouble(record['protein_target_g']);
    final carbs = _dDouble(record['carbs_target_g']);
    final fats = _dDouble(record['fats_target_g']);

    final subtitleParts = <String>[
      if (!isTemplate) memberName,
      if (goal != null) goal,
      if (isTemplate && goal == null) prefs ?? 'Global blueprint',
    ];

    final badgeColor = isTemplate && !_isPlatform
        ? AppColors.primary
        : (status == 'active' ? AppColors.success : AppColors.textMuted);

    return AttendanceEntryCard(
      icon: isTemplate
          ? Icons.auto_awesome_mosaic_outlined
          : Icons.restaurant_menu_rounded,
      leading: !isTemplate && member.isNotEmpty
          ? AttendanceMemberAvatar(member: member, name: memberName)
          : AttendanceEntryIcon(
              icon: isTemplate
                  ? Icons.auto_awesome_mosaic_outlined
                  : Icons.restaurant_menu_rounded,
            ),
      title: _dText(record['name']) ?? 'Diet plan',
      subtitle: subtitleParts.join(' · '),
      badge: StatusBadge(
        label: isTemplate && !_isPlatform ? 'Template' : _label(status),
        color: badgeColor,
      ),
      onTap: () => _openDetailSheet(record, isTemplate: isTemplate),
      trailing: PopupMenuButton<String>(
        tooltip: 'Plan actions',
        onSelected: (action) {
          if (action == 'view') {
            _openDetailSheet(record, isTemplate: isTemplate);
          } else if (action == 'assign') {
            _openEditor(initialTemplateId: _dInt(record['id']));
          } else if (action == 'edit') {
            _openEditor(record: record);
          } else if (action == 'delete') {
            _deletePlan(record);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'view',
            child: Text('View meals & macros'),
          ),
          if (isTemplate && !_isPlatform && _canManage)
            const PopupMenuItem(
              value: 'assign',
              child: Text('Assign to members'),
            ),
          if ((!isTemplate || _isPlatform) && _canManage)
            const PopupMenuItem(value: 'edit', child: Text('Edit plan')),
          if (!isTemplate && !_isPlatform && _canManage)
            const PopupMenuItem(
              value: 'delete',
              child: Text(
                'Delete plan',
                style: TextStyle(color: AppColors.error),
              ),
            ),
        ],
      ),
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  kcal != null
                      ? '${NumberFormat.decimalPattern('en_IN').format(kcal)} kcal / day'
                      : 'Custom calorie target',
                  style: theme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.stroke),
                ),
                child: Text(
                  '${meals.length} ${meals.length == 1 ? 'meal' : 'meals'}',
                  style: theme.labelSmall?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (protein != null || carbs != null || fats != null) ...[
            _MacroSplitBar(
              protein: protein ?? 0,
              carbs: carbs ?? 0,
              fats: fats ?? 0,
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (protein != null)
                  _MacroPill(
                    label: 'P ${_fmtNum(protein)}g',
                    color: AppColors.success,
                  ),
                if (carbs != null)
                  _MacroPill(
                    label: 'C ${_fmtNum(carbs)}g',
                    color: AppColors.warning,
                  ),
                if (fats != null)
                  _MacroPill(
                    label: 'F ${_fmtNum(fats)}g',
                    color: AppColors.info,
                  ),
              ],
            ),
          ],
          if (schedule != null ||
              prefs != null ||
              _dText(trainer['name']) != null) ...[
            const Divider(height: 4, color: AppColors.stroke),
            AdminMetricStrip(
              metrics: [
                if (schedule != null) (label: 'Schedule', value: schedule),
                if (prefs != null) (label: 'Preference', value: prefs),
                if (_dText(trainer['name']) case final trainerName?)
                  (label: 'Coach', value: trainerName),
              ],
            ),
          ],
        ],
      ),
      actions: Wrap(
        alignment: WrapAlignment.end,
        spacing: 4,
        children: [
          TextButton(
            onPressed: () => _openDetailSheet(record, isTemplate: isTemplate),
            child: Text(isTemplate ? 'Preview' : 'View meals'),
          ),
          if (isTemplate && !_isPlatform && _canManage)
            TextButton(
              onPressed: () =>
                  _openEditor(initialTemplateId: _dInt(record['id'])),
              child: const Text('Assign'),
            ),
          if ((!isTemplate || _isPlatform) && _canManage)
            TextButton(
              onPressed: () => _openEditor(record: record),
              child: const Text('Edit'),
            ),
        ],
      ),
    );
  }
}

class _MacroSplitBar extends StatelessWidget {
  const _MacroSplitBar({
    required this.protein,
    required this.carbs,
    required this.fats,
  });

  final double protein;
  final double carbs;
  final double fats;

  @override
  Widget build(BuildContext context) {
    final total = protein + carbs + fats;
    if (total <= 0) return const SizedBox.shrink();
    final pFlex = (protein * 100 / total).round().clamp(1, 100);
    final cFlex = (carbs * 100 / total).round().clamp(1, 100);
    final fFlex = (fats * 100 / total).round().clamp(1, 100);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 6,
        child: Row(
          children: [
            if (protein > 0)
              Expanded(
                flex: pFlex,
                child: Container(color: AppColors.success),
              ),
            if (carbs > 0)
              Expanded(
                flex: cFlex,
                child: Container(color: AppColors.warning),
              ),
            if (fats > 0)
              Expanded(
                flex: fFlex,
                child: Container(color: AppColors.info),
              ),
          ],
        ),
      ),
    );
  }
}

class _MacroPill extends StatelessWidget {
  const _MacroPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _MealDetailTile extends StatelessWidget {
  const _MealDetailTile({required this.meal, required this.index});

  final Map<String, dynamic> meal;
  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final name = _dText(meal['name']) ?? 'Meal ${index + 1}';
    final time = _dText(meal['scheduled_time']);
    final kcal = _dInt(meal['calories']);
    final protein = _dDouble(meal['protein_g']);
    final carbs = _dDouble(meal['carbs_g']);
    final fats = _dDouble(meal['fats_g']);
    final notes = _dText(meal['notes']);
    final items = (meal['items'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: theme.titleSmall),
                    if (time != null)
                      Text(
                        time,
                        style: theme.labelSmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (kcal != null)
                StatusBadge(label: '$kcal kcal', color: AppColors.primary),
            ],
          ),
          if (protein != null || carbs != null || fats != null)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (protein != null)
                  _MacroPill(
                    label: 'P ${_fmtNum(protein)}g',
                    color: AppColors.success,
                  ),
                if (carbs != null)
                  _MacroPill(
                    label: 'C ${_fmtNum(carbs)}g',
                    color: AppColors.warning,
                  ),
                if (fats != null)
                  _MacroPill(
                    label: 'F ${_fmtNum(fats)}g',
                    color: AppColors.info,
                  ),
              ],
            ),
          if (items.isNotEmpty) ...[
            const Divider(height: 4, color: AppColors.stroke),
            for (final item in items)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 6, right: 8),
                    child: Icon(
                      Icons.circle,
                      size: 6,
                      color: AppColors.primary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      [
                        _dText(item['name']) ?? 'Food item',
                        if (_dText(item['quantity']) case final qty?) '($qty)',
                      ].join(' '),
                      style: theme.bodyMedium,
                    ),
                  ),
                  if (_dInt(item['calories']) case final itemKcal?)
                    Text(
                      '$itemKcal kcal',
                      style: theme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
          ],
          if (notes != null) Text(notes, style: theme.bodySmall),
        ],
      ),
    );
  }
}

class _SelectablePill extends StatelessWidget {
  const _SelectablePill({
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

class _SelectableMemberChip extends StatelessWidget {
  const _SelectableMemberChip({
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.10)
          : AppColors.surfaceSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.stroke,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 16,
                color: selected ? AppColors.primary : AppColors.textMuted,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: selected ? AppColors.primary : AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TemplateChoiceCard extends StatelessWidget {
  const _TemplateChoiceCard({
    required this.template,
    required this.selected,
    required this.onTap,
  });

  final Map<String, dynamic> template;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final kcal = _dInt(template['daily_calorie_target']);
    final meals = template['meals'] as List<dynamic>? ?? const [];
    final goal = _dText(template['goal']);

    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.08)
          : AppColors.surfaceSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.stroke,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      _dText(template['name']) ?? 'Global template',
                      style: theme.titleSmall,
                    ),
                    Text(
                      [
                        if (goal != null) goal,
                        if (kcal != null) '$kcal kcal',
                        '${meals.length} meals',
                      ].join(' · '),
                      style: theme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? AppColors.primary : AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Map<String, dynamic> _dMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

int? _dInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

double? _dDouble(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}

String? _dText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String _fmtNum(double value) =>
    value == value.truncateToDouble() ? '${value.toInt()}' : value.toStringAsFixed(1);

String _label(Object? value) {
  final words = (value?.toString() ?? '').replaceAll('_', ' ').trim();
  return words.isEmpty ? '' : '${words[0].toUpperCase()}${words.substring(1)}';
}

String? _formatSchedule(Object? startRaw, Object? endRaw) {
  final start = _formatCompactDate(startRaw);
  final end = _formatCompactDate(endRaw);
  if (start == null && end == null) return null;
  if (start != null && end != null) return '$start → $end';
  return start != null ? 'From $start' : 'Until $end';
}

String? _formatCompactDate(Object? raw) {
  final text = _dText(raw);
  if (text == null) return null;
  final parsed = tryParseIndiaDate(text);
  if (parsed == null) return text;
  return DateFormat('dd MMM').format(inIndia(parsed));
}

List<Map<String, dynamic>> _defaultMeals() => const [
  {'name': 'Breakfast', 'meal_type': 'breakfast', 'items': []},
  {'name': 'Lunch', 'meal_type': 'lunch', 'items': []},
  {'name': 'Dinner', 'meal_type': 'dinner', 'items': []},
].map((meal) => Map<String, dynamic>.from(meal)).toList();
