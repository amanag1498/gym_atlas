import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_state.dart';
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
  List<Map<String, dynamic>> _events = const [];
  int _eventsPage = 1;
  bool _eventsHasMore = false;
  bool _loadingMoreEvents = false;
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
      final data = _rewardMap(response['data']);
      setState(() {
        _data = data;
        _events = _rewardRows(data['recent_events']);
        _eventsPage = 1;
        _eventsHasMore = data['events_has_more'] == true;
      });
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

  Future<void> _loadMoreEvents() async {
    if (_loadingMoreEvents || !_eventsHasMore) return;
    setState(() => _loadingMoreEvents = true);
    try {
      final nextPage = _eventsPage + 1;
      final response = await widget.repository.fetchRewardEvents(
        page: nextPage,
      );
      if (!mounted) return;
      final payload = _rewardMap(response['data']);
      final more = _rewardRows(payload['items']);
      setState(() {
        _events = [..._events, ...more];
        _eventsPage = (payload['current_page'] as num?)?.toInt() ?? nextPage;
        _eventsHasMore = payload['has_more'] == true;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _loadingMoreEvents = false);
    }
  }

  Future<void> _saveProfile(bool visible, String? name) async {
    setState(() => _saving = true);
    try {
      final trimmed = name?.trim();
      await widget.repository.updateRewardProfile(
        leaderboardVisible: visible,
        displayName: trimmed == null || trimmed.isEmpty ? null : trimmed,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              visible
                  ? 'You are now visible on public leaderboards.'
                  : 'Your rank is now hidden from public leaderboards.',
            ),
          ),
        );
      }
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

  Future<void> _editName() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _LeaderboardNameDialog(
        initialName: _data['display_name']?.toString() ?? '',
      ),
    );
    if (name != null && mounted) {
      await _saveProfile(_data['leaderboard_visible'] == true, name);
    }
  }

  Future<void> _applyReferral() async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const _ReferralCodeDialog(),
    );
    if (code == null || !mounted) return;
    try {
      final result = await widget.repository.applyReferralCode(code);
      if (!mounted) return;
      final payload = _rewardMap(result['data']);
      final accepted = payload['accepted'] == true;
      final serverMessage = result['message']?.toString().trim();
      final appEligible = payload['app_eligible'] != false;
      final feedback = (serverMessage != null && serverMessage.isNotEmpty)
          ? serverMessage
          : accepted
          ? (appEligible
                ? 'Code applied. Your friend earns points after your first eligible activity.'
                : 'Code applied for gym referrals. App signup bonus is only for new members before their first activity.')
          : 'This code could not be applied.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(feedback)));
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    }
  }

  Future<void> _claimPerk(Map<String, dynamic> perk) async {
    final perkId = (perk['id'] as num?)?.toInt();
    if (perkId == null || _claiming.contains(perkId)) return;

    final title = perk['title']?.toString() ?? 'Gym perk';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Claim gym perk?'),
        content: Text(
          'Your claim for "$title" will be sent to your gym team to fulfill at the desk.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirm claim'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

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

  Future<void> _shareReferralCode(String code) async {
    try {
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          subject: 'Join me on Gym Atlas',
          text:
              'Train with me on Gym Atlas! Use my referral code $code when you sign up.',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: code));
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Code copied')));
      }
    }
  }

  Future<void> _showHowItWorksSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext).textTheme;
        final rules = const [
          (
            icon: Icons.how_to_reg_rounded,
            title: 'Gym check-ins & streaks',
            body:
                '+10 global & gym points per open-day visit plus streak bonuses. Gym holidays and weekly off days keep your streak intact.',
          ),
          (
            icon: Icons.directions_walk_rounded,
            title: 'Daily steps',
            body:
                'Earn up to 20 global points per day across milestones at 3,000, 6,000, 9,000, 12,000, and 15,000 steps.',
          ),
          (
            icon: Icons.fitness_center_rounded,
            title: 'Workouts & weekly quests',
            body:
                'Log eligible workouts and complete your weekly gym visit goal for an extra +20 global and +20 gym points.',
          ),
          (
            icon: Icons.card_giftcard_rounded,
            title: 'Gym perks (30-day window)',
            body:
                'Unlock perks using your active 30-day gym points. Your gym desk fulfills claims in person.',
          ),
          (
            icon: Icons.group_add_rounded,
            title: 'Friend referrals',
            body:
                'New members must enter a code before their first workout or visit for the +20 global app bonus. Joining & visiting a gym adds +50 global & +50 gym points.',
          ),
        ];

        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.9,
          expand: false,
          builder: (_, controller) => Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.stroke,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                child: Row(
                  children: [
                    const Icon(
                      Icons.emoji_events_outlined,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'How rewards work',
                        style: theme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close rewards guide',
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.stroke),
              Expanded(
                child: ListView.separated(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                  itemCount: rules.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, index) {
                    final rule = rules[index];
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.stroke),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              rule.icon,
                              size: 18,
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
                                  rule.title,
                                  style: theme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  rule.body,
                                  style: theme.bodySmall?.copyWith(
                                    color: AppColors.textSecondary,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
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
                padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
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
                    IconButton(
                      tooltip: 'How rewards work',
                      onPressed: _showHowItWorksSheet,
                      icon: const Icon(Icons.help_outline_rounded),
                    ),
                    IconButton(
                      tooltip: 'Refresh rewards',
                      onPressed: _loading ? null : _load,
                      icon: const Icon(Icons.refresh_rounded),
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
    final badgesCatalog = _resolvedBadgesCatalog();
    final referral = _rewardMap(_data['referral']);
    final gymStatusNotice = _gymStatusNotice();
    final questTarget = (quest['target'] as num?)?.toInt();
    final questVisits = (quest['visits'] as num?)?.toInt() ?? 0;

    final customGoals = _rewardRows(_data['goals']);

    return [
      _RewardBalance(global: global, gym: gym),
      if (gymStatusNotice != null) _GymStatusInfoCard(notice: gymStatusNotice),
      _RewardSection(
        title: 'Your goals',
        children: [
          _StepGoal(steps: steps),
          if (gym.isNotEmpty && questTarget != null)
            _Goal(
              icon: Icons.calendar_today_rounded,
              title: 'This week at your gym',
              value: '${_count(questVisits)} of ${_count(questTarget)} visits',
              detail: questVisits >= questTarget
                  ? 'Weekly goal reached · +20 global and +20 gym points earned'
                  : 'Complete $questTarget visits for +20 global and +20 gym points',
              progress: _progress(questVisits, questTarget),
              completed: questVisits >= questTarget,
            ),
          for (final goal in customGoals) _CustomRewardGoal(goal: goal),
        ],
      ),
      _RewardSection(
        title: 'Attendance streaks',
        children: [
          _Streak(label: 'Global', streak: globalStreak),
          if (gym.isNotEmpty) _Streak(label: 'At your gym', streak: gymStreak),
        ],
      ),
      if (gym.isNotEmpty)
        _RewardSection(
          title: 'Gym perks',
          children: perks.isEmpty
              ? [
                  const _RewardNote(
                    'Your gym has not published redeemable perks yet.',
                  ),
                ]
              : perks.map(_perk).toList(),
        ),
      if (badgesCatalog.isNotEmpty)
        _RewardSection(
          title: 'Badges',
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final badge in badgesCatalog) _BadgeTile(badge: badge),
                ],
              ),
            ),
          ],
        ),
      _RewardSection(title: 'Invite a friend', children: [_invite(referral)]),
    ];
  }

  ({String title, String message})? _gymStatusNotice() {
    final gymMap = _rewardMap(_data['gym']);
    if (gymMap.isNotEmpty) return null;
    final status = _data['gym_status']?.toString();
    final gymName =
        _data['gym_status_gym_name']?.toString().trim().isNotEmpty == true
        ? _data['gym_status_gym_name'].toString().trim()
        : 'your gym';
    return switch (status) {
      'gym_disabled' => (
        title: 'Gym rewards paused',
        message:
            '$gymName has not enabled club rewards yet. You still earn global points from daily steps and workouts.',
      ),
      'membership_paused' => (
        title: 'Membership paused',
        message:
            'Your membership at $gymName is paused. Gym points, perks, and club streaks resume when you reactivate.',
      ),
      'membership_inactive' => (
        title: 'Gym membership inactive',
        message:
            'Renew or activate your membership at $gymName to unlock gym perks and club standings.',
      ),
      _ => null,
    };
  }

  List<Map<String, dynamic>> _resolvedBadgesCatalog() {
    final catalog = _rewardRows(_data['badges_catalog']);
    if (catalog.isNotEmpty) return catalog;
    final legacy = _rewardRows(_data['badges']);
    return legacy
        .map(
          (badge) => {
            'slug': badge['slug'],
            'title': _humanize(badge['slug']),
            'earned': true,
            'earned_at': badge['earned_at'],
          },
        )
        .toList();
  }

  Widget _perk(Map<String, dynamic> perk) {
    final id = (perk['id'] as num?)?.toInt();
    final claim = perk['claim_status']?.toString();
    final description = perk['description']?.toString().trim() ?? '';
    final currentPoints = (perk['current_points'] as num?)?.toInt() ?? 0;
    final requiredPoints = (perk['required_points'] as num?)?.toInt() ?? 0;
    final remainingClaims = (perk['remaining_claims'] as num?)?.toInt();
    final isExhausted = perk['is_exhausted'] == true;
    final unlocked = perk['unlocked'] == true;
    final canClaim =
        perk['can_claim'] == true ||
        (claim == null && unlocked && !isExhausted);

    final statusPill = claim == 'fulfilled'
        ? (label: 'Fulfilled', color: AppColors.success)
        : claim != null
        ? (label: 'Pending', color: AppColors.warning)
        : isExhausted
        ? (label: 'Limit reached', color: AppColors.textMuted)
        : unlocked
        ? (label: 'Ready to claim', color: AppColors.primary)
        : (
            label:
                '${_count((requiredPoints - currentPoints).clamp(0, requiredPoints))} pts left',
            color: AppColors.textSecondary,
          );

    final claimedAt = tryParseIndiaDate(perk['claimed_at']?.toString() ?? '');
    final fulfilledAt = tryParseIndiaDate(
      perk['fulfilled_at']?.toString() ?? '',
    );

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                perk['title']?.toString() ?? 'Perk',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              _RewardPill(label: statusPill.label, color: statusPill.color),
              if (claim == null && remainingClaims != null && !isExhausted)
                _RewardPill(
                  label: '$remainingClaims left',
                  color: AppColors.textSecondary,
                ),
            ],
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              description,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: _progress(currentPoints, requiredPoints),
            minHeight: 6,
            color: unlocked ? AppColors.success : AppColors.primary,
            backgroundColor: AppColors.primary.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(height: 6),
          Text(
            '${_count(currentPoints)} of ${_count(requiredPoints)} gym points in the last 30 days',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (claim != null) ...[
            const SizedBox(height: 8),
            Text(
              claim == 'fulfilled'
                  ? (fulfilledAt != null
                        ? 'Fulfilled by your gym on ${DateFormat.MMMd().format(inIndia(fulfilledAt))}'
                        : 'Fulfilled by your gym')
                  : (claimedAt != null
                        ? 'Claim sent to your gym on ${DateFormat.MMMd().format(inIndia(claimedAt))}'
                        : 'Claim sent to your gym'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: claim == 'fulfilled'
                    ? AppColors.success
                    : AppColors.warning,
                fontWeight: FontWeight.w700,
              ),
            ),
          ] else if (canClaim && id != null) ...[
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: _claiming.contains(id) ? null : () => _claimPerk(perk),
              child: Text(_claiming.contains(id) ? 'Claiming…' : 'Claim perk'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _invite(Map<String, dynamic> referral) {
    final code = referral['code']?.toString() ?? '';
    final invitedCount = (referral['invited_count'] as num?)?.toInt();
    final convertedCount = (referral['converted_count'] as num?)?.toInt();
    final applied = referral['applied'] == true;
    final canApply = referral['can_apply'] == true;
    final emailUnverified =
        !canApply && !applied && referral['email_verified'] == false;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Earn 20 global points after a new member uses your code before their first workout or visit. Their first visit with a new gym membership can add 50 global and 50 gym points.',
          ),
          if (invitedCount != null || convertedCount != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (invitedCount != null)
                  _RewardPill(
                    label: '${_count(invitedCount)} invited',
                    color: AppColors.primary,
                  ),
                if (convertedCount != null)
                  _RewardPill(
                    label: '${_count(convertedCount)} gym joins',
                    color: AppColors.success,
                  ),
              ],
            ),
          ],
          if (code.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surfaceSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.stroke),
              ),
              child: SelectableText(
                code,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Code copied')),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy code'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _shareReferralCode(code),
                  icon: const Icon(Icons.share_rounded, size: 18),
                  label: const Text('Share code'),
                ),
              ],
            ),
          ],
          if (canApply) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _applyReferral,
              icon: const Icon(Icons.redeem_rounded, size: 18),
              label: const Text('Have a friend’s code?'),
            ),
          ] else if (applied) ...[
            const SizedBox(height: 8),
            _RewardPill(
              label: referral['applied_app_eligible'] == false
                  ? 'Friend’s code applied (gym referral active)'
                  : 'Friend’s code applied',
              color: AppColors.success,
            ),
          ] else if (emailUnverified) ...[
            const SizedBox(height: 8),
            Text(
              'Verify your email address to apply a friend’s referral code.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _rankings(
    Map<String, dynamic> global,
    Map<String, dynamic> gym,
  ) {
    final visible = _data['leaderboard_visible'] == true;
    return [
      _RewardSurface(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _RewardPill(
                      label: 'Global: ${_rankWithCount(global)}',
                      color: AppColors.primary,
                    ),
                    if (gym.isNotEmpty)
                      _RewardPill(
                        label: 'Gym: ${_rankWithCount(gym)}',
                        color: AppColors.success,
                      ),
                  ],
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: _saving
                      ? null
                      : () => _saveProfile(
                          !visible,
                          _data['display_name']?.toString(),
                        ),
                  child: Text(visible ? 'Listed publicly' : 'Join board'),
                ),
              ],
            ),
          ),
        ],
      ),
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
            value: visible,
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
  }

  List<Widget> _activity() {
    return [
      _RewardSection(
        title: 'Recent points',
        children: _events.isEmpty
            ? [
                const _RewardNote(
                  'Your points will appear here after eligible activity.',
                ),
              ]
            : [for (final event in _events) _PointEvent(event: event)],
      ),
      if (_eventsHasMore)
        Center(
          child: OutlinedButton.icon(
            onPressed: _loadingMoreEvents ? null : _loadMoreEvents,
            icon: _loadingMoreEvents
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.expand_more_rounded),
            label: Text(_loadingMoreEvents ? 'Loading…' : 'Load more activity'),
          ),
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
    final points = _rewardMap(rewards['global'])['points'];
    final gym = _rewardMap(rewards['gym']);
    final gymPoints = gym['points'];
    final steps = _rewardMap(rewards['today_steps']);
    final stepCount = steps['steps'] as num?;
    final stepTarget = steps['next_target'] as num?;
    final stepPoints = steps['points'] as num?;
    final nextStepPoints = steps['next_target_points'] as num?;
    final quest = _rewardMap(rewards['weekly_quest']);
    final visits = quest['visits'] as num?;
    final visitTarget = quest['target'] as num?;
    final goals = _rewardRows(rewards['goals']);
    final claimablePerks = _rewardRows(rewards['perks'])
        .where(
          (perk) =>
              perk['can_claim'] == true ||
              (perk['claim_status'] == null &&
                  perk['unlocked'] == true &&
                  perk['is_exhausted'] != true),
        )
        .length;
    final theme = Theme.of(context).textTheme;

    final balances = [
      if (points is num)
        _HomeRewardBalance(value: _count(points), label: 'Lifetime points'),
      if (gymPoints is num)
        _HomeRewardBalance(
          value: _count(gymPoints),
          label: 'Gym points · 30 days',
        ),
    ];

    final goalRows = [
      if (stepCount != null && stepTarget != null && stepTarget > 0)
        _HomeRewardGoal(
          title: 'Today’s steps',
          detail:
              '${_count(stepCount)} / ${_count(stepTarget)} steps'
              '${nextStepPoints == null ? '' : ' · ${_count(nextStepPoints)} pts at target'}',
          progress: _progress(stepCount, stepTarget),
        )
      else if (stepCount != null && stepPoints != null && stepPoints >= 20)
        _HomeRewardGoal(
          title: 'Today’s steps',
          detail:
              '${_count(stepCount)} steps · ${_count(stepPoints)} pts earned',
          progress: 1,
        ),
      if (visits != null && visitTarget != null && visitTarget > 0)
        _HomeRewardGoal(
          title: 'Weekly gym goal',
          detail: '${_count(visits)} / ${_count(visitTarget)} visits',
          progress: _progress(visits, visitTarget),
        ),
      for (final goal in goals)
        if (goal['title'] case final String title when title.trim().isNotEmpty)
          if ((goal['current_value'], goal['target_value']) case (
            final num current,
            final num target,
          ) when target > 0)
            _HomeRewardGoal(
              title: title,
              detail: '${_count(current)} / ${_count(target)}',
              progress: _progress(current, target),
            ),
    ];

    return PremiumCard(
      onTap: onTap,
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              const Icon(
                Icons.emoji_events_outlined,
                size: 19,
                color: AppColors.primaryBright,
              ),
              Expanded(child: Text('Rewards', style: theme.titleMedium)),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
          if (balances.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.045),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  for (final balance in balances) Expanded(child: balance),
                ],
              ),
            ),
          ],
          if (claimablePerks > 0) ...[
            const SizedBox(height: 10),
            Text(
              '$claimablePerks gym ${claimablePerks == 1 ? 'perk' : 'perks'} ready to claim',
              style: theme.bodySmall?.copyWith(
                color: AppColors.success,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (goalRows.isNotEmpty) ...[
            const Divider(height: 25, color: AppColors.stroke),
            Text('Your goals', style: theme.titleSmall),
            const SizedBox(height: 10),
            Column(spacing: 12, children: goalRows),
          ],
        ],
      ),
    );
  }
}

