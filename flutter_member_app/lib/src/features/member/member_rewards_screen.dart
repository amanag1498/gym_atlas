import 'package:gym_flutter_core/india_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
import '../../core/user_facing_error.dart';
import 'member_repository.dart';

Map<String, dynamic> _rewardMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : const <String, dynamic>{};

class MemberRewardsScreen extends StatefulWidget {
  const MemberRewardsScreen({super.key, required this.repository});

  final MemberRepository repository;

  @override
  State<MemberRewardsScreen> createState() => _MemberRewardsScreenState();
}

class _MemberRewardsScreenState extends State<MemberRewardsScreen> {
  Map<String, dynamic> _data = const {};
  bool _loading = true;
  bool _saving = false;
  bool _refreshing = false;
  final Set<int> _claiming = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_refreshing) return;
    _refreshing = true;
    if (_data.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final response = await widget.repository.fetchRewards();
      if (!mounted) return;
      _data = _rewardMap(response['data']);
    } catch (error) {
      if (!mounted) return;
      final message = userFacingError(error);
      if (_data.isEmpty) {
        _error = message;
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveProfile(bool visible, String? name) async {
    setState(() => _saving = true);
    try {
      await widget.repository.updateRewardProfile(
        leaderboardVisible: visible,
        displayName: name?.trim().isEmpty == true ? null : name?.trim(),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _editName() async {
    final controller = TextEditingController(
      text: _data['display_name']?.toString(),
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leaderboard name'),
        content: TextField(
          controller: controller,
          maxLength: 50,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Public display name',
            helperText: 'Shown only when public ranking is on',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name != null && mounted) {
      await _saveProfile(_data['leaderboard_visible'] == true, name);
    }
  }

  Future<void> _applyReferral() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add a friend’s code'),
        content: TextField(
          controller: controller,
          maxLength: 8,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Referral code'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code == null || !mounted) return;
    try {
      final result = await widget.repository.applyReferralCode(code);
      if (!mounted) return;
      final accepted = _rewardMap(result['data'])['accepted'] == true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            accepted
                ? 'Code applied. Your friend earns points after your first eligible activity.'
                : 'This code could not be applied.',
          ),
        ),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    }
  }

  Future<void> _claimPerk(int perkId) async {
    if (_claiming.contains(perkId)) return;
    setState(() => _claiming.add(perkId));
    try {
      await widget.repository.claimRewardPerk(perkId);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Claim sent to your gym.')));
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _claiming.remove(perkId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final global = _rewardMap(_data['global']);
    final gym = _rewardMap(_data['gym']);
    return DefaultTabController(
      length: 3,
      child: AppGradientScaffold(
        title: 'Rewards',
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    const BackButton(),
                    Expanded(
                      child: Text(
                        'Rewards',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
              if (_data['enabled'] == true)
                const TabBar(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  labelPadding: EdgeInsets.symmetric(horizontal: 4),
                  dividerColor: AppColors.stroke,
                  tabs: [
                    Tab(text: 'Overview'),
                    Tab(text: 'Rankings'),
                    Tab(text: 'Activity'),
                  ],
                ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? ErrorState(message: _error!, onRetry: _load)
                    : _data['enabled'] != true
                    ? const EmptyState(
                        title: 'Rewards are coming soon',
                        message:
                            'Check back for points, rankings, and gym perks.',
                        icon: Icons.emoji_events_outlined,
                      )
                    : TabBarView(
                        children: [
                          _tab('overview', _overview(global, gym)),
                          _tab('rankings', _rankings(global, gym)),
                          _tab('activity', _activity()),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(String key, List<Widget> children) => RefreshIndicator(
    onRefresh: _load,
    child: ListView.separated(
      key: PageStorageKey<String>(key),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      itemCount: children.length,
      itemBuilder: (context, index) => children[index],
      separatorBuilder: (context, index) => const SizedBox(height: 20),
    ),
  );

  List<Widget> _overview(
    Map<String, dynamic> global,
    Map<String, dynamic> gym,
  ) {
    final steps = _rewardMap(_data['today_steps']);
    final quest = _rewardMap(_data['weekly_quest']);
    final globalStreak = _rewardMap(_data['global_streak']);
    final gymStreak = _rewardMap(gym['streak']);
    final perks = _rewardRows(_data['perks']);
    final badges = _rewardRows(_data['badges']);
    final referral = _rewardMap(_data['referral']);
    return [
      _RewardBalance(global: global, gym: gym),
      _RewardSection(
        title: 'Your goals',
        children: [
          _StepGoal(steps: steps),
          if (gym.isNotEmpty && quest['target'] != null)
            _Goal(
              icon: Icons.calendar_today_rounded,
              title: 'This week at your gym',
              value:
                  '${_count(quest['visits'])} of ${_count(quest['target'])} visits',
              detail: 'Earn 20 global and 20 gym points',
              progress: _progress(quest['visits'], quest['target']),
            ),
        ],
      ),
      _RewardSection(
        title: 'Attendance streaks',
        children: [
          _Streak(label: 'Global', streak: globalStreak),
          if (gym.isNotEmpty) _Streak(label: 'At your gym', streak: gymStreak),
        ],
      ),
      if (perks.isNotEmpty)
        _RewardSection(title: 'Gym perks', children: perks.map(_perk).toList()),
      if (badges.isNotEmpty)
        _RewardSection(
          title: 'Badges',
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final badge in badges)
                    Chip(
                      avatar: const Icon(Icons.workspace_premium_outlined),
                      label: Text(_humanize(badge['slug'])),
                    ),
                ],
              ),
            ),
          ],
        ),
      _RewardSection(title: 'Invite a friend', children: [_invite(referral)]),
    ];
  }

  Widget _perk(Map<String, dynamic> perk) {
    final id = (perk['id'] as num?)?.toInt();
    final claim = perk['claim_status'];
    final description = perk['description']?.toString() ?? '';
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            perk['title']?.toString() ?? 'Perk',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (description.isNotEmpty) Text(description),
          const SizedBox(height: 8),
          Text(
            '${_count(perk['current_points'])} of ${_count(perk['required_points'])} gym points in the last 30 days',
          ),
          if (claim != null) ...[
            const SizedBox(height: 8),
            Text(
              claim == 'fulfilled'
                  ? 'Fulfilled by your gym'
                  : 'Claim sent to your gym',
            ),
          ] else if (perk['unlocked'] == true && id != null) ...[
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: _claiming.contains(id) ? null : () => _claimPerk(id),
              child: Text(_claiming.contains(id) ? 'Claiming…' : 'Claim perk'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _invite(Map<String, dynamic> referral) {
    final code = referral['code']?.toString() ?? '';
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Earn 20 global points after a new member uses your code and completes eligible activity. Their first visit with a new gym membership can add 50 global and 50 gym points.',
          ),
          if (code.isNotEmpty) ...[
            const SizedBox(height: 12),
            SelectableText(code, style: Theme.of(context).textTheme.titleLarge),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Code copied')));
                }
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy code'),
            ),
          ],
          if (referral['can_apply'] == true)
            TextButton(
              onPressed: _applyReferral,
              child: const Text('Have a friend’s code?'),
            ),
          if (referral['applied'] == true) const Text('Friend’s code applied'),
        ],
      ),
    );
  }

  List<Widget> _rankings(
    Map<String, dynamic> global,
    Map<String, dynamic> gym,
  ) => [
    _RewardSection(title: 'Global top 10', children: _boardRows(global)),
    if (gym.isNotEmpty)
      _RewardSection(title: 'Gym top 10', children: _boardRows(gym)),
    _RewardSection(
      title: 'Leaderboard profile',
      children: [
        SwitchListTile.adaptive(
          title: const Text('Show me on leaderboards'),
          subtitle: const Text(
            'Turning this off hides your name and score from public leaderboards.',
          ),
          value: _data['leaderboard_visible'] == true,
          onChanged: _saving
              ? null
              : (value) =>
                    _saveProfile(value, _data['display_name']?.toString()),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _saving ? null : _editName,
              icon: const Icon(Icons.edit_outlined),
              label: Text(
                _data['display_name'] == null
                    ? 'Set leaderboard name'
                    : 'Edit leaderboard name',
              ),
            ),
          ),
        ),
      ],
    ),
  ];

  List<Widget> _activity() {
    final events = _rewardRows(_data['recent_events']);
    return [
      _RewardSection(
        title: 'Recent points',
        children: events.isEmpty
            ? [
                const _RewardNote(
                  'Your points will appear here after eligible activity.',
                ),
              ]
            : [for (final event in events) _PointEvent(event: event)],
      ),
    ];
  }
}

class MemberRewardsHomeCard extends StatelessWidget {
  const MemberRewardsHomeCard({
    super.key,
    required this.rewards,
    required this.onTap,
  });

  final Map<String, dynamic> rewards;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final global = _rewardMap(rewards['global']);
    final gym = _rewardMap(rewards['gym']);
    final steps = _rewardMap(rewards['today_steps']);
    final globalStreak = _rewardMap(rewards['global_streak']);
    final gymStreak = _rewardMap(gym['streak']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RewardBalance(global: global, gym: gym, onTap: onTap),
        const SizedBox(height: 8),
        _RewardSurface(
          children: [
            _StepGoal(steps: steps, compact: true),
            ExpansionTile(
              title: Text(gym.isEmpty ? 'Global top 10' : 'Gym top 10'),
              subtitle: Text(
                gym.isEmpty
                    ? '${_count(globalStreak['current_days'])}-day global streak'
                    : '${_count(gymStreak['current_days'])}-day gym streak · ${_count(globalStreak['current_days'])}-day global streak',
              ),
              children: _boardRows(gym.isEmpty ? global : gym),
            ),
          ],
        ),
      ],
    );
  }
}

class _RewardBalance extends StatelessWidget {
  const _RewardBalance({required this.global, required this.gym, this.onTap});

  final Map<String, dynamic> global;
  final Map<String, dynamic> gym;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    final compact = onTap != null;
    const muted = Color(0xFFCDD5E4);
    return Material(
      color: AppColors.textPrimary,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.emoji_events_outlined,
                    color: AppColors.accentAmber,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      compact ? 'Rewards' : 'Points balance',
                      style: typography.titleMedium?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (compact)
                    const Icon(Icons.arrow_forward_rounded, color: muted),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    _count(global['points']),
                    style: typography.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    _rank(global),
                    style: typography.labelLarge?.copyWith(color: muted),
                  ),
                ],
              ),
              Text(
                'Lifetime global points',
                style: typography.bodySmall?.copyWith(color: muted),
              ),
              if (gym.isNotEmpty) ...[
                const SizedBox(height: 14),
                Divider(height: 1, color: Colors.white.withValues(alpha: .22)),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 16,
                  runSpacing: 3,
                  children: [
                    Text(
                      gym['gym_name']?.toString() ?? 'Your gym',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: typography.titleSmall?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      '${_count(gym['points'])} pts · ${_rank(gym)}',
                      style: typography.labelLarge?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Last 30 days',
                  style: typography.bodySmall?.copyWith(color: muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StepGoal extends StatelessWidget {
  const _StepGoal({required this.steps, this.compact = false});

  final Map<String, dynamic> steps;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final next = steps['next_target'] as num?;
    final points = steps['points'] as num? ?? 0;
    return _Goal(
      icon: Icons.directions_walk_rounded,
      title: 'Today’s steps',
      value: '${_count(steps['steps'])} steps',
      detail: next == null
          ? '${_count(points)} of 20 points today'
          : '${_count(points)} pts earned · Next: ${_count(next)} steps for ${_count(steps['next_target_points'])} pts total',
      progress: next == null
          ? _progress(points, 20)
          : _progress(steps['steps'], next),
      compact: compact,
    );
  }
}

class _Goal extends StatelessWidget {
  const _Goal({
    required this.icon,
    required this.title,
    required this.value,
    required this.detail,
    required this.progress,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String value;
  final String detail;
  final double progress;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style:
                (compact
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.headlineSmall)
                    ?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            color: AppColors.primary,
            backgroundColor: AppColors.primary.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(8),
            semanticsLabel: title,
          ),
          const SizedBox(height: 8),
          Text(
            detail,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Streak extends StatelessWidget {
  const _Streak({required this.label, required this.streak});

  final String label;
  final Map<String, dynamic> streak;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(
      Icons.local_fire_department_outlined,
      color: AppColors.primary,
    ),
    title: Text(label),
    subtitle: Text('Best: ${_count(streak['best_days'])} days'),
    trailing: Text('${_count(streak['current_days'])} days'),
  );
}

class _RewardSection extends StatelessWidget {
  const _RewardSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 9),
      _RewardSurface(children: children),
    ],
  );
}

class _RewardSurface extends StatelessWidget {
  const _RewardSurface({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: AppColors.stroke),
      borderRadius: BorderRadius.circular(18),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0)
            const Divider(
              height: 1,
              indent: 16,
              endIndent: 16,
              color: AppColors.stroke,
            ),
          children[index],
        ],
      ],
    ),
  );
}

