import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/features/auth/presentation/manager_pin_override_dialog.dart';

/// Top-level tab shown on [RolesPermissionsScreen].
enum RolesPermissionsTab { roles, audit }

/// Optional online callback invoked when saving a role on an activated device
/// (wired to the `upsertRole` Cloud Function when online admin is enabled).
typedef OnlineRoleSaver = Future<void> Function({
  required String name,
  required List<String> permissions,
  required int maxDiscountBp,
  String? roleId,
});

/// Arabic-first Material Design 3 screen for managing fine-grained roles,
/// discount thresholds, and inspecting the append-only sensitive operations
/// audit log (`TAS2-36`, `core-schema §2.4`).
class RolesPermissionsScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.initialTab = RolesPermissionsTab.roles,
    this.onSaveRoleOnline,
  });

  final RolesPermissionsTab initialTab;
  final OnlineRoleSaver? onSaveRoleOnline;

  @override
  ConsumerState<RolesPermissionsScreen> createState() =>
      _RolesPermissionsScreenState();
}

class _RolesPermissionsScreenState
    extends ConsumerState<RolesPermissionsScreen> {
  late RolesPermissionsTab _tab = widget.initialTab;
  bool _onlyOverrides = false;

  Future<void> _openEditor({Role? role}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RoleEditorScreen(
          initialRole: role,
          onSaveRoleOnline: widget.onSaveRoleOnline,
        ),
      ),
    );
    if (saved == true && mounted) {
      ref.read(rolesAuditRefreshCounterProvider.notifier).bump();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rolesAsync = ref.watch(rolesListProvider);
    final auditAsync = ref.watch(sensitiveAuditLogsProvider);
    final activation = ref.watch(deviceActivationProvider);
    final deviceActivated = activation.identity != null;

    return Scaffold(
      appBar: AppBar(title: const Text('الأدوار والصلاحيات')),
      floatingActionButton:
          _tab == RolesPermissionsTab.roles &&
              (!deviceActivated || widget.onSaveRoleOnline != null)
          ? FloatingActionButton.extended(
              key: const Key('add_role_fab'),
              onPressed: _openEditor,
              icon: const Icon(Icons.add),
              label: const Text(
                'دور جديد',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            )
          : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: TashilSizes.compactMax),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TashilSpacing.page,
                    TashilSpacing.md,
                    TashilSpacing.page,
                    TashilSpacing.sm,
                  ),
                  child: SegmentedButton<RolesPermissionsTab>(
                    key: const Key('roles_audit_segmented'),
                    segments: const [
                      ButtonSegment<RolesPermissionsTab>(
                        value: RolesPermissionsTab.roles,
                        icon: Icon(Icons.shield_outlined),
                        label: Text('الأدوار'),
                      ),
                      ButtonSegment<RolesPermissionsTab>(
                        value: RolesPermissionsTab.audit,
                        icon: Icon(Icons.history_outlined),
                        label: Text('سجل العمليات'),
                      ),
                    ],
                    selected: <RolesPermissionsTab>{_tab},
                    onSelectionChanged: (next) {
                      if (next.isNotEmpty) {
                        setState(() => _tab = next.first);
                      }
                    },
                  ),
                ),
                Expanded(
                  child: _tab == RolesPermissionsTab.roles
                      ? _RolesListView(
                          rolesAsync: rolesAsync,
                          deviceActivated: deviceActivated,
                          hasOnlineSaver: widget.onSaveRoleOnline != null,
                          onSelectRole: (role) => _openEditor(role: role),
                        )
                      : _AuditLogView(
                          auditAsync: auditAsync,
                          onlyOverrides: _onlyOverrides,
                          onToggleOnlyOverrides: (v) =>
                              setState(() => _onlyOverrides = v),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RolesListView extends StatelessWidget {
  const new({
    required this.rolesAsync,
    required this.deviceActivated,
    required this.hasOnlineSaver,
    required this.onSelectRole,
  });

  final AsyncValue<List<Role>> rolesAsync;
  final bool deviceActivated;
  final bool hasOnlineSaver;
  final ValueChanged<Role> onSelectRole;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return rolesAsync.when(
      loading: () => const Center(child: DelayedLoadingIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.page),
          child: Text('تعذّر تحميل الأدوار: $err'),
        ),
      ),
      data: (roles) => ListView(
        padding: const EdgeInsets.fromLTRB(
          TashilSpacing.page,
          TashilSpacing.sm,
          TashilSpacing.page,
          TashilSpacing.xxl * 3,
        ),
        children: [
          if (deviceActivated && !hasOnlineSaver) ...[
            Card(
              key: const Key('roles_activated_readonly_banner'),
              elevation: 0,
              color: scheme.surfaceContainerHigh,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.cloud_done_outlined, color: scheme.primary),
                    const SizedBox(width: TashilSpacing.sm),
                    Expanded(
                      child: Text(
                        'الجهاز مفعّل ومربوط بالشركة — عرض الصلاحيات للقراءة '
                        'فقط محلياً، ويتم تعديل الأدوار من لوحة الإدارة '
                        'عبر الخادم.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
          ],
          for (final role in roles) ...[
            _RoleSummaryCard(role: role, onTap: () => onSelectRole(role)),
            const SizedBox(height: TashilSpacing.sm),
          ],
        ],
      ),
    );
  }
}

class _RoleSummaryCard extends StatelessWidget {
  const new({required this.role, required this.onTap});

  final Role role;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final permCount = role.isOwner
        ? AppPermission.all.length
        : role.permissions.length;
    final discountLabel = role.isOwner
        ? 'خصم مفتوح (100%)'
        : role.permissions.contains(AppPermission.posDiscount) &&
              role.maxDiscountBp > 0
        ? 'خصم حتى ${formatDiscountBp(role.maxDiscountBp)}'
        : 'بدون خصم مباشر';

    return Card(
      key: Key('role_card_${role.id}'),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: role.isOwner
              ? scheme.primaryContainer
              : scheme.secondaryContainer,
          foregroundColor: role.isOwner
              ? scheme.onPrimaryContainer
              : scheme.onSecondaryContainer,
          child: Icon(
            role.isOwner
                ? Icons.workspace_premium_outlined
                : role.isSystem
                ? Icons.badge_outlined
                : Icons.tune_outlined,
          ),
        ),
        title: Row(
          children: [
            Expanded(child: Text(role.name, style: theme.textTheme.titleSmall)),
            if (role.isSystem)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: TashilSpacing.sm,
                  vertical: TashilSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(TashilRadius.small),
                ),
                child: Text(
                  'أساسي',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: TashilSpacing.xs),
          child: Text(
            role.isOwner
                ? 'صلاحية كاملة ($permCount صلاحية) • $discountLabel'
                : '$permCount صلاحية • $discountLabel',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        trailing: const MirroredIcon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _AuditLogView extends StatelessWidget {
  const new({
    required this.auditAsync,
    required this.onlyOverrides,
    required this.onToggleOnlyOverrides,
  });

  final AsyncValue<List<SensitiveAuditEntry>> auditAsync;
  final bool onlyOverrides;
  final ValueChanged<bool> onToggleOnlyOverrides;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TashilSpacing.page,
            vertical: TashilSpacing.xs,
          ),
          child: Wrap(
            spacing: TashilSpacing.sm,
            children: [
              FilterChip(
                key: const Key('audit_filter_all'),
                label: const Text('كل العمليات'),
                selected: !onlyOverrides,
                onSelected: (_) => onToggleOnlyOverrides(false),
              ),
              FilterChip(
                key: const Key('audit_filter_overrides'),
                avatar: const Icon(
                  Icons.admin_panel_settings_outlined,
                  size: 18,
                ),
                label: const Text('موافقات المدير بالـ PIN'),
                selected: onlyOverrides,
                onSelected: (_) => onToggleOnlyOverrides(true),
              ),
            ],
          ),
        ),
        Expanded(
          child: auditAsync.when(
            loading: () => const Center(child: DelayedLoadingIndicator()),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.page),
                child: Text('تعذّر تحميل سجل العمليات: $err'),
              ),
            ),
            data: (entries) {
              final visible = onlyOverrides
                  ? entries.where((e) => e.usedManagerOverride).toList()
                  : entries;
              if (visible.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.history_toggle_off_outlined,
                          size: 48,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: TashilSpacing.md),
                        Text(
                          onlyOverrides
                              ? 'لا توجد موافقات مدير مسجّلة حتى الآن'
                              : 'لا توجد عمليات حساسة مسجّلة حتى الآن',
                          style: theme.textTheme.titleSmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(TashilSpacing.page),
                itemCount: visible.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: TashilSpacing.sm),
                itemBuilder: (context, index) =>
                    _AuditEntryCard(entry: visible[index]),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AuditEntryCard extends StatelessWidget {
  const new({required this.entry});

  final SensitiveAuditEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final semantic = TashilSemanticColors.of(context);
    final timestamp = formatCairoTimestamp(entry.occurredAtMs);

    return Card(
      key: Key('audit_entry_${entry.id}'),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  entry.usedManagerOverride
                      ? Icons.admin_panel_settings_outlined
                      : Icons.verified_user_outlined,
                  color: entry.usedManagerOverride
                      ? semantic.warning
                      : scheme.primary,
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: Text(
                    entry.actionLabelAr,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                LtrIsland(
                  child: Text(
                    timestamp,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.sm),
            Text(
              'المنفّذ: ${entry.actorName}',
              style: theme.textTheme.bodySmall,
            ),
            if (entry.usedManagerOverride) ...[
              const SizedBox(height: TashilSpacing.xs),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: TashilSpacing.sm,
                  vertical: TashilSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: semantic.warningContainer,
                  borderRadius: BorderRadius.circular(TashilRadius.small),
                ),
                child: Text(
                  'موافقة المدير بالـ PIN: ${entry.approvedByName ?? ''}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: semantic.onWarningContainer,
                  ),
                ),
              ),
            ],
            if (entry.entityId != null && entry.entityId!.isNotEmpty) ...[
              const SizedBox(height: TashilSpacing.xs),
              Text(
                'المرجع: ${Bidi.ltr(entry.entityId!)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Preset discount caps in basis points (`0..10000`) selectable in the editor.
const List<int> kDiscountPresetBps = <int>[
  0,
  500,
  1000,
  1500,
  2000,
  5000,
  10000,
];

/// Detail / editor screen for inspecting or customizing a role's permissions
/// and discount threshold (`TAS2-36`).
class RoleEditorScreen extends ConsumerStatefulWidget {
  const new({super.key, this.initialRole, this.onSaveRoleOnline});

  final Role? initialRole;
  final OnlineRoleSaver? onSaveRoleOnline;

  @override
  ConsumerState<RoleEditorScreen> createState() => _RoleEditorScreenState();
}

class _RoleEditorScreenState extends ConsumerState<RoleEditorScreen> {
  late final TextEditingController _nameController;
  late Set<String> _selectedPermissions;
  late int _maxDiscountBp;
  bool _isSaving = false;
  String? _errorText;

  bool get _isEditingOwner => widget.initialRole?.isOwner ?? false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialRole;
    _nameController = TextEditingController(text: initial?.name ?? '');
    _selectedPermissions = Set<String>.of(
      initial?.permissions ?? const <String>[],
    );
    _maxDiscountBp = initial?.maxDiscountBp ?? 0;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'يرجى إدخال اسم الدور.');
      return;
    }

    final deviceActivated = ref.read(deviceActivationProvider).identity != null;
    if (deviceActivated && widget.onSaveRoleOnline == null) {
      showTashilSnackBar(
        context,
        'الجهاز مفعّل — تعديل الأدوار يتم من لوحة الإدارة عبر الخادم.',
      );
      return;
    }

    final authDecision = await authorizeSensitiveAction(
      context,
      ref,
      permission: AppPermission.adminRoles,
      action: widget.initialRole == null ? 'role.create' : 'role.update',
      actionLabelAr: widget.initialRole == null
          ? 'إنشاء دور جديد ($name)'
          : 'تعديل صلاحيات الدور ($name)',
      entityType: 'role',
      entityId: widget.initialRole?.id,
      logIfAllowed: false,
      recordAuditOnOverride: deviceActivated && widget.onSaveRoleOnline != null,
    );
    if (!authDecision.isAllowed || !mounted) return;

    final actor = ref.read(memberSessionProvider).activeMember;
    if (actor == null) return;

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    try {
      final sortedPerms = _selectedPermissions.toList()..sort();
      final effectiveDiscountBp = _isEditingOwner
          ? 10000
          : _selectedPermissions.contains(AppPermission.posDiscount)
          ? _maxDiscountBp
          : 0;

      if (deviceActivated && widget.onSaveRoleOnline != null) {
        await widget.onSaveRoleOnline!(
          roleId: widget.initialRole?.id,
          name: name,
          permissions: sortedPerms,
          maxDiscountBp: effectiveDiscountBp,
        );
      } else {
        await ref
            .read(authorizationServiceProvider)
            .saveLocalRole(
              actor: actor,
              approvedBy: authDecision.approvedBy,
              roleId: widget.initialRole?.id,
              name: name,
              permissions: sortedPerms,
              maxDiscountBp: effectiveDiscountBp,
              deviceActivated: deviceActivated,
            );
      }

      if (!mounted) return;
      ref.read(rolesAuditRefreshCounterProvider.notifier).bump();
      showTashilSnackBar(context, 'تم حفظ صلاحيات الدور بنجاح');
      Navigator.of(context).pop(true);
    } on Object catch (err) {
      if (!mounted) return;
      final message = err is FormatException
          ? err.message
          : err is StateError
          ? err.message
          : 'تعذّر حفظ الدور. حاول مرة أخرى.';
      setState(() {
        _isSaving = false;
        _errorText = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabledModules = ref.watch(enabledModulesProvider);
    final deviceActivated =
        ref.watch(deviceActivationProvider).identity != null;
    final readOnly = deviceActivated && widget.onSaveRoleOnline == null;

    // Group canonical permissions by module preserving catalog order.
    final byModule = <String, List<PermissionMeta>>{};
    for (final meta in kPermissionCatalog) {
      byModule.putIfAbsent(meta.module, () => <PermissionMeta>[]).add(meta);
    }

    final hasDiscountPerm =
        _isEditingOwner ||
        _selectedPermissions.contains(AppPermission.posDiscount);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.initialRole == null
              ? 'إنشاء دور جديد'
              : 'صلاحيات: ${widget.initialRole!.name}',
        ),
        actions: [
          if (!readOnly)
            TextButton(
              key: const Key('role_editor_save_button'),
              onPressed: _isSaving ? null : _save,
              child: _isSaving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('حفظ'),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: TashilSizes.compactMax),
            child: ListView(
              padding: const EdgeInsets.all(TashilSpacing.page),
              children: [
                if (_isEditingOwner) ...[
                  Card(
                    elevation: 0,
                    color: scheme.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Text(
                        'دور المالك يملك جميع الصلاحيات تلقائياً لكل '
                        'الموديولات المفعّلة ولا يمكن تقليص صلاحياته.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.md),
                ],
                TashilTextField(
                  key: const Key('role_name_field'),
                  label: 'اسم الدور',
                  controller: _nameController,
                  isRequired: true,
                  enabled: !readOnly && !_isSaving,
                  errorText: _errorText,
                  leadingIcon: Icons.badge_outlined,
                  onChanged: (_) {
                    if (_errorText != null) {
                      setState(() => _errorText = null);
                    }
                  },
                ),
                const SizedBox(height: TashilSpacing.lg),
                Text(
                  'الحد الأقصى للخصم بدون موافقة المدير',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  hasDiscountPerm
                      ? 'أي خصم أعلى من الحد المختار يتطلب إدخال PIN المدير.'
                      : 'فعّل صلاحية "عمل خصم على الفاتورة" لتحديد نسبة الخصم.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: TashilSpacing.sm),
                Wrap(
                  spacing: TashilSpacing.sm,
                  runSpacing: TashilSpacing.sm,
                  children: [
                    for (final bp in kDiscountPresetBps)
                      ChoiceChip(
                        key: Key('discount_cap_$bp'),
                        label: Text(formatDiscountBp(bp)),
                        selected:
                            (_isEditingOwner ? 10000 : _maxDiscountBp) == bp,
                        onSelected:
                            (readOnly ||
                                _isSaving ||
                                _isEditingOwner ||
                                !hasDiscountPerm)
                            ? null
                            : (_) => setState(() => _maxDiscountBp = bp),
                      ),
                  ],
                ),
                const SizedBox(height: TashilSpacing.lg),
                for (final entry in byModule.entries) ...[
                  _ModulePermissionGroup(
                    moduleId: entry.key,
                    permissions: entry.value,
                    moduleEnabled: enabledModules.contains(entry.key),
                    isOwner: _isEditingOwner,
                    readOnly: readOnly || _isSaving,
                    selected: _selectedPermissions,
                    onToggle: (code, value) {
                      setState(() {
                        if (value) {
                          _selectedPermissions.add(code);
                          if (code == AppPermission.posDiscount &&
                              _maxDiscountBp == 0) {
                            _maxDiscountBp = 1000;
                          }
                        } else {
                          _selectedPermissions.remove(code);
                          if (code == AppPermission.posDiscount) {
                            _maxDiscountBp = 0;
                          }
                        }
                      });
                    },
                  ),
                  const SizedBox(height: TashilSpacing.md),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModulePermissionGroup extends StatelessWidget {
  const new({
    required this.moduleId,
    required this.permissions,
    required this.moduleEnabled,
    required this.isOwner,
    required this.readOnly,
    required this.selected,
    required this.onToggle,
  });

  final String moduleId;
  final List<PermissionMeta> permissions;
  final bool moduleEnabled;
  final bool isOwner;
  final bool readOnly;
  final Set<String> selected;
  final void Function(String code, bool value) onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TashilSpacing.lg,
              TashilSpacing.md,
              TashilSpacing.lg,
              TashilSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    AppModule.labelAr(moduleId),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (!moduleEnabled)
                  Text(
                    'الموديول غير مفعّل',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final meta in permissions)
            SwitchListTile(
              key: Key('perm_switch_${meta.code}'),
              title: Text(meta.labelAr),
              subtitle: Text(
                meta.descriptionAr,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              value: moduleEnabled && (isOwner || selected.contains(meta.code)),
              onChanged: (!moduleEnabled || isOwner || readOnly)
                  ? null
                  : (v) => onToggle(meta.code, v),
            ),
        ],
      ),
    );
  }
}
