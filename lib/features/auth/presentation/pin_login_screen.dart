import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';

const int _kMinPinLength = 4;
const int _kMaxPinLength = 6;

/// Arabic-first Material Design 3 offline PIN login, fast cashier switching,
/// and first-run manager onboarding screen (`TAS2-6` / Step 03).
///
/// Tuned for the SUNMI V3 (`360×780 dp`, Arabic RTL, one-handed 48–64 dp
/// targets, Western digits `0-9`).
class PinLoginScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.isSwitching = false,
    this.onAuthenticated,
    this.initialPin = '',
  });

  /// When `true`, renders the fast user-switch header ("تبديل المستخدم").
  final bool isSwitching;

  /// Invoked after a member authenticates or completes first-run setup.
  /// When `null` and the route can pop, pops with the authenticated [Member].
  final ValueChanged<Member>? onAuthenticated;

  /// Optional pre-filled PIN buffer (used by golden scenarios).
  final String initialPin;

  @override
  ConsumerState<PinLoginScreen> createState() => _PinLoginScreenState();
}

class _PinLoginScreenState extends ConsumerState<PinLoginScreen> {
  late String _pin = widget.initialPin;

  // First-run manager setup form controllers.
  final _nameController = TextEditingController();
  final _setupPinController = TextEditingController();
  final _confirmPinController = TextEditingController();
  String? _setupValidationError;

  @override
  void initState() {
    super.initState();
    unawaited(
      Future<void>.microtask(
        () => ref.read(memberSessionProvider.notifier).loadMembers(),
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _setupPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  void _onDigitPressed(String digit) {
    final session = ref.read(memberSessionProvider);
    if (session.isSubmitting || session.isSelectedMemberLocked) return;
    if (_pin.length >= _kMaxPinLength) return;

    ref.read(memberSessionProvider.notifier).clearError();
    setState(() {
      _pin += digit;
    });
  }

  void _onBackspacePressed() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
    });
  }

  void _onClearPressed() {
    if (_pin.isEmpty) return;
    ref.read(memberSessionProvider.notifier).clearError();
    setState(() {
      _pin = '';
    });
  }

  void _onMemberSelected(String memberId) {
    unawaited(ref.read(memberSessionProvider.notifier).selectMember(memberId));
    setState(() {
      _pin = '';
    });
  }

  Future<void> _submitPin() async {
    if (_pin.length < _kMinPinLength || _pin.length > _kMaxPinLength) return;
    final notifier = ref.read(memberSessionProvider.notifier);
    final result = await notifier.submitPin(_pin);
    if (!mounted) return;

    if (result.isSuccess && result.member != null) {
      setState(() => _pin = '');
      _completeAuth(result.member!);
    } else {
      setState(() => _pin = '');
    }
  }

  Future<void> _submitFirstRunSetup() async {
    final name = _nameController.text.trim();
    final pin = _setupPinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();

    if (name.isEmpty) {
      setState(() => _setupValidationError = 'يرجى إدخال اسم المدير.');
      return;
    }
    if (!isValidPin(pin)) {
      setState(
        () => _setupValidationError = 'رمز PIN يجب أن يكون من 4 إلى 6 أرقام.',
      );
      return;
    }
    if (pin != confirmPin) {
      setState(() => _setupValidationError = 'رمزا PIN غير متطابقين.');
      return;
    }

    setState(() => _setupValidationError = null);

    final ok = await ref
        .read(memberSessionProvider.notifier)
        .setupInitialManager(displayName: name, pin: pin);
    if (!mounted) return;

    if (ok) {
      final created = ref.read(memberSessionProvider).activeMember;
      if (created != null) {
        _completeAuth(created);
      }
    }
  }