class _HomeRewardBalance extends StatelessWidget {
  const _HomeRewardBalance({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          value,
          style: theme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(label, style: theme.bodySmall),
      ],
    );
  }
}

class _HomeRewardGoal extends StatelessWidget {
  const _HomeRewardGoal({
    required this.title,
    required this.detail,
    required this.progress,
  });

  final String title;
  final String detail;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final color = progress >= 1 ? AppColors.success : AppColors.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        Text(title, style: theme.labelLarge),
        Text(detail, style: theme.bodySmall),
        LinearProgressIndicator(
          value: progress,
          minHeight: 4,
          borderRadius: BorderRadius.circular(4),
          backgroundColor: AppColors.stroke,
          color: color,
          semanticsLabel: title,
        ),
      ],
    );
  }
}

class _RewardBalance extends StatelessWidget {
  const _RewardBalance({required this.global, required this.gym});

  final Map<String, dynamic> global;
  final Map<String, dynamic> gym;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    const muted = Color(0xFFCDD5E4);
    return Material(
      color: AppColors.textPrimary,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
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
                    'Points balance',
                    style: typography.titleMedium?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                ),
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
                  _rankWithCount(global),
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
                    style: typography.titleSmall?.copyWith(color: Colors.white),
                  ),
                  Text(
                    '${_count(gym['points'])} pts · ${_rankWithCount(gym)}',
                    style: typography.labelLarge?.copyWith(color: Colors.white),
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
    );
  }
}

