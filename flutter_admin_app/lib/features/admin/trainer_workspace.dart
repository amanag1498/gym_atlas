import 'package:gym_flutter_core/india_time.dart';
import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';

import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'team_roster_summary.dart';

typedef _TrainerRecord = Map<String, dynamic>;

_TrainerRecord _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

List<_TrainerRecord> _rows(Object? value) =>
    value is List ? value.whereType<Map>().map(_map).toList() : const [];

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

_TrainerRecord _profile(_TrainerRecord trainer) =>
    _map(trainer['trainer_profile'] ?? trainer['managed_trainer_profile']);

_TrainerRecord _branch(_TrainerRecord profile) =>
    _map(profile['assigned_branch'] ?? profile['branch']);

int? _branchId(_TrainerRecord profile) =>
    attendanceRecordId(profile['branch_id'] ?? _branch(profile)['id']);

String _name(_TrainerRecord trainer) => _text(trainer['name']) ?? 'Trainer';

List<String> _specializations(_TrainerRecord profile) => {
  if (_text(profile['primary_specialization'] ?? profile['specialization'])
      case final value?)
    value,
  if (profile['specializations'] case final List<dynamic> values)
    ...values.map(_text).whereType<String>(),
}.toList();

bool _isActive(_TrainerRecord trainer) {
  final profile = _profile(trainer);
  return trainer['is_active'] != false &&
      profile['is_active'] != false &&
      (profile['status'] == null || profile['status'] == 'active');
}

int? _assignedCount(_TrainerRecord trainer) =>
    attendanceRecordId(
      trainer['assigned_members_count'] ??
          _profile(trainer)['assigned_members_count'] ??
          _profile(trainer)['client_count'],
    ) ??
    _assignedMembers(trainer)?.length;

List<_TrainerRecord>? _assignedMembers(_TrainerRecord trainer) {
  final value = trainer['assigned_members'] ?? trainer['assignedMembers'];
  return value is List ? _rows(value) : null;
}

enum _TrainerStatus { all, active, inactive }

enum _TrainerAction { edit, assign, activate, release, remove }

class GymTrainerWorkspace extends StatefulWidget {
  const GymTrainerWorkspace({
    super.key,
    required this.repository,
    required this.canManage,
    required this.onOpenForm,
  });

  final AdminRepository repository;
  final bool canManage;
  final Future<bool?> Function(Map<String, dynamic> prefill) onOpenForm;

  @override
  State<GymTrainerWorkspace> createState() => _GymTrainerWorkspaceState();
}

class _GymTrainerWorkspaceState extends State<GymTrainerWorkspace> {
  final _search = TextEditingController();
  List<_TrainerRecord> _trainers = const [];
  List<_TrainerRecord> _branches = const [];
  _TrainerStatus _status = _TrainerStatus.all;
  int? _branchFilter;
  String? _specialization;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  int _request = 0;