class _RewardNote extends StatelessWidget {
  const _RewardNote(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Text(
      message,
      style: const TextStyle(color: AppColors.textSecondary),
    ),
  );
}

class _PointEvent extends StatelessWidget {
  const _PointEvent({required this.event});

  final Map<String, dynamic> event;

  @override
  Widget build(BuildContext context) {
    final earnedAt = tryParseIndiaDate(event['earned_at']?.toString() ?? '');
    final global = (event['global_points'] as num?)?.toInt() ?? 0;
    final gym = (event['gym_points'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event['description']?.toString() ?? 'Reward'),
                if (earnedAt != null)
                  Text(
                    DateFormat.MMMd().add_jm().format(inIndia(earnedAt)),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          if (global != 0 || gym != 0) ...[
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (global != 0) _delta(global, 'global'),
                if (gym != 0) _delta(gym, 'gym'),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _delta(int value, String scope) => Text(
    '${value > 0 ? '+' : ''}${_count(value)} $scope',
    style: TextStyle(
      color: value < 0 ? AppColors.error : AppColors.textPrimary,
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

List<Widget> _boardRows(Map<String, dynamic> score) {
  final rows = _rewardRows(score['top_ten']);
  if (rows.isEmpty) {
    return [
      const _RewardNote('No members have joined this public leaderboard yet.'),
    ];
  }
  return [
    for (final row in rows)
      ListTile(
        leading: Text(
          '#${row['rank']}',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: AppColors.primary,
          ),
        ),
        title: Text(
          row['display_name']?.toString() ?? 'Member',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text('${_count(row['points'])} pts'),
      ),
  ];
}

List<Map<String, dynamic>> _rewardRows(Object? value) =>
    (value as List? ?? const []).whereType<Map>().map(_rewardMap).toList();

final _rewardNumber = NumberFormat.decimalPattern();

String _count(Object? value) => _rewardNumber.format(value as num? ?? 0);

String _rank(Map<String, dynamic> score) => score['private_rank'] == null
    ? 'Unranked'
    : 'Rank #${_count(score['private_rank'])}';

double _progress(Object? value, Object? goal) {
  final target = goal as num? ?? 0;
  return target > 0
      ? ((value as num? ?? 0) / target).clamp(0, 1).toDouble()
      : 0;
}

String _humanize(Object? value) => (value?.toString() ?? 'Badge')
    .split('_')
    .where((word) => word.isNotEmpty)
    .map((word) => word[0].toUpperCase() + word.substring(1))
    .join(' ');