class _GymStatusInfoCard extends StatelessWidget {
  const _GymStatusInfoCard({required this.notice});

  final ({String title, String message}) notice;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.30)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  notice.title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                Text(
                  notice.message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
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

class _StepGoal extends StatelessWidget {
  const _StepGoal({required this.steps});

  final Map<String, dynamic> steps;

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
      completed: next == null && points >= 20,
    );
  }
}

class _CustomRewardGoal extends StatelessWidget {
  const _CustomRewardGoal({required this.goal});

  final Map<String, dynamic> goal;

  @override
  Widget build(BuildContext context) {
    final metric = goal['metric_type']?.toString() ?? 'gym_visits';
    final isGlobal = goal['scope']?.toString() == 'global';
    final current = (goal['current_value'] as num?)?.toInt() ?? 0;
    final target = (goal['target_value'] as num?)?.toInt() ?? 1;
    final completed = goal['completed'] == true || current >= target;
    final points =
        (isGlobal ? goal['global_points'] : goal['gym_points']) as num? ?? 0;
    final periodLabel = goal['period_label']?.toString().trim() ?? 'Active';
    final description = goal['description']?.toString().trim() ?? '';

    final (icon, unit) = switch (metric) {
      'gym_visits' => (
        Icons.how_to_reg_rounded,
        target == 1 ? 'visit' : 'visits',
      ),
      'in_gym_workouts' => (
        Icons.fitness_center_rounded,
        target == 1 ? 'workout' : 'workouts',
      ),
      'daily_steps' ||
      'total_steps' => (Icons.directions_walk_rounded, 'steps'),
      _ => (Icons.flag_rounded, 'done'),
    };

    final scopeColor = isGlobal ? AppColors.primary : AppColors.success;
    final scopeLabel = isGlobal ? 'Global' : 'Gym';
    final rewardSuffix =
        '$periodLabel · +${_count(points)} ${isGlobal ? 'global' : 'gym'} pts';
    final detail = description.isNotEmpty
        ? '$description · $rewardSuffix'
        : rewardSuffix;

    return _Goal(
      icon: icon,
      title: goal['title']?.toString() ?? 'Goal',
      value: '${_count(current)} of ${_count(target)} $unit',
      detail: detail,
      progress: _progress(current, target),
      completed: completed,
      leadingBadge: _RewardPill(label: scopeLabel, color: scopeColor),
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
    this.completed = false,
    this.leadingBadge,
  });

