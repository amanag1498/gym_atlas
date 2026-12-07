import 'package:gym_flutter_core/india_time.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:gym_flutter_core/gym_flutter_core.dart' show AtlasBrandMark;
import 'package:provider/provider.dart';

import '../../core/user_facing_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../core/widgets/premium_card.dart';
import '../auth/session_controller.dart';
import 'member_repository.dart';

class GymSelfEnrollmentScreen extends StatefulWidget {
  const GymSelfEnrollmentScreen({
    super.key,
    required this.token,
    required this.repository,
  });

  final String token;
  final MemberRepository repository;

  @override
  State<GymSelfEnrollmentScreen> createState() =>
      _GymSelfEnrollmentScreenState();
}

class _GymSelfEnrollmentScreenState extends State<GymSelfEnrollmentScreen> {
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _dateOfBirthController = TextEditingController();
  Map<String, dynamic>? _preview;
  bool _loading = true;
  bool _joining = false;
  bool _reuseProfile = true;
  int? _branchId;
  String? _error;
  String? _gender;

  @override
  void dispose() {
    _phoneController.dispose();
    _dateOfBirthController.dispose();
    super.dispose();
  }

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
      final response = await widget.repository.fetchSelfEnrollmentPreview(
        widget.token,
      );
      final data = Map<String, dynamic>.from(response['data'] as Map);
      final gym = Map<String, dynamic>.from(data['gym'] as Map);
      final profile = Map<String, dynamic>.from(data['profile'] as Map);
      _phoneController.text = profile['phone']?.toString() ?? '';
      _dateOfBirthController.text = profile['date_of_birth']?.toString() ?? '';
      _gender = profile['gender']?.toString();
      final branch = gym['branch'] as Map?;
      if (branch != null) {
        _branchId = (branch['id'] as num?)?.toInt();
      }
      if (mounted) setState(() => _preview = data);
    } catch (exception) {
      if (mounted) {
        setState(
          () => _error = userFacingError(
            exception,
          ).replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _join() async {
    final preview = _preview;
    if (preview == null) return;
    final gym = Map<String, dynamic>.from(preview['gym'] as Map);
    final branches = (gym['branches'] as List<dynamic>? ?? const []);
    if (gym['branch'] == null && branches.isNotEmpty && _branchId == null) {
      setState(() => _error = 'Choose the gym branch you are joining.');
      return;
    }
    final phone = _phoneController.text.trim();
    final phoneDigitCount = phone.codeUnits
        .where((unit) => unit >= 48 && unit <= 57)
        .length;
    if (phoneDigitCount < 7 || phoneDigitCount > 15) {
      setState(() => _error = 'Enter a valid phone number before joining.');
      return;
    }

    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final response = await widget.repository.joinGymFromSelfEnrollment(
        widget.token,
        branchId: _branchId,
        reuseProfile: _reuseProfile,
        phone: phone,
        gender: _gender,
        dateOfBirth: _dateOfBirthController.text.trim().isEmpty
            ? null
            : _dateOfBirthController.text.trim(),
      );
      final data = Map<String, dynamic>.from(response['data'] as Map);
      final gymId = (data['gym_id'] as num?)?.toInt();
      if (data['outcome'] == 'inactive_member') {
        throw Exception(response['message']?.toString());
      }
      if (!mounted) return;
      await context.read<MemberSessionController>().selectGymContext(gymId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            response['message']?.toString() ?? 'Gym joined successfully.',
          ),
        ),
      );
      context.go('/home');
    } catch (exception) {
      if (mounted) {
        setState(
          () => _error = userFacingError(
            exception,
          ).replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppGradientScaffold(
      title: 'Join gym',
      subtitle: 'Atlas self-enrollment',
      body: SafeArea(
        child: _loading
            ? const LoadingStateView(label: 'Checking your gym invitation...')
            : _error != null && _preview == null
            ? ErrorStateView(message: _error!, onRetry: _load)
            : _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    final data = _preview!;
    final gym = Map<String, dynamic>.from(data['gym'] as Map);
    final profile = Map<String, dynamic>.from(data['profile'] as Map);
    final fixedBranch = gym['branch'] == null
        ? null
        : Map<String, dynamic>.from(gym['branch'] as Map);
    final branches = (gym['branches'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final goals = (profile['fitness_goals'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => item['name']?.toString())
        .whereType<String>()
        .toList();
    final blocked = data['requires_gym_assistance'] == true;
    final already = data['already_enrolled'] == true;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF07152F), Color(0xFF173B73)],
                    ),
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF07152F).withValues(alpha: 0.22),
                        blurRadius: 30,
                        offset: const Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      _GymEnrollmentLogo(imageUrl: gym['logo_url']?.toString()),
                      const SizedBox(height: AppSpacing.md),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: const Text(
                          'VERIFIED ENROLLMENT LINK',
                          style: TextStyle(
                            color: Color(0xFFA7F3D0),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        gym['name']?.toString() ?? 'Gym',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        fixedBranch?['name']?.toString() ??
                            'Choose the branch you are joining',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: const Color(0xFFCBD5E1),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (blocked || already) ...[
                  PremiumCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          blocked
                              ? Icons.support_agent_rounded
                              : Icons.check_circle_rounded,
                          color: blocked
                              ? AppColors.warning
                              : AppColors.success,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                blocked
                                    ? 'Previous membership found'
                                    : 'You already belong to this gym',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                blocked
                                    ? 'Your old record is protected. Ask the gym desk to start a new membership cycle.'
                                    : 'Continue to switch the app to this gym.',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                PremiumCard(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  borderRadius: 28,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Confirm your details',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        profile['name']?.toString() ?? '',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        profile['email']?.toString() ?? '',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        autofillHints: const [AutofillHints.telephoneNumber],
                        decoration: const InputDecoration(
                          labelText: 'Phone number',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      DropdownButtonFormField<String>(
                        initialValue:
                            const [
                              'female',
                              'male',
                              'non_binary',
                              'prefer_not_to_say',
                            ].contains(_gender)
                            ? _gender
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Gender (optional)',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                        items:
                            const {
                                  'female': 'Female',
                                  'male': 'Male',
                                  'non_binary': 'Non-binary',
                                  'prefer_not_to_say': 'Prefer not to say',
                                }.entries
                                .map(
                                  (entry) => DropdownMenuItem<String>(
                                    value: entry.key,
                                    child: Text(entry.value),
                                  ),
                                )
                                .toList(),
                        onChanged: (value) => setState(() => _gender = value),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _dateOfBirthController,
                        readOnly: true,
                        onTap: _pickDateOfBirth,
                        decoration: const InputDecoration(
                          labelText: 'Date of birth (optional)',
                          prefixIcon: Icon(Icons.cake_outlined),
                          suffixIcon: Icon(Icons.calendar_month_outlined),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'These account details are shared only with gyms you join.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (goals.isNotEmpty) _ProfileChip(goals.join(', ')),
                          if (profile['experience_level'] != null)
                            _ProfileChip(
                              profile['experience_level'].toString(),
                            ),
                          if (profile['height_cm'] != null)
                            _ProfileChip('${profile['height_cm']} cm'),
                          if (profile['weight_kg'] != null)
                            _ProfileChip('${profile['weight_kg']} kg'),
                          if (profile['has_health_notes'] == true)
                            const _ProfileChip('Health context saved'),
                        ],
                      ),
                      if (branches.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        DropdownButtonFormField<int>(
                          initialValue: _branchId,
                          decoration: const InputDecoration(
                            labelText: 'Branch',
                            prefixIcon: Icon(Icons.location_on_outlined),
                          ),
                          items: branches
                              .map(
                                (branch) => DropdownMenuItem<int>(
                                  value: (branch['id'] as num).toInt(),
                                  child: Text(
                                    branch['name']?.toString() ?? 'Branch',
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) =>
                              setState(() => _branchId = value),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: _reuseProfile,
                        onChanged: blocked || already
                            ? null
                            : (value) => setState(() => _reuseProfile = value),
                        title: const Text('Use my current Atlas profile'),
                        subtitle: const Text(
                          'Copy your goals, baseline, and health context to this gym profile.',
                        ),
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  PremiumCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                GradientButton(
                  label: blocked
                      ? 'Ask the gym desk for help'
                      : already
                      ? 'Open this gym'
                      : 'Join ${gym['name']}',
                  icon: blocked
                      ? Icons.support_agent_rounded
                      : Icons.check_circle_outline_rounded,
                  loading: _joining,
                  onPressed: blocked ? null : _join,
                  expanded: true,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  blocked
                      ? 'Only this gym can reactivate an old membership record.'
                      : 'Your existing Gym Atlas account stays the same.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pickDateOfBirth() async {
    final now = indiaNow();
    final current = tryParseIndiaDate(_dateOfBirthController.text);
    final selected = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: current ?? DateTime(now.year - 18, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (selected != null && mounted) {
      setState(() {
        _dateOfBirthController.text =
            '${selected.year.toString().padLeft(4, '0')}-${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')}';
      });
    }
  }
}

class _GymEnrollmentLogo extends StatelessWidget {
  const _GymEnrollmentLogo({this.imageUrl});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final resolved = imageUrl?.trim();
    if (resolved == null || resolved.isEmpty) {
      return const AtlasBrandMark(size: 76);
    }

    return Container(
      width: 76,
      height: 76,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.network(
        resolved,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const AtlasBrandMark(size: 68),
      ),
    );
  }
}

class _ProfileChip extends StatelessWidget {
  const _ProfileChip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.14)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: AppColors.primary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