  void _completeAuth(Member member) {
    if (widget.onAuthenticated != null) {
      widget.onAuthenticated!(member);
      return;
    }
    showTashilSnackBar(context, 'أهلاً ${member.displayName}');
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(member);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(memberSessionProvider);
    final title = state.needsFirstRunSetup
        ? 'إعداد حساب المدير الأول'
        : (widget.isSwitching ? 'تبديل المستخدم' : 'تسجيل الدخول بالـ PIN');

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: TashilSizes.compactMax),
            child: state.isLoading
                ? const Center(child: DelayedLoadingIndicator())
                : state.needsFirstRunSetup
                ? _buildFirstRunSetup(context, state)
                : state.awaitingMemberSync
                ? _buildAwaitingSync(context)
                : _buildPinLoginBody(context, state),
          ),
        ),
      ),
    );
  }

  Widget _buildAwaitingSync(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(TashilSpacing.page),
      child: Center(
        child: Card(
          key: const Key('awaiting_member_sync_card'),
          color: scheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.sync_problem_outlined,
                  size: 40,
                  color: scheme.primary,
                ),
                const SizedBox(height: TashilSpacing.md),
                Text(
                  'لم يتم مزامنة الموظفين بعد',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: TashilSpacing.sm),
                Text(
                  'هذا الجهاز مفعّل ومرتبط بالشركة. قم بالمزامنة مع السحابة '
                  'أو تواصل مع المدير لإضافة حسابات الكاشيرات.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: TashilSpacing.lg),
                SizedBox(
                  height: TashilSizes.minTouch,
                  child: FilledButton.tonalIcon(
                    onPressed: () =>
                        ref.read(memberSessionProvider.notifier).loadMembers(),
                    icon: const Icon(Icons.refresh_outlined),
                    label: const Text('إعادة المحاولة'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPinLoginBody(BuildContext context, MemberSessionState state) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locked = state.isSelectedMemberLocked;
    final canSubmit =
        _pin.length >= _kMinPinLength &&
        _pin.length <= _kMaxPinLength &&
        !locked &&
        !state.isSubmitting &&
        state.selectedMemberId != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(TashilSpacing.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.activeMember != null && widget.isSwitching) ...[
            _ActiveMemberBanner(member: state.activeMember!),
            const SizedBox(height: TashilSpacing.md),
          ],
          Text('اختر المستخدم', style: theme.textTheme.titleSmall),
          const SizedBox(height: TashilSpacing.sm),
          _MemberSelectorList(
            members: state.members,
            selectedMemberId: state.selectedMemberId,
            isLocked: state.isMemberLocked,
            onSelected: _onMemberSelected,
          ),
          const SizedBox(height: TashilSpacing.lg),
          _PinDotsCard(
            pinLength: _pin.length,
            isLocked: locked,
            selectedMember: state.selectedMember,
          ),
          if (state.errorMessage != null) ...[
            const SizedBox(height: TashilSpacing.md),
            _StatusBanner(
              key: Key(locked ? 'pin_lockout_banner' : 'pin_error_banner'),
              icon: locked ? Icons.lock_clock_outlined : Icons.error_outline,
              message: state.errorMessage!,
              backgroundColor: scheme.errorContainer,
              foregroundColor: scheme.onErrorContainer,
            ),
          ],
          const SizedBox(height: TashilSpacing.lg),
          _PinKeypad(
            enabled: !locked && !state.isSubmitting,
            hasDigits: _pin.isNotEmpty,
            onDigit: _onDigitPressed,
            onBackspace: _onBackspacePressed,
            onClear: _onClearPressed,
          ),
          const SizedBox(height: TashilSpacing.md),
          SizedBox(
            height: TashilSizes.posButtonHeight,
            child: FilledButton.icon(
              key: const Key('pin_submit_button'),
              onPressed: canSubmit ? _submitPin : null,
              icon: const Icon(Icons.login_outlined),
              label: Text(
                state.isSubmitting
                    ? 'جارٍ التحقق…'
                    : (widget.isSwitching ? 'تبديل والدخول' : 'دخول'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFirstRunSetup(BuildContext context, MemberSessionState state) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = _setupValidationError ?? state.errorMessage;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(TashilSpacing.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: scheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.lg),
              child: Row(
                children: [
                  Icon(
                    Icons.admin_panel_settings_outlined,
                    size: 32,
                    color: scheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: TashilSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'مرحباً بك في تسهيل',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        Text(
                          'أول تشغيل على الجهاز — أنشئ حساب المدير '
                          'للعمل أوفلاين.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: TashilSpacing.lg),
          TextField(
            key: const Key('setup_name_field'),
            controller: _nameController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'اسم المدير',
              hintText: 'مثال: أحمد محمد',
              prefixIcon: Icon(Icons.person_outline),
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          TextField(
            key: const Key('setup_pin_field'),
            controller: _setupPinController,
            obscureText: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            maxLength: _kMaxPinLength,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'رمز PIN (4 إلى 6 أرقام)',
              prefixIcon: Icon(Icons.pin_outlined),
              counterText: '',
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          TextField(
            key: const Key('setup_confirm_pin_field'),
            controller: _confirmPinController,
            obscureText: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            maxLength: _kMaxPinLength,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => _submitFirstRunSetup(),
            decoration: const InputDecoration(
              labelText: 'تأكيد رمز PIN',
              prefixIcon: Icon(Icons.lock_outline),
              counterText: '',
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: TashilSpacing.md),
            _StatusBanner(
              key: const Key('setup_error_banner'),
              icon: Icons.error_outline,
              message: error,
              backgroundColor: scheme.errorContainer,
              foregroundColor: scheme.onErrorContainer,
            ),
          ],
          const SizedBox(height: TashilSpacing.lg),
          SizedBox(
            height: TashilSizes.posButtonHeight,
            child: FilledButton.icon(
              key: const Key('setup_submit_button'),
              onPressed: state.isSubmitting ? null : _submitFirstRunSetup,
              icon: const Icon(Icons.check_circle_outline),
              label: Text(
                state.isSubmitting
                    ? 'جارٍ الحفظ…'
                    : 'إنشاء حساب المدير والدخول',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveMemberBanner extends StatelessWidget {
  const new({required this.member});

  final Member member;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TashilSpacing.md,
          vertical: TashilSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(Icons.person_outline, color: scheme.primary),
            const SizedBox(width: TashilSpacing.sm),
            Expanded(
              child: Text(
                'المستخدم الحالي: ${member.displayName} '
                '(${member.roleLabelAr})',
                style: theme.textTheme.bodyMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberSelectorList extends StatelessWidget {
  const new({
    required this.members,
    required this.selectedMemberId,
    required this.isLocked,
    required this.onSelected,
  });

  final List<Member> members;
  final String? selectedMemberId;
  final bool Function(String memberId) isLocked;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Wrap(
      spacing: TashilSpacing.sm,
      runSpacing: TashilSpacing.sm,
      children: [
        for (final member in members)
          _MemberChip(
            member: member,
            selected: member.id == selectedMemberId,
            locked: isLocked(member.id),
            theme: theme,
            scheme: scheme,
            onTap: () => onSelected(member.id),
          ),
      ],
    );
  }
}

class _MemberChip extends StatelessWidget {
  const new({
    required this.member,
    required this.selected,
    required this.locked,
    required this.theme,
    required this.scheme,
    required this.onTap,
  });

  final Member member;
  final bool selected;
  final bool locked;
  final ThemeData theme;
  final ColorScheme scheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bgColor = selected
        ? scheme.primaryContainer
        : scheme.surfaceContainerLow;
    final fgColor = selected ? scheme.onPrimaryContainer : scheme.onSurface;
    final borderColor = selected ? scheme.primary : scheme.outlineVariant;

    return Material(
      color: bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TashilRadius.medium),
        side: BorderSide(color: borderColor, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        key: Key('member_tile_${member.id}'),
        borderRadius: BorderRadius.circular(TashilRadius.medium),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TashilSizes.minTouch),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TashilSpacing.md,
              vertical: TashilSpacing.sm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: selected
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  foregroundColor: selected
                      ? scheme.onPrimary
                      : scheme.onSurfaceVariant,
                  child: locked
                      ? const Icon(Icons.lock_outline, size: 16)
                      : Text(
                          member.initials,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: selected
                                ? scheme.onPrimary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                ),
                const SizedBox(width: TashilSpacing.sm),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.displayName,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: fgColor,
                      ),
                    ),
                    Text(
                      member.roleLabelAr,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: selected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PinDotsCard extends StatelessWidget {
  const new({
    required this.pinLength,
    required this.isLocked,
    required this.selectedMember,
  });

  final int pinLength;
  final bool isLocked;
  final Member? selectedMember;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      color: scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TashilRadius.large),
        side: BorderSide(
          color: isLocked ? scheme.error : scheme.outlineVariant,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TashilSpacing.lg,
          vertical: TashilSpacing.md,
        ),
        child: Column(
          children: [
            Text(
              selectedMember != null
                  ? 'أدخل رمز PIN لـ ${selectedMember!.displayName}'
                  : 'أدخل رمز PIN',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: TashilSpacing.md),
            Semantics(
              label: 'عدد أرقام رمز PIN المدخلة: $pinLength',
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _kMaxPinLength; i++) ...[
                      if (i > 0) const SizedBox(width: TashilSpacing.sm),
                      _PinDot(
                        filled: i < pinLength,
                        requiredSlot: i < _kMinPinLength,
                        isLocked: isLocked,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.xs),
            Text(
              '4 إلى 6 أرقام (يعمل أوفلاين)',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinDot extends StatelessWidget {
  const new({
    required this.filled,
    required this.requiredSlot,
    required this.isLocked,
  });

  final bool filled;
  final bool requiredSlot;
  final bool isLocked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fillColor = isLocked
        ? scheme.error
        : (filled ? scheme.primary : scheme.surface);
    final borderColor = isLocked
        ? scheme.error
        : (filled
              ? scheme.primary
              : (requiredSlot ? scheme.outline : scheme.outlineVariant));

    return Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fillColor,
        border: Border.all(color: borderColor, width: 1.5),
      ),
    );
  }
}

class _PinKeypad extends StatelessWidget {
  const new({
    required this.enabled,
    required this.hasDigits,
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
  });

  final bool enabled;
  final bool hasDigits;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          _row(context, ['1', '2', '3']),
          const SizedBox(height: TashilSpacing.sm),
          _row(context, ['4', '5', '6']),
          const SizedBox(height: TashilSpacing.sm),
          _row(context, ['7', '8', '9']),
          const SizedBox(height: TashilSpacing.sm),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: TashilSizes.keypadKey,
                  child: OutlinedButton(
                    key: const Key('pin_key_clear'),
                    onPressed: enabled && hasDigits ? onClear : null,
                    child: const Text('مسح'),
                  ),
                ),
              ),
              const SizedBox(width: TashilSpacing.sm),
              Expanded(child: _digitKey(context, '0')),
              const SizedBox(width: TashilSpacing.sm),
              Expanded(
                child: SizedBox(
                  height: TashilSizes.keypadKey,
                  child: OutlinedButton(
                    key: const Key('pin_key_backspace'),
                    onPressed: enabled && hasDigits ? onBackspace : null,
                    child: const Tooltip(
                      message: 'حذف رقم',
                      child: Icon(Icons.backspace_outlined),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, List<String> digits) {
    return Row(
      children: [
        for (var i = 0; i < digits.length; i++) ...[
          if (i > 0) const SizedBox(width: TashilSpacing.sm),
          Expanded(child: _digitKey(context, digits[i])),
        ],
      ],
    );
  }

  Widget _digitKey(BuildContext context, String digit) {
    final theme = Theme.of(context);
    return SizedBox(
      height: TashilSizes.keypadKey,
      child: FilledButton.tonal(
        key: Key('pin_key_$digit'),
        onPressed: enabled ? () => onDigit(digit) : null,
        child: Text(digit, style: theme.textTheme.headlineSmall),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const new({
    super.key,
    required this.icon,
    required this.message,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final IconData icon;
  final String message;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(TashilRadius.medium),
      ),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Row(
          children: [
            Icon(icon, color: foregroundColor),
            const SizedBox(width: TashilSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: foregroundColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
