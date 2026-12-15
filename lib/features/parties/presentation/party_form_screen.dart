import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/parties/presentation/parties_provider.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';

/// Add/Edit form for a Customer or Supplier (`core-schema §4`,
/// `docs/plan/steps/08-customers-suppliers.md`, `TAS2-29`).
///
/// Offline policy (`core-schema §4.1`):
/// - Creating a **new Customer** works both online (`upsertMaster`) and
///   offline (atomic local insert + `sync_outbox` `customer_create`).
/// - Editing an existing Customer, and creating/editing a Supplier, are
///   **online only** (shows a clear Arabic notice and disables Save offline).
/// - Cash Customer (`عميل نقدي`) cannot be deactivated or given a credit limit.
class PartyFormScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.kind,
    this.existingCustomer,
    this.existingSupplier,
  });

  final PartyKind kind;
  final CustomerView? existingCustomer;
  final SupplierView? existingSupplier;

  bool get isEdit => existingCustomer != null || existingSupplier != null;

  @override
  ConsumerState<PartyFormScreen> createState() => _PartyFormScreenState();
}

class _PartyFormScreenState extends ConsumerState<PartyFormScreen> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _creditLimitController = TextEditingController(text: '0');
  final _taxIdController = TextEditingController();
  final _nationalIdController = TextEditingController();
  final _governorateController = TextEditingController();
  final _regionCityController = TextEditingController();
  final _streetController = TextEditingController();
  final _buildingController = TextEditingController();

  EtaBuyerType _buyerType = EtaBuyerType.person;
  bool _isActive = true;
  bool _saving = false;
  String? _errorMessage;

  bool get _isCustomer => widget.kind == PartyKind.customer;
  bool get _isCashCustomer => widget.existingCustomer?.isCashCustomer ?? false;

  @override
  void initState() {
    super.initState();
    final customer = widget.existingCustomer;
    final supplier = widget.existingSupplier;
    if (customer != null) {
      _nameController.text = customer.name;
      _phoneController.text = customer.phone;
      _buyerType = customer.buyerType;
      _creditLimitController.text = formatPiastresForInput(
        customer.creditLimit,
      );
      _taxIdController.text = customer.taxId ?? '';
      _nationalIdController.text = customer.nationalId ?? '';
      _isActive = customer.isActive;
      _populateAddress(customer.address);
    } else if (supplier != null) {
      _nameController.text = supplier.name;
      _phoneController.text = supplier.phone;
      _taxIdController.text = supplier.taxId ?? '';
      _isActive = supplier.isActive;
      _populateAddress(supplier.address);
    }
  }

  void _populateAddress(PartyAddress? addr) {
    if (addr == null) return;
    _governorateController.text = addr.governorate ?? '';
    _regionCityController.text = addr.regionCity ?? '';
    _streetController.text = addr.street ?? '';
    _buildingController.text = addr.buildingNumber ?? '';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _creditLimitController.dispose();
    _taxIdController.dispose();
    _nationalIdController.dispose();
    _governorateController.dispose();
    _regionCityController.dispose();
    _streetController.dispose();
    _buildingController.dispose();
    super.dispose();
  }

  PartyAddress? _readAddress() {
    final addr = PartyAddress(
      country:
          _governorateController.text.trim().isNotEmpty ||
              _regionCityController.text.trim().isNotEmpty ||
              _streetController.text.trim().isNotEmpty ||
              _buildingController.text.trim().isNotEmpty
          ? 'EG'
          : null,
      governorate: _governorateController.text.trim().isEmpty
          ? null
          : _governorateController.text.trim(),
      regionCity: _regionCityController.text.trim().isEmpty
          ? null
          : _regionCityController.text.trim(),
      street: _streetController.text.trim().isEmpty
          ? null
          : _streetController.text.trim(),
      buildingNumber: _buildingController.text.trim().isEmpty
          ? null
          : _buildingController.text.trim(),
    );
    return addr.isEmpty ? null : addr;
  }

  Future<void> _submit({required bool isOnline}) async {
    if (_saving) return;

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(
        () => _errorMessage = _isCustomer
            ? 'اسم العميل مطلوب.'
            : 'اسم المورد مطلوب.',
      );
      return;
    }

    final phoneErr = validatePartyPhone(_phoneController.text);
    if (phoneErr != null) {
      setState(() => _errorMessage = phoneErr);
      return;
    }

    final taxErr = validateEtaTaxId(_taxIdController.text);
    if (taxErr != null) {
      setState(() => _errorMessage = taxErr);
      return;
    }

    var creditLimit = 0;
    if (_isCustomer) {
      final natErr = validateEtaNationalId(_nationalIdController.text);
      if (natErr != null) {
        setState(() => _errorMessage = natErr);
        return;
      }

      if (!_isCashCustomer) {
        final parsed = parseEgpToPiastres(_creditLimitController.text);
        if (parsed == null || parsed < 0) {
          setState(
            () => _errorMessage = 'أدخل حد آجل صالح بالجنيه (أو 0 للنقدي فقط).',
          );
          return;
        }
        creditLimit = parsed;
      }
    }

    setState(() {
      _saving = true;
      _errorMessage = null;
    });

    final repo = ref.read(partiesRepositoryProvider);
    final address = _readAddress();

    try {
      if (_isCustomer) {
        final existing = widget.existingCustomer;
        if (existing == null) {
          final activation = ref.read(deviceActivationProvider);
          final memberId = ref.read(memberSessionProvider).activeMember?.id;
          final result = await repo.createCustomer(
            name: name,
            isOnline: isOnline,
            phone: _phoneController.text,
            buyerType: _buyerType,
            taxId: _taxIdController.text,
            nationalId: _nationalIdController.text,
            address: address,
            creditLimit: creditLimit,
            deviceId: activation.identity?.deviceId,
            createdBy: memberId,
          );
          if (!mounted) return;
          Navigator.of(context).pop(result);
        } else {
          final result = await repo.updateCustomer(
            customerId: existing.id,
            expectedRevision: existing.revision,
            name: name,
            isOnline: isOnline,
            phone: _phoneController.text,
            buyerType: _buyerType,
            taxId: _taxIdController.text,
            nationalId: _nationalIdController.text,
            address: address,
            creditLimit: _isCashCustomer ? 0 : creditLimit,
            isActive: _isCashCustomer || _isActive,
          );
          if (!mounted) return;
          Navigator.of(context).pop(result);
        }
      } else {
        final existing = widget.existingSupplier;
        final result = await repo.saveSupplier(
          supplierId: existing?.id,
          expectedRevision: existing?.revision,
          name: name,
          isOnline: isOnline,
          phone: _phoneController.text,
          taxId: _taxIdController.text,
          address: address,
          isActive: _isActive,
        );
        if (!mounted) return;
        Navigator.of(context).pop(result);
      }
    } on PartyIntegrityException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMessage = error.messageAr;
      });
    } on UpsertMasterException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMessage = error.messageAr;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOnline = ref.watch(isOnlineProvider);
    final canEdit = ref.watch(canEditPartiesProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // Offline creation is allowed ONLY for new Customers (`core-schema §4.1`).
    final isOfflineCustomerCreate = _isCustomer && !widget.isEdit && !isOnline;
    final isPendingCustomerEdit =
        widget.existingCustomer?.isPendingSync ?? false;
    final requiresOnline = !isOnline && (!_isCustomer || widget.isEdit);
    final canSubmit =
        canEdit && !_saving && !requiresOnline && !isPendingCustomerEdit;

    final title = widget.isEdit
        ? (_isCustomer ? 'تعديل بيانات عميل' : 'تعديل بيانات مورد')
        : (_isCustomer ? 'إضافة عميل جديد' : 'إضافة مورد جديد');

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          TashilSpacing.page,
          TashilSpacing.md,
          TashilSpacing.page,
          TashilSpacing.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isOfflineCustomerCreate) ...[
              Card(
                key: const Key('party_form_offline_queue_banner'),
                color: scheme.tertiaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Row(
                    children: [
                      Icon(
                        Icons.cloud_queue_outlined,
                        color: scheme.onTertiaryContainer,
                      ),
                      const SizedBox(width: TashilSpacing.sm),
                      Expanded(
                        child: Text(
                          'وضع أوفلاين — سيُحفظ العميل محلياً ويُزامن تلقائياً '
                          'مع السحابة عند عودة الاتصال.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onTertiaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: TashilSpacing.md),
            ] else if (requiresOnline) ...[
              Card(
                key: const Key('party_form_offline_blocked_banner'),
                color: scheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Row(
                    children: [
                      Icon(
                        Icons.cloud_off_outlined,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: TashilSpacing.sm),
                      Expanded(
                        child: Text(
                          _isCustomer
                              ? 'تعديل بيانات العملاء متاح عند الاتصال '
                                    'بالإنترنت فقط.'
                              : 'إضافة وتعديل الموردين متاحة عند الاتصال '
                                    'بالإنترنت فقط.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: TashilSpacing.md),
            ] else if (isPendingCustomerEdit) ...[
              Card(
                key: const Key('party_form_pending_sync_banner'),
                color: scheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Text(
                    'هذا العميل في انتظار المزامنة الأولى — انتظر اكتمال '
                    'المزامنة قبل تعديله.',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: TashilSpacing.md),
            ],

            if (_errorMessage != null) ...[
              Card(
                key: const Key('party_form_error'),
                color: scheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Text(
                    _errorMessage!,
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: TashilSpacing.md),
            ],

            TashilTextField(
              key: const Key('party_form_name_field'),
              controller: _nameController,
              label: _isCustomer ? 'اسم العميل *' : 'اسم المورد *',
              enabled: canSubmit,
            ),
            const SizedBox(height: TashilSpacing.sm),

            TashilTextField(
              key: const Key('party_form_phone_field'),
              controller: _phoneController,
              label: 'رقم الهاتف (01xxxxxxxxx)',
              keyboardType: TextInputType.phone,
              enabled: canSubmit,
            ),
            const SizedBox(height: TashilSpacing.md),

            if (_isCustomer) ...[
              Text(
                'نوع المستلم (الفاتورة الإلكترونية ETA)',
                style: textTheme.titleSmall,
              ),
              const SizedBox(height: TashilSpacing.xs),
              ButtonGroup<EtaBuyerType>(
                key: const Key('party_form_buyer_type_group'),
                variant: ButtonGroupVariant.connected,
                expand: true,
                selected: {_buyerType},
                onSelectionChanged: canSubmit
                    ? (v) => setState(() => _buyerType = v.first)
                    : (_) {},
                items: [
                  for (final t in EtaBuyerType.values)
                    ButtonGroupItem<EtaBuyerType>(value: t, label: t.labelAr),
                ],
              ),
              const SizedBox(height: TashilSpacing.md),

              if (!_isCashCustomer) ...[
                TashilTextField(
                  key: const Key('party_form_credit_limit_field'),
                  controller: _creditLimitController,
                  label: 'حد الآجل (ج.م — 0 للنقدي فقط)',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  enabled: canSubmit,
                ),
                const SizedBox(height: TashilSpacing.sm),
              ],
            ],

            TashilTextField(
              key: const Key('party_form_tax_id_field'),
              controller: _taxIdController,
              label: 'رقم التسجيل الضريبي (9 أرقام — اختياري)',
              keyboardType: TextInputType.number,
              enabled: canSubmit,
            ),
            if (_isCustomer) ...[
              const SizedBox(height: TashilSpacing.sm),
              TashilTextField(
                key: const Key('party_form_national_id_field'),
                controller: _nationalIdController,
                label: 'الرقم القومي (14 رقماً — اختياري)',
                keyboardType: TextInputType.number,
                enabled: canSubmit,
              ),
            ],
            const SizedBox(height: TashilSpacing.md),

            Text('العنوان (اختياري)', style: textTheme.titleSmall),
            const SizedBox(height: TashilSpacing.xs),
            TashilTextField(
              key: const Key('party_form_governorate_field'),
              controller: _governorateController,
              label: 'المحافظة',
              enabled: canSubmit,
            ),
            const SizedBox(height: TashilSpacing.xs),
            TashilTextField(
              key: const Key('party_form_city_field'),
              controller: _regionCityController,
              label: 'المدينة / الحي',
              enabled: canSubmit,
            ),
            const SizedBox(height: TashilSpacing.xs),
            TashilTextField(
              key: const Key('party_form_street_field'),
              controller: _streetController,
              label: 'الشارع',
              enabled: canSubmit,
            ),
            const SizedBox(height: TashilSpacing.xs),
            TashilTextField(
              key: const Key('party_form_building_field'),
              controller: _buildingController,
              label: 'رقم المبنى',
              enabled: canSubmit,
            ),

            if (widget.isEdit && !_isCashCustomer) ...[
              const SizedBox(height: TashilSpacing.sm),
              SwitchListTile(
                key: const Key('party_form_active_switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(_isCustomer ? 'العميل نشط' : 'المورد نشط'),
                value: _isActive,
                onChanged: canSubmit
                    ? (v) => setState(() => _isActive = v)
                    : null,
              ),
            ],
            const SizedBox(height: TashilSpacing.lg),

            FilledButton.icon(
              key: const Key('party_form_save_button'),
              onPressed: canSubmit ? () => _submit(isOnline: isOnline) : null,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(
                isOfflineCustomerCreate
                    ? 'حفظ محلياً للمزامنة'
                    : (widget.isEdit ? 'حفظ التعديلات' : 'حفظ'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
