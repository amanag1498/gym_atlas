import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../core/widgets/premium_card.dart';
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
  String? _error;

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
      final response = await widget.repository.fetchRewards();
      if (!mounted) return;
      _data = _rewardMap(response['data']);
    } catch (error) {
      if (!mounted) return;
      _error = userFacingError(error);
    }
    if (mounted) setState(() => _loading = false);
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final global = _rewardMap(_data['global']);
    final gym = _rewardMap(_data['gym']);
    final globalStreak = _rewardMap(_data['global_streak']);
    final gymStreak = _rewardMap(gym['streak']);
    final todaySteps = _rewardMap(_data['today_steps']);
    final quest = _rewardMap(_data['weekly_quest']);
    final referral = _rewardMap(_data['referral']);
    final badges = (_data['badges'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final perks = (_data['perks'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final events = (_data['recent_events'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();

    return AppGradientScaffold(
      title: 'Rewards',
      body: SafeArea(
        bottom: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: TextButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text('Retry: $_error'),
                ),
              )
            : _data['enabled'] != true
            ? const Center(child: Text('Rewards are coming soon.'))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                  children: [
                    _ScoreCard(
                      title: 'Global',
                      subtitle: 'Lifetime points',
                      score: global,
                      icon: Icons.public_rounded,
                    ),
                    const SizedBox(height: 12),
                    if (gym.isNotEmpty) ...[
                      _ScoreCard(
                        title: gym['gym_name']?.toString() ?? 'Your gym',
                        subtitle: 'Rolling 30 days',
                        score: gym,
                        icon: Icons.fitness_center_rounded,
                      ),
                      const SizedBox(height: 12),
                    ],
                    PremiumCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Your momentum',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Global attendance streak: ${globalStreak['current_days'] ?? 0} days · best ${globalStreak['best_days'] ?? 0}',
                          ),
                          if (gym.isNotEmpty)
                            Text(
                              'Gym attendance streak: ${gymStreak['current_days'] ?? 0} days · best ${gymStreak['best_days'] ?? 0}',
                            ),
                          const SizedBox(height: 8),
                          Text(
                            'Today: ${todaySteps['steps'] ?? 0} steps · ${todaySteps['points'] ?? 0}/20 points',
                          ),
                          Text(
                            todaySteps['next_target'] == null
                                ? 'All step point goals reached today'
                                : 'Next: ${todaySteps['next_target']} steps for ${todaySteps['next_target_points']} total points',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (gym.isNotEmpty && quest['target'] != null) ...[
                      PremiumCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'This week’s gym goal',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${quest['visits'] ?? 0} of ${quest['target']} visits · +20 global and +20 gym points',
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value:
                                  ((quest['visits'] as num?)?.toDouble() ?? 0) /
                                          ((quest['target'] as num?)
                                                  ?.toDouble() ??
                                              1) >
                                      1
                                  ? 1
                                  : ((quest['visits'] as num?)?.toDouble() ??
                                            0) /
                                        ((quest['target'] as num?)
                                                ?.toDouble() ??
                                            1),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    PremiumCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Invite a friend',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'You earn 20 global points when a new member joins with your code and completes eligible activity. A new gym membership and first visit can add 50 global and 50 gym points.',
                          ),
                          const SizedBox(height: 8),
                          SelectableText(
                            'Your code: ${referral['code'] ?? ''}',
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(
                                  text: referral['code']?.toString() ?? '',
                                ),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Code copied')),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy_rounded),
                            label: const Text('Copy code'),
                          ),
                          if (referral['can_apply'] == true)
                            TextButton(
                              onPressed: _applyReferral,
                              child: const Text('Have a friend’s code?'),
                            ),
                          if (referral['applied'] == true)
                            const Text('Friend’s code applied'),
                        ],
                      ),
                    ),
                    if (badges.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Badges',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      PremiumCard(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: badges
                              .map(
                                (badge) => Chip(
                                  label: Text(
                                    (badge['slug']?.toString() ?? '')
                                        .replaceAll('_', ' '),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                    if (perks.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Gym perks',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      ...perks.map(
                        (perk) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: PremiumCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  perk['title']?.toString() ?? 'Perk',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                Text(perk['description']?.toString() ?? ''),
                                Text(
                                  '${perk['current_points']}/${perk['required_points']} gym points this month',
                                ),
                                if (perk['claim_status'] != null)
                                  Text('Claim: ${perk['claim_status']}'),
                                if (perk['unlocked'] == true &&
                                    perk['claim_status'] == null)
                                  TextButton(
                                    onPressed: () =>
                                        _claimPerk((perk['id'] as num).toInt()),
                                    child: const Text('Claim perk'),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    PremiumCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Show me on leaderboards'),
                            subtitle: const Text(
                              'Your points and rank stay private when this is off.',
                            ),
                            value: _data['leaderboard_visible'] == true,
                            onChanged: _saving
                                ? null
                                : (value) => _saveProfile(
                                    value,
                                    _data['display_name']?.toString(),
                                  ),
                          ),
                          TextButton.icon(
                            onPressed: _saving ? null : _editName,
                            icon: const Icon(Icons.edit_outlined),
                            label: Text(
                              _data['display_name'] == null
                                  ? 'Set leaderboard name'
                                  : 'Edit leaderboard name',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    _Board(title: 'Global top 10', score: global),
                    if (gym.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _Board(title: 'Gym top 10', score: gym),
                    ],
                    const SizedBox(height: 20),
                    Text(
                      'Recent points',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    if (events.isEmpty)
                      const PremiumCard(
                        child: Text(
                          'Your points will appear here after eligible activity.',
                        ),
                      )
                    else
                      ...events.map(
                        (event) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: PremiumCard(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    event['description']?.toString() ??
                                        'Reward',
                                  ),
                                ),
                                Builder(
                                  builder: (context) {
                                    final globalPoints =
                                        (event['global_points'] as num?)
                                            ?.toInt() ??
                                        0;
                                    final gymPoints =
                                        (event['gym_points'] as num?)
                                            ?.toInt() ??
                                        0;
                                    final points = globalPoints != 0
                                        ? globalPoints
                                        : gymPoints;
                                    return Text(
                                      '${points > 0 ? '+' : ''}$points ${globalPoints != 0 ? 'global' : 'gym'}',
                                      style: TextStyle(
                                        color: points < 0
                                            ? AppColors.error
                                            : AppColors.success,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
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

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({
    required this.title,
    required this.subtitle,
    required this.score,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final Map<String, dynamic> score;
  final IconData icon;

  @override
  Widget build(BuildContext context) => PremiumCard(
    glowColor: AppColors.accentAmber,
    child: Row(
      children: [
        Icon(icon, color: AppColors.primary, size: 32),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              Text(
                subtitle,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${score['points'] ?? 0}',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
            Text(
              'Rank #${score['private_rank'] ?? '—'}',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ],
    ),
  );
}

class _Board extends StatelessWidget {
  const _Board({required this.title, required this.score});

  final String title;
  final Map<String, dynamic> score;

  @override
  Widget build(BuildContext context) {
    final rows = (score['top_ten'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          const PremiumCard(
            child: Text('No members have opted into this board yet.'),
          )
        else
          ...rows.map(
            (row) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PremiumCard(
                child: Row(
                  children: [
                    SizedBox(
                      width: 36,
                      child: Text(
                        '#${row['rank']}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Expanded(
                      child: Text(row['display_name']?.toString() ?? 'Member'),
                    ),
                    Text('${row['points'] ?? 0} pts'),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
