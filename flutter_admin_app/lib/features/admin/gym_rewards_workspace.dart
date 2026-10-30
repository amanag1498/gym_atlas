import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/user_facing_error.dart';
import '../../core/models/session_models.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';

class GymRewardsWorkspace extends StatefulWidget {
  const GymRewardsWorkspace({
    super.key,
    required this.repository,
    required this.appUser,
  });

  final AdminRepository repository;
  final AppUser appUser;

  @override
  State<GymRewardsWorkspace> createState() => _GymRewardsWorkspaceState();
}

class _GymRewardsWorkspaceState extends State<GymRewardsWorkspace> {
  static const _days = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _tab = 0;
  int _awardPage = 1;
  int _lastAwardPage = 1;
  int? _gymId;
  Map<String, dynamic> _overview = const {};
  Map<String, dynamic> _perks = const {};
  List<Map<String, dynamic>> _closures = const [];
  List<Map<String, dynamic>> _awards = const [];

  @override
  void initState() {
    super.initState();
    _gymId = (widget.appUser.gyms.firstOrNull?['id'] as num?)?.toInt();
    _load();
  }

  List<Map<String, dynamic>> get _branches =>
      (_overview['branches'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

  Future<void> _load() async {
    final gymId = _gymId;
    if (gymId == null) {
      setState(() {
        _loading = false;
        _error = 'No gym is available for this account.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final overview = await widget.repository.fetchRewardOverview(gymId);
      final perks = await widget.repository.fetchRewardPerks(gymId);
      final closures = await widget.repository.fetchRewardClosures(gymId);
      final awards = await widget.repository.fetchRewardAwards(
        gymId,
        page: _awardPage,
      );
      if (!mounted || _gymId != gymId) return;
      setState(() {
        _overview = overview;
        _perks = perks;
        _closures = closures;
        _awards = awards.items;
        _lastAwardPage = awards.lastPage;
      });
    } catch (error) {
      if (mounted && _gymId == gymId) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted && _gymId == gymId) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action, String message) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addPerk() async {
    final title = TextEditingController();
    final description = TextEditingController();
    final points = TextEditingController();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add gym perk'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              TextField(
                controller: description,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'What the gym provides',
                ),
              ),
              TextField(
                controller: points,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '30 day gym points to unlock',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, {
              'title': title.text.trim(),
              'description': description.text.trim(),
              'required_points': int.tryParse(points.text) ?? 0,
            }),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    title.dispose();
    description.dispose();
    points.dispose();
    if (result != null && mounted) {
      await _run(
        () => widget.repository.createRewardPerk(_gymId!, result),
        'Perk created.',
      );
    }
  }

  Future<void> _editWeeklyOff(Map<String, dynamic> branch) async {
    final selected = (branch['weekly_off'] as List? ?? const [])
        .map((day) => day.toString().toLowerCase())
        .toSet();
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('${branch['name']} · weekly closed days'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Closed days do not break attendance streaks.'),
                  const SizedBox(height: 12),
                  ..._days.map(
                    (day) => CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_title(day)),
                      value: selected.contains(day),
                      onChanged: (value) => update(() {
                        value == true
                            ? selected.add(day)
                            : selected.remove(day);
                      }),
                    ),
                  ),
                  const Text(
                    'To reopen a day, also check the branch opening hours.',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected),
              child: const Text('Save days'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    await _run(
      () => widget.repository.saveRewardWeeklyOff(
        _gymId!,
        (branch['id'] as num).toInt(),
        _days.where(result.contains).toList(),
      ),
      'Weekly closed days saved.',
    );
  }

  Future<void> _addClosure() async {
    final form = GlobalKey<FormState>();
    final reason = TextEditingController();
    DateTime? selectedDate;
    int? branchId;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Mark a gym closure'),
          content: SizedBox(
            width: 430,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'A closed date is skipped when calculating attendance streaks.',
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final date = await showDatePicker(
                          context: context,
                          firstDate: DateTime.now(),
                          lastDate: DateTime.now().add(
                            const Duration(days: 730),
                          ),
                          initialDate: selectedDate ?? DateTime.now(),
                        );
                        if (date != null) update(() => selectedDate = date);
                      },
                      icon: const Icon(Icons.calendar_today_rounded),
                      label: Text(
                        selectedDate == null
                            ? 'Choose closure date *'
                            : DateFormat('dd MMM yyyy').format(selectedDate!),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      initialValue: branchId,
                      decoration: const InputDecoration(
                        labelText: 'Applies to',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('All branches'),
                        ),
                        ..._branches.map(
                          (branch) => DropdownMenuItem(
                            value: (branch['id'] as num).toInt(),
                            child: Text(branch['name']?.toString() ?? 'Branch'),
                          ),
                        ),
                      ],
                      onChanged: (value) => update(() => branchId = value),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: reason,
                      maxLength: 200,
                      decoration: const InputDecoration(labelText: 'Reason *'),
                      validator: (value) => (value?.trim().isEmpty ?? true)
                          ? 'Enter a reason'
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (selectedDate == null || !form.currentState!.validate()) {
                  return;
                }
                Navigator.pop(context, {
                  'closed_on': DateFormat('yyyy-MM-dd').format(selectedDate!),
                  'branch_id': branchId,
                  'reason': reason.text.trim(),
                });
              },
              child: const Text('Mark closed'),
            ),
          ],
        ),
      ),
    );
    reason.dispose();
    if (result != null) {
      await _run(
        () => widget.repository.createRewardClosure(_gymId!, result),
        'Closure saved.',
      );
    }
  }

  Future<void> _removeClosure(Map<String, dynamic> closure) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this closure?'),
        content: const Text(
          'Attendance rewards for this date will be recalculated. An audit entry will remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove closure'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _run(
        () => widget.repository.removeRewardClosure(
          _gymId!,
          (closure['id'] as num).toInt(),
        ),
        'Closure removed.',
      );
    }
  }

  Future<void> _awardMember() async {
    final form = GlobalKey<FormState>();
    final search = TextEditingController();
    final reason = TextEditingController();
    final points = TextEditingController();
    List<Map<String, dynamic>> matches = const [];
    Map<String, dynamic>? member;
    String achievementType = 'milestone';
    bool searching = false;
    final reference = _newUuid();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Reward an achievement'),
          content: SizedBox(
            width: 480,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Award 1–50 points. Each member can receive up to 100 owner-awarded points per IST month.',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: search,
                      decoration: InputDecoration(
                        labelText: 'Find an active member',
                        suffixIcon: IconButton(
                          tooltip: 'Search members',
                          onPressed: searching
                              ? null
                              : () async {
                                  update(() => searching = true);
                                  try {
                                    final found = await widget.repository
                                        .searchRewardMembers(
                                          _gymId!,
                                          search.text.trim(),
                                        );
                                    update(() => matches = found);
                                  } catch (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(userFacingError(error)),
                                        ),
                                      );
                                    }
                                  } finally {
                                    update(() => searching = false);
                                  }
                                },
                          icon: const Icon(Icons.search_rounded),
                        ),
                      ),
                      onFieldSubmitted: (_) async {
                        update(() => searching = true);
                        try {
                          final found = await widget.repository
                              .searchRewardMembers(_gymId!, search.text.trim());
                          update(() => matches = found);
                        } catch (error) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(userFacingError(error))),
                            );
                          }
                        } finally {
                          update(() => searching = false);
                        }
                      },
                    ),
                    if (searching) const LinearProgressIndicator(),
                    if (matches.isNotEmpty)
                      SizedBox(
                        height: min(190, matches.length * 58).toDouble(),
                        child: ListView.builder(
                          itemCount: matches.length,
                          itemBuilder: (context, index) {
                            final option = matches[index];
                            return ListTile(
                              dense: true,
                              title: Text(
                                option['name']?.toString() ?? 'Member',
                              ),
                              subtitle: Text(
                                '${option['monthly_remaining_points']} points available this month',
                              ),
                              selected: option['id'] == member?['id'],
                              onTap: () => update(() {
                                member = option;
                                matches = const [];
                              }),
                            );
                          },
                        ),
                      ),
                    if (member != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Selected: ${member!['name']} · ${member!['monthly_remaining_points']} points remaining',
                        ),
                      ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: achievementType,
                      decoration: const InputDecoration(
                        labelText: 'Achievement type',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'milestone',
                          child: Text('Milestone'),
                        ),
                        DropdownMenuItem(
                          value: 'challenge',
                          child: Text('Challenge'),
                        ),
                        DropdownMenuItem(
                          value: 'community',
                          child: Text('Community'),
                        ),
                        DropdownMenuItem(value: 'other', child: Text('Other')),
                      ],
                      onChanged: (value) =>
                          update(() => achievementType = value ?? 'milestone'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: points,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Points *'),
                      validator: (value) {
                        final count = int.tryParse(value?.trim() ?? '');
                        if (count == null || count < 1 || count > 50) {
                          return 'Enter 1 to 50 points';
                        }
                        if (member != null &&
                            count >
                                ((member!['monthly_remaining_points'] as num?)
                                        ?.toInt() ??
                                    0)) {
                          return 'Exceeds member monthly limit';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: reason,
                      maxLength: 200,
                      decoration: const InputDecoration(
                        labelText: 'What did they achieve? *',
                      ),
                      validator: (value) => (value?.trim().length ?? 0) < 5
                          ? 'Use at least 5 characters'
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (member == null || !form.currentState!.validate()) return;
                Navigator.pop(context, {
                  'member_id': member!['id'],
                  'points': int.parse(points.text.trim()),
                  'achievement_type': achievementType,
                  'reason': reason.text.trim(),
                  'reference': reference,
                });
              },
              child: const Text('Award points'),
            ),
          ],
        ),
      ),
    );
    search.dispose();
    reason.dispose();
    points.dispose();
    if (result != null) {
      await _run(
        () => widget.repository.awardRewardAchievement(_gymId!, result),
        'Achievement points awarded.',
      );
    }
  }

  Future<void> _reverseAward(Map<String, dynamic> award) async {
    final form = GlobalKey<FormState>();
    final reason = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reverse this award?'),
        content: Form(
          key: form,
          child: TextFormField(
            controller: reason,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'Reason for reversal *',
            ),
            validator: (value) => (value?.trim().length ?? 0) < 5
                ? 'Use at least 5 characters'
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, reason.text.trim());
              }
            },
            child: const Text('Reverse points'),
          ),
        ],
      ),
    );
    reason.dispose();
    if (result != null) {
      await _run(
        () => widget.repository.reverseRewardAchievement(
          _gymId!,
          (award['id'] as num).toInt(),
          result,
        ),
        'Award reversed.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(label: 'Loading rewards...'),
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Member Rewards',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (widget.appUser.gyms.length > 1) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: _gymId,
                      decoration: const InputDecoration(labelText: 'Gym'),
                      items: widget.appUser.gyms
                          .map(
                            (gym) => DropdownMenuItem<int>(
                              value: (gym['id'] as num).toInt(),
                              child: Text(gym['name']?.toString() ?? 'Gym'),
                            ),
                          )
                          .toList(),
                      onChanged: _saving
                          ? null
                          : (value) {
                              if (value == null) return;
                              setState(() {
                                _gymId = value;
                                _awardPage = 1;
                              });
                              _load();
                            },
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    _overview['enabled'] == true &&
                            _overview['gym_enabled'] == true
                        ? 'Manage closed days and recognize member achievements.'
                        : 'Rewards are off for members. You can prepare closure days now; points will start only after the release launch gate is enabled.',
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable rewards for this gym'),
                    subtitle: const Text(
                      'Points begin only after the platform launch gate is enabled. Earlier activity is not backfilled.',
                    ),
                    value: _overview['gym_enabled'] == true,
                    onChanged: _saving
                        ? null
                        : (value) => _run(
                            () => widget.repository.updateGymRewardsEnabled(
                              _gymId!,
                              value,
                            ),
                            'Gym rewards setting saved.',
                          ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Times and reward dates use ${_overview['timezone'] ?? 'Asia/Kolkata'}.',
                  ),
                  Text(
                    '${_overview['awards_this_month'] ?? 0} achievement awards this month · up to ${_overview['award_limit'] ?? 50} points per award',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: 0,
                    icon: Icon(Icons.event_busy_rounded),
                    label: Text('Closures'),
                  ),
                  ButtonSegment(
                    value: 1,
                    icon: Icon(Icons.stars_rounded),
                    label: Text('Award'),
                  ),
                  ButtonSegment(
                    value: 2,
                    icon: Icon(Icons.history_rounded),
                    label: Text('History'),
                  ),
                  ButtonSegment(
                    value: 3,
                    icon: Icon(Icons.card_giftcard_rounded),
                    label: Text('Perks'),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (value) =>
                    setState(() => _tab = value.first),
              ),
            ),
            const SizedBox(height: 16),
            if (_tab == 0) ..._closureContent(context),
            if (_tab == 1) ..._awardContent(context),
            if (_tab == 2) ..._historyContent(context),
            if (_tab == 3) ..._perkContent(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _perkContent(BuildContext context) {
    final perks = (_perks['perks'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final claims = (_perks['claims'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    return [
      PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gym funded perks',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Members unlock a perk with rolling 30 day gym points. Claiming does not spend points or change rankings.',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _saving ? null : _addPerk,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add perk'),
            ),
            if (perks.isEmpty) const Text('No perks yet.'),
            ...perks.map(
              (perk) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(perk['title']?.toString() ?? 'Perk'),
                subtitle: Text(
                  '${perk['required_points']} points · ${perk['description'] ?? ''}',
                ),
                trailing: perk['is_active'] == true || perk['is_active'] == 1
                    ? TextButton(
                        onPressed: _saving
                            ? null
                            : () => _run(
                                () => widget.repository.disableRewardPerk(
                                  _gymId!,
                                  (perk['id'] as num).toInt(),
                                ),
                                'Perk disabled.',
                              ),
                        child: const Text('Disable'),
                      )
                    : const Text('Disabled'),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Member claims',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (claims.isEmpty) const Text('No claims yet.'),
            ...claims.map(
              (claim) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${claim['member_name']} · ${claim['perk_title']}'),
                subtitle: Text(claim['status']?.toString() ?? ''),
                trailing: claim['status'] == 'pending'
                    ? TextButton(
                        onPressed: _saving
                            ? null
                            : () => _run(
                                () => widget.repository.fulfillRewardPerkClaim(
                                  _gymId!,
                                  (claim['id'] as num).toInt(),
                                ),
                                'Claim marked fulfilled.',
                              ),
                        child: const Text('Fulfill'),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _closureContent(BuildContext context) => [
    PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Weekly closed days',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (_branches.isEmpty)
            const Text('Add a branch to manage weekly hours.'),
          ..._branches.map(
            (branch) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(branch['name']?.toString() ?? 'Branch'),
              subtitle: Text(
                (branch['weekly_off'] as List? ?? const []).isEmpty
                    ? 'No weekly closed days'
                    : (branch['weekly_off'] as List)
                          .map((day) => _title(day.toString()))
                          .join(', '),
              ),
              trailing: const Icon(Icons.edit_calendar_rounded),
              onTap: _saving ? null : () => _editWeeklyOff(branch),
            ),
          ),
        ],
      ),
    ),
    const SizedBox(height: 12),
    PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Holiday and special closures',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _saving ? null : _addClosure,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Mark a date closed'),
          ),
          if (_closures.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('No upcoming closures.'),
            ),
          ..._closures.map((closure) {
            final branch = _branches
                .where((b) => b['id'] == closure['branch_id'])
                .firstOrNull;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${closure['closed_on']?.toString().substring(0, 10) ?? ''} · ${branch?['name'] ?? 'All branches'}',
              ),
              subtitle: Text(closure['reason']?.toString() ?? ''),
              trailing: IconButton(
                tooltip: 'Remove closure',
                onPressed: _saving ? null : () => _removeClosure(closure),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            );
          }),
        ],
      ),
    ),
  ];

  List<Widget> _awardContent(BuildContext context) => [
    PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recognize a member',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Choose an active gym member, achievement type, points, and a clear reason. Awards are recorded with your account and can be reversed in History.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed:
                _saving ||
                    _overview['enabled'] != true ||
                    _overview['gym_enabled'] != true
                ? null
                : _awardMember,
            icon: const Icon(Icons.stars_rounded),
            label: const Text('Award points'),
          ),
          if (_overview['enabled'] != true || _overview['gym_enabled'] != true)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Awards become available when rewards are launched.'),
            ),
        ],
      ),
    ),
  ];

  List<Widget> _historyContent(BuildContext context) => [
    PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Achievement award history',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (_awards.isEmpty) const Text('No achievement awards yet.'),
          ..._awards.map(
            (award) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${award['member_name'] ?? 'Member'} · ${award['gym_points'] ?? 0} points',
              ),
              subtitle: Text(
                '${award['description'] ?? ''}\nBy ${award['awarded_by_name'] ?? 'Owner'} · ${award['local_date']?.toString().substring(0, 10) ?? ''}${award['reversed'] == true ? '\n${award['reversal_reason'] ?? 'Reversed'} · ${award['reversed_by_name'] ?? 'Owner'}' : ''}',
              ),
              isThreeLine: true,
              trailing: award['reversed'] == true
                  ? const Icon(Icons.undo_rounded)
                  : TextButton(
                      onPressed: _saving ? null : () => _reverseAward(award),
                      child: const Text('Reverse'),
                    ),
            ),
          ),
          if (_lastAwardPage > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _awardPage > 1
                      ? () {
                          _awardPage--;
                          _load();
                        }
                      : null,
                  child: const Text('Previous'),
                ),
                Text('$_awardPage / $_lastAwardPage'),
                TextButton(
                  onPressed: _awardPage < _lastAwardPage
                      ? () {
                          _awardPage++;
                          _load();
                        }
                      : null,
                  child: const Text('Next'),
                ),
              ],
            ),
        ],
      ),
    ),
  ];

  String _title(String value) =>
      value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

  String _newUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