  final IconData icon;
  final String title;
  final String value;
  final String detail;
  final double progress;
  final bool completed;
  final Widget? leadingBadge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = completed ? AppColors.success : AppColors.primary;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
              if (leadingBadge != null) ...[
                leadingBadge!,
                if (completed) const SizedBox(width: 6),
              ],
              if (completed)
                const _RewardPill(label: 'Done', color: AppColors.success),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            color: accent,
            backgroundColor: accent.withValues(alpha: .14),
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
    leading: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(
        Icons.local_fire_department_outlined,
        color: AppColors.primary,
      ),
    ),
    title: Text(label),
    subtitle: Text('Best: ${_count(streak['best_days'])} days'),
    trailing: Text(
      '${_count(streak['current_days'])} days',
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );
}

class _BadgeTile extends StatelessWidget {
  const _BadgeTile({required this.badge});

  final Map<String, dynamic> badge;

  @override
  Widget build(BuildContext context) {
    final earned = badge['earned'] != false;
    final title = badge['title']?.toString().trim().isNotEmpty == true
        ? badge['title'].toString().trim()
        : _humanize(badge['slug']);
    final description = badge['description']?.toString().trim();

    return Tooltip(
      message: description ?? title,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: earned
              ? AppColors.accentAmber.withValues(alpha: 0.14)
              : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: earned
                ? AppColors.accentAmber.withValues(alpha: 0.45)
                : AppColors.stroke,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              earned
                  ? Icons.workspace_premium_rounded
                  : Icons.lock_outline_rounded,
              size: 16,
              color: earned ? AppColors.warning : AppColors.textMuted,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: earned
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RewardPill extends StatelessWidget {
  const _RewardPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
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
    final type = event['type']?.toString().toLowerCase() ?? '';
    final isReversal = type.contains('reversal') || global < 0 || gym < 0;
    final visual = _eventVisual(type, isReversal);
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stackDeltas = largeText || constraints.maxWidth < 270;
          final deltas = [
            if (global != 0) _delta(global, 'global'),
            if (gym != 0) _delta(gym, 'gym'),
          ];
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: visual.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(visual.icon, size: 18, color: visual.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      event['description']?.toString() ?? 'Reward',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (earnedAt != null)
                      Text(
                        DateFormat.MMMd().add_jm().format(inIndia(earnedAt)),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    if (stackDeltas && deltas.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Wrap(spacing: 10, runSpacing: 4, children: deltas),
                    ],
                  ],
                ),
              ),
              if (!stackDeltas && deltas.isNotEmpty) ...[
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: deltas,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  ({IconData icon, Color color}) _eventVisual(String type, bool isReversal) {
    if (isReversal) {
      return (icon: Icons.undo_rounded, color: AppColors.error);
    }
    if (type.contains('attendance')) {
      return (icon: Icons.how_to_reg_rounded, color: AppColors.primary);
    }
    if (type.contains('step')) {
      return (icon: Icons.directions_walk_rounded, color: AppColors.success);
    }
    if (type.contains('workout')) {
      return (icon: Icons.fitness_center_rounded, color: AppColors.primary);
    }
    if (type.contains('referral')) {
      return (icon: Icons.group_add_rounded, color: AppColors.accentPurple);
    }
    if (type.contains('badge')) {
      return (
        icon: Icons.workspace_premium_rounded,
        color: AppColors.accentAmber,
      );
    }
    return (icon: Icons.stars_rounded, color: AppColors.primary);
  }

  Widget _delta(int value, String scope) => Text(
    '${value > 0 ? '+' : ''}${_count(value)} $scope',
    style: TextStyle(
      color: value < 0 ? AppColors.error : AppColors.success,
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
  return [for (final row in rows) _BoardRow(row: row)];
}

class _BoardRow extends StatelessWidget {
  const _BoardRow({required this.row});

  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final rank = (row['rank'] as num?)?.toInt() ?? 0;
    final isSelf = row['is_current_user'] == true;
    final rankColor = switch (rank) {
      1 => AppColors.warning,
      2 => AppColors.textSecondary,
      3 => const Color(0xFFB45309),
      _ => AppColors.primary,
    };

    return Container(
      color: isSelf ? AppColors.primary.withValues(alpha: 0.06) : null,
      child: ListTile(
        leading: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: rank <= 3
                ? rankColor.withValues(alpha: 0.14)
                : AppColors.surfaceSoft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '#$rank',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: rankColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        title: Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              row['display_name']?.toString() ?? 'Member',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (isSelf)
              const _RewardPill(label: 'You', color: AppColors.primary),
          ],
        ),
        trailing: Text(
          '${_count(row['points'])} pts',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

List<Map<String, dynamic>> _rewardRows(Object? value) =>
    (value as List? ?? const []).whereType<Map>().map(_rewardMap).toList();

final _rewardNumber = NumberFormat.decimalPattern();

String _count(Object? value) => _rewardNumber.format(value as num? ?? 0);

String _rankWithCount(Map<String, dynamic> score) {
  final privateRank = score['private_rank'];
  if (privateRank == null) return 'Unranked';
  final total = score['participant_count'];
  if (total is num && total > 0) {
    return 'Rank #${_count(privateRank)} of ${_count(total)}';
  }
  return 'Rank #${_count(privateRank)}';
}

double _progress(Object? value, Object? goal) {
  final target = goal as num? ?? 0;
  return target > 0
      ? ((value as num? ?? 0) / target).clamp(0, 1).toDouble()
      : 0;
}

class _LeaderboardNameDialog extends StatefulWidget {
  const _LeaderboardNameDialog({required this.initialName});

  final String initialName;

  @override
  State<_LeaderboardNameDialog> createState() => _LeaderboardNameDialogState();
}

class _LeaderboardNameDialogState extends State<_LeaderboardNameDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Leaderboard name'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          maxLength: 50,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Public display name',
            helperText: 'Leave blank to use your account name (2–50 chars)',
          ),
          validator: (value) {
            final trimmed = value?.trim() ?? '';
            if (trimmed.isNotEmpty && trimmed.length < 2) {
              return 'Use at least 2 characters';
            }
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(context, _controller.text);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ReferralCodeDialog extends StatefulWidget {
  const _ReferralCodeDialog();

  @override
  State<_ReferralCodeDialog> createState() => _ReferralCodeDialogState();
}

class _ReferralCodeDialogState extends State<_ReferralCodeDialog> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a friend’s code'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _controller,
              maxLength: 8,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')),
              ],
              decoration: const InputDecoration(
                labelText: '8-character referral code',
                hintText: 'e.g. AB12CD34',
              ),
              validator: (value) {
                final cleaned = value?.trim() ?? '';
                if (cleaned.length != 8) {
                  return 'Enter an 8-character referral code';
                }
                return null;
              },
            ),
            const SizedBox(height: 8),
            Text(
              'App bonus applies only before your first workout or gym check-in. Gym bonus still applies when you join their gym.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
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
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(context, _controller.text.trim().toUpperCase());
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

String _humanize(Object? value) => (value?.toString() ?? 'Badge')
    .split('_')
    .where((word) => word.isNotEmpty)
    .map((word) => word[0].toUpperCase() + word.substring(1))
    .join(' ');