  int? get _scopeBranch => widget.repository.activeBranchId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/trainers', perPage: 100),
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
      ]);
      if (!mounted || request != _request) return;
      setState(() {
        _trainers = results[0].items
            .where(
              (trainer) =>
                  _scopeBranch == null ||
                  _branchId(_profile(trainer)) == _scopeBranch,
            )
            .toList();
        _branches = results[1].items;
      });
    } catch (error) {
      if (mounted && request == _request) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  String _branchName(_TrainerRecord trainer) {
    final profile = _profile(trainer);
    final id = _branchId(profile);
    return _text(_branch(profile)['name']) ??
        _text(
          _branches
              .where((branch) => attendanceRecordId(branch['id']) == id)
              .firstOrNull?['name'],
        ) ??
        (id == null ? 'All gym branches' : 'Branch #$id');
  }

  bool _matches(_TrainerRecord trainer, List<String> terms) {
    if (_status != _TrainerStatus.all &&
        _isActive(trainer) != (_status == _TrainerStatus.active)) {
      return false;
    }
    final profile = _profile(trainer);
    if (_branchFilter != null && _branchId(profile) != _branchFilter) {
      return false;
    }
    final specializations = _specializations(profile);
    if (_specialization != null && !specializations.contains(_specialization)) {
      return false;
    }
    final search = [
      _name(trainer),
      trainer['email'],
      trainer['phone'],
      ...specializations,
    ].whereType<String>().join(' ').toLowerCase();
    return terms.every(search.contains);
  }

  Future<void> _openFilters() async {
    var branch = _branchFilter;
    final visibleBranches = {
      for (final item in _branches)
        if (attendanceRecordId(item['id']) case final id?)
          id: _text(item['name']) ?? 'Branch #$id',
    };
    final selectedBranch = _scopeBranch ?? branch;
    if (selectedBranch != null &&
        !visibleBranches.containsKey(selectedBranch)) {
      visibleBranches[selectedBranch] = 'Branch #$selectedBranch';
    }
    var specialization = _specialization;
    final specialties = {
      ..._trainers.expand((trainer) => _specializations(_profile(trainer))),
      if (specialization != null) specialization,
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => FitModalSurface(
        title: 'Trainer filters',
        icon: Icons.tune_rounded,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int>(
                initialValue: _scopeBranch ?? branch ?? 0,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Assigned branch'),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('All branches')),
                  for (final item in visibleBranches.entries)
                    DropdownMenuItem(
                      value: item.key,
                      child: Text(item.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _scopeBranch != null
                    ? null
                    : (value) => branch = value == 0 ? null : value,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: specialization ?? '',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Specialization'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('All specializations'),
                  ),
                  for (final value in specialties)
                    DropdownMenuItem(
                      value: value,
                      child: Text(value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) =>
                    specialization = value == '' ? null : value,
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Clear filters'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientButton(
                      label: 'Apply filters',
                      expanded: true,
                      onPressed: () => Navigator.pop(context, true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (applied == null || !mounted) return;
    setState(() {
      _branchFilter = applied ? branch : null;
      _specialization = applied ? specialization : null;
    });
  }

  Future<void> _openForm([_TrainerRecord? trainer]) async {
    if (!widget.canManage || _busy) return;
    if (await widget.onOpenForm(trainer ?? const {}) == true && mounted) {
      await _load();
    }
  }

  Future<void> _openProfile(_TrainerRecord trainer) async {
    final id = attendanceRecordId(trainer['id']);
    if (id == null || _busy) return;
    final result = await showModalBottomSheet<(_TrainerAction, _TrainerRecord)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _TrainerProfileSheet(
        trainer: trainer,
        loadProfile: () => widget.repository.fetchTrainerDetailWithMeta(id),
        canManage: widget.canManage,
        branchName: _branchName,
      ),
    );
    if (result != null && mounted) await _runAction(result.$1, result.$2);
  }

  Future<void> _runAction(_TrainerAction action, _TrainerRecord trainer) async {
    final id = attendanceRecordId(trainer['id']);
    if (id == null || !widget.canManage || _busy) return;
    if (action == _TrainerAction.edit) {
      await _openForm(trainer);
      return;
    }
    if (action == _TrainerAction.assign) {
      if (!_isActive(trainer)) return;
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: (_) => _TrainerAssignmentSheet(
          repository: widget.repository,
          trainer: trainer,
        ),
      );
      if (saved == true && mounted) {
        _notify('Members assigned to ${_name(trainer)}.');
        await _load();
      }
      return;
    }

    final (label, message) = switch (action) {
      _TrainerAction.activate => ('Activate', 'Activate ${_name(trainer)}?'),
      _TrainerAction.release => (
        'Release',
        'Release ${_name(trainer)} from this gym? Their member assignments will be cleared and they will retain independent trainer access.',
      ),
      _TrainerAction.remove => (
        'Remove',
        'Remove ${_name(trainer)} from the gym roster? Their member assignments will be cleared.',
      ),
      _ => throw StateError('Unexpected trainer action'),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmationDialog(
        title: '$label trainer',
        message: message,
        confirmLabel: label,
        isDestructive: action != _TrainerAction.activate,
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      final repository = widget.repository;
      await switch (action) {
        _TrainerAction.activate => repository.activateTrainer(id),
        _TrainerAction.release => repository.deactivateTrainer(id),
        _TrainerAction.remove => repository.deleteTrainer(id),
        _ => throw StateError('Unexpected trainer action'),
      };
      if (!mounted) return;
      final result = switch (action) {
        _TrainerAction.activate => 'activated',
        _TrainerAction.release => 'released',
        _ => 'removed',
      };
      _notify('${_name(trainer)} $result.');
      await _load();
    } catch (error) {
      if (mounted) _notify(userFacingError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notify(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final terms = query.isEmpty ? <String>[] : query.split(RegExp(r'\s+'));
    final trainers = _trainers
        .where((trainer) => _matches(trainer, terms))
        .toList();
    final hasFilters = _branchFilter != null || _specialization != null;
    final filtered =
        hasFilters || _status != _TrainerStatus.all || query.isNotEmpty;
    final active = _trainers.where(_isActive).length;
    final countsAvailable = !_loading && _error == null || _trainers.isNotEmpty;
    final section = switch (_status) {
      _TrainerStatus.all => 'Trainer roster',
      _TrainerStatus.active => 'Active trainers',
      _TrainerStatus.inactive => 'Inactive trainers',
    };

    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TeamRosterSummary(
                  metrics: {
                    'Total trainers': countsAvailable ? _trainers.length : null,
                    'Active': countsAvailable ? active : null,
                    'Inactive': countsAvailable
                        ? _trainers.length - active
                        : null,
                  },
                ),
                const Divider(height: 1, color: AppColors.stroke),
                const SizedBox(height: 12),
                if (widget.canManage) ...[
                  GradientButton(
                    label: 'Add trainer',
                    icon: Icons.person_add_alt_1_rounded,
                    expanded: true,
                    onPressed: _busy ? null : _openForm,
                  ),
                  const SizedBox(height: 12),
                ],
                _tabs([
                  _tab(
                    'All',
                    Icons.groups_rounded,
                    _status == _TrainerStatus.all,
                    () => setState(() => _status = _TrainerStatus.all),
                  ),
                  _tab(
                    'Active',
                    Icons.verified_user_outlined,
                    _status == _TrainerStatus.active,
                    () => setState(() => _status = _TrainerStatus.active),
                  ),
                  _tab(
                    'Inactive',
                    Icons.pause_circle_outline_rounded,
                    _status == _TrainerStatus.inactive,
                    () => setState(() => _status = _TrainerStatus.inactive),
                  ),
                ]),
                const SizedBox(height: 12),
                Text(section, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Search name, email, or phone',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: () => setState(_search.clear),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                        ),
                      ),
                    ),
                    if (!_loading && _error == null) ...[
                      const SizedBox(width: 8),
                      AdminHeaderActionButton(
                        icon: hasFilters
                            ? Icons.filter_alt_rounded
                            : Icons.tune_rounded,
                        tooltip: hasFilters
                            ? 'Trainer filters applied'
                            : 'Trainer filters',
                        onTap: _openFilters,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          if (_loading && trainers.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingState(label: 'Loading trainer roster…'),
            )
          else if (_loading)
            const SliverToBoxAdapter(child: LinearProgressIndicator())
          else if (_error != null)
            SliverToBoxAdapter(
              child: ErrorState(message: _error!, onRetry: _load),
            )
          else if (trainers.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                title: filtered ? 'No matching trainers' : 'No trainers yet',
                message: filtered
                    ? 'Try changing the search or filters.'
                    : widget.canManage
                    ? 'Invite a trainer to start building your roster.'
                    : 'Trainers will appear here after joining this gym.',
                icon: Icons.fitness_center_rounded,
              ),
            ),
          SliverList.builder(
            itemCount: trainers.length,
            itemBuilder: (_, index) {
              final trainer = trainers[index];
              return Padding(
                key: ValueKey(trainer['id']),
                padding: const EdgeInsets.only(bottom: 12),
                child: _TrainerCard(
                  trainer: trainer,
                  branchName: _branchName(trainer),
                  onOpen: _busy ? null : () => _openProfile(trainer),
                  onAction: widget.canManage && !_busy
                      ? (action) => _runAction(action, trainer)
                      : null,
                ),
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
  }
}

AtlasPillTabBar _tabs(List<AtlasPillTab> tabs) => AtlasPillTabBar(
  surface: AppColors.surfaceOverlay,
  borderColor: AppColors.stroke,
  expand: true,
  children: tabs,
);

AtlasPillTab _tab(
  String label,
  IconData icon,
  bool active,
  VoidCallback onTap,
) => AtlasPillTab(
  label: label,
  icon: icon,
  active: active,
  activeColor: AppColors.primary,
  activeBorderColor: AppColors.primaryBright,
  inactiveColor: AppColors.textSecondary,
  compact: true,
  onTap: onTap,
);

Widget _trainerStatusBadge(BuildContext context, bool active) => StatusBadge(
  label: active ? 'Active' : 'Inactive',
  color: Color.lerp(
    active ? AppColors.success : AppColors.error,
    Theme.of(context).colorScheme.onSurface,
    0.32,
  ),
);

class _TrainerCard extends StatelessWidget {
  const _TrainerCard({
    required this.trainer,
    required this.branchName,
    this.onOpen,
    this.onAction,
  });

  final _TrainerRecord trainer;
  final String branchName;
  final VoidCallback? onOpen;
  final ValueChanged<_TrainerAction>? onAction;

  @override
  Widget build(BuildContext context) {
    final profile = _profile(trainer);
    final active = _isActive(trainer);
    final count = _assignedCount(trainer);
    final specialties = _specializations(profile);
    final contact = [
      _text(trainer['email']),
      _text(trainer['phone']),
    ].whereType<String>().join(' · ');
    return AttendanceEntryCard(
      title: _name(trainer),
      subtitle: contact.isEmpty ? null : contact,
      icon: Icons.fitness_center_rounded,
      leading: _TrainerPhoto(trainer: trainer),
      badge: _trainerStatusBadge(context, active),
      onTap: onOpen,
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _TrainerMetric('Branch scope', branchName)),
                const VerticalDivider(width: 24, color: AppColors.stroke),
                Expanded(
                  child: _TrainerMetric(
                    'Assigned members',
                    count?.toString() ?? '—',
                  ),
                ),
              ],
            ),
          ),
          if (specialties.isNotEmpty) ...[
            const Divider(height: 16, color: AppColors.stroke),
            Text(
              specialties.join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
      actions: onOpen == null && onAction == null
          ? null
          : _TrainerActions(
              active: active,
              onOpen: onOpen,
              onAction: onAction,
              showEdit: false,
            ),
    );
  }
}

class _TrainerMetric extends StatelessWidget {
  const _TrainerMetric(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.bodySmall),
        const SizedBox(height: 4),
        Text(value, style: theme.titleSmall),
      ],
    );
  }
}

class _TrainerPhoto extends StatelessWidget {
  const _TrainerPhoto({required this.trainer, this.size = 40});
  final _TrainerRecord trainer;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url =
        _text(_profile(trainer)['profile_photo_url']) ??
        _text(trainer['avatar']);
    final fallback = CircleAvatar(
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
      child: Text(
        _name(trainer)
            .split(RegExp(r'\s+'))
            .take(2)
            .map((part) => part.characters.first)
            .join()
            .toUpperCase(),
      ),
    );
    return ExcludeSemantics(
      child: ClipOval(
        child: SizedBox.square(
          dimension: size,
          child: url == null
              ? fallback
              : Image.network(
                  url,
                  fit: BoxFit.cover,
                  cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                  errorBuilder: (_, _, _) => fallback,
                  frameBuilder: (_, child, frame, _) =>
                      frame == null ? fallback : child,
                ),
        ),
      ),
    );
  }
}

class _TrainerActions extends StatelessWidget {
  const _TrainerActions({
    required this.active,
    this.onOpen,
    this.onAction,
    this.showEdit = true,
  });

  final bool active;
  final VoidCallback? onOpen;
  final ValueChanged<_TrainerAction>? onAction;
  final bool showEdit;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      if (onOpen != null)
        TextButton.icon(
          onPressed: onOpen,
          icon: const Icon(Icons.visibility_outlined, size: 17),
          label: const Text('Profile'),
        ),
      if (onAction != null) ...[
        if (showEdit)
          TextButton.icon(
            onPressed: () => onAction!(_TrainerAction.edit),
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: const Text('Edit'),
          ),
        if (active)
          TextButton.icon(
            onPressed: () => onAction!(_TrainerAction.assign),
            icon: const Icon(Icons.group_add_outlined, size: 17),
            label: const Text('Assign members'),
          ),
        _TrainerActionsMenu(
          active: active,
          onAction: onAction!,
          includeEdit: !showEdit,
        ),
      ],
    ],
  );
}

class _TrainerActionsMenu extends StatelessWidget {
  const _TrainerActionsMenu({
    required this.active,
    required this.onAction,
    this.includeEdit = false,
  });
  final bool active;
  final ValueChanged<_TrainerAction> onAction;
  final bool includeEdit;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_TrainerAction>(
    tooltip: 'Trainer actions',
    onSelected: onAction,
    itemBuilder: (_) => [
      if (includeEdit)
        const PopupMenuItem(
          value: _TrainerAction.edit,
          child: Text('Edit trainer'),
        ),
      PopupMenuItem(
        value: active ? _TrainerAction.release : _TrainerAction.activate,
        child: Text(active ? 'Release trainer' : 'Activate trainer'),
      ),
      const PopupMenuItem(
        value: _TrainerAction.remove,
        child: Text('Remove trainer'),
      ),
    ],
  );
}

enum _ProfileTab { profile, members, activity }

class _TrainerProfileSheet extends StatefulWidget {
  const _TrainerProfileSheet({
    required this.trainer,
    required this.loadProfile,
    required this.canManage,
    required this.branchName,
  });

  final _TrainerRecord trainer;
  final Future<_TrainerRecord> Function() loadProfile;
  final bool canManage;
  final String Function(_TrainerRecord trainer) branchName;

  @override
  State<_TrainerProfileSheet> createState() => _TrainerProfileSheetState();
}

class _TrainerProfileSheetState extends State<_TrainerProfileSheet> {
  late Future<_TrainerRecord> _detail = widget.loadProfile();
  _ProfileTab _tabSelection = _ProfileTab.profile;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: 0.90,
    child: SafeArea(
      top: false,
      child: FutureBuilder<_TrainerRecord>(
        future: _detail,
        builder: (context, snapshot) {
          final trainer = {...widget.trainer, ...?snapshot.data};
          final ready =
              snapshot.connectionState == ConnectionState.done &&
              !snapshot.hasError;
          final actions = ready && widget.canManage
              ? _TrainerProfileActions(
                  active: _isActive(trainer),
                  onAction: (action) =>
                      Navigator.pop(context, (action, trainer)),
                )
              : null;
          return LayoutBuilder(
            builder: (context, constraints) {
              final inlineActions = constraints.maxHeight < 360
                  ? actions
                  : null;
              return Column(
                children: [
                  Expanded(
                    child: _buildScroll(
                      trainer,
                      loading: snapshot.connectionState != ConnectionState.done,
                      error: snapshot.error,
                      inlineActions: inlineActions,
                    ),
                  ),
                  if (actions != null && inlineActions == null) actions,
                ],
              );
            },
          );
        },
      ),
    ),
  );

  Widget _buildScroll(
    _TrainerRecord trainer, {
    required bool loading,
    required Object? error,
    required Widget? inlineActions,
  }) {
    final members = _assignedMembers(trainer) ?? const [];
    return DefaultTabController(
      length: _ProfileTab.values.length,
      initialIndex: _tabSelection.index,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _buildIdentity(trainer)),
          if (inlineActions != null) SliverToBoxAdapter(child: inlineActions),
          if (loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: LoadingState(label: 'Loading trainer profile…'),
              ),
            )
          else if (error != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: ErrorState(
                  message: userFacingError(error),
                  onRetry: () => setState(() => _detail = widget.loadProfile()),
                ),
              ),
            )
          else ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TabBar(
                  dividerColor: AppColors.stroke,
                  labelColor: Theme.of(context).colorScheme.primary,
                  unselectedLabelColor: AppColors.textSecondary,
                  indicatorSize: TabBarIndicatorSize.label,
                  indicator: UnderlineTabIndicator(
                    borderSide: BorderSide(
                      width: 2,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  onTap: (index) =>
                      setState(() => _tabSelection = _ProfileTab.values[index]),
                  tabs: const [
                    Tab(child: Text('Profile', textAlign: TextAlign.center)),
                    Tab(child: Text('Members', textAlign: TextAlign.center)),
                    Tab(child: Text('Activity', textAlign: TextAlign.center)),
                  ],
                ),
              ),
            ),
            if (_tabSelection == _ProfileTab.members && members.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
                  child: _TrainerSectionTitle(
                    'Assigned members (${members.length})',
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                sliver: SliverList.separated(
                  itemCount: members.length,
                  itemBuilder: (_, index) =>
                      _TrainerProfileMember(member: members[index]),
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                ),
              ),
            ] else
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                  child: switch (_tabSelection) {
                    _ProfileTab.profile => _buildProfile(trainer),
                    _ProfileTab.members => const EmptyState(
                      title: 'No assigned members',
                      message:
                          'Members assigned to this trainer will appear here.',
                      icon: Icons.groups_outlined,
                    ),
                    _ProfileTab.activity => _buildActivity(trainer),
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildIdentity(_TrainerRecord trainer) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ColoredBox(
      color: Color.alphaBlend(
        colors.primary.withValues(alpha: 0.05),
        colors.surface,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 8, 20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TrainerPhoto(trainer: trainer, size: 64),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      _name(trainer),
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.branchName(trainer),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _trainerStatusBadge(context, _isActive(trainer)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Close trainer profile',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfile(_TrainerRecord trainer) {
    final profile = _profile(trainer);
    final specialties = _specializations(profile);
    final certifications = (profile['certifications'] as List? ?? const [])
        .map(_text)
        .whereType<String>();
    final gym = _map(profile['assigned_gym'] ?? profile['gym']);
    final years = attendanceRecordId(profile['experience_years']);
    final slots = _rows(profile['availability_slots'])
        .map((slot) {
          final day = _text(slot['day']) ?? _text(slot['label']);
          final hours = [
            _text(slot['start_time']),
            _text(slot['end_time']),
          ].whereType<String>().join('–');
          return [
            day,
            if (hours.isNotEmpty) hours,
          ].whereType<String>().join(' ');
        })
        .where((slot) => slot.isNotEmpty)
        .toList();

    final contact = <String, String>{
      if (_text(trainer['email']) case final value?) 'Email': value,
      if (_text(trainer['phone']) case final value?) 'Phone': value,
      if (_text(gym['name']) case final value?) 'Gym': value,
    };
    final coaching = <String, String>{
      if (years != null)
        'Experience': '$years ${years == 1 ? 'year' : 'years'}',
      if (certifications.isNotEmpty)
        'Certifications': certifications.join(' · '),
      if (attendanceRecordId(profile['profile_completion_percentage'])
          case final value?)
        'Profile completion': '$value%',
    };
    final bio = _text(profile['bio']);
    final availability = <String, String>{
      if (slots.isNotEmpty) 'Hours': slots.join('\n'),
      if (_text(profile['availability_notes']) case final value?)
        'Notes': value,
    };

    final sections = <Widget>[
      if (bio != null)
        _TrainerSheetSection(title: 'About', children: [Text(bio)]),
      if (specialties.isNotEmpty || coaching.isNotEmpty)
        _TrainerSheetSection(
          title: 'Coaching',
          children: [
            if (specialties.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final specialty in specialties)
                    _TrainerSpecialty(label: specialty),
                ],
              ),
            if (coaching.isNotEmpty) _TrainerDetailRows(items: coaching),
          ],
        ),
      if (contact.isNotEmpty)
        _TrainerSheetSection(
          title: 'Contact & gym',
          children: [_TrainerDetailRows(items: contact)],
        ),
      if (availability.isNotEmpty)
        _TrainerSheetSection(
          title: 'Availability',
          children: [_TrainerDetailRows(items: availability)],
        ),
    ];
    return sections.isEmpty
        ? const Text('No profile details available.')
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: sections,
          );
  }

  Widget _buildActivity(_TrainerRecord trainer) {
    final performance = _map(trainer['performance_snapshot']);
    final timeline = _rows(trainer['activity_timeline']);
    final metrics = <String, String>{
      if (_text(
            performance['monthly_attendance_count'] ??
                performance['monthly_member_checkins'],
          )
          case final value?)
        'Member check-ins this month': value,
      if (_text(
            performance['members_with_attendance'] ??
                performance['active_attending_clients'],
          )
          case final value?)
        'Members checked in this month': value,
      if (_text(
            performance['recent_activity_count'] ??
                performance['recent_coaching_actions'],
          )
          case final value?)
        'Recent coaching actions': value,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (metrics.isNotEmpty)
          _TrainerSheetSection(
            title: 'Performance snapshot',
            children: [_TrainerDetailRows(items: metrics, metric: true)],
          ),
        _TrainerSheetSection(
          title: 'Recent coaching activity',
          children: [
            if (timeline.isEmpty)
              const Text('No recent coaching activity.')
            else
              _TrainerSheetSurface(
                child: Column(
                  children: [
                    for (var i = 0; i < timeline.length; i++) ...[
                      if (i > 0) const _TrainerSheetDivider(),
                      _TrainerProfileEvent(event: timeline[i]),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _TrainerProfileActions extends StatelessWidget {
  const _TrainerProfileActions({required this.active, required this.onAction});
  final bool active;
  final ValueChanged<_TrainerAction> onAction;

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 10);
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _TrainerSheetDivider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              overflowSpacing: 8,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: padding,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => onAction(_TrainerAction.edit),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Edit'),
                ),
                if (active)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: padding,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => onAction(_TrainerAction.assign),
                    icon: const Icon(Icons.group_add_outlined, size: 17),
                    label: const Text('Assign members'),
                  ),
                _TrainerActionsMenu(active: active, onAction: onAction),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrainerSectionTitle extends StatelessWidget {
  const _TrainerSectionTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _TrainerSheetSection extends StatelessWidget {
  const _TrainerSheetSection({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [_TrainerSectionTitle(title), ...children],
    ),
  );
}

class _TrainerSheetSurface extends StatelessWidget {
  const _TrainerSheetSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: AppColors.stroke),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }
}

class _TrainerSheetDivider extends StatelessWidget {
  const _TrainerSheetDivider();

  @override
  Widget build(BuildContext context) =>
      const Divider(height: 1, color: AppColors.stroke);
}

class _TrainerSpecialty extends StatelessWidget {
  const _TrainerSpecialty({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Text(label, style: theme.textTheme.labelMedium),
      ),
    );
  }
}

class _TrainerDetailRows extends StatelessWidget {
  const _TrainerDetailRows({required this.items, this.metric = false});
  final Map<String, String> items;
  final bool metric;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _TrainerSheetSurface(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked =
              constraints.maxWidth < 280 ||
              MediaQuery.textScalerOf(context).scale(14) > 19;
          return Column(
            children: [
              for (final field in items.entries) ...[
                if (field.key != items.keys.first)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14),
                    child: _TrainerSheetDivider(),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Flex(
                    direction: stacked ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: stacked ? 3 : 12,
                    children: [
                      SizedBox(
                        width: stacked
                            ? null
                            : (constraints.maxWidth - 40) *
                                  (metric ? 0.74 : 0.41),
                        child: Text(
                          field.key,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (stacked)
                        _value(theme, field.value)
                      else
                        Expanded(child: _value(theme, field.value)),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _value(ThemeData theme, String value) => Text(
    value,
    textAlign: metric ? TextAlign.end : TextAlign.start,
    style: metric ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium,
  );
}

class _TrainerProfileMember extends StatelessWidget {
  const _TrainerProfileMember({required this.member});
  final _TrainerRecord member;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = _text(member['name']) ?? 'Member';
    final identity = _text(member['email']) ?? _text(member['phone']);
    final status = _text(
      attendanceMemberProfile(member)['membership_status'] ??
          member['membership_status'],
    )?.replaceAll('_', ' ');
    final badge = status == null
        ? null
        : StatusBadge(
            label: '${status[0].toUpperCase()}${status.substring(1)}',
            color: Color.lerp(
              AppColors.statusColor(status),
              theme.colorScheme.onSurface,
              0.32,
            ),
          );
    return _TrainerSheetSurface(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final inline =
                badge != null &&
                status!.length <= 12 &&
                constraints.maxWidth >= 280 &&
                MediaQuery.textScalerOf(context).scale(14) <= 17;
            return Row(
              children: [
                AttendanceMemberAvatar(member: member, name: name),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(name, style: theme.textTheme.titleSmall),
                      if (identity != null)
                        Text(
                          identity,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (badge != null && !inline) badge,
                    ],
                  ),
                ),
                if (inline) ...[const SizedBox(width: 8), badge],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TrainerProfileEvent extends StatelessWidget {
  const _TrainerProfileEvent({required this.event});
  final _TrainerRecord event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = tryParseIndiaDate(event['occurred_at']?.toString() ?? '');
    final summary = _text(event['change_summary'] ?? event['description']);
    final metadata = [
      if (date != null)
        MaterialLocalizations.of(context).formatShortDate(inIndia(date))
      else
        _text(event['date']),
      _text(event['changed_by'] ?? event['actor_name']),
    ].whereType<String>().join(' · ');
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.history_rounded,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  _text(event['title'] ?? event['label']) ??
                      'Coaching activity',
                  style: theme.textTheme.titleSmall,
                ),
                if (summary != null)
                  Text(summary, style: theme.textTheme.bodyMedium),
                if (metadata.isNotEmpty)
                  Text(
                    metadata,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrainerAssignmentSheet extends StatefulWidget {
  const _TrainerAssignmentSheet({
    required this.repository,
    required this.trainer,
  });

  final AdminRepository repository;
  final _TrainerRecord trainer;

  @override
  State<_TrainerAssignmentSheet> createState() =>
      _TrainerAssignmentSheetState();
}

class _TrainerAssignmentSheetState extends State<_TrainerAssignmentSheet> {
  List<_TrainerRecord> _members = const [];
  Set<int> _assigned = const {};
  final _selected = <int>{};
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _saveError;

  int get _trainerId => attendanceRecordId(widget.trainer['id'])!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final trainer = {
        ...widget.trainer,
        ...await widget.repository.fetchTrainerDetailWithMeta(_trainerId),
      };
      if (!mounted) return;
      if (!_isActive(trainer)) {
        setState(
          () => _loadError = 'Activate this trainer before assigning members.',
        );
        return;
      }
      final branchId = _branchId(_profile(trainer));
      final scopedBranch = widget.repository.activeBranchId;
      final response = await widget.repository.fetchCollection(
        '/gym/members',
        perPage: 100,
        queryParameters: {
          if (scopedBranch ?? branchId case final id?) 'branch_id': id,
        },
      );
      if (!mounted) return;
      final members = response.items.where((member) {
        final memberBranch = attendanceRecordId(
          attendanceMemberProfile(member)['branch_id'] ?? member['branch_id'],
        );
        return memberBranch != null &&
            (branchId == null || memberBranch == branchId) &&
            (scopedBranch == null || scopedBranch == memberBranch);
      }).toList();
      setState(() {
        _members = members;
        _assigned = {
          ...(_assignedMembers(trainer) ?? const [])
              .map((member) => attendanceRecordId(member['id']))
              .whereType<int>(),
          for (final member in members)
            if (_currentTrainer(member) == _trainerId &&
                attendanceRecordId(member['id']) != null)
              attendanceRecordId(member['id'])!,
        };
      });
    } catch (error) {
      if (mounted) setState(() => _loadError = userFacingError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int? _currentTrainer(_TrainerRecord member) => attendanceRecordId(
    attendanceMemberProfile(member)['assigned_trainer_user_id'],
  );

  Future<void> _submit() async {
    if (_selected.isEmpty || _saving) return;
    final moving = _members.where((member) {
      final current = _currentTrainer(member);
      return _selected.contains(attendanceRecordId(member['id'])) &&
          current != null &&
          current != _trainerId;
    }).length;
    if (moving > 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => ConfirmationDialog(
          title: 'Reassign members?',
          message:
              '$moving selected ${moving == 1 ? 'member already has' : 'members already have'} a trainer. Their assignment will move to ${_name(widget.trainer)}.',
          confirmLabel: 'Reassign',
        ),
      );
      if (confirmed != true || !mounted || _saving) return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.repository.assignTrainerMembers(
        _trainerId,
        _selected.toList(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = userFacingError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (_loading) {
      content = const Center(
        child: LoadingState(label: 'Loading eligible members…'),
      );
    } else if (_loadError != null) {
      content = ListView(
        padding: const EdgeInsets.all(20),
        children: [ErrorState(message: _loadError!, onRetry: _load)],
      );
    } else {
      content = LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Expanded(
              child: AttendanceMemberList(
                members: _members,
                selectedIds: _selected,
                assignedIds: _assigned,
                enabled: !_saving,
                branchField: Text(
                  'Select members for ${_name(widget.trainer)}.',
                ),
                onSelected: (member) {
                  final id = attendanceRecordId(member['id']);
                  if (id == null) return;
                  setState(() {
                    if (!_selected.add(id)) _selected.remove(id);
                    _saveError = null;
                  });
                },
              ),
            ),
            if (constraints.maxHeight >= 140) ...[
              const Divider(height: 1, color: AppColors.stroke),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_saveError != null &&
                        MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _saveError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    GradientButton(
                      label: _selected.isEmpty
                          ? 'Assign members'
                          : 'Assign ${_selected.length} ${_selected.length == 1 ? 'member' : 'members'}',
                      icon: Icons.group_add_outlined,
                      expanded: true,
                      loading: _saving,
                      onPressed: _saving || _selected.isEmpty ? null : _submit,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }
    return PopScope(
      canPop: !_saving,
      child: AttendanceSheetFrame(
        title: 'Assign members',
        busy: _saving,
        child: content,
      ),
    );
  }
}
