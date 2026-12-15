// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class ProductsFts extends Table
    with
        TableInfo<ProductsFts, ProductsFt>,
        VirtualTableInfo<ProductsFts, ProductsFt> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  ProductsFts(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: '',
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: '',
  );
  static const VerificationMeta _nameEnMeta = const VerificationMeta('nameEn');
  late final GeneratedColumn<String> nameEn = GeneratedColumn<String>(
    'name_en',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: '',
  );
  static const VerificationMeta _skuMeta = const VerificationMeta('sku');
  late final GeneratedColumn<String> sku = GeneratedColumn<String>(
    'sku',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [productId, name, nameEn, sku];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'products_fts';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProductsFt> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('name_en')) {
      context.handle(
        _nameEnMeta,
        nameEn.isAcceptableOrUnknown(data['name_en']!, _nameEnMeta),
      );
    } else if (isInserting) {
      context.missing(_nameEnMeta);
    }
    if (data.containsKey('sku')) {
      context.handle(
        _skuMeta,
        sku.isAcceptableOrUnknown(data['sku']!, _skuMeta),
      );
    } else if (isInserting) {
      context.missing(_skuMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => const {};
  @override
  ProductsFt map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProductsFt(
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      nameEn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_en'],
      )!,
      sku: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sku'],
      )!,
    );
  }

  @override
  ProductsFts createAlias(String alias) {
    return ProductsFts(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
  @override
  String get moduleAndArgs => 'fts5(product_id UNINDEXED, name, name_en, sku)';
}

class ProductsFt extends DataClass implements Insertable<ProductsFt> {
  final String productId;
  final String name;
  final String nameEn;
  final String sku;
  const ProductsFt({
    required this.productId,
    required this.name,
    required this.nameEn,
    required this.sku,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['product_id'] = Variable<String>(productId);
    map['name'] = Variable<String>(name);
    map['name_en'] = Variable<String>(nameEn);
    map['sku'] = Variable<String>(sku);
    return map;
  }

  ProductsFtsCompanion toCompanion(bool nullToAbsent) {
    return ProductsFtsCompanion(
      productId: Value(productId),
      name: Value(name),
      nameEn: Value(nameEn),
      sku: Value(sku),
    );
  }

  factory ProductsFt.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProductsFt(
      productId: serializer.fromJson<String>(json['product_id']),
      name: serializer.fromJson<String>(json['name']),
      nameEn: serializer.fromJson<String>(json['name_en']),
      sku: serializer.fromJson<String>(json['sku']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'product_id': serializer.toJson<String>(productId),
      'name': serializer.toJson<String>(name),
      'name_en': serializer.toJson<String>(nameEn),
      'sku': serializer.toJson<String>(sku),
    };
  }

  ProductsFt copyWith({
    String? productId,
    String? name,
    String? nameEn,
    String? sku,
  }) => ProductsFt(
    productId: productId ?? this.productId,
    name: name ?? this.name,
    nameEn: nameEn ?? this.nameEn,
    sku: sku ?? this.sku,
  );
  ProductsFt copyWithCompanion(ProductsFtsCompanion data) {
    return ProductsFt(
      productId: data.productId.present ? data.productId.value : this.productId,
      name: data.name.present ? data.name.value : this.name,
      nameEn: data.nameEn.present ? data.nameEn.value : this.nameEn,
      sku: data.sku.present ? data.sku.value : this.sku,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProductsFt(')
          ..write('productId: $productId, ')
          ..write('name: $name, ')
          ..write('nameEn: $nameEn, ')
          ..write('sku: $sku')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(productId, name, nameEn, sku);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProductsFt &&
          other.productId == this.productId &&
          other.name == this.name &&
          other.nameEn == this.nameEn &&
          other.sku == this.sku);
}

class ProductsFtsCompanion extends UpdateCompanion<ProductsFt> {
  final Value<String> productId;
  final Value<String> name;
  final Value<String> nameEn;
  final Value<String> sku;
  final Value<int> rowid;
  const ProductsFtsCompanion({
    this.productId = const Value.absent(),
    this.name = const Value.absent(),
    this.nameEn = const Value.absent(),
    this.sku = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProductsFtsCompanion.insert({
    required String productId,
    required String name,
    required String nameEn,
    required String sku,
    this.rowid = const Value.absent(),
  }) : productId = Value(productId),
       name = Value(name),
       nameEn = Value(nameEn),
       sku = Value(sku);
  static Insertable<ProductsFt> custom({
    Expression<String>? productId,
    Expression<String>? name,
    Expression<String>? nameEn,
    Expression<String>? sku,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (productId != null) 'product_id': productId,
      if (name != null) 'name': name,
      if (nameEn != null) 'name_en': nameEn,
      if (sku != null) 'sku': sku,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProductsFtsCompanion copyWith({
    Value<String>? productId,
    Value<String>? name,
    Value<String>? nameEn,
    Value<String>? sku,
    Value<int>? rowid,
  }) {
    return ProductsFtsCompanion(
      productId: productId ?? this.productId,
      name: name ?? this.name,
      nameEn: nameEn ?? this.nameEn,
      sku: sku ?? this.sku,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (nameEn.present) {
      map['name_en'] = Variable<String>(nameEn.value);
    }
    if (sku.present) {
      map['sku'] = Variable<String>(sku.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProductsFtsCompanion(')
          ..write('productId: $productId, ')
          ..write('name: $name, ')
          ..write('nameEn: $nameEn, ')
          ..write('sku: $sku, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CompanyTable extends Company with TableInfo<$CompanyTable, CompanyRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CompanyTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _legalNameMeta = const VerificationMeta(
    'legalName',
  );
  @override
  late final GeneratedColumn<String> legalName = GeneratedColumn<String>(
    'legal_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tradeNameMeta = const VerificationMeta(
    'tradeName',
  );
  @override
  late final GeneratedColumn<String> tradeName = GeneratedColumn<String>(
    'trade_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _taxRegistrationNoMeta = const VerificationMeta(
    'taxRegistrationNo',
  );
  @override
  late final GeneratedColumn<String> taxRegistrationNo =
      GeneratedColumn<String>(
        'tax_registration_no',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _commercialRegisterNoMeta =
      const VerificationMeta('commercialRegisterNo');
  @override
  late final GeneratedColumn<String> commercialRegisterNo =
      GeneratedColumn<String>(
        'commercial_register_no',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _addressJsonMeta = const VerificationMeta(
    'addressJson',
  );
  @override
  late final GeneratedColumn<String> addressJson = GeneratedColumn<String>(
    'address_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('active'),
  );
  static const VerificationMeta _currencyMeta = const VerificationMeta(
    'currency',
  );
  @override
  late final GeneratedColumn<String> currency = GeneratedColumn<String>(
    'currency',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('EGP'),
  );
  static const VerificationMeta _timezoneMeta = const VerificationMeta(
    'timezone',
  );
  @override
  late final GeneratedColumn<String> timezone = GeneratedColumn<String>(
    'timezone',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Africa/Cairo'),
  );
  static const VerificationMeta _pricesIncludeVatMeta = const VerificationMeta(
    'pricesIncludeVat',
  );
  @override
  late final GeneratedColumn<bool> pricesIncludeVat = GeneratedColumn<bool>(
    'prices_include_vat',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("prices_include_vat" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _defaultVatRateBpMeta = const VerificationMeta(
    'defaultVatRateBp',
  );
  @override
  late final GeneratedColumn<int> defaultVatRateBp = GeneratedColumn<int>(
    'default_vat_rate_bp',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1400),
  );
  static const VerificationMeta _maxOfflineHoursMeta = const VerificationMeta(
    'maxOfflineHours',
  );
  @override
  late final GeneratedColumn<int> maxOfflineHours = GeneratedColumn<int>(
    'max_offline_hours',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(24),
  );
  static const VerificationMeta _databaseIdMeta = const VerificationMeta(
    'databaseId',
  );
  @override
  late final GeneratedColumn<String> databaseId = GeneratedColumn<String>(
    'database_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('(default)'),
  );
  static const VerificationMeta _receiptHeaderMeta = const VerificationMeta(
    'receiptHeader',
  );
  @override
  late final GeneratedColumn<String> receiptHeader = GeneratedColumn<String>(
    'receipt_header',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _receiptFooterMeta = const VerificationMeta(
    'receiptFooter',
  );
  @override
  late final GeneratedColumn<String> receiptFooter = GeneratedColumn<String>(
    'receipt_footer',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    code,
    legalName,
    tradeName,
    taxRegistrationNo,
    commercialRegisterNo,
    addressJson,
    status,
    currency,
    timezone,
    pricesIncludeVat,
    defaultVatRateBp,
    maxOfflineHours,
    databaseId,
    receiptHeader,
    receiptFooter,
    revision,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'company';
  @override
  VerificationContext validateIntegrity(
    Insertable<CompanyRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('legal_name')) {
      context.handle(
        _legalNameMeta,
        legalName.isAcceptableOrUnknown(data['legal_name']!, _legalNameMeta),
      );
    } else if (isInserting) {
      context.missing(_legalNameMeta);
    }
    if (data.containsKey('trade_name')) {
      context.handle(
        _tradeNameMeta,
        tradeName.isAcceptableOrUnknown(data['trade_name']!, _tradeNameMeta),
      );
    } else if (isInserting) {
      context.missing(_tradeNameMeta);
    }
    if (data.containsKey('tax_registration_no')) {
      context.handle(
        _taxRegistrationNoMeta,
        taxRegistrationNo.isAcceptableOrUnknown(
          data['tax_registration_no']!,
          _taxRegistrationNoMeta,
        ),
      );
    }
    if (data.containsKey('commercial_register_no')) {
      context.handle(
        _commercialRegisterNoMeta,
        commercialRegisterNo.isAcceptableOrUnknown(
          data['commercial_register_no']!,
          _commercialRegisterNoMeta,
        ),
      );
    }
    if (data.containsKey('address_json')) {
      context.handle(
        _addressJsonMeta,
        addressJson.isAcceptableOrUnknown(
          data['address_json']!,
          _addressJsonMeta,
        ),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('currency')) {
      context.handle(
        _currencyMeta,
        currency.isAcceptableOrUnknown(data['currency']!, _currencyMeta),
      );
    }
    if (data.containsKey('timezone')) {
      context.handle(
        _timezoneMeta,
        timezone.isAcceptableOrUnknown(data['timezone']!, _timezoneMeta),
      );
    }
    if (data.containsKey('prices_include_vat')) {
      context.handle(
        _pricesIncludeVatMeta,
        pricesIncludeVat.isAcceptableOrUnknown(
          data['prices_include_vat']!,
          _pricesIncludeVatMeta,
        ),
      );
    }
    if (data.containsKey('default_vat_rate_bp')) {
      context.handle(
        _defaultVatRateBpMeta,
        defaultVatRateBp.isAcceptableOrUnknown(
          data['default_vat_rate_bp']!,
          _defaultVatRateBpMeta,
        ),
      );
    }
    if (data.containsKey('max_offline_hours')) {
      context.handle(
        _maxOfflineHoursMeta,
        maxOfflineHours.isAcceptableOrUnknown(
          data['max_offline_hours']!,
          _maxOfflineHoursMeta,
        ),
      );
    }
    if (data.containsKey('database_id')) {
      context.handle(
        _databaseIdMeta,
        databaseId.isAcceptableOrUnknown(data['database_id']!, _databaseIdMeta),
      );
    }
    if (data.containsKey('receipt_header')) {
      context.handle(
        _receiptHeaderMeta,
        receiptHeader.isAcceptableOrUnknown(
          data['receipt_header']!,
          _receiptHeaderMeta,
        ),
      );
    }
    if (data.containsKey('receipt_footer')) {
      context.handle(
        _receiptFooterMeta,
        receiptFooter.isAcceptableOrUnknown(
          data['receipt_footer']!,
          _receiptFooterMeta,
        ),
      );
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CompanyRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CompanyRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      legalName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}legal_name'],
      )!,
      tradeName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}trade_name'],
      )!,
      taxRegistrationNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tax_registration_no'],
      ),
      commercialRegisterNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}commercial_register_no'],
      ),
      addressJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}address_json'],
      ),
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      currency: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}currency'],
      )!,
      timezone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}timezone'],
      )!,
      pricesIncludeVat: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}prices_include_vat'],
      )!,
      defaultVatRateBp: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}default_vat_rate_bp'],
      )!,
      maxOfflineHours: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}max_offline_hours'],
      )!,
      databaseId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}database_id'],
      )!,
      receiptHeader: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}receipt_header'],
      ),
      receiptFooter: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}receipt_footer'],
      ),
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $CompanyTable createAlias(String alias) {
    return $CompanyTable(attachedDatabase, alias);
  }
}

class CompanyRow extends DataClass implements Insertable<CompanyRow> {
  final String id;
  final String code;
  final String legalName;
  final String tradeName;
  final String? taxRegistrationNo;
  final String? commercialRegisterNo;

  /// JSON map `{governorate, regionCity, street, buildingNumber}` for ETA.
  final String? addressJson;

  /// `active | suspended | closed`.
  final String status;
  final String currency;
  final String timezone;
  final bool pricesIncludeVat;

  /// Default VAT rate in basis points (`1400` = 14%).
  final int defaultVatRateBp;
  final int maxOfflineHours;
  final String databaseId;
  final String? receiptHeader;
  final String? receiptFooter;
  final int revision;
  final int createdAt;
  final int updatedAt;
  const CompanyRow({
    required this.id,
    required this.code,
    required this.legalName,
    required this.tradeName,
    this.taxRegistrationNo,
    this.commercialRegisterNo,
    this.addressJson,
    required this.status,
    required this.currency,
    required this.timezone,
    required this.pricesIncludeVat,
    required this.defaultVatRateBp,
    required this.maxOfflineHours,
    required this.databaseId,
    this.receiptHeader,
    this.receiptFooter,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['code'] = Variable<String>(code);
    map['legal_name'] = Variable<String>(legalName);
    map['trade_name'] = Variable<String>(tradeName);
    if (!nullToAbsent || taxRegistrationNo != null) {
      map['tax_registration_no'] = Variable<String>(taxRegistrationNo);
    }
    if (!nullToAbsent || commercialRegisterNo != null) {
      map['commercial_register_no'] = Variable<String>(commercialRegisterNo);
    }
    if (!nullToAbsent || addressJson != null) {
      map['address_json'] = Variable<String>(addressJson);
    }
    map['status'] = Variable<String>(status);
    map['currency'] = Variable<String>(currency);
    map['timezone'] = Variable<String>(timezone);
    map['prices_include_vat'] = Variable<bool>(pricesIncludeVat);
    map['default_vat_rate_bp'] = Variable<int>(defaultVatRateBp);
    map['max_offline_hours'] = Variable<int>(maxOfflineHours);
    map['database_id'] = Variable<String>(databaseId);
    if (!nullToAbsent || receiptHeader != null) {
      map['receipt_header'] = Variable<String>(receiptHeader);
    }
    if (!nullToAbsent || receiptFooter != null) {
      map['receipt_footer'] = Variable<String>(receiptFooter);
    }
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  CompanyCompanion toCompanion(bool nullToAbsent) {
    return CompanyCompanion(
      id: Value(id),
      code: Value(code),
      legalName: Value(legalName),
      tradeName: Value(tradeName),
      taxRegistrationNo: taxRegistrationNo == null && nullToAbsent
          ? const Value.absent()
          : Value(taxRegistrationNo),
      commercialRegisterNo: commercialRegisterNo == null && nullToAbsent
          ? const Value.absent()
          : Value(commercialRegisterNo),
      addressJson: addressJson == null && nullToAbsent
          ? const Value.absent()
          : Value(addressJson),
      status: Value(status),
      currency: Value(currency),
      timezone: Value(timezone),
      pricesIncludeVat: Value(pricesIncludeVat),
      defaultVatRateBp: Value(defaultVatRateBp),
      maxOfflineHours: Value(maxOfflineHours),
      databaseId: Value(databaseId),
      receiptHeader: receiptHeader == null && nullToAbsent
          ? const Value.absent()
          : Value(receiptHeader),
      receiptFooter: receiptFooter == null && nullToAbsent
          ? const Value.absent()
          : Value(receiptFooter),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory CompanyRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CompanyRow(
      id: serializer.fromJson<String>(json['id']),
      code: serializer.fromJson<String>(json['code']),
      legalName: serializer.fromJson<String>(json['legalName']),
      tradeName: serializer.fromJson<String>(json['tradeName']),
      taxRegistrationNo: serializer.fromJson<String?>(
        json['taxRegistrationNo'],
      ),
      commercialRegisterNo: serializer.fromJson<String?>(
        json['commercialRegisterNo'],
      ),
      addressJson: serializer.fromJson<String?>(json['addressJson']),
      status: serializer.fromJson<String>(json['status']),
      currency: serializer.fromJson<String>(json['currency']),
      timezone: serializer.fromJson<String>(json['timezone']),
      pricesIncludeVat: serializer.fromJson<bool>(json['pricesIncludeVat']),
      defaultVatRateBp: serializer.fromJson<int>(json['defaultVatRateBp']),
      maxOfflineHours: serializer.fromJson<int>(json['maxOfflineHours']),
      databaseId: serializer.fromJson<String>(json['databaseId']),
      receiptHeader: serializer.fromJson<String?>(json['receiptHeader']),
      receiptFooter: serializer.fromJson<String?>(json['receiptFooter']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'code': serializer.toJson<String>(code),
      'legalName': serializer.toJson<String>(legalName),
      'tradeName': serializer.toJson<String>(tradeName),
      'taxRegistrationNo': serializer.toJson<String?>(taxRegistrationNo),
      'commercialRegisterNo': serializer.toJson<String?>(commercialRegisterNo),
      'addressJson': serializer.toJson<String?>(addressJson),
      'status': serializer.toJson<String>(status),
      'currency': serializer.toJson<String>(currency),
      'timezone': serializer.toJson<String>(timezone),
      'pricesIncludeVat': serializer.toJson<bool>(pricesIncludeVat),
      'defaultVatRateBp': serializer.toJson<int>(defaultVatRateBp),
      'maxOfflineHours': serializer.toJson<int>(maxOfflineHours),
      'databaseId': serializer.toJson<String>(databaseId),
      'receiptHeader': serializer.toJson<String?>(receiptHeader),
      'receiptFooter': serializer.toJson<String?>(receiptFooter),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  CompanyRow copyWith({
    String? id,
    String? code,
    String? legalName,
    String? tradeName,
    Value<String?> taxRegistrationNo = const Value.absent(),
    Value<String?> commercialRegisterNo = const Value.absent(),
    Value<String?> addressJson = const Value.absent(),
    String? status,
    String? currency,
    String? timezone,
    bool? pricesIncludeVat,
    int? defaultVatRateBp,
    int? maxOfflineHours,
    String? databaseId,
    Value<String?> receiptHeader = const Value.absent(),
    Value<String?> receiptFooter = const Value.absent(),
    int? revision,
    int? createdAt,
    int? updatedAt,
  }) => CompanyRow(
    id: id ?? this.id,
    code: code ?? this.code,
    legalName: legalName ?? this.legalName,
    tradeName: tradeName ?? this.tradeName,
    taxRegistrationNo: taxRegistrationNo.present
        ? taxRegistrationNo.value
        : this.taxRegistrationNo,
    commercialRegisterNo: commercialRegisterNo.present
        ? commercialRegisterNo.value
        : this.commercialRegisterNo,
    addressJson: addressJson.present ? addressJson.value : this.addressJson,
    status: status ?? this.status,
    currency: currency ?? this.currency,
    timezone: timezone ?? this.timezone,
    pricesIncludeVat: pricesIncludeVat ?? this.pricesIncludeVat,
    defaultVatRateBp: defaultVatRateBp ?? this.defaultVatRateBp,
    maxOfflineHours: maxOfflineHours ?? this.maxOfflineHours,
    databaseId: databaseId ?? this.databaseId,
    receiptHeader: receiptHeader.present
        ? receiptHeader.value
        : this.receiptHeader,
    receiptFooter: receiptFooter.present
        ? receiptFooter.value
        : this.receiptFooter,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  CompanyRow copyWithCompanion(CompanyCompanion data) {
    return CompanyRow(
      id: data.id.present ? data.id.value : this.id,
      code: data.code.present ? data.code.value : this.code,
      legalName: data.legalName.present ? data.legalName.value : this.legalName,
      tradeName: data.tradeName.present ? data.tradeName.value : this.tradeName,
      taxRegistrationNo: data.taxRegistrationNo.present
          ? data.taxRegistrationNo.value
          : this.taxRegistrationNo,
      commercialRegisterNo: data.commercialRegisterNo.present
          ? data.commercialRegisterNo.value
          : this.commercialRegisterNo,
      addressJson: data.addressJson.present
          ? data.addressJson.value
          : this.addressJson,
      status: data.status.present ? data.status.value : this.status,
      currency: data.currency.present ? data.currency.value : this.currency,
      timezone: data.timezone.present ? data.timezone.value : this.timezone,
      pricesIncludeVat: data.pricesIncludeVat.present
          ? data.pricesIncludeVat.value
          : this.pricesIncludeVat,
      defaultVatRateBp: data.defaultVatRateBp.present
          ? data.defaultVatRateBp.value
          : this.defaultVatRateBp,
      maxOfflineHours: data.maxOfflineHours.present
          ? data.maxOfflineHours.value
          : this.maxOfflineHours,
      databaseId: data.databaseId.present
          ? data.databaseId.value
          : this.databaseId,
      receiptHeader: data.receiptHeader.present
          ? data.receiptHeader.value
          : this.receiptHeader,
      receiptFooter: data.receiptFooter.present
          ? data.receiptFooter.value
          : this.receiptFooter,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CompanyRow(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('legalName: $legalName, ')
          ..write('tradeName: $tradeName, ')
          ..write('taxRegistrationNo: $taxRegistrationNo, ')
          ..write('commercialRegisterNo: $commercialRegisterNo, ')
          ..write('addressJson: $addressJson, ')
          ..write('status: $status, ')
          ..write('currency: $currency, ')
          ..write('timezone: $timezone, ')
          ..write('pricesIncludeVat: $pricesIncludeVat, ')
          ..write('defaultVatRateBp: $defaultVatRateBp, ')
          ..write('maxOfflineHours: $maxOfflineHours, ')
          ..write('databaseId: $databaseId, ')
          ..write('receiptHeader: $receiptHeader, ')
          ..write('receiptFooter: $receiptFooter, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    code,
    legalName,
    tradeName,
    taxRegistrationNo,
    commercialRegisterNo,
    addressJson,
    status,
    currency,
    timezone,
    pricesIncludeVat,
    defaultVatRateBp,
    maxOfflineHours,
    databaseId,
    receiptHeader,
    receiptFooter,
    revision,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CompanyRow &&
          other.id == this.id &&
          other.code == this.code &&
          other.legalName == this.legalName &&
          other.tradeName == this.tradeName &&
          other.taxRegistrationNo == this.taxRegistrationNo &&
          other.commercialRegisterNo == this.commercialRegisterNo &&
          other.addressJson == this.addressJson &&
          other.status == this.status &&
          other.currency == this.currency &&
          other.timezone == this.timezone &&
          other.pricesIncludeVat == this.pricesIncludeVat &&
          other.defaultVatRateBp == this.defaultVatRateBp &&
          other.maxOfflineHours == this.maxOfflineHours &&
          other.databaseId == this.databaseId &&
          other.receiptHeader == this.receiptHeader &&
          other.receiptFooter == this.receiptFooter &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class CompanyCompanion extends UpdateCompanion<CompanyRow> {
  final Value<String> id;
  final Value<String> code;
  final Value<String> legalName;
  final Value<String> tradeName;
  final Value<String?> taxRegistrationNo;
  final Value<String?> commercialRegisterNo;
  final Value<String?> addressJson;
  final Value<String> status;
  final Value<String> currency;
  final Value<String> timezone;
  final Value<bool> pricesIncludeVat;
  final Value<int> defaultVatRateBp;
  final Value<int> maxOfflineHours;
  final Value<String> databaseId;
  final Value<String?> receiptHeader;
  final Value<String?> receiptFooter;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const CompanyCompanion({
    this.id = const Value.absent(),
    this.code = const Value.absent(),
    this.legalName = const Value.absent(),
    this.tradeName = const Value.absent(),
    this.taxRegistrationNo = const Value.absent(),
    this.commercialRegisterNo = const Value.absent(),
    this.addressJson = const Value.absent(),
    this.status = const Value.absent(),
    this.currency = const Value.absent(),
    this.timezone = const Value.absent(),
    this.pricesIncludeVat = const Value.absent(),
    this.defaultVatRateBp = const Value.absent(),
    this.maxOfflineHours = const Value.absent(),
    this.databaseId = const Value.absent(),
    this.receiptHeader = const Value.absent(),
    this.receiptFooter = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CompanyCompanion.insert({
    required String id,
    required String code,
    required String legalName,
    required String tradeName,
    this.taxRegistrationNo = const Value.absent(),
    this.commercialRegisterNo = const Value.absent(),
    this.addressJson = const Value.absent(),
    this.status = const Value.absent(),
    this.currency = const Value.absent(),
    this.timezone = const Value.absent(),
    this.pricesIncludeVat = const Value.absent(),
    this.defaultVatRateBp = const Value.absent(),
    this.maxOfflineHours = const Value.absent(),
    this.databaseId = const Value.absent(),
    this.receiptHeader = const Value.absent(),
    this.receiptFooter = const Value.absent(),
    this.revision = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       code = Value(code),
       legalName = Value(legalName),
       tradeName = Value(tradeName),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<CompanyRow> custom({
    Expression<String>? id,
    Expression<String>? code,
    Expression<String>? legalName,
    Expression<String>? tradeName,
    Expression<String>? taxRegistrationNo,
    Expression<String>? commercialRegisterNo,
    Expression<String>? addressJson,
    Expression<String>? status,
    Expression<String>? currency,
    Expression<String>? timezone,
    Expression<bool>? pricesIncludeVat,
    Expression<int>? defaultVatRateBp,
    Expression<int>? maxOfflineHours,
    Expression<String>? databaseId,
    Expression<String>? receiptHeader,
    Expression<String>? receiptFooter,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (code != null) 'code': code,
      if (legalName != null) 'legal_name': legalName,
      if (tradeName != null) 'trade_name': tradeName,
      if (taxRegistrationNo != null) 'tax_registration_no': taxRegistrationNo,
      if (commercialRegisterNo != null)
        'commercial_register_no': commercialRegisterNo,
      if (addressJson != null) 'address_json': addressJson,
      if (status != null) 'status': status,
      if (currency != null) 'currency': currency,
      if (timezone != null) 'timezone': timezone,
      if (pricesIncludeVat != null) 'prices_include_vat': pricesIncludeVat,
      if (defaultVatRateBp != null) 'default_vat_rate_bp': defaultVatRateBp,
      if (maxOfflineHours != null) 'max_offline_hours': maxOfflineHours,
      if (databaseId != null) 'database_id': databaseId,
      if (receiptHeader != null) 'receipt_header': receiptHeader,
      if (receiptFooter != null) 'receipt_footer': receiptFooter,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CompanyCompanion copyWith({
    Value<String>? id,
    Value<String>? code,
    Value<String>? legalName,
    Value<String>? tradeName,
    Value<String?>? taxRegistrationNo,
    Value<String?>? commercialRegisterNo,
    Value<String?>? addressJson,
    Value<String>? status,
    Value<String>? currency,
    Value<String>? timezone,
    Value<bool>? pricesIncludeVat,
    Value<int>? defaultVatRateBp,
    Value<int>? maxOfflineHours,
    Value<String>? databaseId,
    Value<String?>? receiptHeader,
    Value<String?>? receiptFooter,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return CompanyCompanion(
      id: id ?? this.id,
      code: code ?? this.code,
      legalName: legalName ?? this.legalName,
      tradeName: tradeName ?? this.tradeName,
      taxRegistrationNo: taxRegistrationNo ?? this.taxRegistrationNo,
      commercialRegisterNo: commercialRegisterNo ?? this.commercialRegisterNo,
      addressJson: addressJson ?? this.addressJson,
      status: status ?? this.status,
      currency: currency ?? this.currency,
      timezone: timezone ?? this.timezone,
      pricesIncludeVat: pricesIncludeVat ?? this.pricesIncludeVat,
      defaultVatRateBp: defaultVatRateBp ?? this.defaultVatRateBp,
      maxOfflineHours: maxOfflineHours ?? this.maxOfflineHours,
      databaseId: databaseId ?? this.databaseId,
      receiptHeader: receiptHeader ?? this.receiptHeader,
      receiptFooter: receiptFooter ?? this.receiptFooter,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (legalName.present) {
      map['legal_name'] = Variable<String>(legalName.value);
    }
    if (tradeName.present) {
      map['trade_name'] = Variable<String>(tradeName.value);
    }
    if (taxRegistrationNo.present) {
      map['tax_registration_no'] = Variable<String>(taxRegistrationNo.value);
    }
    if (commercialRegisterNo.present) {
      map['commercial_register_no'] = Variable<String>(
        commercialRegisterNo.value,
      );
    }
    if (addressJson.present) {
      map['address_json'] = Variable<String>(addressJson.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (currency.present) {
      map['currency'] = Variable<String>(currency.value);
    }
    if (timezone.present) {
      map['timezone'] = Variable<String>(timezone.value);
    }
    if (pricesIncludeVat.present) {
      map['prices_include_vat'] = Variable<bool>(pricesIncludeVat.value);
    }
    if (defaultVatRateBp.present) {
      map['default_vat_rate_bp'] = Variable<int>(defaultVatRateBp.value);
    }
    if (maxOfflineHours.present) {
      map['max_offline_hours'] = Variable<int>(maxOfflineHours.value);
    }
    if (databaseId.present) {
      map['database_id'] = Variable<String>(databaseId.value);
    }
    if (receiptHeader.present) {
      map['receipt_header'] = Variable<String>(receiptHeader.value);
    }
    if (receiptFooter.present) {
      map['receipt_footer'] = Variable<String>(receiptFooter.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CompanyCompanion(')
          ..write('id: $id, ')
          ..write('code: $code, ')
          ..write('legalName: $legalName, ')
          ..write('tradeName: $tradeName, ')
          ..write('taxRegistrationNo: $taxRegistrationNo, ')
          ..write('commercialRegisterNo: $commercialRegisterNo, ')
          ..write('addressJson: $addressJson, ')
          ..write('status: $status, ')
          ..write('currency: $currency, ')
          ..write('timezone: $timezone, ')
          ..write('pricesIncludeVat: $pricesIncludeVat, ')
          ..write('defaultVatRateBp: $defaultVatRateBp, ')
          ..write('maxOfflineHours: $maxOfflineHours, ')
          ..write('databaseId: $databaseId, ')
          ..write('receiptHeader: $receiptHeader, ')
          ..write('receiptFooter: $receiptFooter, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $BranchesTable extends Branches
    with TableInfo<$BranchesTable, BranchRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BranchesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
    'code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('store'),
  );
  static const VerificationMeta _addressJsonMeta = const VerificationMeta(
    'addressJson',
  );
  @override
  late final GeneratedColumn<String> addressJson = GeneratedColumn<String>(
    'address_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _etaBranchIdMeta = const VerificationMeta(
    'etaBranchId',
  );
  @override
  late final GeneratedColumn<String> etaBranchId = GeneratedColumn<String>(
    'eta_branch_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _phoneMeta = const VerificationMeta('phone');
  @override
  late final GeneratedColumn<String> phone = GeneratedColumn<String>(
    'phone',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isActiveMeta = const VerificationMeta(
    'isActive',
  );
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
    'is_active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    code,
    kind,
    addressJson,
    etaBranchId,
    phone,
    isActive,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'branches';
  @override
  VerificationContext validateIntegrity(
    Insertable<BranchRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('code')) {
      context.handle(
        _codeMeta,
        code.isAcceptableOrUnknown(data['code']!, _codeMeta),
      );
    } else if (isInserting) {
      context.missing(_codeMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    }
    if (data.containsKey('address_json')) {
      context.handle(
        _addressJsonMeta,
        addressJson.isAcceptableOrUnknown(
          data['address_json']!,
          _addressJsonMeta,
        ),
      );
    }
    if (data.containsKey('eta_branch_id')) {
      context.handle(
        _etaBranchIdMeta,
        etaBranchId.isAcceptableOrUnknown(
          data['eta_branch_id']!,
          _etaBranchIdMeta,
        ),
      );
    }
    if (data.containsKey('phone')) {
      context.handle(
        _phoneMeta,
        phone.isAcceptableOrUnknown(data['phone']!, _phoneMeta),
      );
    }
    if (data.containsKey('is_active')) {
      context.handle(
        _isActiveMeta,
        isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  BranchRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BranchRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      code: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}code'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      addressJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}address_json'],
      ),
      etaBranchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}eta_branch_id'],
      ),
      phone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone'],
      ),
      isActive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_active'],
      )!,
    );
  }

  @override
  $BranchesTable createAlias(String alias) {
    return $BranchesTable(attachedDatabase, alias);
  }
}

class BranchRow extends DataClass implements Insertable<BranchRow> {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  final String id;

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  final int revision;

  /// Epoch milliseconds UTC.
  final int createdAt;

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  final int updatedAt;

  /// Tombstone timestamp (epoch ms UTC); null when active.
  final int? deletedAt;
  final String name;
  final String code;

  /// `store` (POS enabled) or `warehouse` (storage only).
  final String kind;
  final String? addressJson;
  final String? etaBranchId;
  final String? phone;
  final bool isActive;
  const BranchRow({
    required this.id,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    required this.name,
    required this.code,
    required this.kind,
    this.addressJson,
    this.etaBranchId,
    this.phone,
    required this.isActive,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['name'] = Variable<String>(name);
    map['code'] = Variable<String>(code);
    map['kind'] = Variable<String>(kind);
    if (!nullToAbsent || addressJson != null) {
      map['address_json'] = Variable<String>(addressJson);
    }
    if (!nullToAbsent || etaBranchId != null) {
      map['eta_branch_id'] = Variable<String>(etaBranchId);
    }
    if (!nullToAbsent || phone != null) {
      map['phone'] = Variable<String>(phone);
    }
    map['is_active'] = Variable<bool>(isActive);
    return map;
  }

  BranchesCompanion toCompanion(bool nullToAbsent) {
    return BranchesCompanion(
      id: Value(id),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      name: Value(name),
      code: Value(code),
      kind: Value(kind),
      addressJson: addressJson == null && nullToAbsent
          ? const Value.absent()
          : Value(addressJson),
      etaBranchId: etaBranchId == null && nullToAbsent
          ? const Value.absent()
          : Value(etaBranchId),
      phone: phone == null && nullToAbsent
          ? const Value.absent()
          : Value(phone),
      isActive: Value(isActive),
    );
  }

  factory BranchRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BranchRow(
      id: serializer.fromJson<String>(json['id']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      name: serializer.fromJson<String>(json['name']),
      code: serializer.fromJson<String>(json['code']),
      kind: serializer.fromJson<String>(json['kind']),
      addressJson: serializer.fromJson<String?>(json['addressJson']),
      etaBranchId: serializer.fromJson<String?>(json['etaBranchId']),
      phone: serializer.fromJson<String?>(json['phone']),
      isActive: serializer.fromJson<bool>(json['isActive']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'name': serializer.toJson<String>(name),
      'code': serializer.toJson<String>(code),
      'kind': serializer.toJson<String>(kind),
      'addressJson': serializer.toJson<String?>(addressJson),
      'etaBranchId': serializer.toJson<String?>(etaBranchId),
      'phone': serializer.toJson<String?>(phone),
      'isActive': serializer.toJson<bool>(isActive),
    };
  }

  BranchRow copyWith({
    String? id,
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    String? name,
    String? code,
    String? kind,
    Value<String?> addressJson = const Value.absent(),
    Value<String?> etaBranchId = const Value.absent(),
    Value<String?> phone = const Value.absent(),
    bool? isActive,
  }) => BranchRow(
    id: id ?? this.id,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    name: name ?? this.name,
    code: code ?? this.code,
    kind: kind ?? this.kind,
    addressJson: addressJson.present ? addressJson.value : this.addressJson,
    etaBranchId: etaBranchId.present ? etaBranchId.value : this.etaBranchId,
    phone: phone.present ? phone.value : this.phone,
    isActive: isActive ?? this.isActive,
  );
  BranchRow copyWithCompanion(BranchesCompanion data) {
    return BranchRow(
      id: data.id.present ? data.id.value : this.id,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      name: data.name.present ? data.name.value : this.name,
      code: data.code.present ? data.code.value : this.code,
      kind: data.kind.present ? data.kind.value : this.kind,
      addressJson: data.addressJson.present
          ? data.addressJson.value
          : this.addressJson,
      etaBranchId: data.etaBranchId.present
          ? data.etaBranchId.value
          : this.etaBranchId,
      phone: data.phone.present ? data.phone.value : this.phone,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BranchRow(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('code: $code, ')
          ..write('kind: $kind, ')
          ..write('addressJson: $addressJson, ')
          ..write('etaBranchId: $etaBranchId, ')
          ..write('phone: $phone, ')
          ..write('isActive: $isActive')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    code,
    kind,
    addressJson,
    etaBranchId,
    phone,
    isActive,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BranchRow &&
          other.id == this.id &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.name == this.name &&
          other.code == this.code &&
          other.kind == this.kind &&
          other.addressJson == this.addressJson &&
          other.etaBranchId == this.etaBranchId &&
          other.phone == this.phone &&
          other.isActive == this.isActive);
}

class BranchesCompanion extends UpdateCompanion<BranchRow> {
  final Value<String> id;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String> name;
  final Value<String> code;
  final Value<String> kind;
  final Value<String?> addressJson;
  final Value<String?> etaBranchId;
  final Value<String?> phone;
  final Value<bool> isActive;
  final Value<int> rowid;
  const BranchesCompanion({
    this.id = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.name = const Value.absent(),
    this.code = const Value.absent(),
    this.kind = const Value.absent(),
    this.addressJson = const Value.absent(),
    this.etaBranchId = const Value.absent(),
    this.phone = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BranchesCompanion.insert({
    required String id,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    required String name,
    required String code,
    this.kind = const Value.absent(),
    this.addressJson = const Value.absent(),
    this.etaBranchId = const Value.absent(),
    this.phone = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       name = Value(name),
       code = Value(code);
  static Insertable<BranchRow> custom({
    Expression<String>? id,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? name,
    Expression<String>? code,
    Expression<String>? kind,
    Expression<String>? addressJson,
    Expression<String>? etaBranchId,
    Expression<String>? phone,
    Expression<bool>? isActive,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (name != null) 'name': name,
      if (code != null) 'code': code,
      if (kind != null) 'kind': kind,
      if (addressJson != null) 'address_json': addressJson,
      if (etaBranchId != null) 'eta_branch_id': etaBranchId,
      if (phone != null) 'phone': phone,
      if (isActive != null) 'is_active': isActive,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BranchesCompanion copyWith({
    Value<String>? id,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String>? name,
    Value<String>? code,
    Value<String>? kind,
    Value<String?>? addressJson,
    Value<String?>? etaBranchId,
    Value<String?>? phone,
    Value<bool>? isActive,
    Value<int>? rowid,
  }) {
    return BranchesCompanion(
      id: id ?? this.id,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      name: name ?? this.name,
      code: code ?? this.code,
      kind: kind ?? this.kind,
      addressJson: addressJson ?? this.addressJson,
      etaBranchId: etaBranchId ?? this.etaBranchId,
      phone: phone ?? this.phone,
      isActive: isActive ?? this.isActive,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (code.present) {
      map['code'] = Variable<String>(code.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (addressJson.present) {
      map['address_json'] = Variable<String>(addressJson.value);
    }
    if (etaBranchId.present) {
      map['eta_branch_id'] = Variable<String>(etaBranchId.value);
    }
    if (phone.present) {
      map['phone'] = Variable<String>(phone.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BranchesCompanion(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('code: $code, ')
          ..write('kind: $kind, ')
          ..write('addressJson: $addressJson, ')
          ..write('etaBranchId: $etaBranchId, ')
          ..write('phone: $phone, ')
          ..write('isActive: $isActive, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RolesTable extends Roles with TableInfo<$RolesTable, RoleRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RolesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameEnMeta = const VerificationMeta('nameEn');
  @override
  late final GeneratedColumn<String> nameEn = GeneratedColumn<String>(
    'name_en',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isSystemMeta = const VerificationMeta(
    'isSystem',
  );
  @override
  late final GeneratedColumn<bool> isSystem = GeneratedColumn<bool>(
    'is_system',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_system" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _permissionsJsonMeta = const VerificationMeta(
    'permissionsJson',
  );
  @override
  late final GeneratedColumn<String> permissionsJson = GeneratedColumn<String>(
    'permissions_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _maxDiscountBpMeta = const VerificationMeta(
    'maxDiscountBp',
  );
  @override
  late final GeneratedColumn<int> maxDiscountBp = GeneratedColumn<int>(
    'max_discount_bp',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    nameEn,
    isSystem,
    permissionsJson,
    maxDiscountBp,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'roles';
  @override
  VerificationContext validateIntegrity(
    Insertable<RoleRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('name_en')) {
      context.handle(
        _nameEnMeta,
        nameEn.isAcceptableOrUnknown(data['name_en']!, _nameEnMeta),
      );
    }
    if (data.containsKey('is_system')) {
      context.handle(
        _isSystemMeta,
        isSystem.isAcceptableOrUnknown(data['is_system']!, _isSystemMeta),
      );
    }
    if (data.containsKey('permissions_json')) {
      context.handle(
        _permissionsJsonMeta,
        permissionsJson.isAcceptableOrUnknown(
          data['permissions_json']!,
          _permissionsJsonMeta,
        ),
      );
    }
    if (data.containsKey('max_discount_bp')) {
      context.handle(
        _maxDiscountBpMeta,
        maxDiscountBp.isAcceptableOrUnknown(
          data['max_discount_bp']!,
          _maxDiscountBpMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  RoleRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RoleRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      nameEn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_en'],
      ),
      isSystem: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_system'],
      )!,
      permissionsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}permissions_json'],
      )!,
      maxDiscountBp: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}max_discount_bp'],
      )!,
    );
  }

  @override
  $RolesTable createAlias(String alias) {
    return $RolesTable(attachedDatabase, alias);
  }
}

class RoleRow extends DataClass implements Insertable<RoleRow> {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  final String id;

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  final int revision;

  /// Epoch milliseconds UTC.
  final int createdAt;

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  final int updatedAt;

  /// Tombstone timestamp (epoch ms UTC); null when active.
  final int? deletedAt;
  final String name;
  final String? nameEn;
  final bool isSystem;
  final String permissionsJson;

  /// Maximum invoice discount without Manager PIN Override (`0..10000` bp).
  final int maxDiscountBp;
  const RoleRow({
    required this.id,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    required this.name,
    this.nameEn,
    required this.isSystem,
    required this.permissionsJson,
    required this.maxDiscountBp,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || nameEn != null) {
      map['name_en'] = Variable<String>(nameEn);
    }
    map['is_system'] = Variable<bool>(isSystem);
    map['permissions_json'] = Variable<String>(permissionsJson);
    map['max_discount_bp'] = Variable<int>(maxDiscountBp);
    return map;
  }

  RolesCompanion toCompanion(bool nullToAbsent) {
    return RolesCompanion(
      id: Value(id),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      name: Value(name),
      nameEn: nameEn == null && nullToAbsent
          ? const Value.absent()
          : Value(nameEn),
      isSystem: Value(isSystem),
      permissionsJson: Value(permissionsJson),
      maxDiscountBp: Value(maxDiscountBp),
    );
  }

  factory RoleRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RoleRow(
      id: serializer.fromJson<String>(json['id']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      name: serializer.fromJson<String>(json['name']),
      nameEn: serializer.fromJson<String?>(json['nameEn']),
      isSystem: serializer.fromJson<bool>(json['isSystem']),
      permissionsJson: serializer.fromJson<String>(json['permissionsJson']),
      maxDiscountBp: serializer.fromJson<int>(json['maxDiscountBp']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'name': serializer.toJson<String>(name),
      'nameEn': serializer.toJson<String?>(nameEn),
      'isSystem': serializer.toJson<bool>(isSystem),
      'permissionsJson': serializer.toJson<String>(permissionsJson),
      'maxDiscountBp': serializer.toJson<int>(maxDiscountBp),
    };
  }

  RoleRow copyWith({
    String? id,
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    String? name,
    Value<String?> nameEn = const Value.absent(),
    bool? isSystem,
    String? permissionsJson,
    int? maxDiscountBp,
  }) => RoleRow(
    id: id ?? this.id,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    name: name ?? this.name,
    nameEn: nameEn.present ? nameEn.value : this.nameEn,
    isSystem: isSystem ?? this.isSystem,
    permissionsJson: permissionsJson ?? this.permissionsJson,
    maxDiscountBp: maxDiscountBp ?? this.maxDiscountBp,
  );
  RoleRow copyWithCompanion(RolesCompanion data) {
    return RoleRow(
      id: data.id.present ? data.id.value : this.id,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      name: data.name.present ? data.name.value : this.name,
      nameEn: data.nameEn.present ? data.nameEn.value : this.nameEn,
      isSystem: data.isSystem.present ? data.isSystem.value : this.isSystem,
      permissionsJson: data.permissionsJson.present
          ? data.permissionsJson.value
          : this.permissionsJson,
      maxDiscountBp: data.maxDiscountBp.present
          ? data.maxDiscountBp.value
          : this.maxDiscountBp,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RoleRow(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('nameEn: $nameEn, ')
          ..write('isSystem: $isSystem, ')
          ..write('permissionsJson: $permissionsJson, ')
          ..write('maxDiscountBp: $maxDiscountBp')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    nameEn,
    isSystem,
    permissionsJson,
    maxDiscountBp,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RoleRow &&
          other.id == this.id &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.name == this.name &&
          other.nameEn == this.nameEn &&
          other.isSystem == this.isSystem &&
          other.permissionsJson == this.permissionsJson &&
          other.maxDiscountBp == this.maxDiscountBp);
}

class RolesCompanion extends UpdateCompanion<RoleRow> {
  final Value<String> id;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String> name;
  final Value<String?> nameEn;
  final Value<bool> isSystem;
  final Value<String> permissionsJson;
  final Value<int> maxDiscountBp;
  final Value<int> rowid;
  const RolesCompanion({
    this.id = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.name = const Value.absent(),
    this.nameEn = const Value.absent(),
    this.isSystem = const Value.absent(),
    this.permissionsJson = const Value.absent(),
    this.maxDiscountBp = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RolesCompanion.insert({
    required String id,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    required String name,
    this.nameEn = const Value.absent(),
    this.isSystem = const Value.absent(),
    this.permissionsJson = const Value.absent(),
    this.maxDiscountBp = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       name = Value(name);
  static Insertable<RoleRow> custom({
    Expression<String>? id,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? name,
    Expression<String>? nameEn,
    Expression<bool>? isSystem,
    Expression<String>? permissionsJson,
    Expression<int>? maxDiscountBp,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (name != null) 'name': name,
      if (nameEn != null) 'name_en': nameEn,
      if (isSystem != null) 'is_system': isSystem,
      if (permissionsJson != null) 'permissions_json': permissionsJson,
      if (maxDiscountBp != null) 'max_discount_bp': maxDiscountBp,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RolesCompanion copyWith({
    Value<String>? id,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String>? name,
    Value<String?>? nameEn,
    Value<bool>? isSystem,
    Value<String>? permissionsJson,
    Value<int>? maxDiscountBp,
    Value<int>? rowid,
  }) {
    return RolesCompanion(
      id: id ?? this.id,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      name: name ?? this.name,
      nameEn: nameEn ?? this.nameEn,
      isSystem: isSystem ?? this.isSystem,
      permissionsJson: permissionsJson ?? this.permissionsJson,
      maxDiscountBp: maxDiscountBp ?? this.maxDiscountBp,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (nameEn.present) {
      map['name_en'] = Variable<String>(nameEn.value);
    }
    if (isSystem.present) {
      map['is_system'] = Variable<bool>(isSystem.value);
    }
    if (permissionsJson.present) {
      map['permissions_json'] = Variable<String>(permissionsJson.value);
    }
    if (maxDiscountBp.present) {
      map['max_discount_bp'] = Variable<int>(maxDiscountBp.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RolesCompanion(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('nameEn: $nameEn, ')
          ..write('isSystem: $isSystem, ')
          ..write('permissionsJson: $permissionsJson, ')
          ..write('maxDiscountBp: $maxDiscountBp, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MembersTable extends Members with TableInfo<$MembersTable, MemberRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MembersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _uidMeta = const VerificationMeta('uid');
  @override
  late final GeneratedColumn<String> uid = GeneratedColumn<String>(
    'uid',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _phoneMeta = const VerificationMeta('phone');
  @override
  late final GeneratedColumn<String> phone = GeneratedColumn<String>(
    'phone',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _roleIdMeta = const VerificationMeta('roleId');
  @override
  late final GeneratedColumn<String> roleId = GeneratedColumn<String>(
    'role_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdsJsonMeta = const VerificationMeta(
    'branchIdsJson',
  );
  @override
  late final GeneratedColumn<String> branchIdsJson = GeneratedColumn<String>(
    'branch_ids_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _pinHashMeta = const VerificationMeta(
    'pinHash',
  );
  @override
  late final GeneratedColumn<String> pinHash = GeneratedColumn<String>(
    'pin_hash',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('active'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    uid,
    displayName,
    phone,
    roleId,
    branchIdsJson,
    pinHash,
    status,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'members';
  @override
  VerificationContext validateIntegrity(
    Insertable<MemberRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('uid')) {
      context.handle(
        _uidMeta,
        uid.isAcceptableOrUnknown(data['uid']!, _uidMeta),
      );
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('phone')) {
      context.handle(
        _phoneMeta,
        phone.isAcceptableOrUnknown(data['phone']!, _phoneMeta),
      );
    }
    if (data.containsKey('role_id')) {
      context.handle(
        _roleIdMeta,
        roleId.isAcceptableOrUnknown(data['role_id']!, _roleIdMeta),
      );
    } else if (isInserting) {
      context.missing(_roleIdMeta);
    }
    if (data.containsKey('branch_ids_json')) {
      context.handle(
        _branchIdsJsonMeta,
        branchIdsJson.isAcceptableOrUnknown(
          data['branch_ids_json']!,
          _branchIdsJsonMeta,
        ),
      );
    }
    if (data.containsKey('pin_hash')) {
      context.handle(
        _pinHashMeta,
        pinHash.isAcceptableOrUnknown(data['pin_hash']!, _pinHashMeta),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  MemberRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MemberRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      uid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uid'],
      ),
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      phone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone'],
      ),
      roleId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role_id'],
      )!,
      branchIdsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_ids_json'],
      )!,
      pinHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pin_hash'],
      ),
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
    );
  }

  @override
  $MembersTable createAlias(String alias) {
    return $MembersTable(attachedDatabase, alias);
  }
}

class MemberRow extends DataClass implements Insertable<MemberRow> {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  final String id;

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  final int revision;

  /// Epoch milliseconds UTC.
  final int createdAt;

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  final int updatedAt;

  /// Tombstone timestamp (epoch ms UTC); null when active.
  final int? deletedAt;
  final String? uid;
  final String displayName;
  final String? phone;
  final String roleId;

  /// JSON array of branch ULIDs; `[]` grants access to all branches.
  final String branchIdsJson;
  final String? pinHash;

  /// `invited | active | disabled`.
  final String status;
  const MemberRow({
    required this.id,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.uid,
    required this.displayName,
    this.phone,
    required this.roleId,
    required this.branchIdsJson,
    this.pinHash,
    required this.status,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    if (!nullToAbsent || uid != null) {
      map['uid'] = Variable<String>(uid);
    }
    map['display_name'] = Variable<String>(displayName);
    if (!nullToAbsent || phone != null) {
      map['phone'] = Variable<String>(phone);
    }
    map['role_id'] = Variable<String>(roleId);
    map['branch_ids_json'] = Variable<String>(branchIdsJson);
    if (!nullToAbsent || pinHash != null) {
      map['pin_hash'] = Variable<String>(pinHash);
    }
    map['status'] = Variable<String>(status);
    return map;
  }

  MembersCompanion toCompanion(bool nullToAbsent) {
    return MembersCompanion(
      id: Value(id),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      uid: uid == null && nullToAbsent ? const Value.absent() : Value(uid),
      displayName: Value(displayName),
      phone: phone == null && nullToAbsent
          ? const Value.absent()
          : Value(phone),
      roleId: Value(roleId),
      branchIdsJson: Value(branchIdsJson),
      pinHash: pinHash == null && nullToAbsent
          ? const Value.absent()
          : Value(pinHash),
      status: Value(status),
    );
  }

  factory MemberRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MemberRow(
      id: serializer.fromJson<String>(json['id']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      uid: serializer.fromJson<String?>(json['uid']),
      displayName: serializer.fromJson<String>(json['displayName']),
      phone: serializer.fromJson<String?>(json['phone']),
      roleId: serializer.fromJson<String>(json['roleId']),
      branchIdsJson: serializer.fromJson<String>(json['branchIdsJson']),
      pinHash: serializer.fromJson<String?>(json['pinHash']),
      status: serializer.fromJson<String>(json['status']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'uid': serializer.toJson<String?>(uid),
      'displayName': serializer.toJson<String>(displayName),
      'phone': serializer.toJson<String?>(phone),
      'roleId': serializer.toJson<String>(roleId),
      'branchIdsJson': serializer.toJson<String>(branchIdsJson),
      'pinHash': serializer.toJson<String?>(pinHash),
      'status': serializer.toJson<String>(status),
    };
  }

  MemberRow copyWith({
    String? id,
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    Value<String?> uid = const Value.absent(),
    String? displayName,
    Value<String?> phone = const Value.absent(),
    String? roleId,
    String? branchIdsJson,
    Value<String?> pinHash = const Value.absent(),
    String? status,
  }) => MemberRow(
    id: id ?? this.id,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    uid: uid.present ? uid.value : this.uid,
    displayName: displayName ?? this.displayName,
    phone: phone.present ? phone.value : this.phone,
    roleId: roleId ?? this.roleId,
    branchIdsJson: branchIdsJson ?? this.branchIdsJson,
    pinHash: pinHash.present ? pinHash.value : this.pinHash,
    status: status ?? this.status,
  );
  MemberRow copyWithCompanion(MembersCompanion data) {
    return MemberRow(
      id: data.id.present ? data.id.value : this.id,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      uid: data.uid.present ? data.uid.value : this.uid,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      phone: data.phone.present ? data.phone.value : this.phone,
      roleId: data.roleId.present ? data.roleId.value : this.roleId,
      branchIdsJson: data.branchIdsJson.present
          ? data.branchIdsJson.value
          : this.branchIdsJson,
      pinHash: data.pinHash.present ? data.pinHash.value : this.pinHash,
      status: data.status.present ? data.status.value : this.status,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MemberRow(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('uid: $uid, ')
          ..write('displayName: $displayName, ')
          ..write('phone: $phone, ')
          ..write('roleId: $roleId, ')
          ..write('branchIdsJson: $branchIdsJson, ')
          ..write('pinHash: $pinHash, ')
          ..write('status: $status')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    uid,
    displayName,
    phone,
    roleId,
    branchIdsJson,
    pinHash,
    status,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MemberRow &&
          other.id == this.id &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.uid == this.uid &&
          other.displayName == this.displayName &&
          other.phone == this.phone &&
          other.roleId == this.roleId &&
          other.branchIdsJson == this.branchIdsJson &&
          other.pinHash == this.pinHash &&
          other.status == this.status);
}

class MembersCompanion extends UpdateCompanion<MemberRow> {
  final Value<String> id;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String?> uid;
  final Value<String> displayName;
  final Value<String?> phone;
  final Value<String> roleId;
  final Value<String> branchIdsJson;
  final Value<String?> pinHash;
  final Value<String> status;
  final Value<int> rowid;
  const MembersCompanion({
    this.id = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.uid = const Value.absent(),
    this.displayName = const Value.absent(),
    this.phone = const Value.absent(),
    this.roleId = const Value.absent(),
    this.branchIdsJson = const Value.absent(),
    this.pinHash = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MembersCompanion.insert({
    required String id,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    this.uid = const Value.absent(),
    required String displayName,
    this.phone = const Value.absent(),
    required String roleId,
    this.branchIdsJson = const Value.absent(),
    this.pinHash = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       displayName = Value(displayName),
       roleId = Value(roleId);
  static Insertable<MemberRow> custom({
    Expression<String>? id,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? uid,
    Expression<String>? displayName,
    Expression<String>? phone,
    Expression<String>? roleId,
    Expression<String>? branchIdsJson,
    Expression<String>? pinHash,
    Expression<String>? status,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (uid != null) 'uid': uid,
      if (displayName != null) 'display_name': displayName,
      if (phone != null) 'phone': phone,
      if (roleId != null) 'role_id': roleId,
      if (branchIdsJson != null) 'branch_ids_json': branchIdsJson,
      if (pinHash != null) 'pin_hash': pinHash,
      if (status != null) 'status': status,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MembersCompanion copyWith({
    Value<String>? id,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String?>? uid,
    Value<String>? displayName,
    Value<String?>? phone,
    Value<String>? roleId,
    Value<String>? branchIdsJson,
    Value<String?>? pinHash,
    Value<String>? status,
    Value<int>? rowid,
  }) {
    return MembersCompanion(
      id: id ?? this.id,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      uid: uid ?? this.uid,
      displayName: displayName ?? this.displayName,
      phone: phone ?? this.phone,
      roleId: roleId ?? this.roleId,
      branchIdsJson: branchIdsJson ?? this.branchIdsJson,
      pinHash: pinHash ?? this.pinHash,
      status: status ?? this.status,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (uid.present) {
      map['uid'] = Variable<String>(uid.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (phone.present) {
      map['phone'] = Variable<String>(phone.value);
    }
    if (roleId.present) {
      map['role_id'] = Variable<String>(roleId.value);
    }
    if (branchIdsJson.present) {
      map['branch_ids_json'] = Variable<String>(branchIdsJson.value);
    }
    if (pinHash.present) {
      map['pin_hash'] = Variable<String>(pinHash.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MembersCompanion(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('uid: $uid, ')
          ..write('displayName: $displayName, ')
          ..write('phone: $phone, ')
          ..write('roleId: $roleId, ')
          ..write('branchIdsJson: $branchIdsJson, ')
          ..write('pinHash: $pinHash, ')
          ..write('status: $status, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PinLockoutsTable extends PinLockouts
    with TableInfo<$PinLockoutsTable, PinLockoutRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PinLockoutsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _memberIdMeta = const VerificationMeta(
    'memberId',
  );
  @override
  late final GeneratedColumn<String> memberId = GeneratedColumn<String>(
    'member_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _failedAttemptsMeta = const VerificationMeta(
    'failedAttempts',
  );
  @override
  late final GeneratedColumn<int> failedAttempts = GeneratedColumn<int>(
    'failed_attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lockedUntilMsMeta = const VerificationMeta(
    'lockedUntilMs',
  );
  @override
  late final GeneratedColumn<int> lockedUntilMs = GeneratedColumn<int>(
    'locked_until_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    memberId,
    failedAttempts,
    lockedUntilMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pin_lockouts';
  @override
  VerificationContext validateIntegrity(
    Insertable<PinLockoutRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('member_id')) {
      context.handle(
        _memberIdMeta,
        memberId.isAcceptableOrUnknown(data['member_id']!, _memberIdMeta),
      );
    } else if (isInserting) {
      context.missing(_memberIdMeta);
    }
    if (data.containsKey('failed_attempts')) {
      context.handle(
        _failedAttemptsMeta,
        failedAttempts.isAcceptableOrUnknown(
          data['failed_attempts']!,
          _failedAttemptsMeta,
        ),
      );
    }
    if (data.containsKey('locked_until_ms')) {
      context.handle(
        _lockedUntilMsMeta,
        lockedUntilMs.isAcceptableOrUnknown(
          data['locked_until_ms']!,
          _lockedUntilMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {memberId};
  @override
  PinLockoutRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PinLockoutRow(
      memberId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}member_id'],
      )!,
      failedAttempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}failed_attempts'],
      )!,
      lockedUntilMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}locked_until_ms'],
      ),
    );
  }

  @override
  $PinLockoutsTable createAlias(String alias) {
    return $PinLockoutsTable(attachedDatabase, alias);
  }
}

class PinLockoutRow extends DataClass implements Insertable<PinLockoutRow> {
  final String memberId;
  final int failedAttempts;
  final int? lockedUntilMs;
  const PinLockoutRow({
    required this.memberId,
    required this.failedAttempts,
    this.lockedUntilMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['member_id'] = Variable<String>(memberId);
    map['failed_attempts'] = Variable<int>(failedAttempts);
    if (!nullToAbsent || lockedUntilMs != null) {
      map['locked_until_ms'] = Variable<int>(lockedUntilMs);
    }
    return map;
  }

  PinLockoutsCompanion toCompanion(bool nullToAbsent) {
    return PinLockoutsCompanion(
      memberId: Value(memberId),
      failedAttempts: Value(failedAttempts),
      lockedUntilMs: lockedUntilMs == null && nullToAbsent
          ? const Value.absent()
          : Value(lockedUntilMs),
    );
  }

  factory PinLockoutRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PinLockoutRow(
      memberId: serializer.fromJson<String>(json['memberId']),
      failedAttempts: serializer.fromJson<int>(json['failedAttempts']),
      lockedUntilMs: serializer.fromJson<int?>(json['lockedUntilMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'memberId': serializer.toJson<String>(memberId),
      'failedAttempts': serializer.toJson<int>(failedAttempts),
      'lockedUntilMs': serializer.toJson<int?>(lockedUntilMs),
    };
  }

  PinLockoutRow copyWith({
    String? memberId,
    int? failedAttempts,
    Value<int?> lockedUntilMs = const Value.absent(),
  }) => PinLockoutRow(
    memberId: memberId ?? this.memberId,
    failedAttempts: failedAttempts ?? this.failedAttempts,
    lockedUntilMs: lockedUntilMs.present
        ? lockedUntilMs.value
        : this.lockedUntilMs,
  );
  PinLockoutRow copyWithCompanion(PinLockoutsCompanion data) {
    return PinLockoutRow(
      memberId: data.memberId.present ? data.memberId.value : this.memberId,
      failedAttempts: data.failedAttempts.present
          ? data.failedAttempts.value
          : this.failedAttempts,
      lockedUntilMs: data.lockedUntilMs.present
          ? data.lockedUntilMs.value
          : this.lockedUntilMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PinLockoutRow(')
          ..write('memberId: $memberId, ')
          ..write('failedAttempts: $failedAttempts, ')
          ..write('lockedUntilMs: $lockedUntilMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(memberId, failedAttempts, lockedUntilMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PinLockoutRow &&
          other.memberId == this.memberId &&
          other.failedAttempts == this.failedAttempts &&
          other.lockedUntilMs == this.lockedUntilMs);
}

class PinLockoutsCompanion extends UpdateCompanion<PinLockoutRow> {
  final Value<String> memberId;
  final Value<int> failedAttempts;
  final Value<int?> lockedUntilMs;
  final Value<int> rowid;
  const PinLockoutsCompanion({
    this.memberId = const Value.absent(),
    this.failedAttempts = const Value.absent(),
    this.lockedUntilMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PinLockoutsCompanion.insert({
    required String memberId,
    this.failedAttempts = const Value.absent(),
    this.lockedUntilMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : memberId = Value(memberId);
  static Insertable<PinLockoutRow> custom({
    Expression<String>? memberId,
    Expression<int>? failedAttempts,
    Expression<int>? lockedUntilMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (memberId != null) 'member_id': memberId,
      if (failedAttempts != null) 'failed_attempts': failedAttempts,
      if (lockedUntilMs != null) 'locked_until_ms': lockedUntilMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PinLockoutsCompanion copyWith({
    Value<String>? memberId,
    Value<int>? failedAttempts,
    Value<int?>? lockedUntilMs,
    Value<int>? rowid,
  }) {
    return PinLockoutsCompanion(
      memberId: memberId ?? this.memberId,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      lockedUntilMs: lockedUntilMs ?? this.lockedUntilMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (memberId.present) {
      map['member_id'] = Variable<String>(memberId.value);
    }
    if (failedAttempts.present) {
      map['failed_attempts'] = Variable<int>(failedAttempts.value);
    }
    if (lockedUntilMs.present) {
      map['locked_until_ms'] = Variable<int>(lockedUntilMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PinLockoutsCompanion(')
          ..write('memberId: $memberId, ')
          ..write('failedAttempts: $failedAttempts, ')
          ..write('lockedUntilMs: $lockedUntilMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SensitiveAuditLogsTable extends SensitiveAuditLogs
    with TableInfo<$SensitiveAuditLogsTable, SensitiveAuditLogRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SensitiveAuditLogsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceSeqMeta = const VerificationMeta(
    'deviceSeq',
  );
  @override
  late final GeneratedColumn<int> deviceSeq = GeneratedColumn<int>(
    'device_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceTimeMeta = const VerificationMeta(
    'deviceTime',
  );
  @override
  late final GeneratedColumn<int> deviceTime = GeneratedColumn<int>(
    'device_time',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _businessDayMeta = const VerificationMeta(
    'businessDay',
  );
  @override
  late final GeneratedColumn<String> businessDay = GeneratedColumn<String>(
    'business_day',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadHashMeta = const VerificationMeta(
    'payloadHash',
  );
  @override
  late final GeneratedColumn<String> payloadHash = GeneratedColumn<String>(
    'payload_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _syncedAtMeta = const VerificationMeta(
    'syncedAt',
  );
  @override
  late final GeneratedColumn<int> syncedAt = GeneratedColumn<int>(
    'synced_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _actionMeta = const VerificationMeta('action');
  @override
  late final GeneratedColumn<String> action = GeneratedColumn<String>(
    'action',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _permissionMeta = const VerificationMeta(
    'permission',
  );
  @override
  late final GeneratedColumn<String> permission = GeneratedColumn<String>(
    'permission',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actorMemberIdMeta = const VerificationMeta(
    'actorMemberId',
  );
  @override
  late final GeneratedColumn<String> actorMemberId = GeneratedColumn<String>(
    'actor_member_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actorNameMeta = const VerificationMeta(
    'actorName',
  );
  @override
  late final GeneratedColumn<String> actorName = GeneratedColumn<String>(
    'actor_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _approvedByMemberIdMeta =
      const VerificationMeta('approvedByMemberId');
  @override
  late final GeneratedColumn<String> approvedByMemberId =
      GeneratedColumn<String>(
        'approved_by_member_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _approvedByNameMeta = const VerificationMeta(
    'approvedByName',
  );
  @override
  late final GeneratedColumn<String> approvedByName = GeneratedColumn<String>(
    'approved_by_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _detailsJsonMeta = const VerificationMeta(
    'detailsJson',
  );
  @override
  late final GeneratedColumn<String> detailsJson = GeneratedColumn<String>(
    'details_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    action,
    permission,
    actorMemberId,
    actorName,
    approvedByMemberId,
    approvedByName,
    entityType,
    entityId,
    detailsJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sensitive_audit_logs';
  @override
  VerificationContext validateIntegrity(
    Insertable<SensitiveAuditLogRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('device_seq')) {
      context.handle(
        _deviceSeqMeta,
        deviceSeq.isAcceptableOrUnknown(data['device_seq']!, _deviceSeqMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceSeqMeta);
    }
    if (data.containsKey('device_time')) {
      context.handle(
        _deviceTimeMeta,
        deviceTime.isAcceptableOrUnknown(data['device_time']!, _deviceTimeMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceTimeMeta);
    }
    if (data.containsKey('business_day')) {
      context.handle(
        _businessDayMeta,
        businessDay.isAcceptableOrUnknown(
          data['business_day']!,
          _businessDayMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_businessDayMeta);
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    } else if (isInserting) {
      context.missing(_createdByMeta);
    }
    if (data.containsKey('payload_hash')) {
      context.handle(
        _payloadHashMeta,
        payloadHash.isAcceptableOrUnknown(
          data['payload_hash']!,
          _payloadHashMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadHashMeta);
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('synced_at')) {
      context.handle(
        _syncedAtMeta,
        syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta),
      );
    }
    if (data.containsKey('action')) {
      context.handle(
        _actionMeta,
        action.isAcceptableOrUnknown(data['action']!, _actionMeta),
      );
    } else if (isInserting) {
      context.missing(_actionMeta);
    }
    if (data.containsKey('permission')) {
      context.handle(
        _permissionMeta,
        permission.isAcceptableOrUnknown(data['permission']!, _permissionMeta),
      );
    } else if (isInserting) {
      context.missing(_permissionMeta);
    }
    if (data.containsKey('actor_member_id')) {
      context.handle(
        _actorMemberIdMeta,
        actorMemberId.isAcceptableOrUnknown(
          data['actor_member_id']!,
          _actorMemberIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_actorMemberIdMeta);
    }
    if (data.containsKey('actor_name')) {
      context.handle(
        _actorNameMeta,
        actorName.isAcceptableOrUnknown(data['actor_name']!, _actorNameMeta),
      );
    } else if (isInserting) {
      context.missing(_actorNameMeta);
    }
    if (data.containsKey('approved_by_member_id')) {
      context.handle(
        _approvedByMemberIdMeta,
        approvedByMemberId.isAcceptableOrUnknown(
          data['approved_by_member_id']!,
          _approvedByMemberIdMeta,
        ),
      );
    }
    if (data.containsKey('approved_by_name')) {
      context.handle(
        _approvedByNameMeta,
        approvedByName.isAcceptableOrUnknown(
          data['approved_by_name']!,
          _approvedByNameMeta,
        ),
      );
    }
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    }
    if (data.containsKey('details_json')) {
      context.handle(
        _detailsJsonMeta,
        detailsJson.isAcceptableOrUnknown(
          data['details_json']!,
          _detailsJsonMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SensitiveAuditLogRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SensitiveAuditLogRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      deviceSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_seq'],
      )!,
      deviceTime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_time'],
      )!,
      businessDay: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}business_day'],
      )!,
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      payloadHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_hash'],
      )!,
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      syncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at'],
      ),
      action: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}action'],
      )!,
      permission: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}permission'],
      )!,
      actorMemberId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}actor_member_id'],
      )!,
      actorName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}actor_name'],
      )!,
      approvedByMemberId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}approved_by_member_id'],
      ),
      approvedByName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}approved_by_name'],
      ),
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      ),
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      ),
      detailsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}details_json'],
      ),
    );
  }

  @override
  $SensitiveAuditLogsTable createAlias(String alias) {
    return $SensitiveAuditLogsTable(attachedDatabase, alias);
  }
}

class SensitiveAuditLogRow extends DataClass
    implements Insertable<SensitiveAuditLogRow> {
  /// Monotonic 26-char Crockford ULID minted at commit.
  final String id;
  final String branchId;
  final String deviceId;

  /// Outbox sequence number (`= sync_outbox.seq`).
  final int deviceSeq;

  /// Business timestamp (epoch ms UTC).
  final int deviceTime;

  /// `yyyyMMdd` business day in company timezone (`Africa/Cairo`).
  final String businessDay;

  /// Acting member ULID (`core-schema §1.6(b)`).
  final String createdBy;

  /// SHA-256 hex digest of canonical JSON (`hash_v1`).
  final String payloadHash;

  /// Local mirror of outbox status: `pending | synced | poison`.
  final String syncStatus;

  /// Server ACK timestamp (epoch ms UTC) once synced.
  final int? syncedAt;
  final String action;
  final String permission;
  final String actorMemberId;
  final String actorName;
  final String? approvedByMemberId;
  final String? approvedByName;
  final String? entityType;
  final String? entityId;
  final String? detailsJson;
  const SensitiveAuditLogRow({
    required this.id,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTime,
    required this.businessDay,
    required this.createdBy,
    required this.payloadHash,
    required this.syncStatus,
    this.syncedAt,
    required this.action,
    required this.permission,
    required this.actorMemberId,
    required this.actorName,
    this.approvedByMemberId,
    this.approvedByName,
    this.entityType,
    this.entityId,
    this.detailsJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    map['device_id'] = Variable<String>(deviceId);
    map['device_seq'] = Variable<int>(deviceSeq);
    map['device_time'] = Variable<int>(deviceTime);
    map['business_day'] = Variable<String>(businessDay);
    map['created_by'] = Variable<String>(createdBy);
    map['payload_hash'] = Variable<String>(payloadHash);
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<int>(syncedAt);
    }
    map['action'] = Variable<String>(action);
    map['permission'] = Variable<String>(permission);
    map['actor_member_id'] = Variable<String>(actorMemberId);
    map['actor_name'] = Variable<String>(actorName);
    if (!nullToAbsent || approvedByMemberId != null) {
      map['approved_by_member_id'] = Variable<String>(approvedByMemberId);
    }
    if (!nullToAbsent || approvedByName != null) {
      map['approved_by_name'] = Variable<String>(approvedByName);
    }
    if (!nullToAbsent || entityType != null) {
      map['entity_type'] = Variable<String>(entityType);
    }
    if (!nullToAbsent || entityId != null) {
      map['entity_id'] = Variable<String>(entityId);
    }
    if (!nullToAbsent || detailsJson != null) {
      map['details_json'] = Variable<String>(detailsJson);
    }
    return map;
  }

  SensitiveAuditLogsCompanion toCompanion(bool nullToAbsent) {
    return SensitiveAuditLogsCompanion(
      id: Value(id),
      branchId: Value(branchId),
      deviceId: Value(deviceId),
      deviceSeq: Value(deviceSeq),
      deviceTime: Value(deviceTime),
      businessDay: Value(businessDay),
      createdBy: Value(createdBy),
      payloadHash: Value(payloadHash),
      syncStatus: Value(syncStatus),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
      action: Value(action),
      permission: Value(permission),
      actorMemberId: Value(actorMemberId),
      actorName: Value(actorName),
      approvedByMemberId: approvedByMemberId == null && nullToAbsent
          ? const Value.absent()
          : Value(approvedByMemberId),
      approvedByName: approvedByName == null && nullToAbsent
          ? const Value.absent()
          : Value(approvedByName),
      entityType: entityType == null && nullToAbsent
          ? const Value.absent()
          : Value(entityType),
      entityId: entityId == null && nullToAbsent
          ? const Value.absent()
          : Value(entityId),
      detailsJson: detailsJson == null && nullToAbsent
          ? const Value.absent()
          : Value(detailsJson),
    );
  }

  factory SensitiveAuditLogRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SensitiveAuditLogRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      deviceSeq: serializer.fromJson<int>(json['deviceSeq']),
      deviceTime: serializer.fromJson<int>(json['deviceTime']),
      businessDay: serializer.fromJson<String>(json['businessDay']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      payloadHash: serializer.fromJson<String>(json['payloadHash']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      syncedAt: serializer.fromJson<int?>(json['syncedAt']),
      action: serializer.fromJson<String>(json['action']),
      permission: serializer.fromJson<String>(json['permission']),
      actorMemberId: serializer.fromJson<String>(json['actorMemberId']),
      actorName: serializer.fromJson<String>(json['actorName']),
      approvedByMemberId: serializer.fromJson<String?>(
        json['approvedByMemberId'],
      ),
      approvedByName: serializer.fromJson<String?>(json['approvedByName']),
      entityType: serializer.fromJson<String?>(json['entityType']),
      entityId: serializer.fromJson<String?>(json['entityId']),
      detailsJson: serializer.fromJson<String?>(json['detailsJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'deviceId': serializer.toJson<String>(deviceId),
      'deviceSeq': serializer.toJson<int>(deviceSeq),
      'deviceTime': serializer.toJson<int>(deviceTime),
      'businessDay': serializer.toJson<String>(businessDay),
      'createdBy': serializer.toJson<String>(createdBy),
      'payloadHash': serializer.toJson<String>(payloadHash),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'syncedAt': serializer.toJson<int?>(syncedAt),
      'action': serializer.toJson<String>(action),
      'permission': serializer.toJson<String>(permission),
      'actorMemberId': serializer.toJson<String>(actorMemberId),
      'actorName': serializer.toJson<String>(actorName),
      'approvedByMemberId': serializer.toJson<String?>(approvedByMemberId),
      'approvedByName': serializer.toJson<String?>(approvedByName),
      'entityType': serializer.toJson<String?>(entityType),
      'entityId': serializer.toJson<String?>(entityId),
      'detailsJson': serializer.toJson<String?>(detailsJson),
    };
  }

  SensitiveAuditLogRow copyWith({
    String? id,
    String? branchId,
    String? deviceId,
    int? deviceSeq,
    int? deviceTime,
    String? businessDay,
    String? createdBy,
    String? payloadHash,
    String? syncStatus,
    Value<int?> syncedAt = const Value.absent(),
    String? action,
    String? permission,
    String? actorMemberId,
    String? actorName,
    Value<String?> approvedByMemberId = const Value.absent(),
    Value<String?> approvedByName = const Value.absent(),
    Value<String?> entityType = const Value.absent(),
    Value<String?> entityId = const Value.absent(),
    Value<String?> detailsJson = const Value.absent(),
  }) => SensitiveAuditLogRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    deviceId: deviceId ?? this.deviceId,
    deviceSeq: deviceSeq ?? this.deviceSeq,
    deviceTime: deviceTime ?? this.deviceTime,
    businessDay: businessDay ?? this.businessDay,
    createdBy: createdBy ?? this.createdBy,
    payloadHash: payloadHash ?? this.payloadHash,
    syncStatus: syncStatus ?? this.syncStatus,
    syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
    action: action ?? this.action,
    permission: permission ?? this.permission,
    actorMemberId: actorMemberId ?? this.actorMemberId,
    actorName: actorName ?? this.actorName,
    approvedByMemberId: approvedByMemberId.present
        ? approvedByMemberId.value
        : this.approvedByMemberId,
    approvedByName: approvedByName.present
        ? approvedByName.value
        : this.approvedByName,
    entityType: entityType.present ? entityType.value : this.entityType,
    entityId: entityId.present ? entityId.value : this.entityId,
    detailsJson: detailsJson.present ? detailsJson.value : this.detailsJson,
  );
  SensitiveAuditLogRow copyWithCompanion(SensitiveAuditLogsCompanion data) {
    return SensitiveAuditLogRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      deviceSeq: data.deviceSeq.present ? data.deviceSeq.value : this.deviceSeq,
      deviceTime: data.deviceTime.present
          ? data.deviceTime.value
          : this.deviceTime,
      businessDay: data.businessDay.present
          ? data.businessDay.value
          : this.businessDay,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      payloadHash: data.payloadHash.present
          ? data.payloadHash.value
          : this.payloadHash,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
      action: data.action.present ? data.action.value : this.action,
      permission: data.permission.present
          ? data.permission.value
          : this.permission,
      actorMemberId: data.actorMemberId.present
          ? data.actorMemberId.value
          : this.actorMemberId,
      actorName: data.actorName.present ? data.actorName.value : this.actorName,
      approvedByMemberId: data.approvedByMemberId.present
          ? data.approvedByMemberId.value
          : this.approvedByMemberId,
      approvedByName: data.approvedByName.present
          ? data.approvedByName.value
          : this.approvedByName,
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      detailsJson: data.detailsJson.present
          ? data.detailsJson.value
          : this.detailsJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SensitiveAuditLogRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('action: $action, ')
          ..write('permission: $permission, ')
          ..write('actorMemberId: $actorMemberId, ')
          ..write('actorName: $actorName, ')
          ..write('approvedByMemberId: $approvedByMemberId, ')
          ..write('approvedByName: $approvedByName, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('detailsJson: $detailsJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    action,
    permission,
    actorMemberId,
    actorName,
    approvedByMemberId,
    approvedByName,
    entityType,
    entityId,
    detailsJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SensitiveAuditLogRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.deviceId == this.deviceId &&
          other.deviceSeq == this.deviceSeq &&
          other.deviceTime == this.deviceTime &&
          other.businessDay == this.businessDay &&
          other.createdBy == this.createdBy &&
          other.payloadHash == this.payloadHash &&
          other.syncStatus == this.syncStatus &&
          other.syncedAt == this.syncedAt &&
          other.action == this.action &&
          other.permission == this.permission &&
          other.actorMemberId == this.actorMemberId &&
          other.actorName == this.actorName &&
          other.approvedByMemberId == this.approvedByMemberId &&
          other.approvedByName == this.approvedByName &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.detailsJson == this.detailsJson);
}

class SensitiveAuditLogsCompanion
    extends UpdateCompanion<SensitiveAuditLogRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String> deviceId;
  final Value<int> deviceSeq;
  final Value<int> deviceTime;
  final Value<String> businessDay;
  final Value<String> createdBy;
  final Value<String> payloadHash;
  final Value<String> syncStatus;
  final Value<int?> syncedAt;
  final Value<String> action;
  final Value<String> permission;
  final Value<String> actorMemberId;
  final Value<String> actorName;
  final Value<String?> approvedByMemberId;
  final Value<String?> approvedByName;
  final Value<String?> entityType;
  final Value<String?> entityId;
  final Value<String?> detailsJson;
  final Value<int> rowid;
  const SensitiveAuditLogsCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.deviceSeq = const Value.absent(),
    this.deviceTime = const Value.absent(),
    this.businessDay = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.payloadHash = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.action = const Value.absent(),
    this.permission = const Value.absent(),
    this.actorMemberId = const Value.absent(),
    this.actorName = const Value.absent(),
    this.approvedByMemberId = const Value.absent(),
    this.approvedByName = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.detailsJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SensitiveAuditLogsCompanion.insert({
    required String id,
    required String branchId,
    required String deviceId,
    required int deviceSeq,
    required int deviceTime,
    required String businessDay,
    required String createdBy,
    required String payloadHash,
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    required String action,
    required String permission,
    required String actorMemberId,
    required String actorName,
    this.approvedByMemberId = const Value.absent(),
    this.approvedByName = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.detailsJson = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       deviceId = Value(deviceId),
       deviceSeq = Value(deviceSeq),
       deviceTime = Value(deviceTime),
       businessDay = Value(businessDay),
       createdBy = Value(createdBy),
       payloadHash = Value(payloadHash),
       action = Value(action),
       permission = Value(permission),
       actorMemberId = Value(actorMemberId),
       actorName = Value(actorName);
  static Insertable<SensitiveAuditLogRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? deviceId,
    Expression<int>? deviceSeq,
    Expression<int>? deviceTime,
    Expression<String>? businessDay,
    Expression<String>? createdBy,
    Expression<String>? payloadHash,
    Expression<String>? syncStatus,
    Expression<int>? syncedAt,
    Expression<String>? action,
    Expression<String>? permission,
    Expression<String>? actorMemberId,
    Expression<String>? actorName,
    Expression<String>? approvedByMemberId,
    Expression<String>? approvedByName,
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<String>? detailsJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (deviceId != null) 'device_id': deviceId,
      if (deviceSeq != null) 'device_seq': deviceSeq,
      if (deviceTime != null) 'device_time': deviceTime,
      if (businessDay != null) 'business_day': businessDay,
      if (createdBy != null) 'created_by': createdBy,
      if (payloadHash != null) 'payload_hash': payloadHash,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (action != null) 'action': action,
      if (permission != null) 'permission': permission,
      if (actorMemberId != null) 'actor_member_id': actorMemberId,
      if (actorName != null) 'actor_name': actorName,
      if (approvedByMemberId != null)
        'approved_by_member_id': approvedByMemberId,
      if (approvedByName != null) 'approved_by_name': approvedByName,
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (detailsJson != null) 'details_json': detailsJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SensitiveAuditLogsCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String>? deviceId,
    Value<int>? deviceSeq,
    Value<int>? deviceTime,
    Value<String>? businessDay,
    Value<String>? createdBy,
    Value<String>? payloadHash,
    Value<String>? syncStatus,
    Value<int?>? syncedAt,
    Value<String>? action,
    Value<String>? permission,
    Value<String>? actorMemberId,
    Value<String>? actorName,
    Value<String?>? approvedByMemberId,
    Value<String?>? approvedByName,
    Value<String?>? entityType,
    Value<String?>? entityId,
    Value<String?>? detailsJson,
    Value<int>? rowid,
  }) {
    return SensitiveAuditLogsCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      deviceId: deviceId ?? this.deviceId,
      deviceSeq: deviceSeq ?? this.deviceSeq,
      deviceTime: deviceTime ?? this.deviceTime,
      businessDay: businessDay ?? this.businessDay,
      createdBy: createdBy ?? this.createdBy,
      payloadHash: payloadHash ?? this.payloadHash,
      syncStatus: syncStatus ?? this.syncStatus,
      syncedAt: syncedAt ?? this.syncedAt,
      action: action ?? this.action,
      permission: permission ?? this.permission,
      actorMemberId: actorMemberId ?? this.actorMemberId,
      actorName: actorName ?? this.actorName,
      approvedByMemberId: approvedByMemberId ?? this.approvedByMemberId,
      approvedByName: approvedByName ?? this.approvedByName,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      detailsJson: detailsJson ?? this.detailsJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (deviceSeq.present) {
      map['device_seq'] = Variable<int>(deviceSeq.value);
    }
    if (deviceTime.present) {
      map['device_time'] = Variable<int>(deviceTime.value);
    }
    if (businessDay.present) {
      map['business_day'] = Variable<String>(businessDay.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (payloadHash.present) {
      map['payload_hash'] = Variable<String>(payloadHash.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<int>(syncedAt.value);
    }
    if (action.present) {
      map['action'] = Variable<String>(action.value);
    }
    if (permission.present) {
      map['permission'] = Variable<String>(permission.value);
    }
    if (actorMemberId.present) {
      map['actor_member_id'] = Variable<String>(actorMemberId.value);
    }
    if (actorName.present) {
      map['actor_name'] = Variable<String>(actorName.value);
    }
    if (approvedByMemberId.present) {
      map['approved_by_member_id'] = Variable<String>(approvedByMemberId.value);
    }
    if (approvedByName.present) {
      map['approved_by_name'] = Variable<String>(approvedByName.value);
    }
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (detailsJson.present) {
      map['details_json'] = Variable<String>(detailsJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SensitiveAuditLogsCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('action: $action, ')
          ..write('permission: $permission, ')
          ..write('actorMemberId: $actorMemberId, ')
          ..write('actorName: $actorName, ')
          ..write('approvedByMemberId: $approvedByMemberId, ')
          ..write('approvedByName: $approvedByName, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('detailsJson: $detailsJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CategoriesTable extends Categories
    with TableInfo<$CategoriesTable, CategoryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CategoriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _parentIdMeta = const VerificationMeta(
    'parentId',
  );
  @override
  late final GeneratedColumn<String> parentId = GeneratedColumn<String>(
    'parent_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isActiveMeta = const VerificationMeta(
    'isActive',
  );
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
    'is_active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    parentId,
    sortOrder,
    isActive,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'categories';
  @override
  VerificationContext validateIntegrity(
    Insertable<CategoryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('parent_id')) {
      context.handle(
        _parentIdMeta,
        parentId.isAcceptableOrUnknown(data['parent_id']!, _parentIdMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('is_active')) {
      context.handle(
        _isActiveMeta,
        isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CategoryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CategoryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      parentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parent_id'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      isActive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_active'],
      )!,
    );
  }

  @override
  $CategoriesTable createAlias(String alias) {
    return $CategoriesTable(attachedDatabase, alias);
  }
}

class CategoryRow extends DataClass implements Insertable<CategoryRow> {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  final String id;

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  final int revision;

  /// Epoch milliseconds UTC.
  final int createdAt;

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  final int updatedAt;

  /// Tombstone timestamp (epoch ms UTC); null when active.
  final int? deletedAt;
  final String name;
  final String? parentId;
  final int sortOrder;
  final bool isActive;
  const CategoryRow({
    required this.id,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    required this.name,
    this.parentId,
    required this.sortOrder,
    required this.isActive,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || parentId != null) {
      map['parent_id'] = Variable<String>(parentId);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    map['is_active'] = Variable<bool>(isActive);
    return map;
  }

  CategoriesCompanion toCompanion(bool nullToAbsent) {
    return CategoriesCompanion(
      id: Value(id),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      name: Value(name),
      parentId: parentId == null && nullToAbsent
          ? const Value.absent()
          : Value(parentId),
      sortOrder: Value(sortOrder),
      isActive: Value(isActive),
    );
  }

  factory CategoryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CategoryRow(
      id: serializer.fromJson<String>(json['id']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      name: serializer.fromJson<String>(json['name']),
      parentId: serializer.fromJson<String?>(json['parentId']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      isActive: serializer.fromJson<bool>(json['isActive']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'name': serializer.toJson<String>(name),
      'parentId': serializer.toJson<String?>(parentId),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'isActive': serializer.toJson<bool>(isActive),
    };
  }

  CategoryRow copyWith({
    String? id,
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    String? name,
    Value<String?> parentId = const Value.absent(),
    int? sortOrder,
    bool? isActive,
  }) => CategoryRow(
    id: id ?? this.id,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    name: name ?? this.name,
    parentId: parentId.present ? parentId.value : this.parentId,
    sortOrder: sortOrder ?? this.sortOrder,
    isActive: isActive ?? this.isActive,
  );
  CategoryRow copyWithCompanion(CategoriesCompanion data) {
    return CategoryRow(
      id: data.id.present ? data.id.value : this.id,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      name: data.name.present ? data.name.value : this.name,
      parentId: data.parentId.present ? data.parentId.value : this.parentId,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CategoryRow(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('parentId: $parentId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isActive: $isActive')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    parentId,
    sortOrder,
    isActive,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CategoryRow &&
          other.id == this.id &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.name == this.name &&
          other.parentId == this.parentId &&
          other.sortOrder == this.sortOrder &&
          other.isActive == this.isActive);
}

class CategoriesCompanion extends UpdateCompanion<CategoryRow> {
  final Value<String> id;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String> name;
  final Value<String?> parentId;
  final Value<int> sortOrder;
  final Value<bool> isActive;
  final Value<int> rowid;
  const CategoriesCompanion({
    this.id = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.name = const Value.absent(),
    this.parentId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CategoriesCompanion.insert({
    required String id,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    required String name,
    this.parentId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       name = Value(name);
  static Insertable<CategoryRow> custom({
    Expression<String>? id,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? name,
    Expression<String>? parentId,
    Expression<int>? sortOrder,
    Expression<bool>? isActive,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (name != null) 'name': name,
      if (parentId != null) 'parent_id': parentId,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (isActive != null) 'is_active': isActive,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CategoriesCompanion copyWith({
    Value<String>? id,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String>? name,
    Value<String?>? parentId,
    Value<int>? sortOrder,
    Value<bool>? isActive,
    Value<int>? rowid,
  }) {
    return CategoriesCompanion(
      id: id ?? this.id,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      name: name ?? this.name,
      parentId: parentId ?? this.parentId,
      sortOrder: sortOrder ?? this.sortOrder,
      isActive: isActive ?? this.isActive,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (parentId.present) {
      map['parent_id'] = Variable<String>(parentId.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CategoriesCompanion(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('parentId: $parentId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('isActive: $isActive, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $UnitsTable extends Units with TableInfo<$UnitsTable, UnitRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $UnitsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _etaUnitCodeMeta = const VerificationMeta(
    'etaUnitCode',
  );
  @override
  late final GeneratedColumn<String> etaUnitCode = GeneratedColumn<String>(
    'eta_unit_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _decimalsMeta = const VerificationMeta(
    'decimals',
  );
  @override
  late final GeneratedColumn<int> decimals = GeneratedColumn<int>(
    'decimals',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    etaUnitCode,
    decimals,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'units';
  @override
  VerificationContext validateIntegrity(
    Insertable<UnitRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('eta_unit_code')) {
      context.handle(
        _etaUnitCodeMeta,
        etaUnitCode.isAcceptableOrUnknown(
          data['eta_unit_code']!,
          _etaUnitCodeMeta,
        ),
      );
    }
    if (data.containsKey('decimals')) {
      context.handle(
        _decimalsMeta,
        decimals.isAcceptableOrUnknown(data['decimals']!, _decimalsMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  UnitRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return UnitRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      etaUnitCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}eta_unit_code'],
      ),
      decimals: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}decimals'],
      )!,
    );
  }

  @override
  $UnitsTable createAlias(String alias) {
    return $UnitsTable(attachedDatabase, alias);
  }
}

class UnitRow extends DataClass implements Insertable<UnitRow> {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  final String id;

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  final int revision;

  /// Epoch milliseconds UTC.
  final int createdAt;

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  final int updatedAt;

  /// Tombstone timestamp (epoch ms UTC); null when active.
  final int? deletedAt;
  final String name;
  final String? etaUnitCode;

  /// Allowed fractional decimals (`0` = integers only, up to `3`).
  final int decimals;
  const UnitRow({
    required this.id,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    required this.name,
    this.etaUnitCode,
    required this.decimals,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || etaUnitCode != null) {
      map['eta_unit_code'] = Variable<String>(etaUnitCode);
    }
    map['decimals'] = Variable<int>(decimals);
    return map;
  }

  UnitsCompanion toCompanion(bool nullToAbsent) {
    return UnitsCompanion(
      id: Value(id),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      name: Value(name),
      etaUnitCode: etaUnitCode == null && nullToAbsent
          ? const Value.absent()
          : Value(etaUnitCode),
      decimals: Value(decimals),
    );
  }

  factory UnitRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return UnitRow(
      id: serializer.fromJson<String>(json['id']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      name: serializer.fromJson<String>(json['name']),
      etaUnitCode: serializer.fromJson<String?>(json['etaUnitCode']),
      decimals: serializer.fromJson<int>(json['decimals']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'name': serializer.toJson<String>(name),
      'etaUnitCode': serializer.toJson<String?>(etaUnitCode),
      'decimals': serializer.toJson<int>(decimals),
    };
  }

  UnitRow copyWith({
    String? id,
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    String? name,
    Value<String?> etaUnitCode = const Value.absent(),
    int? decimals,
  }) => UnitRow(
    id: id ?? this.id,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    name: name ?? this.name,
    etaUnitCode: etaUnitCode.present ? etaUnitCode.value : this.etaUnitCode,
    decimals: decimals ?? this.decimals,
  );
  UnitRow copyWithCompanion(UnitsCompanion data) {
    return UnitRow(
      id: data.id.present ? data.id.value : this.id,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      name: data.name.present ? data.name.value : this.name,
      etaUnitCode: data.etaUnitCode.present
          ? data.etaUnitCode.value
          : this.etaUnitCode,
      decimals: data.decimals.present ? data.decimals.value : this.decimals,
    );
  }

  @override
  String toString() {
    return (StringBuffer('UnitRow(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('etaUnitCode: $etaUnitCode, ')
          ..write('decimals: $decimals')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    etaUnitCode,
    decimals,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is UnitRow &&
          other.id == this.id &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.name == this.name &&
          other.etaUnitCode == this.etaUnitCode &&
          other.decimals == this.decimals);
}

class UnitsCompanion extends UpdateCompanion<UnitRow> {
  final Value<String> id;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String> name;
  final Value<String?> etaUnitCode;
  final Value<int> decimals;
  final Value<int> rowid;
  const UnitsCompanion({
    this.id = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.name = const Value.absent(),
    this.etaUnitCode = const Value.absent(),
    this.decimals = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  UnitsCompanion.insert({
    required String id,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    required String name,
    this.etaUnitCode = const Value.absent(),
    this.decimals = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       name = Value(name);
  static Insertable<UnitRow> custom({
    Expression<String>? id,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? name,
    Expression<String>? etaUnitCode,
    Expression<int>? decimals,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (name != null) 'name': name,
      if (etaUnitCode != null) 'eta_unit_code': etaUnitCode,
      if (decimals != null) 'decimals': decimals,
      if (rowid != null) 'rowid': rowid,
    });
  }

  UnitsCompanion copyWith({
    Value<String>? id,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String>? name,
    Value<String?>? etaUnitCode,
    Value<int>? decimals,
    Value<int>? rowid,
  }) {
    return UnitsCompanion(
      id: id ?? this.id,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      name: name ?? this.name,
      etaUnitCode: etaUnitCode ?? this.etaUnitCode,
      decimals: decimals ?? this.decimals,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (etaUnitCode.present) {
      map['eta_unit_code'] = Variable<String>(etaUnitCode.value);
    }
    if (decimals.present) {
      map['decimals'] = Variable<int>(decimals.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('UnitsCompanion(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('etaUnitCode: $etaUnitCode, ')
          ..write('decimals: $decimals, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ProductsTable extends Products
    with TableInfo<$ProductsTable, ProductRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProductsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameEnMeta = const VerificationMeta('nameEn');
  @override
  late final GeneratedColumn<String> nameEn = GeneratedColumn<String>(
    'name_en',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _categoryIdMeta = const VerificationMeta(
    'categoryId',
  );
  @override
  late final GeneratedColumn<String> categoryId = GeneratedColumn<String>(
    'category_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _baseUnitIdMeta = const VerificationMeta(
    'baseUnitId',
  );
  @override
  late final GeneratedColumn<String> baseUnitId = GeneratedColumn<String>(
    'base_unit_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _skuMeta = const VerificationMeta('sku');
  @override
  late final GeneratedColumn<String> sku = GeneratedColumn<String>(
    'sku',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sellingPriceMeta = const VerificationMeta(
    'sellingPrice',
  );
  @override
  late final GeneratedColumn<int> sellingPrice = GeneratedColumn<int>(
    'selling_price',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _costPriceMeta = const VerificationMeta(
    'costPrice',
  );
  @override
  late final GeneratedColumn<int> costPrice = GeneratedColumn<int>(
    'cost_price',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _vatRateBpMeta = const VerificationMeta(
    'vatRateBp',
  );
  @override
  late final GeneratedColumn<int> vatRateBp = GeneratedColumn<int>(
    'vat_rate_bp',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _etaItemTypeMeta = const VerificationMeta(
    'etaItemType',
  );
  @override
  late final GeneratedColumn<String> etaItemType = GeneratedColumn<String>(
    'eta_item_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _etaItemCodeMeta = const VerificationMeta(
    'etaItemCode',
  );
  @override
  late final GeneratedColumn<String> etaItemCode = GeneratedColumn<String>(
    'eta_item_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _etaTaxTypeMeta = const VerificationMeta(
    'etaTaxType',
  );
  @override
  late final GeneratedColumn<String> etaTaxType = GeneratedColumn<String>(
    'eta_tax_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _etaTaxSubtypeMeta = const VerificationMeta(
    'etaTaxSubtype',
  );
  @override
  late final GeneratedColumn<String> etaTaxSubtype = GeneratedColumn<String>(
    'eta_tax_subtype',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _minStockMilliMeta = const VerificationMeta(
    'minStockMilli',
  );
  @override
  late final GeneratedColumn<int> minStockMilli = GeneratedColumn<int>(
    'min_stock_milli',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _trackStockMeta = const VerificationMeta(
    'trackStock',
  );
  @override
  late final GeneratedColumn<bool> trackStock = GeneratedColumn<bool>(
    'track_stock',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("track_stock" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _allowNegativeStockMeta =
      const VerificationMeta('allowNegativeStock');
  @override
  late final GeneratedColumn<bool> allowNegativeStock = GeneratedColumn<bool>(
    'allow_negative_stock',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("allow_negative_stock" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _isWeighedMeta = const VerificationMeta(
    'isWeighed',
  );
  @override
  late final GeneratedColumn<bool> isWeighed = GeneratedColumn<bool>(
    'is_weighed',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_weighed" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isActiveMeta = const VerificationMeta(
    'isActive',
  );
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
    'is_active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    nameEn,
    categoryId,
    baseUnitId,
    sku,
    sellingPrice,
    costPrice,
    vatRateBp,
    etaItemType,
    etaItemCode,
    etaTaxType,
    etaTaxSubtype,
    minStockMilli,
    trackStock,
    allowNegativeStock,
    isWeighed,
    isActive,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'products';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProductRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('name_en')) {
      context.handle(
        _nameEnMeta,
        nameEn.isAcceptableOrUnknown(data['name_en']!, _nameEnMeta),
      );
    }
    if (data.containsKey('category_id')) {
      context.handle(
        _categoryIdMeta,
        categoryId.isAcceptableOrUnknown(data['category_id']!, _categoryIdMeta),
      );
    }
    if (data.containsKey('base_unit_id')) {
      context.handle(
        _baseUnitIdMeta,
        baseUnitId.isAcceptableOrUnknown(
          data['base_unit_id']!,
          _baseUnitIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_baseUnitIdMeta);
    }
    if (data.containsKey('sku')) {
      context.handle(
        _skuMeta,
        sku.isAcceptableOrUnknown(data['sku']!, _skuMeta),
      );
    }
    if (data.containsKey('selling_price')) {
      context.handle(
        _sellingPriceMeta,
        sellingPrice.isAcceptableOrUnknown(
          data['selling_price']!,
          _sellingPriceMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sellingPriceMeta);
    }
    if (data.containsKey('cost_price')) {
      context.handle(
        _costPriceMeta,
        costPrice.isAcceptableOrUnknown(data['cost_price']!, _costPriceMeta),
      );
    }
    if (data.containsKey('vat_rate_bp')) {
      context.handle(
        _vatRateBpMeta,
        vatRateBp.isAcceptableOrUnknown(data['vat_rate_bp']!, _vatRateBpMeta),
      );
    }
    if (data.containsKey('eta_item_type')) {
      context.handle(
        _etaItemTypeMeta,
        etaItemType.isAcceptableOrUnknown(
          data['eta_item_type']!,
          _etaItemTypeMeta,
        ),
      );
    }
    if (data.containsKey('eta_item_code')) {
      context.handle(
        _etaItemCodeMeta,
        etaItemCode.isAcceptableOrUnknown(
          data['eta_item_code']!,
          _etaItemCodeMeta,
        ),
      );
    }
    if (data.containsKey('eta_tax_type')) {
      context.handle(
        _etaTaxTypeMeta,
        etaTaxType.isAcceptableOrUnknown(
          data['eta_tax_type']!,
          _etaTaxTypeMeta,
        ),
      );
    }
    if (data.containsKey('eta_tax_subtype')) {
      context.handle(
        _etaTaxSubtypeMeta,
        etaTaxSubtype.isAcceptableOrUnknown(
          data['eta_tax_subtype']!,
          _etaTaxSubtypeMeta,
        ),
      );
    }
    if (data.containsKey('min_stock_milli')) {
      context.handle(
        _minStockMilliMeta,
        minStockMilli.isAcceptableOrUnknown(
          data['min_stock_milli']!,
          _minStockMilliMeta,
        ),
      );
    }
    if (data.containsKey('track_stock')) {
      context.handle(
        _trackStockMeta,
        trackStock.isAcceptableOrUnknown(data['track_stock']!, _trackStockMeta),
      );
    }
    if (data.containsKey('allow_negative_stock')) {
      context.handle(
        _allowNegativeStockMeta,
        allowNegativeStock.isAcceptableOrUnknown(
          data['allow_negative_stock']!,
          _allowNegativeStockMeta,
        ),
      );
    }
    if (data.containsKey('is_weighed')) {
      context.handle(
        _isWeighedMeta,
        isWeighed.isAcceptableOrUnknown(data['is_weighed']!, _isWeighedMeta),
      );
    }
    if (data.containsKey('is_active')) {
      context.handle(
        _isActiveMeta,
        isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ProductRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProductRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      nameEn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_en'],
      ),
      categoryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category_id'],
      ),
      baseUnitId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}base_unit_id'],
      )!,
      sku: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sku'],
      ),
      sellingPrice: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}selling_price'],
      )!,
      costPrice: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cost_price'],
      )!,
      vatRateBp: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}vat_rate_bp'],
      ),
      etaItemType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}eta_item_type'],
      ),
      etaItemCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}eta_item_code'],
      ),
      etaTaxType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}eta_tax_type'],
      ),
      etaTaxSubtype: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}eta_tax_subtype'],
      ),
      minStockMilli: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}min_stock_milli'],
      )!,
      trackStock: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}track_stock'],
      )!,
      allowNegativeStock: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}allow_negative_stock'],
      )!,
      isWeighed: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_weighed'],
      )!,
      isActive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_active'],
      )!,
    );
  }

  @override
  $ProductsTable createAlias(String alias) {
    return $ProductsTable(attachedDatabase, alias);
  }
}

class ProductRow extends DataClass implements Insertable<ProductRow> {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  final String id;

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  final int revision;

  /// Epoch milliseconds UTC.
  final int createdAt;

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  final int updatedAt;

  /// Tombstone timestamp (epoch ms UTC); null when active.
  final int? deletedAt;
  final String name;
  final String? nameEn;
  final String? categoryId;
  final String baseUnitId;
  final String? sku;

  /// Default company selling price in piastres per base unit.
  final int sellingPrice;

  /// Weighted-average cost in piastres per base unit (server-computed).
  final int costPrice;

  /// Optional per-product VAT override in basis points; null = company default.
  final int? vatRateBp;
  final String? etaItemType;
  final String? etaItemCode;
  final String? etaTaxType;
  final String? etaTaxSubtype;

  /// Low-stock alert threshold in thousandths of the base unit (`*Milli`).
  final int minStockMilli;
  final bool trackStock;
  final bool allowNegativeStock;
  final bool isWeighed;
  final bool isActive;
  const ProductRow({
    required this.id,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    required this.name,
    this.nameEn,
    this.categoryId,
    required this.baseUnitId,
    this.sku,
    required this.sellingPrice,
    required this.costPrice,
    this.vatRateBp,
    this.etaItemType,
    this.etaItemCode,
    this.etaTaxType,
    this.etaTaxSubtype,
    required this.minStockMilli,
    required this.trackStock,
    required this.allowNegativeStock,
    required this.isWeighed,
    required this.isActive,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || nameEn != null) {
      map['name_en'] = Variable<String>(nameEn);
    }
    if (!nullToAbsent || categoryId != null) {
      map['category_id'] = Variable<String>(categoryId);
    }
    map['base_unit_id'] = Variable<String>(baseUnitId);
    if (!nullToAbsent || sku != null) {
      map['sku'] = Variable<String>(sku);
    }
    map['selling_price'] = Variable<int>(sellingPrice);
    map['cost_price'] = Variable<int>(costPrice);
    if (!nullToAbsent || vatRateBp != null) {
      map['vat_rate_bp'] = Variable<int>(vatRateBp);
    }
    if (!nullToAbsent || etaItemType != null) {
      map['eta_item_type'] = Variable<String>(etaItemType);
    }
    if (!nullToAbsent || etaItemCode != null) {
      map['eta_item_code'] = Variable<String>(etaItemCode);
    }
    if (!nullToAbsent || etaTaxType != null) {
      map['eta_tax_type'] = Variable<String>(etaTaxType);
    }
    if (!nullToAbsent || etaTaxSubtype != null) {
      map['eta_tax_subtype'] = Variable<String>(etaTaxSubtype);
    }
    map['min_stock_milli'] = Variable<int>(minStockMilli);
    map['track_stock'] = Variable<bool>(trackStock);
    map['allow_negative_stock'] = Variable<bool>(allowNegativeStock);
    map['is_weighed'] = Variable<bool>(isWeighed);
    map['is_active'] = Variable<bool>(isActive);
    return map;
  }

  ProductsCompanion toCompanion(bool nullToAbsent) {
    return ProductsCompanion(
      id: Value(id),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      name: Value(name),
      nameEn: nameEn == null && nullToAbsent
          ? const Value.absent()
          : Value(nameEn),
      categoryId: categoryId == null && nullToAbsent
          ? const Value.absent()
          : Value(categoryId),
      baseUnitId: Value(baseUnitId),
      sku: sku == null && nullToAbsent ? const Value.absent() : Value(sku),
      sellingPrice: Value(sellingPrice),
      costPrice: Value(costPrice),
      vatRateBp: vatRateBp == null && nullToAbsent
          ? const Value.absent()
          : Value(vatRateBp),
      etaItemType: etaItemType == null && nullToAbsent
          ? const Value.absent()
          : Value(etaItemType),
      etaItemCode: etaItemCode == null && nullToAbsent
          ? const Value.absent()
          : Value(etaItemCode),
      etaTaxType: etaTaxType == null && nullToAbsent
          ? const Value.absent()
          : Value(etaTaxType),
      etaTaxSubtype: etaTaxSubtype == null && nullToAbsent
          ? const Value.absent()
          : Value(etaTaxSubtype),
      minStockMilli: Value(minStockMilli),
      trackStock: Value(trackStock),
      allowNegativeStock: Value(allowNegativeStock),
      isWeighed: Value(isWeighed),
      isActive: Value(isActive),
    );
  }

  factory ProductRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProductRow(
      id: serializer.fromJson<String>(json['id']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      name: serializer.fromJson<String>(json['name']),
      nameEn: serializer.fromJson<String?>(json['nameEn']),
      categoryId: serializer.fromJson<String?>(json['categoryId']),
      baseUnitId: serializer.fromJson<String>(json['baseUnitId']),
      sku: serializer.fromJson<String?>(json['sku']),
      sellingPrice: serializer.fromJson<int>(json['sellingPrice']),
      costPrice: serializer.fromJson<int>(json['costPrice']),
      vatRateBp: serializer.fromJson<int?>(json['vatRateBp']),
      etaItemType: serializer.fromJson<String?>(json['etaItemType']),
      etaItemCode: serializer.fromJson<String?>(json['etaItemCode']),
      etaTaxType: serializer.fromJson<String?>(json['etaTaxType']),
      etaTaxSubtype: serializer.fromJson<String?>(json['etaTaxSubtype']),
      minStockMilli: serializer.fromJson<int>(json['minStockMilli']),
      trackStock: serializer.fromJson<bool>(json['trackStock']),
      allowNegativeStock: serializer.fromJson<bool>(json['allowNegativeStock']),
      isWeighed: serializer.fromJson<bool>(json['isWeighed']),
      isActive: serializer.fromJson<bool>(json['isActive']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'name': serializer.toJson<String>(name),
      'nameEn': serializer.toJson<String?>(nameEn),
      'categoryId': serializer.toJson<String?>(categoryId),
      'baseUnitId': serializer.toJson<String>(baseUnitId),
      'sku': serializer.toJson<String?>(sku),
      'sellingPrice': serializer.toJson<int>(sellingPrice),
      'costPrice': serializer.toJson<int>(costPrice),
      'vatRateBp': serializer.toJson<int?>(vatRateBp),
      'etaItemType': serializer.toJson<String?>(etaItemType),
      'etaItemCode': serializer.toJson<String?>(etaItemCode),
      'etaTaxType': serializer.toJson<String?>(etaTaxType),
      'etaTaxSubtype': serializer.toJson<String?>(etaTaxSubtype),
      'minStockMilli': serializer.toJson<int>(minStockMilli),
      'trackStock': serializer.toJson<bool>(trackStock),
      'allowNegativeStock': serializer.toJson<bool>(allowNegativeStock),
      'isWeighed': serializer.toJson<bool>(isWeighed),
      'isActive': serializer.toJson<bool>(isActive),
    };
  }

  ProductRow copyWith({
    String? id,
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    String? name,
    Value<String?> nameEn = const Value.absent(),
    Value<String?> categoryId = const Value.absent(),
    String? baseUnitId,
    Value<String?> sku = const Value.absent(),
    int? sellingPrice,
    int? costPrice,
    Value<int?> vatRateBp = const Value.absent(),
    Value<String?> etaItemType = const Value.absent(),
    Value<String?> etaItemCode = const Value.absent(),
    Value<String?> etaTaxType = const Value.absent(),
    Value<String?> etaTaxSubtype = const Value.absent(),
    int? minStockMilli,
    bool? trackStock,
    bool? allowNegativeStock,
    bool? isWeighed,
    bool? isActive,
  }) => ProductRow(
    id: id ?? this.id,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    name: name ?? this.name,
    nameEn: nameEn.present ? nameEn.value : this.nameEn,
    categoryId: categoryId.present ? categoryId.value : this.categoryId,
    baseUnitId: baseUnitId ?? this.baseUnitId,
    sku: sku.present ? sku.value : this.sku,
    sellingPrice: sellingPrice ?? this.sellingPrice,
    costPrice: costPrice ?? this.costPrice,
    vatRateBp: vatRateBp.present ? vatRateBp.value : this.vatRateBp,
    etaItemType: etaItemType.present ? etaItemType.value : this.etaItemType,
    etaItemCode: etaItemCode.present ? etaItemCode.value : this.etaItemCode,
    etaTaxType: etaTaxType.present ? etaTaxType.value : this.etaTaxType,
    etaTaxSubtype: etaTaxSubtype.present
        ? etaTaxSubtype.value
        : this.etaTaxSubtype,
    minStockMilli: minStockMilli ?? this.minStockMilli,
    trackStock: trackStock ?? this.trackStock,
    allowNegativeStock: allowNegativeStock ?? this.allowNegativeStock,
    isWeighed: isWeighed ?? this.isWeighed,
    isActive: isActive ?? this.isActive,
  );
  ProductRow copyWithCompanion(ProductsCompanion data) {
    return ProductRow(
      id: data.id.present ? data.id.value : this.id,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      name: data.name.present ? data.name.value : this.name,
      nameEn: data.nameEn.present ? data.nameEn.value : this.nameEn,
      categoryId: data.categoryId.present
          ? data.categoryId.value
          : this.categoryId,
      baseUnitId: data.baseUnitId.present
          ? data.baseUnitId.value
          : this.baseUnitId,
      sku: data.sku.present ? data.sku.value : this.sku,
      sellingPrice: data.sellingPrice.present
          ? data.sellingPrice.value
          : this.sellingPrice,
      costPrice: data.costPrice.present ? data.costPrice.value : this.costPrice,
      vatRateBp: data.vatRateBp.present ? data.vatRateBp.value : this.vatRateBp,
      etaItemType: data.etaItemType.present
          ? data.etaItemType.value
          : this.etaItemType,
      etaItemCode: data.etaItemCode.present
          ? data.etaItemCode.value
          : this.etaItemCode,
      etaTaxType: data.etaTaxType.present
          ? data.etaTaxType.value
          : this.etaTaxType,
      etaTaxSubtype: data.etaTaxSubtype.present
          ? data.etaTaxSubtype.value
          : this.etaTaxSubtype,
      minStockMilli: data.minStockMilli.present
          ? data.minStockMilli.value
          : this.minStockMilli,
      trackStock: data.trackStock.present
          ? data.trackStock.value
          : this.trackStock,
      allowNegativeStock: data.allowNegativeStock.present
          ? data.allowNegativeStock.value
          : this.allowNegativeStock,
      isWeighed: data.isWeighed.present ? data.isWeighed.value : this.isWeighed,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProductRow(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('nameEn: $nameEn, ')
          ..write('categoryId: $categoryId, ')
          ..write('baseUnitId: $baseUnitId, ')
          ..write('sku: $sku, ')
          ..write('sellingPrice: $sellingPrice, ')
          ..write('costPrice: $costPrice, ')
          ..write('vatRateBp: $vatRateBp, ')
          ..write('etaItemType: $etaItemType, ')
          ..write('etaItemCode: $etaItemCode, ')
          ..write('etaTaxType: $etaTaxType, ')
          ..write('etaTaxSubtype: $etaTaxSubtype, ')
          ..write('minStockMilli: $minStockMilli, ')
          ..write('trackStock: $trackStock, ')
          ..write('allowNegativeStock: $allowNegativeStock, ')
          ..write('isWeighed: $isWeighed, ')
          ..write('isActive: $isActive')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    nameEn,
    categoryId,
    baseUnitId,
    sku,
    sellingPrice,
    costPrice,
    vatRateBp,
    etaItemType,
    etaItemCode,
    etaTaxType,
    etaTaxSubtype,
    minStockMilli,
    trackStock,
    allowNegativeStock,
    isWeighed,
    isActive,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProductRow &&
          other.id == this.id &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.name == this.name &&
          other.nameEn == this.nameEn &&
          other.categoryId == this.categoryId &&
          other.baseUnitId == this.baseUnitId &&
          other.sku == this.sku &&
          other.sellingPrice == this.sellingPrice &&
          other.costPrice == this.costPrice &&
          other.vatRateBp == this.vatRateBp &&
          other.etaItemType == this.etaItemType &&
          other.etaItemCode == this.etaItemCode &&
          other.etaTaxType == this.etaTaxType &&
          other.etaTaxSubtype == this.etaTaxSubtype &&
          other.minStockMilli == this.minStockMilli &&
          other.trackStock == this.trackStock &&
          other.allowNegativeStock == this.allowNegativeStock &&
          other.isWeighed == this.isWeighed &&
          other.isActive == this.isActive);
}

class ProductsCompanion extends UpdateCompanion<ProductRow> {
  final Value<String> id;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String> name;
  final Value<String?> nameEn;
  final Value<String?> categoryId;
  final Value<String> baseUnitId;
  final Value<String?> sku;
  final Value<int> sellingPrice;
  final Value<int> costPrice;
  final Value<int?> vatRateBp;
  final Value<String?> etaItemType;
  final Value<String?> etaItemCode;
  final Value<String?> etaTaxType;
  final Value<String?> etaTaxSubtype;
  final Value<int> minStockMilli;
  final Value<bool> trackStock;
  final Value<bool> allowNegativeStock;
  final Value<bool> isWeighed;
  final Value<bool> isActive;
  final Value<int> rowid;
  const ProductsCompanion({
    this.id = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.name = const Value.absent(),
    this.nameEn = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.baseUnitId = const Value.absent(),
    this.sku = const Value.absent(),
    this.sellingPrice = const Value.absent(),
    this.costPrice = const Value.absent(),
    this.vatRateBp = const Value.absent(),
    this.etaItemType = const Value.absent(),
    this.etaItemCode = const Value.absent(),
    this.etaTaxType = const Value.absent(),
    this.etaTaxSubtype = const Value.absent(),
    this.minStockMilli = const Value.absent(),
    this.trackStock = const Value.absent(),
    this.allowNegativeStock = const Value.absent(),
    this.isWeighed = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProductsCompanion.insert({
    required String id,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    required String name,
    this.nameEn = const Value.absent(),
    this.categoryId = const Value.absent(),
    required String baseUnitId,
    this.sku = const Value.absent(),
    required int sellingPrice,
    this.costPrice = const Value.absent(),
    this.vatRateBp = const Value.absent(),
    this.etaItemType = const Value.absent(),
    this.etaItemCode = const Value.absent(),
    this.etaTaxType = const Value.absent(),
    this.etaTaxSubtype = const Value.absent(),
    this.minStockMilli = const Value.absent(),
    this.trackStock = const Value.absent(),
    this.allowNegativeStock = const Value.absent(),
    this.isWeighed = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       name = Value(name),
       baseUnitId = Value(baseUnitId),
       sellingPrice = Value(sellingPrice);
  static Insertable<ProductRow> custom({
    Expression<String>? id,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? name,
    Expression<String>? nameEn,
    Expression<String>? categoryId,
    Expression<String>? baseUnitId,
    Expression<String>? sku,
    Expression<int>? sellingPrice,
    Expression<int>? costPrice,
    Expression<int>? vatRateBp,
    Expression<String>? etaItemType,
    Expression<String>? etaItemCode,
    Expression<String>? etaTaxType,
    Expression<String>? etaTaxSubtype,
    Expression<int>? minStockMilli,
    Expression<bool>? trackStock,
    Expression<bool>? allowNegativeStock,
    Expression<bool>? isWeighed,
    Expression<bool>? isActive,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (name != null) 'name': name,
      if (nameEn != null) 'name_en': nameEn,
      if (categoryId != null) 'category_id': categoryId,
      if (baseUnitId != null) 'base_unit_id': baseUnitId,
      if (sku != null) 'sku': sku,
      if (sellingPrice != null) 'selling_price': sellingPrice,
      if (costPrice != null) 'cost_price': costPrice,
      if (vatRateBp != null) 'vat_rate_bp': vatRateBp,
      if (etaItemType != null) 'eta_item_type': etaItemType,
      if (etaItemCode != null) 'eta_item_code': etaItemCode,
      if (etaTaxType != null) 'eta_tax_type': etaTaxType,
      if (etaTaxSubtype != null) 'eta_tax_subtype': etaTaxSubtype,
      if (minStockMilli != null) 'min_stock_milli': minStockMilli,
      if (trackStock != null) 'track_stock': trackStock,
      if (allowNegativeStock != null)
        'allow_negative_stock': allowNegativeStock,
      if (isWeighed != null) 'is_weighed': isWeighed,
      if (isActive != null) 'is_active': isActive,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProductsCompanion copyWith({
    Value<String>? id,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String>? name,
    Value<String?>? nameEn,
    Value<String?>? categoryId,
    Value<String>? baseUnitId,
    Value<String?>? sku,
    Value<int>? sellingPrice,
    Value<int>? costPrice,
    Value<int?>? vatRateBp,
    Value<String?>? etaItemType,
    Value<String?>? etaItemCode,
    Value<String?>? etaTaxType,
    Value<String?>? etaTaxSubtype,
    Value<int>? minStockMilli,
    Value<bool>? trackStock,
    Value<bool>? allowNegativeStock,
    Value<bool>? isWeighed,
    Value<bool>? isActive,
    Value<int>? rowid,
  }) {
    return ProductsCompanion(
      id: id ?? this.id,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      name: name ?? this.name,
      nameEn: nameEn ?? this.nameEn,
      categoryId: categoryId ?? this.categoryId,
      baseUnitId: baseUnitId ?? this.baseUnitId,
      sku: sku ?? this.sku,
      sellingPrice: sellingPrice ?? this.sellingPrice,
      costPrice: costPrice ?? this.costPrice,
      vatRateBp: vatRateBp ?? this.vatRateBp,
      etaItemType: etaItemType ?? this.etaItemType,
      etaItemCode: etaItemCode ?? this.etaItemCode,
      etaTaxType: etaTaxType ?? this.etaTaxType,
      etaTaxSubtype: etaTaxSubtype ?? this.etaTaxSubtype,
      minStockMilli: minStockMilli ?? this.minStockMilli,
      trackStock: trackStock ?? this.trackStock,
      allowNegativeStock: allowNegativeStock ?? this.allowNegativeStock,
      isWeighed: isWeighed ?? this.isWeighed,
      isActive: isActive ?? this.isActive,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (nameEn.present) {
      map['name_en'] = Variable<String>(nameEn.value);
    }
    if (categoryId.present) {
      map['category_id'] = Variable<String>(categoryId.value);
    }
    if (baseUnitId.present) {
      map['base_unit_id'] = Variable<String>(baseUnitId.value);
    }
    if (sku.present) {
      map['sku'] = Variable<String>(sku.value);
    }
    if (sellingPrice.present) {
      map['selling_price'] = Variable<int>(sellingPrice.value);
    }
    if (costPrice.present) {
      map['cost_price'] = Variable<int>(costPrice.value);
    }
    if (vatRateBp.present) {
      map['vat_rate_bp'] = Variable<int>(vatRateBp.value);
    }
    if (etaItemType.present) {
      map['eta_item_type'] = Variable<String>(etaItemType.value);
    }
    if (etaItemCode.present) {
      map['eta_item_code'] = Variable<String>(etaItemCode.value);
    }
    if (etaTaxType.present) {
      map['eta_tax_type'] = Variable<String>(etaTaxType.value);
    }
    if (etaTaxSubtype.present) {
      map['eta_tax_subtype'] = Variable<String>(etaTaxSubtype.value);
    }
    if (minStockMilli.present) {
      map['min_stock_milli'] = Variable<int>(minStockMilli.value);
    }
    if (trackStock.present) {
      map['track_stock'] = Variable<bool>(trackStock.value);
    }
    if (allowNegativeStock.present) {
      map['allow_negative_stock'] = Variable<bool>(allowNegativeStock.value);
    }
    if (isWeighed.present) {
      map['is_weighed'] = Variable<bool>(isWeighed.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProductsCompanion(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('nameEn: $nameEn, ')
          ..write('categoryId: $categoryId, ')
          ..write('baseUnitId: $baseUnitId, ')
          ..write('sku: $sku, ')
          ..write('sellingPrice: $sellingPrice, ')
          ..write('costPrice: $costPrice, ')
          ..write('vatRateBp: $vatRateBp, ')
          ..write('etaItemType: $etaItemType, ')
          ..write('etaItemCode: $etaItemCode, ')
          ..write('etaTaxType: $etaTaxType, ')
          ..write('etaTaxSubtype: $etaTaxSubtype, ')
          ..write('minStockMilli: $minStockMilli, ')
          ..write('trackStock: $trackStock, ')
          ..write('allowNegativeStock: $allowNegativeStock, ')
          ..write('isWeighed: $isWeighed, ')
          ..write('isActive: $isActive, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ProductUnitsTable extends ProductUnits
    with TableInfo<$ProductUnitsTable, ProductUnitRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProductUnitsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _factorMilliMeta = const VerificationMeta(
    'factorMilli',
  );
  @override
  late final GeneratedColumn<int> factorMilli = GeneratedColumn<int>(
    'factor_milli',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sellingPriceMeta = const VerificationMeta(
    'sellingPrice',
  );
  @override
  late final GeneratedColumn<int> sellingPrice = GeneratedColumn<int>(
    'selling_price',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isDefaultSaleMeta = const VerificationMeta(
    'isDefaultSale',
  );
  @override
  late final GeneratedColumn<bool> isDefaultSale = GeneratedColumn<bool>(
    'is_default_sale',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_default_sale" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isDefaultPurchaseMeta = const VerificationMeta(
    'isDefaultPurchase',
  );
  @override
  late final GeneratedColumn<bool> isDefaultPurchase = GeneratedColumn<bool>(
    'is_default_purchase',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_default_purchase" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    productId,
    name,
    factorMilli,
    sellingPrice,
    isDefaultSale,
    isDefaultPurchase,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'product_units';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProductUnitRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('factor_milli')) {
      context.handle(
        _factorMilliMeta,
        factorMilli.isAcceptableOrUnknown(
          data['factor_milli']!,
          _factorMilliMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_factorMilliMeta);
    }
    if (data.containsKey('selling_price')) {
      context.handle(
        _sellingPriceMeta,
        sellingPrice.isAcceptableOrUnknown(
          data['selling_price']!,
          _sellingPriceMeta,
        ),
      );
    }
    if (data.containsKey('is_default_sale')) {
      context.handle(
        _isDefaultSaleMeta,
        isDefaultSale.isAcceptableOrUnknown(
          data['is_default_sale']!,
          _isDefaultSaleMeta,
        ),
      );
    }
    if (data.containsKey('is_default_purchase')) {
      context.handle(
        _isDefaultPurchaseMeta,
        isDefaultPurchase.isAcceptableOrUnknown(
          data['is_default_purchase']!,
          _isDefaultPurchaseMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ProductUnitRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProductUnitRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      factorMilli: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}factor_milli'],
      )!,
      sellingPrice: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}selling_price'],
      ),
      isDefaultSale: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_default_sale'],
      )!,
      isDefaultPurchase: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_default_purchase'],
      )!,
    );
  }

  @override
  $ProductUnitsTable createAlias(String alias) {
    return $ProductUnitsTable(attachedDatabase, alias);
  }
}

class ProductUnitRow extends DataClass implements Insertable<ProductUnitRow> {
  final String id;
  final String productId;
  final String name;

  /// Multiplied by 1000 relative to the base unit (e.g. carton of 12 = 12000).
  final int factorMilli;

  /// Optional unit selling price in piastres; null = `factor * base price`.
  final int? sellingPrice;
  final bool isDefaultSale;
  final bool isDefaultPurchase;
  const ProductUnitRow({
    required this.id,
    required this.productId,
    required this.name,
    required this.factorMilli,
    this.sellingPrice,
    required this.isDefaultSale,
    required this.isDefaultPurchase,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['product_id'] = Variable<String>(productId);
    map['name'] = Variable<String>(name);
    map['factor_milli'] = Variable<int>(factorMilli);
    if (!nullToAbsent || sellingPrice != null) {
      map['selling_price'] = Variable<int>(sellingPrice);
    }
    map['is_default_sale'] = Variable<bool>(isDefaultSale);
    map['is_default_purchase'] = Variable<bool>(isDefaultPurchase);
    return map;
  }

  ProductUnitsCompanion toCompanion(bool nullToAbsent) {
    return ProductUnitsCompanion(
      id: Value(id),
      productId: Value(productId),
      name: Value(name),
      factorMilli: Value(factorMilli),
      sellingPrice: sellingPrice == null && nullToAbsent
          ? const Value.absent()
          : Value(sellingPrice),
      isDefaultSale: Value(isDefaultSale),
      isDefaultPurchase: Value(isDefaultPurchase),
    );
  }

  factory ProductUnitRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProductUnitRow(
      id: serializer.fromJson<String>(json['id']),
      productId: serializer.fromJson<String>(json['productId']),
      name: serializer.fromJson<String>(json['name']),
      factorMilli: serializer.fromJson<int>(json['factorMilli']),
      sellingPrice: serializer.fromJson<int?>(json['sellingPrice']),
      isDefaultSale: serializer.fromJson<bool>(json['isDefaultSale']),
      isDefaultPurchase: serializer.fromJson<bool>(json['isDefaultPurchase']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'productId': serializer.toJson<String>(productId),
      'name': serializer.toJson<String>(name),
      'factorMilli': serializer.toJson<int>(factorMilli),
      'sellingPrice': serializer.toJson<int?>(sellingPrice),
      'isDefaultSale': serializer.toJson<bool>(isDefaultSale),
      'isDefaultPurchase': serializer.toJson<bool>(isDefaultPurchase),
    };
  }

  ProductUnitRow copyWith({
    String? id,
    String? productId,
    String? name,
    int? factorMilli,
    Value<int?> sellingPrice = const Value.absent(),
    bool? isDefaultSale,
    bool? isDefaultPurchase,
  }) => ProductUnitRow(
    id: id ?? this.id,
    productId: productId ?? this.productId,
    name: name ?? this.name,
    factorMilli: factorMilli ?? this.factorMilli,
    sellingPrice: sellingPrice.present ? sellingPrice.value : this.sellingPrice,
    isDefaultSale: isDefaultSale ?? this.isDefaultSale,
    isDefaultPurchase: isDefaultPurchase ?? this.isDefaultPurchase,
  );
  ProductUnitRow copyWithCompanion(ProductUnitsCompanion data) {
    return ProductUnitRow(
      id: data.id.present ? data.id.value : this.id,
      productId: data.productId.present ? data.productId.value : this.productId,
      name: data.name.present ? data.name.value : this.name,
      factorMilli: data.factorMilli.present
          ? data.factorMilli.value
          : this.factorMilli,
      sellingPrice: data.sellingPrice.present
          ? data.sellingPrice.value
          : this.sellingPrice,
      isDefaultSale: data.isDefaultSale.present
          ? data.isDefaultSale.value
          : this.isDefaultSale,
      isDefaultPurchase: data.isDefaultPurchase.present
          ? data.isDefaultPurchase.value
          : this.isDefaultPurchase,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProductUnitRow(')
          ..write('id: $id, ')
          ..write('productId: $productId, ')
          ..write('name: $name, ')
          ..write('factorMilli: $factorMilli, ')
          ..write('sellingPrice: $sellingPrice, ')
          ..write('isDefaultSale: $isDefaultSale, ')
          ..write('isDefaultPurchase: $isDefaultPurchase')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    productId,
    name,
    factorMilli,
    sellingPrice,
    isDefaultSale,
    isDefaultPurchase,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProductUnitRow &&
          other.id == this.id &&
          other.productId == this.productId &&
          other.name == this.name &&
          other.factorMilli == this.factorMilli &&
          other.sellingPrice == this.sellingPrice &&
          other.isDefaultSale == this.isDefaultSale &&
          other.isDefaultPurchase == this.isDefaultPurchase);
}

class ProductUnitsCompanion extends UpdateCompanion<ProductUnitRow> {
  final Value<String> id;
  final Value<String> productId;
  final Value<String> name;
  final Value<int> factorMilli;
  final Value<int?> sellingPrice;
  final Value<bool> isDefaultSale;
  final Value<bool> isDefaultPurchase;
  final Value<int> rowid;
  const ProductUnitsCompanion({
    this.id = const Value.absent(),
    this.productId = const Value.absent(),
    this.name = const Value.absent(),
    this.factorMilli = const Value.absent(),
    this.sellingPrice = const Value.absent(),
    this.isDefaultSale = const Value.absent(),
    this.isDefaultPurchase = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProductUnitsCompanion.insert({
    required String id,
    required String productId,
    required String name,
    required int factorMilli,
    this.sellingPrice = const Value.absent(),
    this.isDefaultSale = const Value.absent(),
    this.isDefaultPurchase = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       productId = Value(productId),
       name = Value(name),
       factorMilli = Value(factorMilli);
  static Insertable<ProductUnitRow> custom({
    Expression<String>? id,
    Expression<String>? productId,
    Expression<String>? name,
    Expression<int>? factorMilli,
    Expression<int>? sellingPrice,
    Expression<bool>? isDefaultSale,
    Expression<bool>? isDefaultPurchase,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (productId != null) 'product_id': productId,
      if (name != null) 'name': name,
      if (factorMilli != null) 'factor_milli': factorMilli,
      if (sellingPrice != null) 'selling_price': sellingPrice,
      if (isDefaultSale != null) 'is_default_sale': isDefaultSale,
      if (isDefaultPurchase != null) 'is_default_purchase': isDefaultPurchase,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProductUnitsCompanion copyWith({
    Value<String>? id,
    Value<String>? productId,
    Value<String>? name,
    Value<int>? factorMilli,
    Value<int?>? sellingPrice,
    Value<bool>? isDefaultSale,
    Value<bool>? isDefaultPurchase,
    Value<int>? rowid,
  }) {
    return ProductUnitsCompanion(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      name: name ?? this.name,
      factorMilli: factorMilli ?? this.factorMilli,
      sellingPrice: sellingPrice ?? this.sellingPrice,
      isDefaultSale: isDefaultSale ?? this.isDefaultSale,
      isDefaultPurchase: isDefaultPurchase ?? this.isDefaultPurchase,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (factorMilli.present) {
      map['factor_milli'] = Variable<int>(factorMilli.value);
    }
    if (sellingPrice.present) {
      map['selling_price'] = Variable<int>(sellingPrice.value);
    }
    if (isDefaultSale.present) {
      map['is_default_sale'] = Variable<bool>(isDefaultSale.value);
    }
    if (isDefaultPurchase.present) {
      map['is_default_purchase'] = Variable<bool>(isDefaultPurchase.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProductUnitsCompanion(')
          ..write('id: $id, ')
          ..write('productId: $productId, ')
          ..write('name: $name, ')
          ..write('factorMilli: $factorMilli, ')
          ..write('sellingPrice: $sellingPrice, ')
          ..write('isDefaultSale: $isDefaultSale, ')
          ..write('isDefaultPurchase: $isDefaultPurchase, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ProductBarcodesTable extends ProductBarcodes
    with TableInfo<$ProductBarcodesTable, ProductBarcodeRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProductBarcodesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _barcodeMeta = const VerificationMeta(
    'barcode',
  );
  @override
  late final GeneratedColumn<String> barcode = GeneratedColumn<String>(
    'barcode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productUnitIdMeta = const VerificationMeta(
    'productUnitId',
  );
  @override
  late final GeneratedColumn<String> productUnitId = GeneratedColumn<String>(
    'product_unit_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    barcode,
    productId,
    productUnitId,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'product_barcodes';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProductBarcodeRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('barcode')) {
      context.handle(
        _barcodeMeta,
        barcode.isAcceptableOrUnknown(data['barcode']!, _barcodeMeta),
      );
    } else if (isInserting) {
      context.missing(_barcodeMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('product_unit_id')) {
      context.handle(
        _productUnitIdMeta,
        productUnitId.isAcceptableOrUnknown(
          data['product_unit_id']!,
          _productUnitIdMeta,
        ),
      );
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {barcode};
  @override
  ProductBarcodeRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProductBarcodeRow(
      barcode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}barcode'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      productUnitId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_unit_id'],
      ),
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
    );
  }

  @override
  $ProductBarcodesTable createAlias(String alias) {
    return $ProductBarcodesTable(attachedDatabase, alias);
  }
}

class ProductBarcodeRow extends DataClass
    implements Insertable<ProductBarcodeRow> {
  final String barcode;
  final String productId;
  final String? productUnitId;
  final int revision;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;
  const ProductBarcodeRow({
    required this.barcode,
    required this.productId,
    this.productUnitId,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['barcode'] = Variable<String>(barcode);
    map['product_id'] = Variable<String>(productId);
    if (!nullToAbsent || productUnitId != null) {
      map['product_unit_id'] = Variable<String>(productUnitId);
    }
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    return map;
  }

  ProductBarcodesCompanion toCompanion(bool nullToAbsent) {
    return ProductBarcodesCompanion(
      barcode: Value(barcode),
      productId: Value(productId),
      productUnitId: productUnitId == null && nullToAbsent
          ? const Value.absent()
          : Value(productUnitId),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
    );
  }

  factory ProductBarcodeRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProductBarcodeRow(
      barcode: serializer.fromJson<String>(json['barcode']),
      productId: serializer.fromJson<String>(json['productId']),
      productUnitId: serializer.fromJson<String?>(json['productUnitId']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'barcode': serializer.toJson<String>(barcode),
      'productId': serializer.toJson<String>(productId),
      'productUnitId': serializer.toJson<String?>(productUnitId),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
    };
  }

  ProductBarcodeRow copyWith({
    String? barcode,
    String? productId,
    Value<String?> productUnitId = const Value.absent(),
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
  }) => ProductBarcodeRow(
    barcode: barcode ?? this.barcode,
    productId: productId ?? this.productId,
    productUnitId: productUnitId.present
        ? productUnitId.value
        : this.productUnitId,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
  );
  ProductBarcodeRow copyWithCompanion(ProductBarcodesCompanion data) {
    return ProductBarcodeRow(
      barcode: data.barcode.present ? data.barcode.value : this.barcode,
      productId: data.productId.present ? data.productId.value : this.productId,
      productUnitId: data.productUnitId.present
          ? data.productUnitId.value
          : this.productUnitId,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProductBarcodeRow(')
          ..write('barcode: $barcode, ')
          ..write('productId: $productId, ')
          ..write('productUnitId: $productUnitId, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    barcode,
    productId,
    productUnitId,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProductBarcodeRow &&
          other.barcode == this.barcode &&
          other.productId == this.productId &&
          other.productUnitId == this.productUnitId &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt);
}

class ProductBarcodesCompanion extends UpdateCompanion<ProductBarcodeRow> {
  final Value<String> barcode;
  final Value<String> productId;
  final Value<String?> productUnitId;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<int> rowid;
  const ProductBarcodesCompanion({
    this.barcode = const Value.absent(),
    this.productId = const Value.absent(),
    this.productUnitId = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProductBarcodesCompanion.insert({
    required String barcode,
    required String productId,
    this.productUnitId = const Value.absent(),
    this.revision = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : barcode = Value(barcode),
       productId = Value(productId),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<ProductBarcodeRow> custom({
    Expression<String>? barcode,
    Expression<String>? productId,
    Expression<String>? productUnitId,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (barcode != null) 'barcode': barcode,
      if (productId != null) 'product_id': productId,
      if (productUnitId != null) 'product_unit_id': productUnitId,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProductBarcodesCompanion copyWith({
    Value<String>? barcode,
    Value<String>? productId,
    Value<String?>? productUnitId,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<int>? rowid,
  }) {
    return ProductBarcodesCompanion(
      barcode: barcode ?? this.barcode,
      productId: productId ?? this.productId,
      productUnitId: productUnitId ?? this.productUnitId,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (barcode.present) {
      map['barcode'] = Variable<String>(barcode.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (productUnitId.present) {
      map['product_unit_id'] = Variable<String>(productUnitId.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProductBarcodesCompanion(')
          ..write('barcode: $barcode, ')
          ..write('productId: $productId, ')
          ..write('productUnitId: $productUnitId, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ProductBranchPricesTable extends ProductBranchPrices
    with TableInfo<$ProductBranchPricesTable, ProductBranchPriceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProductBranchPricesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productUnitIdMeta = const VerificationMeta(
    'productUnitId',
  );
  @override
  late final GeneratedColumn<String> productUnitId = GeneratedColumn<String>(
    'product_unit_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sellingPriceMeta = const VerificationMeta(
    'sellingPrice',
  );
  @override
  late final GeneratedColumn<int> sellingPrice = GeneratedColumn<int>(
    'selling_price',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    branchId,
    productId,
    productUnitId,
    sellingPrice,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'product_branch_prices';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProductBranchPriceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('product_unit_id')) {
      context.handle(
        _productUnitIdMeta,
        productUnitId.isAcceptableOrUnknown(
          data['product_unit_id']!,
          _productUnitIdMeta,
        ),
      );
    }
    if (data.containsKey('selling_price')) {
      context.handle(
        _sellingPriceMeta,
        sellingPrice.isAcceptableOrUnknown(
          data['selling_price']!,
          _sellingPriceMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sellingPriceMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ProductBranchPriceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProductBranchPriceRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      productUnitId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_unit_id'],
      ),
      sellingPrice: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}selling_price'],
      )!,
    );
  }

  @override
  $ProductBranchPricesTable createAlias(String alias) {
    return $ProductBranchPricesTable(attachedDatabase, alias);
  }
}

class ProductBranchPriceRow extends DataClass
    implements Insertable<ProductBranchPriceRow> {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  final String id;

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  final int revision;

  /// Epoch milliseconds UTC.
  final int createdAt;

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  final int updatedAt;

  /// Tombstone timestamp (epoch ms UTC); null when active.
  final int? deletedAt;
  final String branchId;
  final String productId;
  final String? productUnitId;

  /// Branch selling price in piastres.
  final int sellingPrice;
  const ProductBranchPriceRow({
    required this.id,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    required this.branchId,
    required this.productId,
    this.productUnitId,
    required this.sellingPrice,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['branch_id'] = Variable<String>(branchId);
    map['product_id'] = Variable<String>(productId);
    if (!nullToAbsent || productUnitId != null) {
      map['product_unit_id'] = Variable<String>(productUnitId);
    }
    map['selling_price'] = Variable<int>(sellingPrice);
    return map;
  }

  ProductBranchPricesCompanion toCompanion(bool nullToAbsent) {
    return ProductBranchPricesCompanion(
      id: Value(id),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      branchId: Value(branchId),
      productId: Value(productId),
      productUnitId: productUnitId == null && nullToAbsent
          ? const Value.absent()
          : Value(productUnitId),
      sellingPrice: Value(sellingPrice),
    );
  }

  factory ProductBranchPriceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProductBranchPriceRow(
      id: serializer.fromJson<String>(json['id']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      branchId: serializer.fromJson<String>(json['branchId']),
      productId: serializer.fromJson<String>(json['productId']),
      productUnitId: serializer.fromJson<String?>(json['productUnitId']),
      sellingPrice: serializer.fromJson<int>(json['sellingPrice']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'branchId': serializer.toJson<String>(branchId),
      'productId': serializer.toJson<String>(productId),
      'productUnitId': serializer.toJson<String?>(productUnitId),
      'sellingPrice': serializer.toJson<int>(sellingPrice),
    };
  }

  ProductBranchPriceRow copyWith({
    String? id,
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    String? branchId,
    String? productId,
    Value<String?> productUnitId = const Value.absent(),
    int? sellingPrice,
  }) => ProductBranchPriceRow(
    id: id ?? this.id,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    branchId: branchId ?? this.branchId,
    productId: productId ?? this.productId,
    productUnitId: productUnitId.present
        ? productUnitId.value
        : this.productUnitId,
    sellingPrice: sellingPrice ?? this.sellingPrice,
  );
  ProductBranchPriceRow copyWithCompanion(ProductBranchPricesCompanion data) {
    return ProductBranchPriceRow(
      id: data.id.present ? data.id.value : this.id,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      productId: data.productId.present ? data.productId.value : this.productId,
      productUnitId: data.productUnitId.present
          ? data.productUnitId.value
          : this.productUnitId,
      sellingPrice: data.sellingPrice.present
          ? data.sellingPrice.value
          : this.sellingPrice,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProductBranchPriceRow(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('productUnitId: $productUnitId, ')
          ..write('sellingPrice: $sellingPrice')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    branchId,
    productId,
    productUnitId,
    sellingPrice,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProductBranchPriceRow &&
          other.id == this.id &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.branchId == this.branchId &&
          other.productId == this.productId &&
          other.productUnitId == this.productUnitId &&
          other.sellingPrice == this.sellingPrice);
}

class ProductBranchPricesCompanion
    extends UpdateCompanion<ProductBranchPriceRow> {
  final Value<String> id;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String> branchId;
  final Value<String> productId;
  final Value<String?> productUnitId;
  final Value<int> sellingPrice;
  final Value<int> rowid;
  const ProductBranchPricesCompanion({
    this.id = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.branchId = const Value.absent(),
    this.productId = const Value.absent(),
    this.productUnitId = const Value.absent(),
    this.sellingPrice = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProductBranchPricesCompanion.insert({
    required String id,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    required String branchId,
    required String productId,
    this.productUnitId = const Value.absent(),
    required int sellingPrice,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       branchId = Value(branchId),
       productId = Value(productId),
       sellingPrice = Value(sellingPrice);
  static Insertable<ProductBranchPriceRow> custom({
    Expression<String>? id,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? branchId,
    Expression<String>? productId,
    Expression<String>? productUnitId,
    Expression<int>? sellingPrice,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (branchId != null) 'branch_id': branchId,
      if (productId != null) 'product_id': productId,
      if (productUnitId != null) 'product_unit_id': productUnitId,
      if (sellingPrice != null) 'selling_price': sellingPrice,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProductBranchPricesCompanion copyWith({
    Value<String>? id,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String>? branchId,
    Value<String>? productId,
    Value<String?>? productUnitId,
    Value<int>? sellingPrice,
    Value<int>? rowid,
  }) {
    return ProductBranchPricesCompanion(
      id: id ?? this.id,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      branchId: branchId ?? this.branchId,
      productId: productId ?? this.productId,
      productUnitId: productUnitId ?? this.productUnitId,
      sellingPrice: sellingPrice ?? this.sellingPrice,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (productUnitId.present) {
      map['product_unit_id'] = Variable<String>(productUnitId.value);
    }
    if (sellingPrice.present) {
      map['selling_price'] = Variable<int>(sellingPrice.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProductBranchPricesCompanion(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('productUnitId: $productUnitId, ')
          ..write('sellingPrice: $sellingPrice, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CustomersTable extends Customers
    with TableInfo<$CustomersTable, CustomerRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CustomersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _phoneMeta = const VerificationMeta('phone');
  @override
  late final GeneratedColumn<String> phone = GeneratedColumn<String>(
    'phone',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _buyerTypeMeta = const VerificationMeta(
    'buyerType',
  );
  @override
  late final GeneratedColumn<String> buyerType = GeneratedColumn<String>(
    'buyer_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('P'),
  );
  static const VerificationMeta _taxIdMeta = const VerificationMeta('taxId');
  @override
  late final GeneratedColumn<String> taxId = GeneratedColumn<String>(
    'tax_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nationalIdMeta = const VerificationMeta(
    'nationalId',
  );
  @override
  late final GeneratedColumn<String> nationalId = GeneratedColumn<String>(
    'national_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addressJsonMeta = const VerificationMeta(
    'addressJson',
  );
  @override
  late final GeneratedColumn<String> addressJson = GeneratedColumn<String>(
    'address_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _creditLimitMeta = const VerificationMeta(
    'creditLimit',
  );
  @override
  late final GeneratedColumn<int> creditLimit = GeneratedColumn<int>(
    'credit_limit',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isActiveMeta = const VerificationMeta(
    'isActive',
  );
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
    'is_active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    phone,
    buyerType,
    taxId,
    nationalId,
    addressJson,
    creditLimit,
    isActive,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'customers';
  @override
  VerificationContext validateIntegrity(
    Insertable<CustomerRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('phone')) {
      context.handle(
        _phoneMeta,
        phone.isAcceptableOrUnknown(data['phone']!, _phoneMeta),
      );
    } else if (isInserting) {
      context.missing(_phoneMeta);
    }
    if (data.containsKey('buyer_type')) {
      context.handle(
        _buyerTypeMeta,
        buyerType.isAcceptableOrUnknown(data['buyer_type']!, _buyerTypeMeta),
      );
    }
    if (data.containsKey('tax_id')) {
      context.handle(
        _taxIdMeta,
        taxId.isAcceptableOrUnknown(data['tax_id']!, _taxIdMeta),
      );
    }
    if (data.containsKey('national_id')) {
      context.handle(
        _nationalIdMeta,
        nationalId.isAcceptableOrUnknown(data['national_id']!, _nationalIdMeta),
      );
    }
    if (data.containsKey('address_json')) {
      context.handle(
        _addressJsonMeta,
        addressJson.isAcceptableOrUnknown(
          data['address_json']!,
          _addressJsonMeta,
        ),
      );
    }
    if (data.containsKey('credit_limit')) {
      context.handle(
        _creditLimitMeta,
        creditLimit.isAcceptableOrUnknown(
          data['credit_limit']!,
          _creditLimitMeta,
        ),
      );
    }
    if (data.containsKey('is_active')) {
      context.handle(
        _isActiveMeta,
        isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CustomerRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CustomerRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      phone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone'],
      )!,
      buyerType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}buyer_type'],
      )!,
      taxId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tax_id'],
      ),
      nationalId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}national_id'],
      ),
      addressJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}address_json'],
      ),
      creditLimit: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}credit_limit'],
      )!,
      isActive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_active'],
      )!,
    );
  }

  @override
  $CustomersTable createAlias(String alias) {
    return $CustomersTable(attachedDatabase, alias);
  }
}

class CustomerRow extends DataClass implements Insertable<CustomerRow> {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  final String id;

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  final int revision;

  /// Epoch milliseconds UTC.
  final int createdAt;

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  final int updatedAt;

  /// Tombstone timestamp (epoch ms UTC); null when active.
  final int? deletedAt;
  final String name;

  /// Normalized `01xxxxxxxxx` phone string for fast search.
  final String phone;

  /// ETA buyer type: `P` person, `B` business, `F` foreign.
  final String buyerType;
  final String? taxId;
  final String? nationalId;
  final String? addressJson;

  /// Maximum credit limit in piastres (`0` = cash only).
  final int creditLimit;
  final bool isActive;
  const CustomerRow({
    required this.id,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    required this.name,
    required this.phone,
    required this.buyerType,
    this.taxId,
    this.nationalId,
    this.addressJson,
    required this.creditLimit,
    required this.isActive,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['name'] = Variable<String>(name);
    map['phone'] = Variable<String>(phone);
    map['buyer_type'] = Variable<String>(buyerType);
    if (!nullToAbsent || taxId != null) {
      map['tax_id'] = Variable<String>(taxId);
    }
    if (!nullToAbsent || nationalId != null) {
      map['national_id'] = Variable<String>(nationalId);
    }
    if (!nullToAbsent || addressJson != null) {
      map['address_json'] = Variable<String>(addressJson);
    }
    map['credit_limit'] = Variable<int>(creditLimit);
    map['is_active'] = Variable<bool>(isActive);
    return map;
  }

  CustomersCompanion toCompanion(bool nullToAbsent) {
    return CustomersCompanion(
      id: Value(id),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      name: Value(name),
      phone: Value(phone),
      buyerType: Value(buyerType),
      taxId: taxId == null && nullToAbsent
          ? const Value.absent()
          : Value(taxId),
      nationalId: nationalId == null && nullToAbsent
          ? const Value.absent()
          : Value(nationalId),
      addressJson: addressJson == null && nullToAbsent
          ? const Value.absent()
          : Value(addressJson),
      creditLimit: Value(creditLimit),
      isActive: Value(isActive),
    );
  }

  factory CustomerRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CustomerRow(
      id: serializer.fromJson<String>(json['id']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      name: serializer.fromJson<String>(json['name']),
      phone: serializer.fromJson<String>(json['phone']),
      buyerType: serializer.fromJson<String>(json['buyerType']),
      taxId: serializer.fromJson<String?>(json['taxId']),
      nationalId: serializer.fromJson<String?>(json['nationalId']),
      addressJson: serializer.fromJson<String?>(json['addressJson']),
      creditLimit: serializer.fromJson<int>(json['creditLimit']),
      isActive: serializer.fromJson<bool>(json['isActive']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'name': serializer.toJson<String>(name),
      'phone': serializer.toJson<String>(phone),
      'buyerType': serializer.toJson<String>(buyerType),
      'taxId': serializer.toJson<String?>(taxId),
      'nationalId': serializer.toJson<String?>(nationalId),
      'addressJson': serializer.toJson<String?>(addressJson),
      'creditLimit': serializer.toJson<int>(creditLimit),
      'isActive': serializer.toJson<bool>(isActive),
    };
  }

  CustomerRow copyWith({
    String? id,
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    String? name,
    String? phone,
    String? buyerType,
    Value<String?> taxId = const Value.absent(),
    Value<String?> nationalId = const Value.absent(),
    Value<String?> addressJson = const Value.absent(),
    int? creditLimit,
    bool? isActive,
  }) => CustomerRow(
    id: id ?? this.id,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    name: name ?? this.name,
    phone: phone ?? this.phone,
    buyerType: buyerType ?? this.buyerType,
    taxId: taxId.present ? taxId.value : this.taxId,
    nationalId: nationalId.present ? nationalId.value : this.nationalId,
    addressJson: addressJson.present ? addressJson.value : this.addressJson,
    creditLimit: creditLimit ?? this.creditLimit,
    isActive: isActive ?? this.isActive,
  );
  CustomerRow copyWithCompanion(CustomersCompanion data) {
    return CustomerRow(
      id: data.id.present ? data.id.value : this.id,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      name: data.name.present ? data.name.value : this.name,
      phone: data.phone.present ? data.phone.value : this.phone,
      buyerType: data.buyerType.present ? data.buyerType.value : this.buyerType,
      taxId: data.taxId.present ? data.taxId.value : this.taxId,
      nationalId: data.nationalId.present
          ? data.nationalId.value
          : this.nationalId,
      addressJson: data.addressJson.present
          ? data.addressJson.value
          : this.addressJson,
      creditLimit: data.creditLimit.present
          ? data.creditLimit.value
          : this.creditLimit,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CustomerRow(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('buyerType: $buyerType, ')
          ..write('taxId: $taxId, ')
          ..write('nationalId: $nationalId, ')
          ..write('addressJson: $addressJson, ')
          ..write('creditLimit: $creditLimit, ')
          ..write('isActive: $isActive')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    phone,
    buyerType,
    taxId,
    nationalId,
    addressJson,
    creditLimit,
    isActive,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomerRow &&
          other.id == this.id &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.name == this.name &&
          other.phone == this.phone &&
          other.buyerType == this.buyerType &&
          other.taxId == this.taxId &&
          other.nationalId == this.nationalId &&
          other.addressJson == this.addressJson &&
          other.creditLimit == this.creditLimit &&
          other.isActive == this.isActive);
}

class CustomersCompanion extends UpdateCompanion<CustomerRow> {
  final Value<String> id;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String> name;
  final Value<String> phone;
  final Value<String> buyerType;
  final Value<String?> taxId;
  final Value<String?> nationalId;
  final Value<String?> addressJson;
  final Value<int> creditLimit;
  final Value<bool> isActive;
  final Value<int> rowid;
  const CustomersCompanion({
    this.id = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.name = const Value.absent(),
    this.phone = const Value.absent(),
    this.buyerType = const Value.absent(),
    this.taxId = const Value.absent(),
    this.nationalId = const Value.absent(),
    this.addressJson = const Value.absent(),
    this.creditLimit = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CustomersCompanion.insert({
    required String id,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    required String name,
    required String phone,
    this.buyerType = const Value.absent(),
    this.taxId = const Value.absent(),
    this.nationalId = const Value.absent(),
    this.addressJson = const Value.absent(),
    this.creditLimit = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       name = Value(name),
       phone = Value(phone);
  static Insertable<CustomerRow> custom({
    Expression<String>? id,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? name,
    Expression<String>? phone,
    Expression<String>? buyerType,
    Expression<String>? taxId,
    Expression<String>? nationalId,
    Expression<String>? addressJson,
    Expression<int>? creditLimit,
    Expression<bool>? isActive,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (name != null) 'name': name,
      if (phone != null) 'phone': phone,
      if (buyerType != null) 'buyer_type': buyerType,
      if (taxId != null) 'tax_id': taxId,
      if (nationalId != null) 'national_id': nationalId,
      if (addressJson != null) 'address_json': addressJson,
      if (creditLimit != null) 'credit_limit': creditLimit,
      if (isActive != null) 'is_active': isActive,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CustomersCompanion copyWith({
    Value<String>? id,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String>? name,
    Value<String>? phone,
    Value<String>? buyerType,
    Value<String?>? taxId,
    Value<String?>? nationalId,
    Value<String?>? addressJson,
    Value<int>? creditLimit,
    Value<bool>? isActive,
    Value<int>? rowid,
  }) {
    return CustomersCompanion(
      id: id ?? this.id,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      buyerType: buyerType ?? this.buyerType,
      taxId: taxId ?? this.taxId,
      nationalId: nationalId ?? this.nationalId,
      addressJson: addressJson ?? this.addressJson,
      creditLimit: creditLimit ?? this.creditLimit,
      isActive: isActive ?? this.isActive,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (phone.present) {
      map['phone'] = Variable<String>(phone.value);
    }
    if (buyerType.present) {
      map['buyer_type'] = Variable<String>(buyerType.value);
    }
    if (taxId.present) {
      map['tax_id'] = Variable<String>(taxId.value);
    }
    if (nationalId.present) {
      map['national_id'] = Variable<String>(nationalId.value);
    }
    if (addressJson.present) {
      map['address_json'] = Variable<String>(addressJson.value);
    }
    if (creditLimit.present) {
      map['credit_limit'] = Variable<int>(creditLimit.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CustomersCompanion(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('buyerType: $buyerType, ')
          ..write('taxId: $taxId, ')
          ..write('nationalId: $nationalId, ')
          ..write('addressJson: $addressJson, ')
          ..write('creditLimit: $creditLimit, ')
          ..write('isActive: $isActive, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SuppliersTable extends Suppliers
    with TableInfo<$SuppliersTable, SupplierRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SuppliersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _phoneMeta = const VerificationMeta('phone');
  @override
  late final GeneratedColumn<String> phone = GeneratedColumn<String>(
    'phone',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _taxIdMeta = const VerificationMeta('taxId');
  @override
  late final GeneratedColumn<String> taxId = GeneratedColumn<String>(
    'tax_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addressJsonMeta = const VerificationMeta(
    'addressJson',
  );
  @override
  late final GeneratedColumn<String> addressJson = GeneratedColumn<String>(
    'address_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isActiveMeta = const VerificationMeta(
    'isActive',
  );
  @override
  late final GeneratedColumn<bool> isActive = GeneratedColumn<bool>(
    'is_active',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_active" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    phone,
    taxId,
    addressJson,
    isActive,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'suppliers';
  @override
  VerificationContext validateIntegrity(
    Insertable<SupplierRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('phone')) {
      context.handle(
        _phoneMeta,
        phone.isAcceptableOrUnknown(data['phone']!, _phoneMeta),
      );
    } else if (isInserting) {
      context.missing(_phoneMeta);
    }
    if (data.containsKey('tax_id')) {
      context.handle(
        _taxIdMeta,
        taxId.isAcceptableOrUnknown(data['tax_id']!, _taxIdMeta),
      );
    }
    if (data.containsKey('address_json')) {
      context.handle(
        _addressJsonMeta,
        addressJson.isAcceptableOrUnknown(
          data['address_json']!,
          _addressJsonMeta,
        ),
      );
    }
    if (data.containsKey('is_active')) {
      context.handle(
        _isActiveMeta,
        isActive.isAcceptableOrUnknown(data['is_active']!, _isActiveMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SupplierRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SupplierRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      phone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone'],
      )!,
      taxId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tax_id'],
      ),
      addressJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}address_json'],
      ),
      isActive: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_active'],
      )!,
    );
  }

  @override
  $SuppliersTable createAlias(String alias) {
    return $SuppliersTable(attachedDatabase, alias);
  }
}

class SupplierRow extends DataClass implements Insertable<SupplierRow> {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  final String id;

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  final int revision;

  /// Epoch milliseconds UTC.
  final int createdAt;

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  final int updatedAt;

  /// Tombstone timestamp (epoch ms UTC); null when active.
  final int? deletedAt;
  final String name;
  final String phone;
  final String? taxId;
  final String? addressJson;
  final bool isActive;
  const SupplierRow({
    required this.id,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    required this.name,
    required this.phone,
    this.taxId,
    this.addressJson,
    required this.isActive,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['revision'] = Variable<int>(revision);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['name'] = Variable<String>(name);
    map['phone'] = Variable<String>(phone);
    if (!nullToAbsent || taxId != null) {
      map['tax_id'] = Variable<String>(taxId);
    }
    if (!nullToAbsent || addressJson != null) {
      map['address_json'] = Variable<String>(addressJson);
    }
    map['is_active'] = Variable<bool>(isActive);
    return map;
  }

  SuppliersCompanion toCompanion(bool nullToAbsent) {
    return SuppliersCompanion(
      id: Value(id),
      revision: Value(revision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      name: Value(name),
      phone: Value(phone),
      taxId: taxId == null && nullToAbsent
          ? const Value.absent()
          : Value(taxId),
      addressJson: addressJson == null && nullToAbsent
          ? const Value.absent()
          : Value(addressJson),
      isActive: Value(isActive),
    );
  }

  factory SupplierRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SupplierRow(
      id: serializer.fromJson<String>(json['id']),
      revision: serializer.fromJson<int>(json['revision']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      name: serializer.fromJson<String>(json['name']),
      phone: serializer.fromJson<String>(json['phone']),
      taxId: serializer.fromJson<String?>(json['taxId']),
      addressJson: serializer.fromJson<String?>(json['addressJson']),
      isActive: serializer.fromJson<bool>(json['isActive']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'revision': serializer.toJson<int>(revision),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'name': serializer.toJson<String>(name),
      'phone': serializer.toJson<String>(phone),
      'taxId': serializer.toJson<String?>(taxId),
      'addressJson': serializer.toJson<String?>(addressJson),
      'isActive': serializer.toJson<bool>(isActive),
    };
  }

  SupplierRow copyWith({
    String? id,
    int? revision,
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
    String? name,
    String? phone,
    Value<String?> taxId = const Value.absent(),
    Value<String?> addressJson = const Value.absent(),
    bool? isActive,
  }) => SupplierRow(
    id: id ?? this.id,
    revision: revision ?? this.revision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    name: name ?? this.name,
    phone: phone ?? this.phone,
    taxId: taxId.present ? taxId.value : this.taxId,
    addressJson: addressJson.present ? addressJson.value : this.addressJson,
    isActive: isActive ?? this.isActive,
  );
  SupplierRow copyWithCompanion(SuppliersCompanion data) {
    return SupplierRow(
      id: data.id.present ? data.id.value : this.id,
      revision: data.revision.present ? data.revision.value : this.revision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      name: data.name.present ? data.name.value : this.name,
      phone: data.phone.present ? data.phone.value : this.phone,
      taxId: data.taxId.present ? data.taxId.value : this.taxId,
      addressJson: data.addressJson.present
          ? data.addressJson.value
          : this.addressJson,
      isActive: data.isActive.present ? data.isActive.value : this.isActive,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SupplierRow(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('taxId: $taxId, ')
          ..write('addressJson: $addressJson, ')
          ..write('isActive: $isActive')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
    name,
    phone,
    taxId,
    addressJson,
    isActive,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SupplierRow &&
          other.id == this.id &&
          other.revision == this.revision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt &&
          other.name == this.name &&
          other.phone == this.phone &&
          other.taxId == this.taxId &&
          other.addressJson == this.addressJson &&
          other.isActive == this.isActive);
}

class SuppliersCompanion extends UpdateCompanion<SupplierRow> {
  final Value<String> id;
  final Value<int> revision;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  final Value<String> name;
  final Value<String> phone;
  final Value<String?> taxId;
  final Value<String?> addressJson;
  final Value<bool> isActive;
  final Value<int> rowid;
  const SuppliersCompanion({
    this.id = const Value.absent(),
    this.revision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.name = const Value.absent(),
    this.phone = const Value.absent(),
    this.taxId = const Value.absent(),
    this.addressJson = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SuppliersCompanion.insert({
    required String id,
    required int revision,
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
    required String name,
    required String phone,
    this.taxId = const Value.absent(),
    this.addressJson = const Value.absent(),
    this.isActive = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       revision = Value(revision),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt),
       name = Value(name),
       phone = Value(phone);
  static Insertable<SupplierRow> custom({
    Expression<String>? id,
    Expression<int>? revision,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
    Expression<String>? name,
    Expression<String>? phone,
    Expression<String>? taxId,
    Expression<String>? addressJson,
    Expression<bool>? isActive,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (revision != null) 'revision': revision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (name != null) 'name': name,
      if (phone != null) 'phone': phone,
      if (taxId != null) 'tax_id': taxId,
      if (addressJson != null) 'address_json': addressJson,
      if (isActive != null) 'is_active': isActive,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SuppliersCompanion copyWith({
    Value<String>? id,
    Value<int>? revision,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
    Value<String>? name,
    Value<String>? phone,
    Value<String?>? taxId,
    Value<String?>? addressJson,
    Value<bool>? isActive,
    Value<int>? rowid,
  }) {
    return SuppliersCompanion(
      id: id ?? this.id,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      taxId: taxId ?? this.taxId,
      addressJson: addressJson ?? this.addressJson,
      isActive: isActive ?? this.isActive,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (phone.present) {
      map['phone'] = Variable<String>(phone.value);
    }
    if (taxId.present) {
      map['tax_id'] = Variable<String>(taxId.value);
    }
    if (addressJson.present) {
      map['address_json'] = Variable<String>(addressJson.value);
    }
    if (isActive.present) {
      map['is_active'] = Variable<bool>(isActive.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SuppliersCompanion(')
          ..write('id: $id, ')
          ..write('revision: $revision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('name: $name, ')
          ..write('phone: $phone, ')
          ..write('taxId: $taxId, ')
          ..write('addressJson: $addressJson, ')
          ..write('isActive: $isActive, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PartyBalancesTable extends PartyBalances
    with TableInfo<$PartyBalancesTable, PartyBalanceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PartyBalancesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _partyTypeMeta = const VerificationMeta(
    'partyType',
  );
  @override
  late final GeneratedColumn<String> partyType = GeneratedColumn<String>(
    'party_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _partyIdMeta = const VerificationMeta(
    'partyId',
  );
  @override
  late final GeneratedColumn<String> partyId = GeneratedColumn<String>(
    'party_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _balanceMeta = const VerificationMeta(
    'balance',
  );
  @override
  late final GeneratedColumn<int> balance = GeneratedColumn<int>(
    'balance',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    partyType,
    partyId,
    balance,
    revision,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'party_balances';
  @override
  VerificationContext validateIntegrity(
    Insertable<PartyBalanceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('party_type')) {
      context.handle(
        _partyTypeMeta,
        partyType.isAcceptableOrUnknown(data['party_type']!, _partyTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_partyTypeMeta);
    }
    if (data.containsKey('party_id')) {
      context.handle(
        _partyIdMeta,
        partyId.isAcceptableOrUnknown(data['party_id']!, _partyIdMeta),
      );
    } else if (isInserting) {
      context.missing(_partyIdMeta);
    }
    if (data.containsKey('balance')) {
      context.handle(
        _balanceMeta,
        balance.isAcceptableOrUnknown(data['balance']!, _balanceMeta),
      );
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PartyBalanceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PartyBalanceRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      partyType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}party_type'],
      )!,
      partyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}party_id'],
      )!,
      balance: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}balance'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PartyBalancesTable createAlias(String alias) {
    return $PartyBalancesTable(attachedDatabase, alias);
  }
}

class PartyBalanceRow extends DataClass implements Insertable<PartyBalanceRow> {
  /// Composite key: `customer_{id}` or `supplier_{id}`.
  final String id;

  /// `customer` or `supplier`.
  final String partyType;
  final String partyId;

  /// Signed balance in piastres.
  final int balance;
  final int revision;
  final int updatedAt;
  const PartyBalanceRow({
    required this.id,
    required this.partyType,
    required this.partyId,
    required this.balance,
    required this.revision,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['party_type'] = Variable<String>(partyType);
    map['party_id'] = Variable<String>(partyId);
    map['balance'] = Variable<int>(balance);
    map['revision'] = Variable<int>(revision);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  PartyBalancesCompanion toCompanion(bool nullToAbsent) {
    return PartyBalancesCompanion(
      id: Value(id),
      partyType: Value(partyType),
      partyId: Value(partyId),
      balance: Value(balance),
      revision: Value(revision),
      updatedAt: Value(updatedAt),
    );
  }

  factory PartyBalanceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PartyBalanceRow(
      id: serializer.fromJson<String>(json['id']),
      partyType: serializer.fromJson<String>(json['partyType']),
      partyId: serializer.fromJson<String>(json['partyId']),
      balance: serializer.fromJson<int>(json['balance']),
      revision: serializer.fromJson<int>(json['revision']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'partyType': serializer.toJson<String>(partyType),
      'partyId': serializer.toJson<String>(partyId),
      'balance': serializer.toJson<int>(balance),
      'revision': serializer.toJson<int>(revision),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  PartyBalanceRow copyWith({
    String? id,
    String? partyType,
    String? partyId,
    int? balance,
    int? revision,
    int? updatedAt,
  }) => PartyBalanceRow(
    id: id ?? this.id,
    partyType: partyType ?? this.partyType,
    partyId: partyId ?? this.partyId,
    balance: balance ?? this.balance,
    revision: revision ?? this.revision,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PartyBalanceRow copyWithCompanion(PartyBalancesCompanion data) {
    return PartyBalanceRow(
      id: data.id.present ? data.id.value : this.id,
      partyType: data.partyType.present ? data.partyType.value : this.partyType,
      partyId: data.partyId.present ? data.partyId.value : this.partyId,
      balance: data.balance.present ? data.balance.value : this.balance,
      revision: data.revision.present ? data.revision.value : this.revision,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PartyBalanceRow(')
          ..write('id: $id, ')
          ..write('partyType: $partyType, ')
          ..write('partyId: $partyId, ')
          ..write('balance: $balance, ')
          ..write('revision: $revision, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, partyType, partyId, balance, revision, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PartyBalanceRow &&
          other.id == this.id &&
          other.partyType == this.partyType &&
          other.partyId == this.partyId &&
          other.balance == this.balance &&
          other.revision == this.revision &&
          other.updatedAt == this.updatedAt);
}

class PartyBalancesCompanion extends UpdateCompanion<PartyBalanceRow> {
  final Value<String> id;
  final Value<String> partyType;
  final Value<String> partyId;
  final Value<int> balance;
  final Value<int> revision;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const PartyBalancesCompanion({
    this.id = const Value.absent(),
    this.partyType = const Value.absent(),
    this.partyId = const Value.absent(),
    this.balance = const Value.absent(),
    this.revision = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PartyBalancesCompanion.insert({
    required String id,
    required String partyType,
    required String partyId,
    this.balance = const Value.absent(),
    this.revision = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       partyType = Value(partyType),
       partyId = Value(partyId),
       updatedAt = Value(updatedAt);
  static Insertable<PartyBalanceRow> custom({
    Expression<String>? id,
    Expression<String>? partyType,
    Expression<String>? partyId,
    Expression<int>? balance,
    Expression<int>? revision,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (partyType != null) 'party_type': partyType,
      if (partyId != null) 'party_id': partyId,
      if (balance != null) 'balance': balance,
      if (revision != null) 'revision': revision,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PartyBalancesCompanion copyWith({
    Value<String>? id,
    Value<String>? partyType,
    Value<String>? partyId,
    Value<int>? balance,
    Value<int>? revision,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return PartyBalancesCompanion(
      id: id ?? this.id,
      partyType: partyType ?? this.partyType,
      partyId: partyId ?? this.partyId,
      balance: balance ?? this.balance,
      revision: revision ?? this.revision,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (partyType.present) {
      map['party_type'] = Variable<String>(partyType.value);
    }
    if (partyId.present) {
      map['party_id'] = Variable<String>(partyId.value);
    }
    if (balance.present) {
      map['balance'] = Variable<int>(balance.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PartyBalancesCompanion(')
          ..write('id: $id, ')
          ..write('partyType: $partyType, ')
          ..write('partyId: $partyId, ')
          ..write('balance: $balance, ')
          ..write('revision: $revision, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StockSnapshotTable extends StockSnapshot
    with TableInfo<$StockSnapshotTable, StockSnapshotRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StockSnapshotTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _quantityMilliMeta = const VerificationMeta(
    'quantityMilli',
  );
  @override
  late final GeneratedColumn<int> quantityMilli = GeneratedColumn<int>(
    'quantity_milli',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _appliedSeqMeta = const VerificationMeta(
    'appliedSeq',
  );
  @override
  late final GeneratedColumn<int> appliedSeq = GeneratedColumn<int>(
    'applied_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    branchId,
    productId,
    quantityMilli,
    appliedSeq,
    revision,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stock_snapshot';
  @override
  VerificationContext validateIntegrity(
    Insertable<StockSnapshotRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('quantity_milli')) {
      context.handle(
        _quantityMilliMeta,
        quantityMilli.isAcceptableOrUnknown(
          data['quantity_milli']!,
          _quantityMilliMeta,
        ),
      );
    }
    if (data.containsKey('applied_seq')) {
      context.handle(
        _appliedSeqMeta,
        appliedSeq.isAcceptableOrUnknown(data['applied_seq']!, _appliedSeqMeta),
      );
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {branchId, productId};
  @override
  StockSnapshotRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StockSnapshotRow(
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      quantityMilli: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}quantity_milli'],
      )!,
      appliedSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}applied_seq'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $StockSnapshotTable createAlias(String alias) {
    return $StockSnapshotTable(attachedDatabase, alias);
  }
}

class StockSnapshotRow extends DataClass
    implements Insertable<StockSnapshotRow> {
  final String branchId;
  final String productId;

  /// Signed quantity in thousandths of the base unit (`*Milli`).
  final int quantityMilli;

  /// Highest `device_seq` from this device already folded into [quantityMilli].
  final int appliedSeq;
  final int revision;
  final int updatedAt;
  const StockSnapshotRow({
    required this.branchId,
    required this.productId,
    required this.quantityMilli,
    required this.appliedSeq,
    required this.revision,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['branch_id'] = Variable<String>(branchId);
    map['product_id'] = Variable<String>(productId);
    map['quantity_milli'] = Variable<int>(quantityMilli);
    map['applied_seq'] = Variable<int>(appliedSeq);
    map['revision'] = Variable<int>(revision);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StockSnapshotCompanion toCompanion(bool nullToAbsent) {
    return StockSnapshotCompanion(
      branchId: Value(branchId),
      productId: Value(productId),
      quantityMilli: Value(quantityMilli),
      appliedSeq: Value(appliedSeq),
      revision: Value(revision),
      updatedAt: Value(updatedAt),
    );
  }

  factory StockSnapshotRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StockSnapshotRow(
      branchId: serializer.fromJson<String>(json['branchId']),
      productId: serializer.fromJson<String>(json['productId']),
      quantityMilli: serializer.fromJson<int>(json['quantityMilli']),
      appliedSeq: serializer.fromJson<int>(json['appliedSeq']),
      revision: serializer.fromJson<int>(json['revision']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'branchId': serializer.toJson<String>(branchId),
      'productId': serializer.toJson<String>(productId),
      'quantityMilli': serializer.toJson<int>(quantityMilli),
      'appliedSeq': serializer.toJson<int>(appliedSeq),
      'revision': serializer.toJson<int>(revision),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  StockSnapshotRow copyWith({
    String? branchId,
    String? productId,
    int? quantityMilli,
    int? appliedSeq,
    int? revision,
    int? updatedAt,
  }) => StockSnapshotRow(
    branchId: branchId ?? this.branchId,
    productId: productId ?? this.productId,
    quantityMilli: quantityMilli ?? this.quantityMilli,
    appliedSeq: appliedSeq ?? this.appliedSeq,
    revision: revision ?? this.revision,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  StockSnapshotRow copyWithCompanion(StockSnapshotCompanion data) {
    return StockSnapshotRow(
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      productId: data.productId.present ? data.productId.value : this.productId,
      quantityMilli: data.quantityMilli.present
          ? data.quantityMilli.value
          : this.quantityMilli,
      appliedSeq: data.appliedSeq.present
          ? data.appliedSeq.value
          : this.appliedSeq,
      revision: data.revision.present ? data.revision.value : this.revision,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StockSnapshotRow(')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('quantityMilli: $quantityMilli, ')
          ..write('appliedSeq: $appliedSeq, ')
          ..write('revision: $revision, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    branchId,
    productId,
    quantityMilli,
    appliedSeq,
    revision,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StockSnapshotRow &&
          other.branchId == this.branchId &&
          other.productId == this.productId &&
          other.quantityMilli == this.quantityMilli &&
          other.appliedSeq == this.appliedSeq &&
          other.revision == this.revision &&
          other.updatedAt == this.updatedAt);
}

class StockSnapshotCompanion extends UpdateCompanion<StockSnapshotRow> {
  final Value<String> branchId;
  final Value<String> productId;
  final Value<int> quantityMilli;
  final Value<int> appliedSeq;
  final Value<int> revision;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StockSnapshotCompanion({
    this.branchId = const Value.absent(),
    this.productId = const Value.absent(),
    this.quantityMilli = const Value.absent(),
    this.appliedSeq = const Value.absent(),
    this.revision = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StockSnapshotCompanion.insert({
    required String branchId,
    required String productId,
    this.quantityMilli = const Value.absent(),
    this.appliedSeq = const Value.absent(),
    this.revision = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : branchId = Value(branchId),
       productId = Value(productId),
       updatedAt = Value(updatedAt);
  static Insertable<StockSnapshotRow> custom({
    Expression<String>? branchId,
    Expression<String>? productId,
    Expression<int>? quantityMilli,
    Expression<int>? appliedSeq,
    Expression<int>? revision,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (branchId != null) 'branch_id': branchId,
      if (productId != null) 'product_id': productId,
      if (quantityMilli != null) 'quantity_milli': quantityMilli,
      if (appliedSeq != null) 'applied_seq': appliedSeq,
      if (revision != null) 'revision': revision,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StockSnapshotCompanion copyWith({
    Value<String>? branchId,
    Value<String>? productId,
    Value<int>? quantityMilli,
    Value<int>? appliedSeq,
    Value<int>? revision,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return StockSnapshotCompanion(
      branchId: branchId ?? this.branchId,
      productId: productId ?? this.productId,
      quantityMilli: quantityMilli ?? this.quantityMilli,
      appliedSeq: appliedSeq ?? this.appliedSeq,
      revision: revision ?? this.revision,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (quantityMilli.present) {
      map['quantity_milli'] = Variable<int>(quantityMilli.value);
    }
    if (appliedSeq.present) {
      map['applied_seq'] = Variable<int>(appliedSeq.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StockSnapshotCompanion(')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('quantityMilli: $quantityMilli, ')
          ..write('appliedSeq: $appliedSeq, ')
          ..write('revision: $revision, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalStockMovementsTable extends LocalStockMovements
    with TableInfo<$LocalStockMovementsTable, LocalStockMovementRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalStockMovementsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _quantityMilliMeta = const VerificationMeta(
    'quantityMilli',
  );
  @override
  late final GeneratedColumn<int> quantityMilli = GeneratedColumn<int>(
    'quantity_milli',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceTypeMeta = const VerificationMeta(
    'sourceType',
  );
  @override
  late final GeneratedColumn<String> sourceType = GeneratedColumn<String>(
    'source_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceIdMeta = const VerificationMeta(
    'sourceId',
  );
  @override
  late final GeneratedColumn<String> sourceId = GeneratedColumn<String>(
    'source_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lineNoMeta = const VerificationMeta('lineNo');
  @override
  late final GeneratedColumn<int> lineNo = GeneratedColumn<int>(
    'line_no',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceSeqMeta = const VerificationMeta(
    'deviceSeq',
  );
  @override
  late final GeneratedColumn<int> deviceSeq = GeneratedColumn<int>(
    'device_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceTimeMeta = const VerificationMeta(
    'deviceTime',
  );
  @override
  late final GeneratedColumn<int> deviceTime = GeneratedColumn<int>(
    'device_time',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    productId,
    quantityMilli,
    sourceType,
    sourceId,
    lineNo,
    deviceSeq,
    deviceTime,
    createdBy,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_stock_movements';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalStockMovementRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('quantity_milli')) {
      context.handle(
        _quantityMilliMeta,
        quantityMilli.isAcceptableOrUnknown(
          data['quantity_milli']!,
          _quantityMilliMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_quantityMilliMeta);
    }
    if (data.containsKey('source_type')) {
      context.handle(
        _sourceTypeMeta,
        sourceType.isAcceptableOrUnknown(data['source_type']!, _sourceTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceTypeMeta);
    }
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceIdMeta);
    }
    if (data.containsKey('line_no')) {
      context.handle(
        _lineNoMeta,
        lineNo.isAcceptableOrUnknown(data['line_no']!, _lineNoMeta),
      );
    } else if (isInserting) {
      context.missing(_lineNoMeta);
    }
    if (data.containsKey('device_seq')) {
      context.handle(
        _deviceSeqMeta,
        deviceSeq.isAcceptableOrUnknown(data['device_seq']!, _deviceSeqMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceSeqMeta);
    }
    if (data.containsKey('device_time')) {
      context.handle(
        _deviceTimeMeta,
        deviceTime.isAcceptableOrUnknown(data['device_time']!, _deviceTimeMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceTimeMeta);
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalStockMovementRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalStockMovementRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      quantityMilli: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}quantity_milli'],
      )!,
      sourceType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_type'],
      )!,
      sourceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_id'],
      )!,
      lineNo: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}line_no'],
      )!,
      deviceSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_seq'],
      )!,
      deviceTime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_time'],
      )!,
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      ),
    );
  }

  @override
  $LocalStockMovementsTable createAlias(String alias) {
    return $LocalStockMovementsTable(attachedDatabase, alias);
  }
}

class LocalStockMovementRow extends DataClass
    implements Insertable<LocalStockMovementRow> {
  final String id;
  final String branchId;
  final String productId;

  /// Signed delta in thousandths of the base unit (`+` in, `-` out).
  final int quantityMilli;

  /// `OPENING | PURCHASE | PURCHASE_RETURN | SALE | SALE_RETURN | TRANSFER_OUT
  /// | TRANSFER_IN | COUNT | WASTE`.
  final String sourceType;
  final String sourceId;
  final int lineNo;
  final int deviceSeq;
  final int deviceTime;

  /// Actor `memberId` from the originating document (`core-schema §5.4`,
  /// `docs/decisions.md` #22). Nullable for rows migrated from schema v2.
  final String? createdBy;
  const LocalStockMovementRow({
    required this.id,
    required this.branchId,
    required this.productId,
    required this.quantityMilli,
    required this.sourceType,
    required this.sourceId,
    required this.lineNo,
    required this.deviceSeq,
    required this.deviceTime,
    this.createdBy,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    map['product_id'] = Variable<String>(productId);
    map['quantity_milli'] = Variable<int>(quantityMilli);
    map['source_type'] = Variable<String>(sourceType);
    map['source_id'] = Variable<String>(sourceId);
    map['line_no'] = Variable<int>(lineNo);
    map['device_seq'] = Variable<int>(deviceSeq);
    map['device_time'] = Variable<int>(deviceTime);
    if (!nullToAbsent || createdBy != null) {
      map['created_by'] = Variable<String>(createdBy);
    }
    return map;
  }

  LocalStockMovementsCompanion toCompanion(bool nullToAbsent) {
    return LocalStockMovementsCompanion(
      id: Value(id),
      branchId: Value(branchId),
      productId: Value(productId),
      quantityMilli: Value(quantityMilli),
      sourceType: Value(sourceType),
      sourceId: Value(sourceId),
      lineNo: Value(lineNo),
      deviceSeq: Value(deviceSeq),
      deviceTime: Value(deviceTime),
      createdBy: createdBy == null && nullToAbsent
          ? const Value.absent()
          : Value(createdBy),
    );
  }

  factory LocalStockMovementRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalStockMovementRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      productId: serializer.fromJson<String>(json['productId']),
      quantityMilli: serializer.fromJson<int>(json['quantityMilli']),
      sourceType: serializer.fromJson<String>(json['sourceType']),
      sourceId: serializer.fromJson<String>(json['sourceId']),
      lineNo: serializer.fromJson<int>(json['lineNo']),
      deviceSeq: serializer.fromJson<int>(json['deviceSeq']),
      deviceTime: serializer.fromJson<int>(json['deviceTime']),
      createdBy: serializer.fromJson<String?>(json['createdBy']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'productId': serializer.toJson<String>(productId),
      'quantityMilli': serializer.toJson<int>(quantityMilli),
      'sourceType': serializer.toJson<String>(sourceType),
      'sourceId': serializer.toJson<String>(sourceId),
      'lineNo': serializer.toJson<int>(lineNo),
      'deviceSeq': serializer.toJson<int>(deviceSeq),
      'deviceTime': serializer.toJson<int>(deviceTime),
      'createdBy': serializer.toJson<String?>(createdBy),
    };
  }

  LocalStockMovementRow copyWith({
    String? id,
    String? branchId,
    String? productId,
    int? quantityMilli,
    String? sourceType,
    String? sourceId,
    int? lineNo,
    int? deviceSeq,
    int? deviceTime,
    Value<String?> createdBy = const Value.absent(),
  }) => LocalStockMovementRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    productId: productId ?? this.productId,
    quantityMilli: quantityMilli ?? this.quantityMilli,
    sourceType: sourceType ?? this.sourceType,
    sourceId: sourceId ?? this.sourceId,
    lineNo: lineNo ?? this.lineNo,
    deviceSeq: deviceSeq ?? this.deviceSeq,
    deviceTime: deviceTime ?? this.deviceTime,
    createdBy: createdBy.present ? createdBy.value : this.createdBy,
  );
  LocalStockMovementRow copyWithCompanion(LocalStockMovementsCompanion data) {
    return LocalStockMovementRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      productId: data.productId.present ? data.productId.value : this.productId,
      quantityMilli: data.quantityMilli.present
          ? data.quantityMilli.value
          : this.quantityMilli,
      sourceType: data.sourceType.present
          ? data.sourceType.value
          : this.sourceType,
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      lineNo: data.lineNo.present ? data.lineNo.value : this.lineNo,
      deviceSeq: data.deviceSeq.present ? data.deviceSeq.value : this.deviceSeq,
      deviceTime: data.deviceTime.present
          ? data.deviceTime.value
          : this.deviceTime,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalStockMovementRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('quantityMilli: $quantityMilli, ')
          ..write('sourceType: $sourceType, ')
          ..write('sourceId: $sourceId, ')
          ..write('lineNo: $lineNo, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('createdBy: $createdBy')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    branchId,
    productId,
    quantityMilli,
    sourceType,
    sourceId,
    lineNo,
    deviceSeq,
    deviceTime,
    createdBy,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalStockMovementRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.productId == this.productId &&
          other.quantityMilli == this.quantityMilli &&
          other.sourceType == this.sourceType &&
          other.sourceId == this.sourceId &&
          other.lineNo == this.lineNo &&
          other.deviceSeq == this.deviceSeq &&
          other.deviceTime == this.deviceTime &&
          other.createdBy == this.createdBy);
}

class LocalStockMovementsCompanion
    extends UpdateCompanion<LocalStockMovementRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String> productId;
  final Value<int> quantityMilli;
  final Value<String> sourceType;
  final Value<String> sourceId;
  final Value<int> lineNo;
  final Value<int> deviceSeq;
  final Value<int> deviceTime;
  final Value<String?> createdBy;
  final Value<int> rowid;
  const LocalStockMovementsCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.productId = const Value.absent(),
    this.quantityMilli = const Value.absent(),
    this.sourceType = const Value.absent(),
    this.sourceId = const Value.absent(),
    this.lineNo = const Value.absent(),
    this.deviceSeq = const Value.absent(),
    this.deviceTime = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalStockMovementsCompanion.insert({
    required String id,
    required String branchId,
    required String productId,
    required int quantityMilli,
    required String sourceType,
    required String sourceId,
    required int lineNo,
    required int deviceSeq,
    required int deviceTime,
    this.createdBy = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       productId = Value(productId),
       quantityMilli = Value(quantityMilli),
       sourceType = Value(sourceType),
       sourceId = Value(sourceId),
       lineNo = Value(lineNo),
       deviceSeq = Value(deviceSeq),
       deviceTime = Value(deviceTime);
  static Insertable<LocalStockMovementRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? productId,
    Expression<int>? quantityMilli,
    Expression<String>? sourceType,
    Expression<String>? sourceId,
    Expression<int>? lineNo,
    Expression<int>? deviceSeq,
    Expression<int>? deviceTime,
    Expression<String>? createdBy,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (productId != null) 'product_id': productId,
      if (quantityMilli != null) 'quantity_milli': quantityMilli,
      if (sourceType != null) 'source_type': sourceType,
      if (sourceId != null) 'source_id': sourceId,
      if (lineNo != null) 'line_no': lineNo,
      if (deviceSeq != null) 'device_seq': deviceSeq,
      if (deviceTime != null) 'device_time': deviceTime,
      if (createdBy != null) 'created_by': createdBy,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalStockMovementsCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String>? productId,
    Value<int>? quantityMilli,
    Value<String>? sourceType,
    Value<String>? sourceId,
    Value<int>? lineNo,
    Value<int>? deviceSeq,
    Value<int>? deviceTime,
    Value<String?>? createdBy,
    Value<int>? rowid,
  }) {
    return LocalStockMovementsCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      productId: productId ?? this.productId,
      quantityMilli: quantityMilli ?? this.quantityMilli,
      sourceType: sourceType ?? this.sourceType,
      sourceId: sourceId ?? this.sourceId,
      lineNo: lineNo ?? this.lineNo,
      deviceSeq: deviceSeq ?? this.deviceSeq,
      deviceTime: deviceTime ?? this.deviceTime,
      createdBy: createdBy ?? this.createdBy,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (quantityMilli.present) {
      map['quantity_milli'] = Variable<int>(quantityMilli.value);
    }
    if (sourceType.present) {
      map['source_type'] = Variable<String>(sourceType.value);
    }
    if (sourceId.present) {
      map['source_id'] = Variable<String>(sourceId.value);
    }
    if (lineNo.present) {
      map['line_no'] = Variable<int>(lineNo.value);
    }
    if (deviceSeq.present) {
      map['device_seq'] = Variable<int>(deviceSeq.value);
    }
    if (deviceTime.present) {
      map['device_time'] = Variable<int>(deviceTime.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalStockMovementsCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('quantityMilli: $quantityMilli, ')
          ..write('sourceType: $sourceType, ')
          ..write('sourceId: $sourceId, ')
          ..write('lineNo: $lineNo, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('createdBy: $createdBy, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OpeningBalancesTable extends OpeningBalances
    with TableInfo<$OpeningBalancesTable, OpeningBalanceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OpeningBalancesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceSeqMeta = const VerificationMeta(
    'deviceSeq',
  );
  @override
  late final GeneratedColumn<int> deviceSeq = GeneratedColumn<int>(
    'device_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceTimeMeta = const VerificationMeta(
    'deviceTime',
  );
  @override
  late final GeneratedColumn<int> deviceTime = GeneratedColumn<int>(
    'device_time',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _businessDayMeta = const VerificationMeta(
    'businessDay',
  );
  @override
  late final GeneratedColumn<String> businessDay = GeneratedColumn<String>(
    'business_day',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadHashMeta = const VerificationMeta(
    'payloadHash',
  );
  @override
  late final GeneratedColumn<String> payloadHash = GeneratedColumn<String>(
    'payload_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _syncedAtMeta = const VerificationMeta(
    'syncedAt',
  );
  @override
  late final GeneratedColumn<int> syncedAt = GeneratedColumn<int>(
    'synced_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _linesJsonMeta = const VerificationMeta(
    'linesJson',
  );
  @override
  late final GeneratedColumn<String> linesJson = GeneratedColumn<String>(
    'lines_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lineCountMeta = const VerificationMeta(
    'lineCount',
  );
  @override
  late final GeneratedColumn<int> lineCount = GeneratedColumn<int>(
    'line_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    notes,
    linesJson,
    lineCount,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'opening_balances';
  @override
  VerificationContext validateIntegrity(
    Insertable<OpeningBalanceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('device_seq')) {
      context.handle(
        _deviceSeqMeta,
        deviceSeq.isAcceptableOrUnknown(data['device_seq']!, _deviceSeqMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceSeqMeta);
    }
    if (data.containsKey('device_time')) {
      context.handle(
        _deviceTimeMeta,
        deviceTime.isAcceptableOrUnknown(data['device_time']!, _deviceTimeMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceTimeMeta);
    }
    if (data.containsKey('business_day')) {
      context.handle(
        _businessDayMeta,
        businessDay.isAcceptableOrUnknown(
          data['business_day']!,
          _businessDayMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_businessDayMeta);
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    } else if (isInserting) {
      context.missing(_createdByMeta);
    }
    if (data.containsKey('payload_hash')) {
      context.handle(
        _payloadHashMeta,
        payloadHash.isAcceptableOrUnknown(
          data['payload_hash']!,
          _payloadHashMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadHashMeta);
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('synced_at')) {
      context.handle(
        _syncedAtMeta,
        syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('lines_json')) {
      context.handle(
        _linesJsonMeta,
        linesJson.isAcceptableOrUnknown(data['lines_json']!, _linesJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_linesJsonMeta);
    }
    if (data.containsKey('line_count')) {
      context.handle(
        _lineCountMeta,
        lineCount.isAcceptableOrUnknown(data['line_count']!, _lineCountMeta),
      );
    } else if (isInserting) {
      context.missing(_lineCountMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  OpeningBalanceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OpeningBalanceRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      deviceSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_seq'],
      )!,
      deviceTime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_time'],
      )!,
      businessDay: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}business_day'],
      )!,
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      payloadHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_hash'],
      )!,
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      syncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at'],
      ),
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      linesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lines_json'],
      )!,
      lineCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}line_count'],
      )!,
    );
  }

  @override
  $OpeningBalancesTable createAlias(String alias) {
    return $OpeningBalancesTable(attachedDatabase, alias);
  }
}

class OpeningBalanceRow extends DataClass
    implements Insertable<OpeningBalanceRow> {
  /// Monotonic 26-char Crockford ULID minted at commit.
  final String id;
  final String branchId;
  final String deviceId;

  /// Outbox sequence number (`= sync_outbox.seq`).
  final int deviceSeq;

  /// Business timestamp (epoch ms UTC).
  final int deviceTime;

  /// `yyyyMMdd` business day in company timezone (`Africa/Cairo`).
  final String businessDay;

  /// Acting member ULID (`core-schema §1.6(b)`).
  final String createdBy;

  /// SHA-256 hex digest of canonical JSON (`hash_v1`).
  final String payloadHash;

  /// Local mirror of outbox status: `pending | synced | poison`.
  final String syncStatus;

  /// Server ACK timestamp (epoch ms UTC) once synced.
  final int? syncedAt;
  final String? notes;

  /// Canonical JSON array of opening-balance line snapshots:
  /// `[{lineNo, productId, productName, quantityMilli, unitCost}]`.
  final String linesJson;
  final int lineCount;
  const OpeningBalanceRow({
    required this.id,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTime,
    required this.businessDay,
    required this.createdBy,
    required this.payloadHash,
    required this.syncStatus,
    this.syncedAt,
    this.notes,
    required this.linesJson,
    required this.lineCount,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    map['device_id'] = Variable<String>(deviceId);
    map['device_seq'] = Variable<int>(deviceSeq);
    map['device_time'] = Variable<int>(deviceTime);
    map['business_day'] = Variable<String>(businessDay);
    map['created_by'] = Variable<String>(createdBy);
    map['payload_hash'] = Variable<String>(payloadHash);
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<int>(syncedAt);
    }
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['lines_json'] = Variable<String>(linesJson);
    map['line_count'] = Variable<int>(lineCount);
    return map;
  }

  OpeningBalancesCompanion toCompanion(bool nullToAbsent) {
    return OpeningBalancesCompanion(
      id: Value(id),
      branchId: Value(branchId),
      deviceId: Value(deviceId),
      deviceSeq: Value(deviceSeq),
      deviceTime: Value(deviceTime),
      businessDay: Value(businessDay),
      createdBy: Value(createdBy),
      payloadHash: Value(payloadHash),
      syncStatus: Value(syncStatus),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      linesJson: Value(linesJson),
      lineCount: Value(lineCount),
    );
  }

  factory OpeningBalanceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OpeningBalanceRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      deviceSeq: serializer.fromJson<int>(json['deviceSeq']),
      deviceTime: serializer.fromJson<int>(json['deviceTime']),
      businessDay: serializer.fromJson<String>(json['businessDay']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      payloadHash: serializer.fromJson<String>(json['payloadHash']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      syncedAt: serializer.fromJson<int?>(json['syncedAt']),
      notes: serializer.fromJson<String?>(json['notes']),
      linesJson: serializer.fromJson<String>(json['linesJson']),
      lineCount: serializer.fromJson<int>(json['lineCount']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'deviceId': serializer.toJson<String>(deviceId),
      'deviceSeq': serializer.toJson<int>(deviceSeq),
      'deviceTime': serializer.toJson<int>(deviceTime),
      'businessDay': serializer.toJson<String>(businessDay),
      'createdBy': serializer.toJson<String>(createdBy),
      'payloadHash': serializer.toJson<String>(payloadHash),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'syncedAt': serializer.toJson<int?>(syncedAt),
      'notes': serializer.toJson<String?>(notes),
      'linesJson': serializer.toJson<String>(linesJson),
      'lineCount': serializer.toJson<int>(lineCount),
    };
  }

  OpeningBalanceRow copyWith({
    String? id,
    String? branchId,
    String? deviceId,
    int? deviceSeq,
    int? deviceTime,
    String? businessDay,
    String? createdBy,
    String? payloadHash,
    String? syncStatus,
    Value<int?> syncedAt = const Value.absent(),
    Value<String?> notes = const Value.absent(),
    String? linesJson,
    int? lineCount,
  }) => OpeningBalanceRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    deviceId: deviceId ?? this.deviceId,
    deviceSeq: deviceSeq ?? this.deviceSeq,
    deviceTime: deviceTime ?? this.deviceTime,
    businessDay: businessDay ?? this.businessDay,
    createdBy: createdBy ?? this.createdBy,
    payloadHash: payloadHash ?? this.payloadHash,
    syncStatus: syncStatus ?? this.syncStatus,
    syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
    notes: notes.present ? notes.value : this.notes,
    linesJson: linesJson ?? this.linesJson,
    lineCount: lineCount ?? this.lineCount,
  );
  OpeningBalanceRow copyWithCompanion(OpeningBalancesCompanion data) {
    return OpeningBalanceRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      deviceSeq: data.deviceSeq.present ? data.deviceSeq.value : this.deviceSeq,
      deviceTime: data.deviceTime.present
          ? data.deviceTime.value
          : this.deviceTime,
      businessDay: data.businessDay.present
          ? data.businessDay.value
          : this.businessDay,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      payloadHash: data.payloadHash.present
          ? data.payloadHash.value
          : this.payloadHash,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
      notes: data.notes.present ? data.notes.value : this.notes,
      linesJson: data.linesJson.present ? data.linesJson.value : this.linesJson,
      lineCount: data.lineCount.present ? data.lineCount.value : this.lineCount,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OpeningBalanceRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('notes: $notes, ')
          ..write('linesJson: $linesJson, ')
          ..write('lineCount: $lineCount')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    notes,
    linesJson,
    lineCount,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OpeningBalanceRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.deviceId == this.deviceId &&
          other.deviceSeq == this.deviceSeq &&
          other.deviceTime == this.deviceTime &&
          other.businessDay == this.businessDay &&
          other.createdBy == this.createdBy &&
          other.payloadHash == this.payloadHash &&
          other.syncStatus == this.syncStatus &&
          other.syncedAt == this.syncedAt &&
          other.notes == this.notes &&
          other.linesJson == this.linesJson &&
          other.lineCount == this.lineCount);
}

class OpeningBalancesCompanion extends UpdateCompanion<OpeningBalanceRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String> deviceId;
  final Value<int> deviceSeq;
  final Value<int> deviceTime;
  final Value<String> businessDay;
  final Value<String> createdBy;
  final Value<String> payloadHash;
  final Value<String> syncStatus;
  final Value<int?> syncedAt;
  final Value<String?> notes;
  final Value<String> linesJson;
  final Value<int> lineCount;
  final Value<int> rowid;
  const OpeningBalancesCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.deviceSeq = const Value.absent(),
    this.deviceTime = const Value.absent(),
    this.businessDay = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.payloadHash = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.notes = const Value.absent(),
    this.linesJson = const Value.absent(),
    this.lineCount = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OpeningBalancesCompanion.insert({
    required String id,
    required String branchId,
    required String deviceId,
    required int deviceSeq,
    required int deviceTime,
    required String businessDay,
    required String createdBy,
    required String payloadHash,
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.notes = const Value.absent(),
    required String linesJson,
    required int lineCount,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       deviceId = Value(deviceId),
       deviceSeq = Value(deviceSeq),
       deviceTime = Value(deviceTime),
       businessDay = Value(businessDay),
       createdBy = Value(createdBy),
       payloadHash = Value(payloadHash),
       linesJson = Value(linesJson),
       lineCount = Value(lineCount);
  static Insertable<OpeningBalanceRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? deviceId,
    Expression<int>? deviceSeq,
    Expression<int>? deviceTime,
    Expression<String>? businessDay,
    Expression<String>? createdBy,
    Expression<String>? payloadHash,
    Expression<String>? syncStatus,
    Expression<int>? syncedAt,
    Expression<String>? notes,
    Expression<String>? linesJson,
    Expression<int>? lineCount,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (deviceId != null) 'device_id': deviceId,
      if (deviceSeq != null) 'device_seq': deviceSeq,
      if (deviceTime != null) 'device_time': deviceTime,
      if (businessDay != null) 'business_day': businessDay,
      if (createdBy != null) 'created_by': createdBy,
      if (payloadHash != null) 'payload_hash': payloadHash,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (notes != null) 'notes': notes,
      if (linesJson != null) 'lines_json': linesJson,
      if (lineCount != null) 'line_count': lineCount,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OpeningBalancesCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String>? deviceId,
    Value<int>? deviceSeq,
    Value<int>? deviceTime,
    Value<String>? businessDay,
    Value<String>? createdBy,
    Value<String>? payloadHash,
    Value<String>? syncStatus,
    Value<int?>? syncedAt,
    Value<String?>? notes,
    Value<String>? linesJson,
    Value<int>? lineCount,
    Value<int>? rowid,
  }) {
    return OpeningBalancesCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      deviceId: deviceId ?? this.deviceId,
      deviceSeq: deviceSeq ?? this.deviceSeq,
      deviceTime: deviceTime ?? this.deviceTime,
      businessDay: businessDay ?? this.businessDay,
      createdBy: createdBy ?? this.createdBy,
      payloadHash: payloadHash ?? this.payloadHash,
      syncStatus: syncStatus ?? this.syncStatus,
      syncedAt: syncedAt ?? this.syncedAt,
      notes: notes ?? this.notes,
      linesJson: linesJson ?? this.linesJson,
      lineCount: lineCount ?? this.lineCount,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (deviceSeq.present) {
      map['device_seq'] = Variable<int>(deviceSeq.value);
    }
    if (deviceTime.present) {
      map['device_time'] = Variable<int>(deviceTime.value);
    }
    if (businessDay.present) {
      map['business_day'] = Variable<String>(businessDay.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (payloadHash.present) {
      map['payload_hash'] = Variable<String>(payloadHash.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<int>(syncedAt.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (linesJson.present) {
      map['lines_json'] = Variable<String>(linesJson.value);
    }
    if (lineCount.present) {
      map['line_count'] = Variable<int>(lineCount.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OpeningBalancesCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('notes: $notes, ')
          ..write('linesJson: $linesJson, ')
          ..write('lineCount: $lineCount, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StockCountsTable extends StockCounts
    with TableInfo<$StockCountsTable, StockCountRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StockCountsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceSeqMeta = const VerificationMeta(
    'deviceSeq',
  );
  @override
  late final GeneratedColumn<int> deviceSeq = GeneratedColumn<int>(
    'device_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceTimeMeta = const VerificationMeta(
    'deviceTime',
  );
  @override
  late final GeneratedColumn<int> deviceTime = GeneratedColumn<int>(
    'device_time',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _businessDayMeta = const VerificationMeta(
    'businessDay',
  );
  @override
  late final GeneratedColumn<String> businessDay = GeneratedColumn<String>(
    'business_day',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadHashMeta = const VerificationMeta(
    'payloadHash',
  );
  @override
  late final GeneratedColumn<String> payloadHash = GeneratedColumn<String>(
    'payload_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _syncedAtMeta = const VerificationMeta(
    'syncedAt',
  );
  @override
  late final GeneratedColumn<int> syncedAt = GeneratedColumn<int>(
    'synced_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _categoryIdMeta = const VerificationMeta(
    'categoryId',
  );
  @override
  late final GeneratedColumn<String> categoryId = GeneratedColumn<String>(
    'category_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _linesJsonMeta = const VerificationMeta(
    'linesJson',
  );
  @override
  late final GeneratedColumn<String> linesJson = GeneratedColumn<String>(
    'lines_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _diffLineCountMeta = const VerificationMeta(
    'diffLineCount',
  );
  @override
  late final GeneratedColumn<int> diffLineCount = GeneratedColumn<int>(
    'diff_line_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _totalDiffValuePiastresMeta =
      const VerificationMeta('totalDiffValuePiastres');
  @override
  late final GeneratedColumn<int> totalDiffValuePiastres = GeneratedColumn<int>(
    'total_diff_value_piastres',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    categoryId,
    notes,
    linesJson,
    diffLineCount,
    totalDiffValuePiastres,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stock_counts';
  @override
  VerificationContext validateIntegrity(
    Insertable<StockCountRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('device_seq')) {
      context.handle(
        _deviceSeqMeta,
        deviceSeq.isAcceptableOrUnknown(data['device_seq']!, _deviceSeqMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceSeqMeta);
    }
    if (data.containsKey('device_time')) {
      context.handle(
        _deviceTimeMeta,
        deviceTime.isAcceptableOrUnknown(data['device_time']!, _deviceTimeMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceTimeMeta);
    }
    if (data.containsKey('business_day')) {
      context.handle(
        _businessDayMeta,
        businessDay.isAcceptableOrUnknown(
          data['business_day']!,
          _businessDayMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_businessDayMeta);
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    } else if (isInserting) {
      context.missing(_createdByMeta);
    }
    if (data.containsKey('payload_hash')) {
      context.handle(
        _payloadHashMeta,
        payloadHash.isAcceptableOrUnknown(
          data['payload_hash']!,
          _payloadHashMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadHashMeta);
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('synced_at')) {
      context.handle(
        _syncedAtMeta,
        syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta),
      );
    }
    if (data.containsKey('category_id')) {
      context.handle(
        _categoryIdMeta,
        categoryId.isAcceptableOrUnknown(data['category_id']!, _categoryIdMeta),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('lines_json')) {
      context.handle(
        _linesJsonMeta,
        linesJson.isAcceptableOrUnknown(data['lines_json']!, _linesJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_linesJsonMeta);
    }
    if (data.containsKey('diff_line_count')) {
      context.handle(
        _diffLineCountMeta,
        diffLineCount.isAcceptableOrUnknown(
          data['diff_line_count']!,
          _diffLineCountMeta,
        ),
      );
    }
    if (data.containsKey('total_diff_value_piastres')) {
      context.handle(
        _totalDiffValuePiastresMeta,
        totalDiffValuePiastres.isAcceptableOrUnknown(
          data['total_diff_value_piastres']!,
          _totalDiffValuePiastresMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StockCountRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StockCountRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      deviceSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_seq'],
      )!,
      deviceTime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_time'],
      )!,
      businessDay: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}business_day'],
      )!,
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      payloadHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_hash'],
      )!,
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      syncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at'],
      ),
      categoryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category_id'],
      ),
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      linesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lines_json'],
      )!,
      diffLineCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}diff_line_count'],
      )!,
      totalDiffValuePiastres: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_diff_value_piastres'],
      )!,
    );
  }

  @override
  $StockCountsTable createAlias(String alias) {
    return $StockCountsTable(attachedDatabase, alias);
  }
}

class StockCountRow extends DataClass implements Insertable<StockCountRow> {
  /// Monotonic 26-char Crockford ULID minted at commit.
  final String id;
  final String branchId;
  final String deviceId;

  /// Outbox sequence number (`= sync_outbox.seq`).
  final int deviceSeq;

  /// Business timestamp (epoch ms UTC).
  final int deviceTime;

  /// `yyyyMMdd` business day in company timezone (`Africa/Cairo`).
  final String businessDay;

  /// Acting member ULID (`core-schema §1.6(b)`).
  final String createdBy;

  /// SHA-256 hex digest of canonical JSON (`hash_v1`).
  final String payloadHash;

  /// Local mirror of outbox status: `pending | synced | poison`.
  final String syncStatus;

  /// Server ACK timestamp (epoch ms UTC) once synced.
  final int? syncedAt;

  /// Optional category ULID for partial category counts (`null` = full count).
  final String? categoryId;
  final String? notes;

  /// Canonical JSON array of counted line snapshots:
  /// `[{lineNo, productId, productName, expectedMilli, countedMilli,
  /// diffMilli, unitCost}]`.
  final String linesJson;

  /// Number of counted lines with `diffMilli != 0`.
  final int diffLineCount;

  /// Signed valuation of count variances in integer piastres.
  final int totalDiffValuePiastres;
  const StockCountRow({
    required this.id,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTime,
    required this.businessDay,
    required this.createdBy,
    required this.payloadHash,
    required this.syncStatus,
    this.syncedAt,
    this.categoryId,
    this.notes,
    required this.linesJson,
    required this.diffLineCount,
    required this.totalDiffValuePiastres,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    map['device_id'] = Variable<String>(deviceId);
    map['device_seq'] = Variable<int>(deviceSeq);
    map['device_time'] = Variable<int>(deviceTime);
    map['business_day'] = Variable<String>(businessDay);
    map['created_by'] = Variable<String>(createdBy);
    map['payload_hash'] = Variable<String>(payloadHash);
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<int>(syncedAt);
    }
    if (!nullToAbsent || categoryId != null) {
      map['category_id'] = Variable<String>(categoryId);
    }
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['lines_json'] = Variable<String>(linesJson);
    map['diff_line_count'] = Variable<int>(diffLineCount);
    map['total_diff_value_piastres'] = Variable<int>(totalDiffValuePiastres);
    return map;
  }

  StockCountsCompanion toCompanion(bool nullToAbsent) {
    return StockCountsCompanion(
      id: Value(id),
      branchId: Value(branchId),
      deviceId: Value(deviceId),
      deviceSeq: Value(deviceSeq),
      deviceTime: Value(deviceTime),
      businessDay: Value(businessDay),
      createdBy: Value(createdBy),
      payloadHash: Value(payloadHash),
      syncStatus: Value(syncStatus),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
      categoryId: categoryId == null && nullToAbsent
          ? const Value.absent()
          : Value(categoryId),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      linesJson: Value(linesJson),
      diffLineCount: Value(diffLineCount),
      totalDiffValuePiastres: Value(totalDiffValuePiastres),
    );
  }

  factory StockCountRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StockCountRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      deviceSeq: serializer.fromJson<int>(json['deviceSeq']),
      deviceTime: serializer.fromJson<int>(json['deviceTime']),
      businessDay: serializer.fromJson<String>(json['businessDay']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      payloadHash: serializer.fromJson<String>(json['payloadHash']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      syncedAt: serializer.fromJson<int?>(json['syncedAt']),
      categoryId: serializer.fromJson<String?>(json['categoryId']),
      notes: serializer.fromJson<String?>(json['notes']),
      linesJson: serializer.fromJson<String>(json['linesJson']),
      diffLineCount: serializer.fromJson<int>(json['diffLineCount']),
      totalDiffValuePiastres: serializer.fromJson<int>(
        json['totalDiffValuePiastres'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'deviceId': serializer.toJson<String>(deviceId),
      'deviceSeq': serializer.toJson<int>(deviceSeq),
      'deviceTime': serializer.toJson<int>(deviceTime),
      'businessDay': serializer.toJson<String>(businessDay),
      'createdBy': serializer.toJson<String>(createdBy),
      'payloadHash': serializer.toJson<String>(payloadHash),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'syncedAt': serializer.toJson<int?>(syncedAt),
      'categoryId': serializer.toJson<String?>(categoryId),
      'notes': serializer.toJson<String?>(notes),
      'linesJson': serializer.toJson<String>(linesJson),
      'diffLineCount': serializer.toJson<int>(diffLineCount),
      'totalDiffValuePiastres': serializer.toJson<int>(totalDiffValuePiastres),
    };
  }

  StockCountRow copyWith({
    String? id,
    String? branchId,
    String? deviceId,
    int? deviceSeq,
    int? deviceTime,
    String? businessDay,
    String? createdBy,
    String? payloadHash,
    String? syncStatus,
    Value<int?> syncedAt = const Value.absent(),
    Value<String?> categoryId = const Value.absent(),
    Value<String?> notes = const Value.absent(),
    String? linesJson,
    int? diffLineCount,
    int? totalDiffValuePiastres,
  }) => StockCountRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    deviceId: deviceId ?? this.deviceId,
    deviceSeq: deviceSeq ?? this.deviceSeq,
    deviceTime: deviceTime ?? this.deviceTime,
    businessDay: businessDay ?? this.businessDay,
    createdBy: createdBy ?? this.createdBy,
    payloadHash: payloadHash ?? this.payloadHash,
    syncStatus: syncStatus ?? this.syncStatus,
    syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
    categoryId: categoryId.present ? categoryId.value : this.categoryId,
    notes: notes.present ? notes.value : this.notes,
    linesJson: linesJson ?? this.linesJson,
    diffLineCount: diffLineCount ?? this.diffLineCount,
    totalDiffValuePiastres:
        totalDiffValuePiastres ?? this.totalDiffValuePiastres,
  );
  StockCountRow copyWithCompanion(StockCountsCompanion data) {
    return StockCountRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      deviceSeq: data.deviceSeq.present ? data.deviceSeq.value : this.deviceSeq,
      deviceTime: data.deviceTime.present
          ? data.deviceTime.value
          : this.deviceTime,
      businessDay: data.businessDay.present
          ? data.businessDay.value
          : this.businessDay,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      payloadHash: data.payloadHash.present
          ? data.payloadHash.value
          : this.payloadHash,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
      categoryId: data.categoryId.present
          ? data.categoryId.value
          : this.categoryId,
      notes: data.notes.present ? data.notes.value : this.notes,
      linesJson: data.linesJson.present ? data.linesJson.value : this.linesJson,
      diffLineCount: data.diffLineCount.present
          ? data.diffLineCount.value
          : this.diffLineCount,
      totalDiffValuePiastres: data.totalDiffValuePiastres.present
          ? data.totalDiffValuePiastres.value
          : this.totalDiffValuePiastres,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StockCountRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('categoryId: $categoryId, ')
          ..write('notes: $notes, ')
          ..write('linesJson: $linesJson, ')
          ..write('diffLineCount: $diffLineCount, ')
          ..write('totalDiffValuePiastres: $totalDiffValuePiastres')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    categoryId,
    notes,
    linesJson,
    diffLineCount,
    totalDiffValuePiastres,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StockCountRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.deviceId == this.deviceId &&
          other.deviceSeq == this.deviceSeq &&
          other.deviceTime == this.deviceTime &&
          other.businessDay == this.businessDay &&
          other.createdBy == this.createdBy &&
          other.payloadHash == this.payloadHash &&
          other.syncStatus == this.syncStatus &&
          other.syncedAt == this.syncedAt &&
          other.categoryId == this.categoryId &&
          other.notes == this.notes &&
          other.linesJson == this.linesJson &&
          other.diffLineCount == this.diffLineCount &&
          other.totalDiffValuePiastres == this.totalDiffValuePiastres);
}

class StockCountsCompanion extends UpdateCompanion<StockCountRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String> deviceId;
  final Value<int> deviceSeq;
  final Value<int> deviceTime;
  final Value<String> businessDay;
  final Value<String> createdBy;
  final Value<String> payloadHash;
  final Value<String> syncStatus;
  final Value<int?> syncedAt;
  final Value<String?> categoryId;
  final Value<String?> notes;
  final Value<String> linesJson;
  final Value<int> diffLineCount;
  final Value<int> totalDiffValuePiastres;
  final Value<int> rowid;
  const StockCountsCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.deviceSeq = const Value.absent(),
    this.deviceTime = const Value.absent(),
    this.businessDay = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.payloadHash = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.notes = const Value.absent(),
    this.linesJson = const Value.absent(),
    this.diffLineCount = const Value.absent(),
    this.totalDiffValuePiastres = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StockCountsCompanion.insert({
    required String id,
    required String branchId,
    required String deviceId,
    required int deviceSeq,
    required int deviceTime,
    required String businessDay,
    required String createdBy,
    required String payloadHash,
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.notes = const Value.absent(),
    required String linesJson,
    this.diffLineCount = const Value.absent(),
    this.totalDiffValuePiastres = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       deviceId = Value(deviceId),
       deviceSeq = Value(deviceSeq),
       deviceTime = Value(deviceTime),
       businessDay = Value(businessDay),
       createdBy = Value(createdBy),
       payloadHash = Value(payloadHash),
       linesJson = Value(linesJson);
  static Insertable<StockCountRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? deviceId,
    Expression<int>? deviceSeq,
    Expression<int>? deviceTime,
    Expression<String>? businessDay,
    Expression<String>? createdBy,
    Expression<String>? payloadHash,
    Expression<String>? syncStatus,
    Expression<int>? syncedAt,
    Expression<String>? categoryId,
    Expression<String>? notes,
    Expression<String>? linesJson,
    Expression<int>? diffLineCount,
    Expression<int>? totalDiffValuePiastres,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (deviceId != null) 'device_id': deviceId,
      if (deviceSeq != null) 'device_seq': deviceSeq,
      if (deviceTime != null) 'device_time': deviceTime,
      if (businessDay != null) 'business_day': businessDay,
      if (createdBy != null) 'created_by': createdBy,
      if (payloadHash != null) 'payload_hash': payloadHash,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (categoryId != null) 'category_id': categoryId,
      if (notes != null) 'notes': notes,
      if (linesJson != null) 'lines_json': linesJson,
      if (diffLineCount != null) 'diff_line_count': diffLineCount,
      if (totalDiffValuePiastres != null)
        'total_diff_value_piastres': totalDiffValuePiastres,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StockCountsCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String>? deviceId,
    Value<int>? deviceSeq,
    Value<int>? deviceTime,
    Value<String>? businessDay,
    Value<String>? createdBy,
    Value<String>? payloadHash,
    Value<String>? syncStatus,
    Value<int?>? syncedAt,
    Value<String?>? categoryId,
    Value<String?>? notes,
    Value<String>? linesJson,
    Value<int>? diffLineCount,
    Value<int>? totalDiffValuePiastres,
    Value<int>? rowid,
  }) {
    return StockCountsCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      deviceId: deviceId ?? this.deviceId,
      deviceSeq: deviceSeq ?? this.deviceSeq,
      deviceTime: deviceTime ?? this.deviceTime,
      businessDay: businessDay ?? this.businessDay,
      createdBy: createdBy ?? this.createdBy,
      payloadHash: payloadHash ?? this.payloadHash,
      syncStatus: syncStatus ?? this.syncStatus,
      syncedAt: syncedAt ?? this.syncedAt,
      categoryId: categoryId ?? this.categoryId,
      notes: notes ?? this.notes,
      linesJson: linesJson ?? this.linesJson,
      diffLineCount: diffLineCount ?? this.diffLineCount,
      totalDiffValuePiastres:
          totalDiffValuePiastres ?? this.totalDiffValuePiastres,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (deviceSeq.present) {
      map['device_seq'] = Variable<int>(deviceSeq.value);
    }
    if (deviceTime.present) {
      map['device_time'] = Variable<int>(deviceTime.value);
    }
    if (businessDay.present) {
      map['business_day'] = Variable<String>(businessDay.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (payloadHash.present) {
      map['payload_hash'] = Variable<String>(payloadHash.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<int>(syncedAt.value);
    }
    if (categoryId.present) {
      map['category_id'] = Variable<String>(categoryId.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (linesJson.present) {
      map['lines_json'] = Variable<String>(linesJson.value);
    }
    if (diffLineCount.present) {
      map['diff_line_count'] = Variable<int>(diffLineCount.value);
    }
    if (totalDiffValuePiastres.present) {
      map['total_diff_value_piastres'] = Variable<int>(
        totalDiffValuePiastres.value,
      );
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StockCountsCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('categoryId: $categoryId, ')
          ..write('notes: $notes, ')
          ..write('linesJson: $linesJson, ')
          ..write('diffLineCount: $diffLineCount, ')
          ..write('totalDiffValuePiastres: $totalDiffValuePiastres, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StockWasteTable extends StockWaste
    with TableInfo<$StockWasteTable, StockWasteRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StockWasteTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceSeqMeta = const VerificationMeta(
    'deviceSeq',
  );
  @override
  late final GeneratedColumn<int> deviceSeq = GeneratedColumn<int>(
    'device_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceTimeMeta = const VerificationMeta(
    'deviceTime',
  );
  @override
  late final GeneratedColumn<int> deviceTime = GeneratedColumn<int>(
    'device_time',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _businessDayMeta = const VerificationMeta(
    'businessDay',
  );
  @override
  late final GeneratedColumn<String> businessDay = GeneratedColumn<String>(
    'business_day',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadHashMeta = const VerificationMeta(
    'payloadHash',
  );
  @override
  late final GeneratedColumn<String> payloadHash = GeneratedColumn<String>(
    'payload_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _syncedAtMeta = const VerificationMeta(
    'syncedAt',
  );
  @override
  late final GeneratedColumn<int> syncedAt = GeneratedColumn<int>(
    'synced_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reasonMeta = const VerificationMeta('reason');
  @override
  late final GeneratedColumn<String> reason = GeneratedColumn<String>(
    'reason',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _linesJsonMeta = const VerificationMeta(
    'linesJson',
  );
  @override
  late final GeneratedColumn<String> linesJson = GeneratedColumn<String>(
    'lines_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _totalCostPiastresMeta = const VerificationMeta(
    'totalCostPiastres',
  );
  @override
  late final GeneratedColumn<int> totalCostPiastres = GeneratedColumn<int>(
    'total_cost_piastres',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    reason,
    notes,
    linesJson,
    totalCostPiastres,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stock_waste';
  @override
  VerificationContext validateIntegrity(
    Insertable<StockWasteRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('device_seq')) {
      context.handle(
        _deviceSeqMeta,
        deviceSeq.isAcceptableOrUnknown(data['device_seq']!, _deviceSeqMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceSeqMeta);
    }
    if (data.containsKey('device_time')) {
      context.handle(
        _deviceTimeMeta,
        deviceTime.isAcceptableOrUnknown(data['device_time']!, _deviceTimeMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceTimeMeta);
    }
    if (data.containsKey('business_day')) {
      context.handle(
        _businessDayMeta,
        businessDay.isAcceptableOrUnknown(
          data['business_day']!,
          _businessDayMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_businessDayMeta);
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    } else if (isInserting) {
      context.missing(_createdByMeta);
    }
    if (data.containsKey('payload_hash')) {
      context.handle(
        _payloadHashMeta,
        payloadHash.isAcceptableOrUnknown(
          data['payload_hash']!,
          _payloadHashMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadHashMeta);
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('synced_at')) {
      context.handle(
        _syncedAtMeta,
        syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta),
      );
    }
    if (data.containsKey('reason')) {
      context.handle(
        _reasonMeta,
        reason.isAcceptableOrUnknown(data['reason']!, _reasonMeta),
      );
    } else if (isInserting) {
      context.missing(_reasonMeta);
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('lines_json')) {
      context.handle(
        _linesJsonMeta,
        linesJson.isAcceptableOrUnknown(data['lines_json']!, _linesJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_linesJsonMeta);
    }
    if (data.containsKey('total_cost_piastres')) {
      context.handle(
        _totalCostPiastresMeta,
        totalCostPiastres.isAcceptableOrUnknown(
          data['total_cost_piastres']!,
          _totalCostPiastresMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StockWasteRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StockWasteRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      deviceSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_seq'],
      )!,
      deviceTime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_time'],
      )!,
      businessDay: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}business_day'],
      )!,
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      payloadHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_hash'],
      )!,
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      syncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at'],
      ),
      reason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason'],
      )!,
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      linesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lines_json'],
      )!,
      totalCostPiastres: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_cost_piastres'],
      )!,
    );
  }

  @override
  $StockWasteTable createAlias(String alias) {
    return $StockWasteTable(attachedDatabase, alias);
  }
}

class StockWasteRow extends DataClass implements Insertable<StockWasteRow> {
  /// Monotonic 26-char Crockford ULID minted at commit.
  final String id;
  final String branchId;
  final String deviceId;

  /// Outbox sequence number (`= sync_outbox.seq`).
  final int deviceSeq;

  /// Business timestamp (epoch ms UTC).
  final int deviceTime;

  /// `yyyyMMdd` business day in company timezone (`Africa/Cairo`).
  final String businessDay;

  /// Acting member ULID (`core-schema §1.6(b)`).
  final String createdBy;

  /// SHA-256 hex digest of canonical JSON (`hash_v1`).
  final String payloadHash;

  /// Local mirror of outbox status: `pending | synced | poison`.
  final String syncStatus;

  /// Server ACK timestamp (epoch ms UTC) once synced.
  final int? syncedAt;

  /// `damaged | expired | spoilage | theft | other`.
  final String reason;
  final String? notes;

  /// Canonical JSON array of waste line snapshots:
  /// `[{lineNo, productId, productName, quantityMilli, unitCost, reason}]`.
  final String linesJson;

  /// Total cost value of wasted items in integer piastres (`>= 0`).
  final int totalCostPiastres;
  const StockWasteRow({
    required this.id,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTime,
    required this.businessDay,
    required this.createdBy,
    required this.payloadHash,
    required this.syncStatus,
    this.syncedAt,
    required this.reason,
    this.notes,
    required this.linesJson,
    required this.totalCostPiastres,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    map['device_id'] = Variable<String>(deviceId);
    map['device_seq'] = Variable<int>(deviceSeq);
    map['device_time'] = Variable<int>(deviceTime);
    map['business_day'] = Variable<String>(businessDay);
    map['created_by'] = Variable<String>(createdBy);
    map['payload_hash'] = Variable<String>(payloadHash);
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<int>(syncedAt);
    }
    map['reason'] = Variable<String>(reason);
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['lines_json'] = Variable<String>(linesJson);
    map['total_cost_piastres'] = Variable<int>(totalCostPiastres);
    return map;
  }

  StockWasteCompanion toCompanion(bool nullToAbsent) {
    return StockWasteCompanion(
      id: Value(id),
      branchId: Value(branchId),
      deviceId: Value(deviceId),
      deviceSeq: Value(deviceSeq),
      deviceTime: Value(deviceTime),
      businessDay: Value(businessDay),
      createdBy: Value(createdBy),
      payloadHash: Value(payloadHash),
      syncStatus: Value(syncStatus),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
      reason: Value(reason),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      linesJson: Value(linesJson),
      totalCostPiastres: Value(totalCostPiastres),
    );
  }

  factory StockWasteRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StockWasteRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      deviceSeq: serializer.fromJson<int>(json['deviceSeq']),
      deviceTime: serializer.fromJson<int>(json['deviceTime']),
      businessDay: serializer.fromJson<String>(json['businessDay']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      payloadHash: serializer.fromJson<String>(json['payloadHash']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      syncedAt: serializer.fromJson<int?>(json['syncedAt']),
      reason: serializer.fromJson<String>(json['reason']),
      notes: serializer.fromJson<String?>(json['notes']),
      linesJson: serializer.fromJson<String>(json['linesJson']),
      totalCostPiastres: serializer.fromJson<int>(json['totalCostPiastres']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'deviceId': serializer.toJson<String>(deviceId),
      'deviceSeq': serializer.toJson<int>(deviceSeq),
      'deviceTime': serializer.toJson<int>(deviceTime),
      'businessDay': serializer.toJson<String>(businessDay),
      'createdBy': serializer.toJson<String>(createdBy),
      'payloadHash': serializer.toJson<String>(payloadHash),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'syncedAt': serializer.toJson<int?>(syncedAt),
      'reason': serializer.toJson<String>(reason),
      'notes': serializer.toJson<String?>(notes),
      'linesJson': serializer.toJson<String>(linesJson),
      'totalCostPiastres': serializer.toJson<int>(totalCostPiastres),
    };
  }

  StockWasteRow copyWith({
    String? id,
    String? branchId,
    String? deviceId,
    int? deviceSeq,
    int? deviceTime,
    String? businessDay,
    String? createdBy,
    String? payloadHash,
    String? syncStatus,
    Value<int?> syncedAt = const Value.absent(),
    String? reason,
    Value<String?> notes = const Value.absent(),
    String? linesJson,
    int? totalCostPiastres,
  }) => StockWasteRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    deviceId: deviceId ?? this.deviceId,
    deviceSeq: deviceSeq ?? this.deviceSeq,
    deviceTime: deviceTime ?? this.deviceTime,
    businessDay: businessDay ?? this.businessDay,
    createdBy: createdBy ?? this.createdBy,
    payloadHash: payloadHash ?? this.payloadHash,
    syncStatus: syncStatus ?? this.syncStatus,
    syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
    reason: reason ?? this.reason,
    notes: notes.present ? notes.value : this.notes,
    linesJson: linesJson ?? this.linesJson,
    totalCostPiastres: totalCostPiastres ?? this.totalCostPiastres,
  );
  StockWasteRow copyWithCompanion(StockWasteCompanion data) {
    return StockWasteRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      deviceSeq: data.deviceSeq.present ? data.deviceSeq.value : this.deviceSeq,
      deviceTime: data.deviceTime.present
          ? data.deviceTime.value
          : this.deviceTime,
      businessDay: data.businessDay.present
          ? data.businessDay.value
          : this.businessDay,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      payloadHash: data.payloadHash.present
          ? data.payloadHash.value
          : this.payloadHash,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
      reason: data.reason.present ? data.reason.value : this.reason,
      notes: data.notes.present ? data.notes.value : this.notes,
      linesJson: data.linesJson.present ? data.linesJson.value : this.linesJson,
      totalCostPiastres: data.totalCostPiastres.present
          ? data.totalCostPiastres.value
          : this.totalCostPiastres,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StockWasteRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('reason: $reason, ')
          ..write('notes: $notes, ')
          ..write('linesJson: $linesJson, ')
          ..write('totalCostPiastres: $totalCostPiastres')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    reason,
    notes,
    linesJson,
    totalCostPiastres,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StockWasteRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.deviceId == this.deviceId &&
          other.deviceSeq == this.deviceSeq &&
          other.deviceTime == this.deviceTime &&
          other.businessDay == this.businessDay &&
          other.createdBy == this.createdBy &&
          other.payloadHash == this.payloadHash &&
          other.syncStatus == this.syncStatus &&
          other.syncedAt == this.syncedAt &&
          other.reason == this.reason &&
          other.notes == this.notes &&
          other.linesJson == this.linesJson &&
          other.totalCostPiastres == this.totalCostPiastres);
}

class StockWasteCompanion extends UpdateCompanion<StockWasteRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String> deviceId;
  final Value<int> deviceSeq;
  final Value<int> deviceTime;
  final Value<String> businessDay;
  final Value<String> createdBy;
  final Value<String> payloadHash;
  final Value<String> syncStatus;
  final Value<int?> syncedAt;
  final Value<String> reason;
  final Value<String?> notes;
  final Value<String> linesJson;
  final Value<int> totalCostPiastres;
  final Value<int> rowid;
  const StockWasteCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.deviceSeq = const Value.absent(),
    this.deviceTime = const Value.absent(),
    this.businessDay = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.payloadHash = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.reason = const Value.absent(),
    this.notes = const Value.absent(),
    this.linesJson = const Value.absent(),
    this.totalCostPiastres = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StockWasteCompanion.insert({
    required String id,
    required String branchId,
    required String deviceId,
    required int deviceSeq,
    required int deviceTime,
    required String businessDay,
    required String createdBy,
    required String payloadHash,
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    required String reason,
    this.notes = const Value.absent(),
    required String linesJson,
    this.totalCostPiastres = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       deviceId = Value(deviceId),
       deviceSeq = Value(deviceSeq),
       deviceTime = Value(deviceTime),
       businessDay = Value(businessDay),
       createdBy = Value(createdBy),
       payloadHash = Value(payloadHash),
       reason = Value(reason),
       linesJson = Value(linesJson);
  static Insertable<StockWasteRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? deviceId,
    Expression<int>? deviceSeq,
    Expression<int>? deviceTime,
    Expression<String>? businessDay,
    Expression<String>? createdBy,
    Expression<String>? payloadHash,
    Expression<String>? syncStatus,
    Expression<int>? syncedAt,
    Expression<String>? reason,
    Expression<String>? notes,
    Expression<String>? linesJson,
    Expression<int>? totalCostPiastres,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (deviceId != null) 'device_id': deviceId,
      if (deviceSeq != null) 'device_seq': deviceSeq,
      if (deviceTime != null) 'device_time': deviceTime,
      if (businessDay != null) 'business_day': businessDay,
      if (createdBy != null) 'created_by': createdBy,
      if (payloadHash != null) 'payload_hash': payloadHash,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (reason != null) 'reason': reason,
      if (notes != null) 'notes': notes,
      if (linesJson != null) 'lines_json': linesJson,
      if (totalCostPiastres != null) 'total_cost_piastres': totalCostPiastres,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StockWasteCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String>? deviceId,
    Value<int>? deviceSeq,
    Value<int>? deviceTime,
    Value<String>? businessDay,
    Value<String>? createdBy,
    Value<String>? payloadHash,
    Value<String>? syncStatus,
    Value<int?>? syncedAt,
    Value<String>? reason,
    Value<String?>? notes,
    Value<String>? linesJson,
    Value<int>? totalCostPiastres,
    Value<int>? rowid,
  }) {
    return StockWasteCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      deviceId: deviceId ?? this.deviceId,
      deviceSeq: deviceSeq ?? this.deviceSeq,
      deviceTime: deviceTime ?? this.deviceTime,
      businessDay: businessDay ?? this.businessDay,
      createdBy: createdBy ?? this.createdBy,
      payloadHash: payloadHash ?? this.payloadHash,
      syncStatus: syncStatus ?? this.syncStatus,
      syncedAt: syncedAt ?? this.syncedAt,
      reason: reason ?? this.reason,
      notes: notes ?? this.notes,
      linesJson: linesJson ?? this.linesJson,
      totalCostPiastres: totalCostPiastres ?? this.totalCostPiastres,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (deviceSeq.present) {
      map['device_seq'] = Variable<int>(deviceSeq.value);
    }
    if (deviceTime.present) {
      map['device_time'] = Variable<int>(deviceTime.value);
    }
    if (businessDay.present) {
      map['business_day'] = Variable<String>(businessDay.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (payloadHash.present) {
      map['payload_hash'] = Variable<String>(payloadHash.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<int>(syncedAt.value);
    }
    if (reason.present) {
      map['reason'] = Variable<String>(reason.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (linesJson.present) {
      map['lines_json'] = Variable<String>(linesJson.value);
    }
    if (totalCostPiastres.present) {
      map['total_cost_piastres'] = Variable<int>(totalCostPiastres.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StockWasteCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('reason: $reason, ')
          ..write('notes: $notes, ')
          ..write('linesJson: $linesJson, ')
          ..write('totalCostPiastres: $totalCostPiastres, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StockCountDraftsTable extends StockCountDrafts
    with TableInfo<$StockCountDraftsTable, StockCountDraftRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StockCountDraftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _categoryIdMeta = const VerificationMeta(
    'categoryId',
  );
  @override
  late final GeneratedColumn<String> categoryId = GeneratedColumn<String>(
    'category_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemsJsonMeta = const VerificationMeta(
    'itemsJson',
  );
  @override
  late final GeneratedColumn<String> itemsJson = GeneratedColumn<String>(
    'items_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    categoryId,
    notes,
    createdBy,
    createdAt,
    updatedAt,
    itemsJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stock_count_drafts';
  @override
  VerificationContext validateIntegrity(
    Insertable<StockCountDraftRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('category_id')) {
      context.handle(
        _categoryIdMeta,
        categoryId.isAcceptableOrUnknown(data['category_id']!, _categoryIdMeta),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    } else if (isInserting) {
      context.missing(_createdByMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('items_json')) {
      context.handle(
        _itemsJsonMeta,
        itemsJson.isAcceptableOrUnknown(data['items_json']!, _itemsJsonMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StockCountDraftRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StockCountDraftRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      categoryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category_id'],
      ),
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      itemsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}items_json'],
      )!,
    );
  }

  @override
  $StockCountDraftsTable createAlias(String alias) {
    return $StockCountDraftsTable(attachedDatabase, alias);
  }
}

class StockCountDraftRow extends DataClass
    implements Insertable<StockCountDraftRow> {
  final String id;
  final String branchId;
  final String? categoryId;
  final String? notes;
  final String createdBy;
  final int createdAt;
  final int updatedAt;

  /// JSON array of in-progress counted items:
  /// `[{productId, countedMilli, expectedMilli, unitCost, updatedAt}]`.
  final String itemsJson;
  const StockCountDraftRow({
    required this.id,
    required this.branchId,
    this.categoryId,
    this.notes,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    required this.itemsJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    if (!nullToAbsent || categoryId != null) {
      map['category_id'] = Variable<String>(categoryId);
    }
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['created_by'] = Variable<String>(createdBy);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    map['items_json'] = Variable<String>(itemsJson);
    return map;
  }

  StockCountDraftsCompanion toCompanion(bool nullToAbsent) {
    return StockCountDraftsCompanion(
      id: Value(id),
      branchId: Value(branchId),
      categoryId: categoryId == null && nullToAbsent
          ? const Value.absent()
          : Value(categoryId),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      createdBy: Value(createdBy),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      itemsJson: Value(itemsJson),
    );
  }

  factory StockCountDraftRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StockCountDraftRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      categoryId: serializer.fromJson<String?>(json['categoryId']),
      notes: serializer.fromJson<String?>(json['notes']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      itemsJson: serializer.fromJson<String>(json['itemsJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'categoryId': serializer.toJson<String?>(categoryId),
      'notes': serializer.toJson<String?>(notes),
      'createdBy': serializer.toJson<String>(createdBy),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'itemsJson': serializer.toJson<String>(itemsJson),
    };
  }

  StockCountDraftRow copyWith({
    String? id,
    String? branchId,
    Value<String?> categoryId = const Value.absent(),
    Value<String?> notes = const Value.absent(),
    String? createdBy,
    int? createdAt,
    int? updatedAt,
    String? itemsJson,
  }) => StockCountDraftRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    categoryId: categoryId.present ? categoryId.value : this.categoryId,
    notes: notes.present ? notes.value : this.notes,
    createdBy: createdBy ?? this.createdBy,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    itemsJson: itemsJson ?? this.itemsJson,
  );
  StockCountDraftRow copyWithCompanion(StockCountDraftsCompanion data) {
    return StockCountDraftRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      categoryId: data.categoryId.present
          ? data.categoryId.value
          : this.categoryId,
      notes: data.notes.present ? data.notes.value : this.notes,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      itemsJson: data.itemsJson.present ? data.itemsJson.value : this.itemsJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StockCountDraftRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('categoryId: $categoryId, ')
          ..write('notes: $notes, ')
          ..write('createdBy: $createdBy, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('itemsJson: $itemsJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    branchId,
    categoryId,
    notes,
    createdBy,
    createdAt,
    updatedAt,
    itemsJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StockCountDraftRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.categoryId == this.categoryId &&
          other.notes == this.notes &&
          other.createdBy == this.createdBy &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.itemsJson == this.itemsJson);
}

class StockCountDraftsCompanion extends UpdateCompanion<StockCountDraftRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String?> categoryId;
  final Value<String?> notes;
  final Value<String> createdBy;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<String> itemsJson;
  final Value<int> rowid;
  const StockCountDraftsCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.notes = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.itemsJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StockCountDraftsCompanion.insert({
    required String id,
    required String branchId,
    this.categoryId = const Value.absent(),
    this.notes = const Value.absent(),
    required String createdBy,
    required int createdAt,
    required int updatedAt,
    this.itemsJson = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       createdBy = Value(createdBy),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<StockCountDraftRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? categoryId,
    Expression<String>? notes,
    Expression<String>? createdBy,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<String>? itemsJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (categoryId != null) 'category_id': categoryId,
      if (notes != null) 'notes': notes,
      if (createdBy != null) 'created_by': createdBy,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (itemsJson != null) 'items_json': itemsJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StockCountDraftsCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String?>? categoryId,
    Value<String?>? notes,
    Value<String>? createdBy,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<String>? itemsJson,
    Value<int>? rowid,
  }) {
    return StockCountDraftsCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      categoryId: categoryId ?? this.categoryId,
      notes: notes ?? this.notes,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      itemsJson: itemsJson ?? this.itemsJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (categoryId.present) {
      map['category_id'] = Variable<String>(categoryId.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (itemsJson.present) {
      map['items_json'] = Variable<String>(itemsJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StockCountDraftsCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('categoryId: $categoryId, ')
          ..write('notes: $notes, ')
          ..write('createdBy: $createdBy, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('itemsJson: $itemsJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StockAlertsTable extends StockAlerts
    with TableInfo<$StockAlertsTable, StockAlertRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StockAlertsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _productIdMeta = const VerificationMeta(
    'productId',
  );
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
    'product_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _flagMeta = const VerificationMeta('flag');
  @override
  late final GeneratedColumn<String> flag = GeneratedColumn<String>(
    'flag',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _quantityMilliMeta = const VerificationMeta(
    'quantityMilli',
  );
  @override
  late final GeneratedColumn<int> quantityMilli = GeneratedColumn<int>(
    'quantity_milli',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _triggeredByDocIdMeta = const VerificationMeta(
    'triggeredByDocId',
  );
  @override
  late final GeneratedColumn<String> triggeredByDocId = GeneratedColumn<String>(
    'triggered_by_doc_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _triggeredByDeviceIdMeta =
      const VerificationMeta('triggeredByDeviceId');
  @override
  late final GeneratedColumn<String> triggeredByDeviceId =
      GeneratedColumn<String>(
        'triggered_by_device_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _triggeredByDeviceSeqMeta =
      const VerificationMeta('triggeredByDeviceSeq');
  @override
  late final GeneratedColumn<int> triggeredByDeviceSeq = GeneratedColumn<int>(
    'triggered_by_device_seq',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _resolvedMeta = const VerificationMeta(
    'resolved',
  );
  @override
  late final GeneratedColumn<bool> resolved = GeneratedColumn<bool>(
    'resolved',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("resolved" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _resolvedAtMeta = const VerificationMeta(
    'resolvedAt',
  );
  @override
  late final GeneratedColumn<int> resolvedAt = GeneratedColumn<int>(
    'resolved_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    productId,
    type,
    flag,
    quantityMilli,
    triggeredByDocId,
    triggeredByDeviceId,
    triggeredByDeviceSeq,
    resolved,
    resolvedAt,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stock_alerts';
  @override
  VerificationContext validateIntegrity(
    Insertable<StockAlertRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('product_id')) {
      context.handle(
        _productIdMeta,
        productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta),
      );
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('flag')) {
      context.handle(
        _flagMeta,
        flag.isAcceptableOrUnknown(data['flag']!, _flagMeta),
      );
    } else if (isInserting) {
      context.missing(_flagMeta);
    }
    if (data.containsKey('quantity_milli')) {
      context.handle(
        _quantityMilliMeta,
        quantityMilli.isAcceptableOrUnknown(
          data['quantity_milli']!,
          _quantityMilliMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_quantityMilliMeta);
    }
    if (data.containsKey('triggered_by_doc_id')) {
      context.handle(
        _triggeredByDocIdMeta,
        triggeredByDocId.isAcceptableOrUnknown(
          data['triggered_by_doc_id']!,
          _triggeredByDocIdMeta,
        ),
      );
    }
    if (data.containsKey('triggered_by_device_id')) {
      context.handle(
        _triggeredByDeviceIdMeta,
        triggeredByDeviceId.isAcceptableOrUnknown(
          data['triggered_by_device_id']!,
          _triggeredByDeviceIdMeta,
        ),
      );
    }
    if (data.containsKey('triggered_by_device_seq')) {
      context.handle(
        _triggeredByDeviceSeqMeta,
        triggeredByDeviceSeq.isAcceptableOrUnknown(
          data['triggered_by_device_seq']!,
          _triggeredByDeviceSeqMeta,
        ),
      );
    }
    if (data.containsKey('resolved')) {
      context.handle(
        _resolvedMeta,
        resolved.isAcceptableOrUnknown(data['resolved']!, _resolvedMeta),
      );
    }
    if (data.containsKey('resolved_at')) {
      context.handle(
        _resolvedAtMeta,
        resolvedAt.isAcceptableOrUnknown(data['resolved_at']!, _resolvedAtMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StockAlertRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StockAlertRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      productId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}product_id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      flag: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}flag'],
      )!,
      quantityMilli: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}quantity_milli'],
      )!,
      triggeredByDocId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}triggered_by_doc_id'],
      ),
      triggeredByDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}triggered_by_device_id'],
      ),
      triggeredByDeviceSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}triggered_by_device_seq'],
      ),
      resolved: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}resolved'],
      )!,
      resolvedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}resolved_at'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $StockAlertsTable createAlias(String alias) {
    return $StockAlertsTable(attachedDatabase, alias);
  }
}

class StockAlertRow extends DataClass implements Insertable<StockAlertRow> {
  /// Deterministic ID from projector: `{branchId}_{productId}_negative`.
  final String id;
  final String branchId;
  final String productId;
  final String type;
  final String flag;

  /// Signed stock quantity in base-unit thousandths when alert updated.
  final int quantityMilli;
  final String? triggeredByDocId;
  final String? triggeredByDeviceId;
  final int? triggeredByDeviceSeq;
  final bool resolved;
  final int? resolvedAt;
  final int createdAt;
  final int updatedAt;
  const StockAlertRow({
    required this.id,
    required this.branchId,
    required this.productId,
    required this.type,
    required this.flag,
    required this.quantityMilli,
    this.triggeredByDocId,
    this.triggeredByDeviceId,
    this.triggeredByDeviceSeq,
    required this.resolved,
    this.resolvedAt,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    map['product_id'] = Variable<String>(productId);
    map['type'] = Variable<String>(type);
    map['flag'] = Variable<String>(flag);
    map['quantity_milli'] = Variable<int>(quantityMilli);
    if (!nullToAbsent || triggeredByDocId != null) {
      map['triggered_by_doc_id'] = Variable<String>(triggeredByDocId);
    }
    if (!nullToAbsent || triggeredByDeviceId != null) {
      map['triggered_by_device_id'] = Variable<String>(triggeredByDeviceId);
    }
    if (!nullToAbsent || triggeredByDeviceSeq != null) {
      map['triggered_by_device_seq'] = Variable<int>(triggeredByDeviceSeq);
    }
    map['resolved'] = Variable<bool>(resolved);
    if (!nullToAbsent || resolvedAt != null) {
      map['resolved_at'] = Variable<int>(resolvedAt);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StockAlertsCompanion toCompanion(bool nullToAbsent) {
    return StockAlertsCompanion(
      id: Value(id),
      branchId: Value(branchId),
      productId: Value(productId),
      type: Value(type),
      flag: Value(flag),
      quantityMilli: Value(quantityMilli),
      triggeredByDocId: triggeredByDocId == null && nullToAbsent
          ? const Value.absent()
          : Value(triggeredByDocId),
      triggeredByDeviceId: triggeredByDeviceId == null && nullToAbsent
          ? const Value.absent()
          : Value(triggeredByDeviceId),
      triggeredByDeviceSeq: triggeredByDeviceSeq == null && nullToAbsent
          ? const Value.absent()
          : Value(triggeredByDeviceSeq),
      resolved: Value(resolved),
      resolvedAt: resolvedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(resolvedAt),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory StockAlertRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StockAlertRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      productId: serializer.fromJson<String>(json['productId']),
      type: serializer.fromJson<String>(json['type']),
      flag: serializer.fromJson<String>(json['flag']),
      quantityMilli: serializer.fromJson<int>(json['quantityMilli']),
      triggeredByDocId: serializer.fromJson<String?>(json['triggeredByDocId']),
      triggeredByDeviceId: serializer.fromJson<String?>(
        json['triggeredByDeviceId'],
      ),
      triggeredByDeviceSeq: serializer.fromJson<int?>(
        json['triggeredByDeviceSeq'],
      ),
      resolved: serializer.fromJson<bool>(json['resolved']),
      resolvedAt: serializer.fromJson<int?>(json['resolvedAt']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'productId': serializer.toJson<String>(productId),
      'type': serializer.toJson<String>(type),
      'flag': serializer.toJson<String>(flag),
      'quantityMilli': serializer.toJson<int>(quantityMilli),
      'triggeredByDocId': serializer.toJson<String?>(triggeredByDocId),
      'triggeredByDeviceId': serializer.toJson<String?>(triggeredByDeviceId),
      'triggeredByDeviceSeq': serializer.toJson<int?>(triggeredByDeviceSeq),
      'resolved': serializer.toJson<bool>(resolved),
      'resolvedAt': serializer.toJson<int?>(resolvedAt),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  StockAlertRow copyWith({
    String? id,
    String? branchId,
    String? productId,
    String? type,
    String? flag,
    int? quantityMilli,
    Value<String?> triggeredByDocId = const Value.absent(),
    Value<String?> triggeredByDeviceId = const Value.absent(),
    Value<int?> triggeredByDeviceSeq = const Value.absent(),
    bool? resolved,
    Value<int?> resolvedAt = const Value.absent(),
    int? createdAt,
    int? updatedAt,
  }) => StockAlertRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    productId: productId ?? this.productId,
    type: type ?? this.type,
    flag: flag ?? this.flag,
    quantityMilli: quantityMilli ?? this.quantityMilli,
    triggeredByDocId: triggeredByDocId.present
        ? triggeredByDocId.value
        : this.triggeredByDocId,
    triggeredByDeviceId: triggeredByDeviceId.present
        ? triggeredByDeviceId.value
        : this.triggeredByDeviceId,
    triggeredByDeviceSeq: triggeredByDeviceSeq.present
        ? triggeredByDeviceSeq.value
        : this.triggeredByDeviceSeq,
    resolved: resolved ?? this.resolved,
    resolvedAt: resolvedAt.present ? resolvedAt.value : this.resolvedAt,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  StockAlertRow copyWithCompanion(StockAlertsCompanion data) {
    return StockAlertRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      productId: data.productId.present ? data.productId.value : this.productId,
      type: data.type.present ? data.type.value : this.type,
      flag: data.flag.present ? data.flag.value : this.flag,
      quantityMilli: data.quantityMilli.present
          ? data.quantityMilli.value
          : this.quantityMilli,
      triggeredByDocId: data.triggeredByDocId.present
          ? data.triggeredByDocId.value
          : this.triggeredByDocId,
      triggeredByDeviceId: data.triggeredByDeviceId.present
          ? data.triggeredByDeviceId.value
          : this.triggeredByDeviceId,
      triggeredByDeviceSeq: data.triggeredByDeviceSeq.present
          ? data.triggeredByDeviceSeq.value
          : this.triggeredByDeviceSeq,
      resolved: data.resolved.present ? data.resolved.value : this.resolved,
      resolvedAt: data.resolvedAt.present
          ? data.resolvedAt.value
          : this.resolvedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StockAlertRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('type: $type, ')
          ..write('flag: $flag, ')
          ..write('quantityMilli: $quantityMilli, ')
          ..write('triggeredByDocId: $triggeredByDocId, ')
          ..write('triggeredByDeviceId: $triggeredByDeviceId, ')
          ..write('triggeredByDeviceSeq: $triggeredByDeviceSeq, ')
          ..write('resolved: $resolved, ')
          ..write('resolvedAt: $resolvedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    branchId,
    productId,
    type,
    flag,
    quantityMilli,
    triggeredByDocId,
    triggeredByDeviceId,
    triggeredByDeviceSeq,
    resolved,
    resolvedAt,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StockAlertRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.productId == this.productId &&
          other.type == this.type &&
          other.flag == this.flag &&
          other.quantityMilli == this.quantityMilli &&
          other.triggeredByDocId == this.triggeredByDocId &&
          other.triggeredByDeviceId == this.triggeredByDeviceId &&
          other.triggeredByDeviceSeq == this.triggeredByDeviceSeq &&
          other.resolved == this.resolved &&
          other.resolvedAt == this.resolvedAt &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class StockAlertsCompanion extends UpdateCompanion<StockAlertRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String> productId;
  final Value<String> type;
  final Value<String> flag;
  final Value<int> quantityMilli;
  final Value<String?> triggeredByDocId;
  final Value<String?> triggeredByDeviceId;
  final Value<int?> triggeredByDeviceSeq;
  final Value<bool> resolved;
  final Value<int?> resolvedAt;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const StockAlertsCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.productId = const Value.absent(),
    this.type = const Value.absent(),
    this.flag = const Value.absent(),
    this.quantityMilli = const Value.absent(),
    this.triggeredByDocId = const Value.absent(),
    this.triggeredByDeviceId = const Value.absent(),
    this.triggeredByDeviceSeq = const Value.absent(),
    this.resolved = const Value.absent(),
    this.resolvedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StockAlertsCompanion.insert({
    required String id,
    required String branchId,
    required String productId,
    required String type,
    required String flag,
    required int quantityMilli,
    this.triggeredByDocId = const Value.absent(),
    this.triggeredByDeviceId = const Value.absent(),
    this.triggeredByDeviceSeq = const Value.absent(),
    this.resolved = const Value.absent(),
    this.resolvedAt = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       productId = Value(productId),
       type = Value(type),
       flag = Value(flag),
       quantityMilli = Value(quantityMilli),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<StockAlertRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? productId,
    Expression<String>? type,
    Expression<String>? flag,
    Expression<int>? quantityMilli,
    Expression<String>? triggeredByDocId,
    Expression<String>? triggeredByDeviceId,
    Expression<int>? triggeredByDeviceSeq,
    Expression<bool>? resolved,
    Expression<int>? resolvedAt,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (productId != null) 'product_id': productId,
      if (type != null) 'type': type,
      if (flag != null) 'flag': flag,
      if (quantityMilli != null) 'quantity_milli': quantityMilli,
      if (triggeredByDocId != null) 'triggered_by_doc_id': triggeredByDocId,
      if (triggeredByDeviceId != null)
        'triggered_by_device_id': triggeredByDeviceId,
      if (triggeredByDeviceSeq != null)
        'triggered_by_device_seq': triggeredByDeviceSeq,
      if (resolved != null) 'resolved': resolved,
      if (resolvedAt != null) 'resolved_at': resolvedAt,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StockAlertsCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String>? productId,
    Value<String>? type,
    Value<String>? flag,
    Value<int>? quantityMilli,
    Value<String?>? triggeredByDocId,
    Value<String?>? triggeredByDeviceId,
    Value<int?>? triggeredByDeviceSeq,
    Value<bool>? resolved,
    Value<int?>? resolvedAt,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return StockAlertsCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      productId: productId ?? this.productId,
      type: type ?? this.type,
      flag: flag ?? this.flag,
      quantityMilli: quantityMilli ?? this.quantityMilli,
      triggeredByDocId: triggeredByDocId ?? this.triggeredByDocId,
      triggeredByDeviceId: triggeredByDeviceId ?? this.triggeredByDeviceId,
      triggeredByDeviceSeq: triggeredByDeviceSeq ?? this.triggeredByDeviceSeq,
      resolved: resolved ?? this.resolved,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (flag.present) {
      map['flag'] = Variable<String>(flag.value);
    }
    if (quantityMilli.present) {
      map['quantity_milli'] = Variable<int>(quantityMilli.value);
    }
    if (triggeredByDocId.present) {
      map['triggered_by_doc_id'] = Variable<String>(triggeredByDocId.value);
    }
    if (triggeredByDeviceId.present) {
      map['triggered_by_device_id'] = Variable<String>(
        triggeredByDeviceId.value,
      );
    }
    if (triggeredByDeviceSeq.present) {
      map['triggered_by_device_seq'] = Variable<int>(
        triggeredByDeviceSeq.value,
      );
    }
    if (resolved.present) {
      map['resolved'] = Variable<bool>(resolved.value);
    }
    if (resolvedAt.present) {
      map['resolved_at'] = Variable<int>(resolvedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StockAlertsCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('productId: $productId, ')
          ..write('type: $type, ')
          ..write('flag: $flag, ')
          ..write('quantityMilli: $quantityMilli, ')
          ..write('triggeredByDocId: $triggeredByDocId, ')
          ..write('triggeredByDeviceId: $triggeredByDeviceId, ')
          ..write('triggeredByDeviceSeq: $triggeredByDeviceSeq, ')
          ..write('resolved: $resolved, ')
          ..write('resolvedAt: $resolvedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PurchasesTable extends Purchases
    with TableInfo<$PurchasesTable, PurchaseRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PurchasesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceSeqMeta = const VerificationMeta(
    'deviceSeq',
  );
  @override
  late final GeneratedColumn<int> deviceSeq = GeneratedColumn<int>(
    'device_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceTimeMeta = const VerificationMeta(
    'deviceTime',
  );
  @override
  late final GeneratedColumn<int> deviceTime = GeneratedColumn<int>(
    'device_time',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _businessDayMeta = const VerificationMeta(
    'businessDay',
  );
  @override
  late final GeneratedColumn<String> businessDay = GeneratedColumn<String>(
    'business_day',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadHashMeta = const VerificationMeta(
    'payloadHash',
  );
  @override
  late final GeneratedColumn<String> payloadHash = GeneratedColumn<String>(
    'payload_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _syncedAtMeta = const VerificationMeta(
    'syncedAt',
  );
  @override
  late final GeneratedColumn<int> syncedAt = GeneratedColumn<int>(
    'synced_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _purchaseNoMeta = const VerificationMeta(
    'purchaseNo',
  );
  @override
  late final GeneratedColumn<String> purchaseNo = GeneratedColumn<String>(
    'purchase_no',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _supplierIdMeta = const VerificationMeta(
    'supplierId',
  );
  @override
  late final GeneratedColumn<String> supplierId = GeneratedColumn<String>(
    'supplier_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _supplierNameMeta = const VerificationMeta(
    'supplierName',
  );
  @override
  late final GeneratedColumn<String> supplierName = GeneratedColumn<String>(
    'supplier_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _supplierInvoiceNoMeta = const VerificationMeta(
    'supplierInvoiceNo',
  );
  @override
  late final GeneratedColumn<String> supplierInvoiceNo =
      GeneratedColumn<String>(
        'supplier_invoice_no',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _paymentMethodMeta = const VerificationMeta(
    'paymentMethod',
  );
  @override
  late final GeneratedColumn<String> paymentMethod = GeneratedColumn<String>(
    'payment_method',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('cash'),
  );
  static const VerificationMeta _subTotalMeta = const VerificationMeta(
    'subTotal',
  );
  @override
  late final GeneratedColumn<int> subTotal = GeneratedColumn<int>(
    'sub_total',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _discountMeta = const VerificationMeta(
    'discount',
  );
  @override
  late final GeneratedColumn<int> discount = GeneratedColumn<int>(
    'discount',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _taxMeta = const VerificationMeta('tax');
  @override
  late final GeneratedColumn<int> tax = GeneratedColumn<int>(
    'tax',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _totalMeta = const VerificationMeta('total');
  @override
  late final GeneratedColumn<int> total = GeneratedColumn<int>(
    'total',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _linesJsonMeta = const VerificationMeta(
    'linesJson',
  );
  @override
  late final GeneratedColumn<String> linesJson = GeneratedColumn<String>(
    'lines_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lineCountMeta = const VerificationMeta(
    'lineCount',
  );
  @override
  late final GeneratedColumn<int> lineCount = GeneratedColumn<int>(
    'line_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    purchaseNo,
    supplierId,
    supplierName,
    supplierInvoiceNo,
    paymentMethod,
    subTotal,
    discount,
    tax,
    total,
    notes,
    linesJson,
    lineCount,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'purchases';
  @override
  VerificationContext validateIntegrity(
    Insertable<PurchaseRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('device_seq')) {
      context.handle(
        _deviceSeqMeta,
        deviceSeq.isAcceptableOrUnknown(data['device_seq']!, _deviceSeqMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceSeqMeta);
    }
    if (data.containsKey('device_time')) {
      context.handle(
        _deviceTimeMeta,
        deviceTime.isAcceptableOrUnknown(data['device_time']!, _deviceTimeMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceTimeMeta);
    }
    if (data.containsKey('business_day')) {
      context.handle(
        _businessDayMeta,
        businessDay.isAcceptableOrUnknown(
          data['business_day']!,
          _businessDayMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_businessDayMeta);
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    } else if (isInserting) {
      context.missing(_createdByMeta);
    }
    if (data.containsKey('payload_hash')) {
      context.handle(
        _payloadHashMeta,
        payloadHash.isAcceptableOrUnknown(
          data['payload_hash']!,
          _payloadHashMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadHashMeta);
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('synced_at')) {
      context.handle(
        _syncedAtMeta,
        syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta),
      );
    }
    if (data.containsKey('purchase_no')) {
      context.handle(
        _purchaseNoMeta,
        purchaseNo.isAcceptableOrUnknown(data['purchase_no']!, _purchaseNoMeta),
      );
    } else if (isInserting) {
      context.missing(_purchaseNoMeta);
    }
    if (data.containsKey('supplier_id')) {
      context.handle(
        _supplierIdMeta,
        supplierId.isAcceptableOrUnknown(data['supplier_id']!, _supplierIdMeta),
      );
    }
    if (data.containsKey('supplier_name')) {
      context.handle(
        _supplierNameMeta,
        supplierName.isAcceptableOrUnknown(
          data['supplier_name']!,
          _supplierNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_supplierNameMeta);
    }
    if (data.containsKey('supplier_invoice_no')) {
      context.handle(
        _supplierInvoiceNoMeta,
        supplierInvoiceNo.isAcceptableOrUnknown(
          data['supplier_invoice_no']!,
          _supplierInvoiceNoMeta,
        ),
      );
    }
    if (data.containsKey('payment_method')) {
      context.handle(
        _paymentMethodMeta,
        paymentMethod.isAcceptableOrUnknown(
          data['payment_method']!,
          _paymentMethodMeta,
        ),
      );
    }
    if (data.containsKey('sub_total')) {
      context.handle(
        _subTotalMeta,
        subTotal.isAcceptableOrUnknown(data['sub_total']!, _subTotalMeta),
      );
    } else if (isInserting) {
      context.missing(_subTotalMeta);
    }
    if (data.containsKey('discount')) {
      context.handle(
        _discountMeta,
        discount.isAcceptableOrUnknown(data['discount']!, _discountMeta),
      );
    }
    if (data.containsKey('tax')) {
      context.handle(
        _taxMeta,
        tax.isAcceptableOrUnknown(data['tax']!, _taxMeta),
      );
    }
    if (data.containsKey('total')) {
      context.handle(
        _totalMeta,
        total.isAcceptableOrUnknown(data['total']!, _totalMeta),
      );
    } else if (isInserting) {
      context.missing(_totalMeta);
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('lines_json')) {
      context.handle(
        _linesJsonMeta,
        linesJson.isAcceptableOrUnknown(data['lines_json']!, _linesJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_linesJsonMeta);
    }
    if (data.containsKey('line_count')) {
      context.handle(
        _lineCountMeta,
        lineCount.isAcceptableOrUnknown(data['line_count']!, _lineCountMeta),
      );
    } else if (isInserting) {
      context.missing(_lineCountMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PurchaseRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PurchaseRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      deviceSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_seq'],
      )!,
      deviceTime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_time'],
      )!,
      businessDay: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}business_day'],
      )!,
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      payloadHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_hash'],
      )!,
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      syncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at'],
      ),
      purchaseNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}purchase_no'],
      )!,
      supplierId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}supplier_id'],
      ),
      supplierName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}supplier_name'],
      )!,
      supplierInvoiceNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}supplier_invoice_no'],
      ),
      paymentMethod: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payment_method'],
      )!,
      subTotal: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sub_total'],
      )!,
      discount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}discount'],
      )!,
      tax: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}tax'],
      )!,
      total: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total'],
      )!,
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      linesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lines_json'],
      )!,
      lineCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}line_count'],
      )!,
    );
  }

  @override
  $PurchasesTable createAlias(String alias) {
    return $PurchasesTable(attachedDatabase, alias);
  }
}

class PurchaseRow extends DataClass implements Insertable<PurchaseRow> {
  /// Monotonic 26-char Crockford ULID minted at commit.
  final String id;
  final String branchId;
  final String deviceId;

  /// Outbox sequence number (`= sync_outbox.seq`).
  final int deviceSeq;

  /// Business timestamp (epoch ms UTC).
  final int deviceTime;

  /// `yyyyMMdd` business day in company timezone (`Africa/Cairo`).
  final String businessDay;

  /// Acting member ULID (`core-schema §1.6(b)`).
  final String createdBy;

  /// SHA-256 hex digest of canonical JSON (`hash_v1`).
  final String payloadHash;

  /// Local mirror of outbox status: `pending | synced | poison`.
  final String syncStatus;

  /// Server ACK timestamp (epoch ms UTC) once synced.
  final int? syncedAt;

  /// Printed sequential receiving number (e.g. `PUR-D1-00001`).
  final String purchaseNo;

  /// Optional supplier ULID from `suppliers` (`null` for free-text supplier).
  final String? supplierId;

  /// Snapshot of the supplier's display name printed on the document.
  final String supplierName;

  /// Optional paper invoice number issued by the supplier.
  final String? supplierInvoiceNo;

  /// `'cash'` or `'credit'`.
  final String paymentMethod;

  /// Gross subtotal in integer piastres (`core-schema §1.2`).
  final int subTotal;

  /// Total discounts (line + invoice) in integer piastres.
  final int discount;

  /// Total VAT in integer piastres.
  final int tax;

  /// Grand total in integer piastres (`totals = sum of lines`, `§1.4`).
  final int total;
  final String? notes;

  /// Canonical JSON array of purchase line snapshots including
  /// `unitFactorMilli`, `quantityMilli`, `baseQuantityMilli`,
  /// `purchaseUnitCost`, and base `unitCost`.
  final String linesJson;
  final int lineCount;
  const PurchaseRow({
    required this.id,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTime,
    required this.businessDay,
    required this.createdBy,
    required this.payloadHash,
    required this.syncStatus,
    this.syncedAt,
    required this.purchaseNo,
    this.supplierId,
    required this.supplierName,
    this.supplierInvoiceNo,
    required this.paymentMethod,
    required this.subTotal,
    required this.discount,
    required this.tax,
    required this.total,
    this.notes,
    required this.linesJson,
    required this.lineCount,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    map['device_id'] = Variable<String>(deviceId);
    map['device_seq'] = Variable<int>(deviceSeq);
    map['device_time'] = Variable<int>(deviceTime);
    map['business_day'] = Variable<String>(businessDay);
    map['created_by'] = Variable<String>(createdBy);
    map['payload_hash'] = Variable<String>(payloadHash);
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<int>(syncedAt);
    }
    map['purchase_no'] = Variable<String>(purchaseNo);
    if (!nullToAbsent || supplierId != null) {
      map['supplier_id'] = Variable<String>(supplierId);
    }
    map['supplier_name'] = Variable<String>(supplierName);
    if (!nullToAbsent || supplierInvoiceNo != null) {
      map['supplier_invoice_no'] = Variable<String>(supplierInvoiceNo);
    }
    map['payment_method'] = Variable<String>(paymentMethod);
    map['sub_total'] = Variable<int>(subTotal);
    map['discount'] = Variable<int>(discount);
    map['tax'] = Variable<int>(tax);
    map['total'] = Variable<int>(total);
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['lines_json'] = Variable<String>(linesJson);
    map['line_count'] = Variable<int>(lineCount);
    return map;
  }

  PurchasesCompanion toCompanion(bool nullToAbsent) {
    return PurchasesCompanion(
      id: Value(id),
      branchId: Value(branchId),
      deviceId: Value(deviceId),
      deviceSeq: Value(deviceSeq),
      deviceTime: Value(deviceTime),
      businessDay: Value(businessDay),
      createdBy: Value(createdBy),
      payloadHash: Value(payloadHash),
      syncStatus: Value(syncStatus),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
      purchaseNo: Value(purchaseNo),
      supplierId: supplierId == null && nullToAbsent
          ? const Value.absent()
          : Value(supplierId),
      supplierName: Value(supplierName),
      supplierInvoiceNo: supplierInvoiceNo == null && nullToAbsent
          ? const Value.absent()
          : Value(supplierInvoiceNo),
      paymentMethod: Value(paymentMethod),
      subTotal: Value(subTotal),
      discount: Value(discount),
      tax: Value(tax),
      total: Value(total),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      linesJson: Value(linesJson),
      lineCount: Value(lineCount),
    );
  }

  factory PurchaseRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PurchaseRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      deviceSeq: serializer.fromJson<int>(json['deviceSeq']),
      deviceTime: serializer.fromJson<int>(json['deviceTime']),
      businessDay: serializer.fromJson<String>(json['businessDay']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      payloadHash: serializer.fromJson<String>(json['payloadHash']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      syncedAt: serializer.fromJson<int?>(json['syncedAt']),
      purchaseNo: serializer.fromJson<String>(json['purchaseNo']),
      supplierId: serializer.fromJson<String?>(json['supplierId']),
      supplierName: serializer.fromJson<String>(json['supplierName']),
      supplierInvoiceNo: serializer.fromJson<String?>(
        json['supplierInvoiceNo'],
      ),
      paymentMethod: serializer.fromJson<String>(json['paymentMethod']),
      subTotal: serializer.fromJson<int>(json['subTotal']),
      discount: serializer.fromJson<int>(json['discount']),
      tax: serializer.fromJson<int>(json['tax']),
      total: serializer.fromJson<int>(json['total']),
      notes: serializer.fromJson<String?>(json['notes']),
      linesJson: serializer.fromJson<String>(json['linesJson']),
      lineCount: serializer.fromJson<int>(json['lineCount']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'deviceId': serializer.toJson<String>(deviceId),
      'deviceSeq': serializer.toJson<int>(deviceSeq),
      'deviceTime': serializer.toJson<int>(deviceTime),
      'businessDay': serializer.toJson<String>(businessDay),
      'createdBy': serializer.toJson<String>(createdBy),
      'payloadHash': serializer.toJson<String>(payloadHash),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'syncedAt': serializer.toJson<int?>(syncedAt),
      'purchaseNo': serializer.toJson<String>(purchaseNo),
      'supplierId': serializer.toJson<String?>(supplierId),
      'supplierName': serializer.toJson<String>(supplierName),
      'supplierInvoiceNo': serializer.toJson<String?>(supplierInvoiceNo),
      'paymentMethod': serializer.toJson<String>(paymentMethod),
      'subTotal': serializer.toJson<int>(subTotal),
      'discount': serializer.toJson<int>(discount),
      'tax': serializer.toJson<int>(tax),
      'total': serializer.toJson<int>(total),
      'notes': serializer.toJson<String?>(notes),
      'linesJson': serializer.toJson<String>(linesJson),
      'lineCount': serializer.toJson<int>(lineCount),
    };
  }

  PurchaseRow copyWith({
    String? id,
    String? branchId,
    String? deviceId,
    int? deviceSeq,
    int? deviceTime,
    String? businessDay,
    String? createdBy,
    String? payloadHash,
    String? syncStatus,
    Value<int?> syncedAt = const Value.absent(),
    String? purchaseNo,
    Value<String?> supplierId = const Value.absent(),
    String? supplierName,
    Value<String?> supplierInvoiceNo = const Value.absent(),
    String? paymentMethod,
    int? subTotal,
    int? discount,
    int? tax,
    int? total,
    Value<String?> notes = const Value.absent(),
    String? linesJson,
    int? lineCount,
  }) => PurchaseRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    deviceId: deviceId ?? this.deviceId,
    deviceSeq: deviceSeq ?? this.deviceSeq,
    deviceTime: deviceTime ?? this.deviceTime,
    businessDay: businessDay ?? this.businessDay,
    createdBy: createdBy ?? this.createdBy,
    payloadHash: payloadHash ?? this.payloadHash,
    syncStatus: syncStatus ?? this.syncStatus,
    syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
    purchaseNo: purchaseNo ?? this.purchaseNo,
    supplierId: supplierId.present ? supplierId.value : this.supplierId,
    supplierName: supplierName ?? this.supplierName,
    supplierInvoiceNo: supplierInvoiceNo.present
        ? supplierInvoiceNo.value
        : this.supplierInvoiceNo,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    subTotal: subTotal ?? this.subTotal,
    discount: discount ?? this.discount,
    tax: tax ?? this.tax,
    total: total ?? this.total,
    notes: notes.present ? notes.value : this.notes,
    linesJson: linesJson ?? this.linesJson,
    lineCount: lineCount ?? this.lineCount,
  );
  PurchaseRow copyWithCompanion(PurchasesCompanion data) {
    return PurchaseRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      deviceSeq: data.deviceSeq.present ? data.deviceSeq.value : this.deviceSeq,
      deviceTime: data.deviceTime.present
          ? data.deviceTime.value
          : this.deviceTime,
      businessDay: data.businessDay.present
          ? data.businessDay.value
          : this.businessDay,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      payloadHash: data.payloadHash.present
          ? data.payloadHash.value
          : this.payloadHash,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
      purchaseNo: data.purchaseNo.present
          ? data.purchaseNo.value
          : this.purchaseNo,
      supplierId: data.supplierId.present
          ? data.supplierId.value
          : this.supplierId,
      supplierName: data.supplierName.present
          ? data.supplierName.value
          : this.supplierName,
      supplierInvoiceNo: data.supplierInvoiceNo.present
          ? data.supplierInvoiceNo.value
          : this.supplierInvoiceNo,
      paymentMethod: data.paymentMethod.present
          ? data.paymentMethod.value
          : this.paymentMethod,
      subTotal: data.subTotal.present ? data.subTotal.value : this.subTotal,
      discount: data.discount.present ? data.discount.value : this.discount,
      tax: data.tax.present ? data.tax.value : this.tax,
      total: data.total.present ? data.total.value : this.total,
      notes: data.notes.present ? data.notes.value : this.notes,
      linesJson: data.linesJson.present ? data.linesJson.value : this.linesJson,
      lineCount: data.lineCount.present ? data.lineCount.value : this.lineCount,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PurchaseRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('purchaseNo: $purchaseNo, ')
          ..write('supplierId: $supplierId, ')
          ..write('supplierName: $supplierName, ')
          ..write('supplierInvoiceNo: $supplierInvoiceNo, ')
          ..write('paymentMethod: $paymentMethod, ')
          ..write('subTotal: $subTotal, ')
          ..write('discount: $discount, ')
          ..write('tax: $tax, ')
          ..write('total: $total, ')
          ..write('notes: $notes, ')
          ..write('linesJson: $linesJson, ')
          ..write('lineCount: $lineCount')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    purchaseNo,
    supplierId,
    supplierName,
    supplierInvoiceNo,
    paymentMethod,
    subTotal,
    discount,
    tax,
    total,
    notes,
    linesJson,
    lineCount,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PurchaseRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.deviceId == this.deviceId &&
          other.deviceSeq == this.deviceSeq &&
          other.deviceTime == this.deviceTime &&
          other.businessDay == this.businessDay &&
          other.createdBy == this.createdBy &&
          other.payloadHash == this.payloadHash &&
          other.syncStatus == this.syncStatus &&
          other.syncedAt == this.syncedAt &&
          other.purchaseNo == this.purchaseNo &&
          other.supplierId == this.supplierId &&
          other.supplierName == this.supplierName &&
          other.supplierInvoiceNo == this.supplierInvoiceNo &&
          other.paymentMethod == this.paymentMethod &&
          other.subTotal == this.subTotal &&
          other.discount == this.discount &&
          other.tax == this.tax &&
          other.total == this.total &&
          other.notes == this.notes &&
          other.linesJson == this.linesJson &&
          other.lineCount == this.lineCount);
}

class PurchasesCompanion extends UpdateCompanion<PurchaseRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String> deviceId;
  final Value<int> deviceSeq;
  final Value<int> deviceTime;
  final Value<String> businessDay;
  final Value<String> createdBy;
  final Value<String> payloadHash;
  final Value<String> syncStatus;
  final Value<int?> syncedAt;
  final Value<String> purchaseNo;
  final Value<String?> supplierId;
  final Value<String> supplierName;
  final Value<String?> supplierInvoiceNo;
  final Value<String> paymentMethod;
  final Value<int> subTotal;
  final Value<int> discount;
  final Value<int> tax;
  final Value<int> total;
  final Value<String?> notes;
  final Value<String> linesJson;
  final Value<int> lineCount;
  final Value<int> rowid;
  const PurchasesCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.deviceSeq = const Value.absent(),
    this.deviceTime = const Value.absent(),
    this.businessDay = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.payloadHash = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.purchaseNo = const Value.absent(),
    this.supplierId = const Value.absent(),
    this.supplierName = const Value.absent(),
    this.supplierInvoiceNo = const Value.absent(),
    this.paymentMethod = const Value.absent(),
    this.subTotal = const Value.absent(),
    this.discount = const Value.absent(),
    this.tax = const Value.absent(),
    this.total = const Value.absent(),
    this.notes = const Value.absent(),
    this.linesJson = const Value.absent(),
    this.lineCount = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PurchasesCompanion.insert({
    required String id,
    required String branchId,
    required String deviceId,
    required int deviceSeq,
    required int deviceTime,
    required String businessDay,
    required String createdBy,
    required String payloadHash,
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    required String purchaseNo,
    this.supplierId = const Value.absent(),
    required String supplierName,
    this.supplierInvoiceNo = const Value.absent(),
    this.paymentMethod = const Value.absent(),
    required int subTotal,
    this.discount = const Value.absent(),
    this.tax = const Value.absent(),
    required int total,
    this.notes = const Value.absent(),
    required String linesJson,
    required int lineCount,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       deviceId = Value(deviceId),
       deviceSeq = Value(deviceSeq),
       deviceTime = Value(deviceTime),
       businessDay = Value(businessDay),
       createdBy = Value(createdBy),
       payloadHash = Value(payloadHash),
       purchaseNo = Value(purchaseNo),
       supplierName = Value(supplierName),
       subTotal = Value(subTotal),
       total = Value(total),
       linesJson = Value(linesJson),
       lineCount = Value(lineCount);
  static Insertable<PurchaseRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? deviceId,
    Expression<int>? deviceSeq,
    Expression<int>? deviceTime,
    Expression<String>? businessDay,
    Expression<String>? createdBy,
    Expression<String>? payloadHash,
    Expression<String>? syncStatus,
    Expression<int>? syncedAt,
    Expression<String>? purchaseNo,
    Expression<String>? supplierId,
    Expression<String>? supplierName,
    Expression<String>? supplierInvoiceNo,
    Expression<String>? paymentMethod,
    Expression<int>? subTotal,
    Expression<int>? discount,
    Expression<int>? tax,
    Expression<int>? total,
    Expression<String>? notes,
    Expression<String>? linesJson,
    Expression<int>? lineCount,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (deviceId != null) 'device_id': deviceId,
      if (deviceSeq != null) 'device_seq': deviceSeq,
      if (deviceTime != null) 'device_time': deviceTime,
      if (businessDay != null) 'business_day': businessDay,
      if (createdBy != null) 'created_by': createdBy,
      if (payloadHash != null) 'payload_hash': payloadHash,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (purchaseNo != null) 'purchase_no': purchaseNo,
      if (supplierId != null) 'supplier_id': supplierId,
      if (supplierName != null) 'supplier_name': supplierName,
      if (supplierInvoiceNo != null) 'supplier_invoice_no': supplierInvoiceNo,
      if (paymentMethod != null) 'payment_method': paymentMethod,
      if (subTotal != null) 'sub_total': subTotal,
      if (discount != null) 'discount': discount,
      if (tax != null) 'tax': tax,
      if (total != null) 'total': total,
      if (notes != null) 'notes': notes,
      if (linesJson != null) 'lines_json': linesJson,
      if (lineCount != null) 'line_count': lineCount,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PurchasesCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String>? deviceId,
    Value<int>? deviceSeq,
    Value<int>? deviceTime,
    Value<String>? businessDay,
    Value<String>? createdBy,
    Value<String>? payloadHash,
    Value<String>? syncStatus,
    Value<int?>? syncedAt,
    Value<String>? purchaseNo,
    Value<String?>? supplierId,
    Value<String>? supplierName,
    Value<String?>? supplierInvoiceNo,
    Value<String>? paymentMethod,
    Value<int>? subTotal,
    Value<int>? discount,
    Value<int>? tax,
    Value<int>? total,
    Value<String?>? notes,
    Value<String>? linesJson,
    Value<int>? lineCount,
    Value<int>? rowid,
  }) {
    return PurchasesCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      deviceId: deviceId ?? this.deviceId,
      deviceSeq: deviceSeq ?? this.deviceSeq,
      deviceTime: deviceTime ?? this.deviceTime,
      businessDay: businessDay ?? this.businessDay,
      createdBy: createdBy ?? this.createdBy,
      payloadHash: payloadHash ?? this.payloadHash,
      syncStatus: syncStatus ?? this.syncStatus,
      syncedAt: syncedAt ?? this.syncedAt,
      purchaseNo: purchaseNo ?? this.purchaseNo,
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      supplierInvoiceNo: supplierInvoiceNo ?? this.supplierInvoiceNo,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      subTotal: subTotal ?? this.subTotal,
      discount: discount ?? this.discount,
      tax: tax ?? this.tax,
      total: total ?? this.total,
      notes: notes ?? this.notes,
      linesJson: linesJson ?? this.linesJson,
      lineCount: lineCount ?? this.lineCount,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (deviceSeq.present) {
      map['device_seq'] = Variable<int>(deviceSeq.value);
    }
    if (deviceTime.present) {
      map['device_time'] = Variable<int>(deviceTime.value);
    }
    if (businessDay.present) {
      map['business_day'] = Variable<String>(businessDay.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (payloadHash.present) {
      map['payload_hash'] = Variable<String>(payloadHash.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<int>(syncedAt.value);
    }
    if (purchaseNo.present) {
      map['purchase_no'] = Variable<String>(purchaseNo.value);
    }
    if (supplierId.present) {
      map['supplier_id'] = Variable<String>(supplierId.value);
    }
    if (supplierName.present) {
      map['supplier_name'] = Variable<String>(supplierName.value);
    }
    if (supplierInvoiceNo.present) {
      map['supplier_invoice_no'] = Variable<String>(supplierInvoiceNo.value);
    }
    if (paymentMethod.present) {
      map['payment_method'] = Variable<String>(paymentMethod.value);
    }
    if (subTotal.present) {
      map['sub_total'] = Variable<int>(subTotal.value);
    }
    if (discount.present) {
      map['discount'] = Variable<int>(discount.value);
    }
    if (tax.present) {
      map['tax'] = Variable<int>(tax.value);
    }
    if (total.present) {
      map['total'] = Variable<int>(total.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (linesJson.present) {
      map['lines_json'] = Variable<String>(linesJson.value);
    }
    if (lineCount.present) {
      map['line_count'] = Variable<int>(lineCount.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PurchasesCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('purchaseNo: $purchaseNo, ')
          ..write('supplierId: $supplierId, ')
          ..write('supplierName: $supplierName, ')
          ..write('supplierInvoiceNo: $supplierInvoiceNo, ')
          ..write('paymentMethod: $paymentMethod, ')
          ..write('subTotal: $subTotal, ')
          ..write('discount: $discount, ')
          ..write('tax: $tax, ')
          ..write('total: $total, ')
          ..write('notes: $notes, ')
          ..write('linesJson: $linesJson, ')
          ..write('lineCount: $lineCount, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PurchaseDraftsTable extends PurchaseDrafts
    with TableInfo<$PurchaseDraftsTable, PurchaseDraftRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PurchaseDraftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _supplierIdMeta = const VerificationMeta(
    'supplierId',
  );
  @override
  late final GeneratedColumn<String> supplierId = GeneratedColumn<String>(
    'supplier_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _supplierNameMeta = const VerificationMeta(
    'supplierName',
  );
  @override
  late final GeneratedColumn<String> supplierName = GeneratedColumn<String>(
    'supplier_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _supplierInvoiceNoMeta = const VerificationMeta(
    'supplierInvoiceNo',
  );
  @override
  late final GeneratedColumn<String> supplierInvoiceNo =
      GeneratedColumn<String>(
        'supplier_invoice_no',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _paymentMethodMeta = const VerificationMeta(
    'paymentMethod',
  );
  @override
  late final GeneratedColumn<String> paymentMethod = GeneratedColumn<String>(
    'payment_method',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('cash'),
  );
  static const VerificationMeta _invoiceDiscountMeta = const VerificationMeta(
    'invoiceDiscount',
  );
  @override
  late final GeneratedColumn<int> invoiceDiscount = GeneratedColumn<int>(
    'invoice_discount',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _notesMeta = const VerificationMeta('notes');
  @override
  late final GeneratedColumn<String> notes = GeneratedColumn<String>(
    'notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _linesJsonMeta = const VerificationMeta(
    'linesJson',
  );
  @override
  late final GeneratedColumn<String> linesJson = GeneratedColumn<String>(
    'lines_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    supplierId,
    supplierName,
    supplierInvoiceNo,
    paymentMethod,
    invoiceDiscount,
    notes,
    createdBy,
    createdAt,
    updatedAt,
    linesJson,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'purchase_drafts';
  @override
  VerificationContext validateIntegrity(
    Insertable<PurchaseDraftRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('supplier_id')) {
      context.handle(
        _supplierIdMeta,
        supplierId.isAcceptableOrUnknown(data['supplier_id']!, _supplierIdMeta),
      );
    }
    if (data.containsKey('supplier_name')) {
      context.handle(
        _supplierNameMeta,
        supplierName.isAcceptableOrUnknown(
          data['supplier_name']!,
          _supplierNameMeta,
        ),
      );
    }
    if (data.containsKey('supplier_invoice_no')) {
      context.handle(
        _supplierInvoiceNoMeta,
        supplierInvoiceNo.isAcceptableOrUnknown(
          data['supplier_invoice_no']!,
          _supplierInvoiceNoMeta,
        ),
      );
    }
    if (data.containsKey('payment_method')) {
      context.handle(
        _paymentMethodMeta,
        paymentMethod.isAcceptableOrUnknown(
          data['payment_method']!,
          _paymentMethodMeta,
        ),
      );
    }
    if (data.containsKey('invoice_discount')) {
      context.handle(
        _invoiceDiscountMeta,
        invoiceDiscount.isAcceptableOrUnknown(
          data['invoice_discount']!,
          _invoiceDiscountMeta,
        ),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    } else if (isInserting) {
      context.missing(_createdByMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('lines_json')) {
      context.handle(
        _linesJsonMeta,
        linesJson.isAcceptableOrUnknown(data['lines_json']!, _linesJsonMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PurchaseDraftRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PurchaseDraftRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      supplierId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}supplier_id'],
      ),
      supplierName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}supplier_name'],
      )!,
      supplierInvoiceNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}supplier_invoice_no'],
      ),
      paymentMethod: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payment_method'],
      )!,
      invoiceDiscount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}invoice_discount'],
      )!,
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      linesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lines_json'],
      )!,
    );
  }

  @override
  $PurchaseDraftsTable createAlias(String alias) {
    return $PurchaseDraftsTable(attachedDatabase, alias);
  }
}

class PurchaseDraftRow extends DataClass
    implements Insertable<PurchaseDraftRow> {
  final String id;
  final String branchId;
  final String? supplierId;
  final String supplierName;
  final String? supplierInvoiceNo;
  final String paymentMethod;
  final int invoiceDiscount;
  final String? notes;
  final String createdBy;
  final int createdAt;
  final int updatedAt;

  /// JSON array of in-progress receiving lines.
  final String linesJson;
  const PurchaseDraftRow({
    required this.id,
    required this.branchId,
    this.supplierId,
    required this.supplierName,
    this.supplierInvoiceNo,
    required this.paymentMethod,
    required this.invoiceDiscount,
    this.notes,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    required this.linesJson,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    if (!nullToAbsent || supplierId != null) {
      map['supplier_id'] = Variable<String>(supplierId);
    }
    map['supplier_name'] = Variable<String>(supplierName);
    if (!nullToAbsent || supplierInvoiceNo != null) {
      map['supplier_invoice_no'] = Variable<String>(supplierInvoiceNo);
    }
    map['payment_method'] = Variable<String>(paymentMethod);
    map['invoice_discount'] = Variable<int>(invoiceDiscount);
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    map['created_by'] = Variable<String>(createdBy);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    map['lines_json'] = Variable<String>(linesJson);
    return map;
  }

  PurchaseDraftsCompanion toCompanion(bool nullToAbsent) {
    return PurchaseDraftsCompanion(
      id: Value(id),
      branchId: Value(branchId),
      supplierId: supplierId == null && nullToAbsent
          ? const Value.absent()
          : Value(supplierId),
      supplierName: Value(supplierName),
      supplierInvoiceNo: supplierInvoiceNo == null && nullToAbsent
          ? const Value.absent()
          : Value(supplierInvoiceNo),
      paymentMethod: Value(paymentMethod),
      invoiceDiscount: Value(invoiceDiscount),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      createdBy: Value(createdBy),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      linesJson: Value(linesJson),
    );
  }

  factory PurchaseDraftRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PurchaseDraftRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      supplierId: serializer.fromJson<String?>(json['supplierId']),
      supplierName: serializer.fromJson<String>(json['supplierName']),
      supplierInvoiceNo: serializer.fromJson<String?>(
        json['supplierInvoiceNo'],
      ),
      paymentMethod: serializer.fromJson<String>(json['paymentMethod']),
      invoiceDiscount: serializer.fromJson<int>(json['invoiceDiscount']),
      notes: serializer.fromJson<String?>(json['notes']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      linesJson: serializer.fromJson<String>(json['linesJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'supplierId': serializer.toJson<String?>(supplierId),
      'supplierName': serializer.toJson<String>(supplierName),
      'supplierInvoiceNo': serializer.toJson<String?>(supplierInvoiceNo),
      'paymentMethod': serializer.toJson<String>(paymentMethod),
      'invoiceDiscount': serializer.toJson<int>(invoiceDiscount),
      'notes': serializer.toJson<String?>(notes),
      'createdBy': serializer.toJson<String>(createdBy),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'linesJson': serializer.toJson<String>(linesJson),
    };
  }

  PurchaseDraftRow copyWith({
    String? id,
    String? branchId,
    Value<String?> supplierId = const Value.absent(),
    String? supplierName,
    Value<String?> supplierInvoiceNo = const Value.absent(),
    String? paymentMethod,
    int? invoiceDiscount,
    Value<String?> notes = const Value.absent(),
    String? createdBy,
    int? createdAt,
    int? updatedAt,
    String? linesJson,
  }) => PurchaseDraftRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    supplierId: supplierId.present ? supplierId.value : this.supplierId,
    supplierName: supplierName ?? this.supplierName,
    supplierInvoiceNo: supplierInvoiceNo.present
        ? supplierInvoiceNo.value
        : this.supplierInvoiceNo,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    invoiceDiscount: invoiceDiscount ?? this.invoiceDiscount,
    notes: notes.present ? notes.value : this.notes,
    createdBy: createdBy ?? this.createdBy,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    linesJson: linesJson ?? this.linesJson,
  );
  PurchaseDraftRow copyWithCompanion(PurchaseDraftsCompanion data) {
    return PurchaseDraftRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      supplierId: data.supplierId.present
          ? data.supplierId.value
          : this.supplierId,
      supplierName: data.supplierName.present
          ? data.supplierName.value
          : this.supplierName,
      supplierInvoiceNo: data.supplierInvoiceNo.present
          ? data.supplierInvoiceNo.value
          : this.supplierInvoiceNo,
      paymentMethod: data.paymentMethod.present
          ? data.paymentMethod.value
          : this.paymentMethod,
      invoiceDiscount: data.invoiceDiscount.present
          ? data.invoiceDiscount.value
          : this.invoiceDiscount,
      notes: data.notes.present ? data.notes.value : this.notes,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      linesJson: data.linesJson.present ? data.linesJson.value : this.linesJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PurchaseDraftRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('supplierId: $supplierId, ')
          ..write('supplierName: $supplierName, ')
          ..write('supplierInvoiceNo: $supplierInvoiceNo, ')
          ..write('paymentMethod: $paymentMethod, ')
          ..write('invoiceDiscount: $invoiceDiscount, ')
          ..write('notes: $notes, ')
          ..write('createdBy: $createdBy, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('linesJson: $linesJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    branchId,
    supplierId,
    supplierName,
    supplierInvoiceNo,
    paymentMethod,
    invoiceDiscount,
    notes,
    createdBy,
    createdAt,
    updatedAt,
    linesJson,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PurchaseDraftRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.supplierId == this.supplierId &&
          other.supplierName == this.supplierName &&
          other.supplierInvoiceNo == this.supplierInvoiceNo &&
          other.paymentMethod == this.paymentMethod &&
          other.invoiceDiscount == this.invoiceDiscount &&
          other.notes == this.notes &&
          other.createdBy == this.createdBy &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.linesJson == this.linesJson);
}

class PurchaseDraftsCompanion extends UpdateCompanion<PurchaseDraftRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String?> supplierId;
  final Value<String> supplierName;
  final Value<String?> supplierInvoiceNo;
  final Value<String> paymentMethod;
  final Value<int> invoiceDiscount;
  final Value<String?> notes;
  final Value<String> createdBy;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<String> linesJson;
  final Value<int> rowid;
  const PurchaseDraftsCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.supplierId = const Value.absent(),
    this.supplierName = const Value.absent(),
    this.supplierInvoiceNo = const Value.absent(),
    this.paymentMethod = const Value.absent(),
    this.invoiceDiscount = const Value.absent(),
    this.notes = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.linesJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PurchaseDraftsCompanion.insert({
    required String id,
    required String branchId,
    this.supplierId = const Value.absent(),
    this.supplierName = const Value.absent(),
    this.supplierInvoiceNo = const Value.absent(),
    this.paymentMethod = const Value.absent(),
    this.invoiceDiscount = const Value.absent(),
    this.notes = const Value.absent(),
    required String createdBy,
    required int createdAt,
    required int updatedAt,
    this.linesJson = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       createdBy = Value(createdBy),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<PurchaseDraftRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? supplierId,
    Expression<String>? supplierName,
    Expression<String>? supplierInvoiceNo,
    Expression<String>? paymentMethod,
    Expression<int>? invoiceDiscount,
    Expression<String>? notes,
    Expression<String>? createdBy,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<String>? linesJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (supplierId != null) 'supplier_id': supplierId,
      if (supplierName != null) 'supplier_name': supplierName,
      if (supplierInvoiceNo != null) 'supplier_invoice_no': supplierInvoiceNo,
      if (paymentMethod != null) 'payment_method': paymentMethod,
      if (invoiceDiscount != null) 'invoice_discount': invoiceDiscount,
      if (notes != null) 'notes': notes,
      if (createdBy != null) 'created_by': createdBy,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (linesJson != null) 'lines_json': linesJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PurchaseDraftsCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String?>? supplierId,
    Value<String>? supplierName,
    Value<String?>? supplierInvoiceNo,
    Value<String>? paymentMethod,
    Value<int>? invoiceDiscount,
    Value<String?>? notes,
    Value<String>? createdBy,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<String>? linesJson,
    Value<int>? rowid,
  }) {
    return PurchaseDraftsCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      supplierInvoiceNo: supplierInvoiceNo ?? this.supplierInvoiceNo,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      invoiceDiscount: invoiceDiscount ?? this.invoiceDiscount,
      notes: notes ?? this.notes,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      linesJson: linesJson ?? this.linesJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (supplierId.present) {
      map['supplier_id'] = Variable<String>(supplierId.value);
    }
    if (supplierName.present) {
      map['supplier_name'] = Variable<String>(supplierName.value);
    }
    if (supplierInvoiceNo.present) {
      map['supplier_invoice_no'] = Variable<String>(supplierInvoiceNo.value);
    }
    if (paymentMethod.present) {
      map['payment_method'] = Variable<String>(paymentMethod.value);
    }
    if (invoiceDiscount.present) {
      map['invoice_discount'] = Variable<int>(invoiceDiscount.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (linesJson.present) {
      map['lines_json'] = Variable<String>(linesJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PurchaseDraftsCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('supplierId: $supplierId, ')
          ..write('supplierName: $supplierName, ')
          ..write('supplierInvoiceNo: $supplierInvoiceNo, ')
          ..write('paymentMethod: $paymentMethod, ')
          ..write('invoiceDiscount: $invoiceDiscount, ')
          ..write('notes: $notes, ')
          ..write('createdBy: $createdBy, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('linesJson: $linesJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PurchaseVoidsTable extends PurchaseVoids
    with TableInfo<$PurchaseVoidsTable, PurchaseVoidRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PurchaseVoidsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _branchIdMeta = const VerificationMeta(
    'branchId',
  );
  @override
  late final GeneratedColumn<String> branchId = GeneratedColumn<String>(
    'branch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceSeqMeta = const VerificationMeta(
    'deviceSeq',
  );
  @override
  late final GeneratedColumn<int> deviceSeq = GeneratedColumn<int>(
    'device_seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceTimeMeta = const VerificationMeta(
    'deviceTime',
  );
  @override
  late final GeneratedColumn<int> deviceTime = GeneratedColumn<int>(
    'device_time',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _businessDayMeta = const VerificationMeta(
    'businessDay',
  );
  @override
  late final GeneratedColumn<String> businessDay = GeneratedColumn<String>(
    'business_day',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadHashMeta = const VerificationMeta(
    'payloadHash',
  );
  @override
  late final GeneratedColumn<String> payloadHash = GeneratedColumn<String>(
    'payload_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _syncedAtMeta = const VerificationMeta(
    'syncedAt',
  );
  @override
  late final GeneratedColumn<int> syncedAt = GeneratedColumn<int>(
    'synced_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _purchaseIdMeta = const VerificationMeta(
    'purchaseId',
  );
  @override
  late final GeneratedColumn<String> purchaseId = GeneratedColumn<String>(
    'purchase_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _purchaseNoMeta = const VerificationMeta(
    'purchaseNo',
  );
  @override
  late final GeneratedColumn<String> purchaseNo = GeneratedColumn<String>(
    'purchase_no',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _supplierIdMeta = const VerificationMeta(
    'supplierId',
  );
  @override
  late final GeneratedColumn<String> supplierId = GeneratedColumn<String>(
    'supplier_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _supplierNameMeta = const VerificationMeta(
    'supplierName',
  );
  @override
  late final GeneratedColumn<String> supplierName = GeneratedColumn<String>(
    'supplier_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reasonMeta = const VerificationMeta('reason');
  @override
  late final GeneratedColumn<String> reason = GeneratedColumn<String>(
    'reason',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _totalMeta = const VerificationMeta('total');
  @override
  late final GeneratedColumn<int> total = GeneratedColumn<int>(
    'total',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _linesJsonMeta = const VerificationMeta(
    'linesJson',
  );
  @override
  late final GeneratedColumn<String> linesJson = GeneratedColumn<String>(
    'lines_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lineCountMeta = const VerificationMeta(
    'lineCount',
  );
  @override
  late final GeneratedColumn<int> lineCount = GeneratedColumn<int>(
    'line_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    purchaseId,
    purchaseNo,
    supplierId,
    supplierName,
    reason,
    total,
    linesJson,
    lineCount,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'purchase_voids';
  @override
  VerificationContext validateIntegrity(
    Insertable<PurchaseVoidRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('branch_id')) {
      context.handle(
        _branchIdMeta,
        branchId.isAcceptableOrUnknown(data['branch_id']!, _branchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_branchIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('device_seq')) {
      context.handle(
        _deviceSeqMeta,
        deviceSeq.isAcceptableOrUnknown(data['device_seq']!, _deviceSeqMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceSeqMeta);
    }
    if (data.containsKey('device_time')) {
      context.handle(
        _deviceTimeMeta,
        deviceTime.isAcceptableOrUnknown(data['device_time']!, _deviceTimeMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceTimeMeta);
    }
    if (data.containsKey('business_day')) {
      context.handle(
        _businessDayMeta,
        businessDay.isAcceptableOrUnknown(
          data['business_day']!,
          _businessDayMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_businessDayMeta);
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    } else if (isInserting) {
      context.missing(_createdByMeta);
    }
    if (data.containsKey('payload_hash')) {
      context.handle(
        _payloadHashMeta,
        payloadHash.isAcceptableOrUnknown(
          data['payload_hash']!,
          _payloadHashMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadHashMeta);
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('synced_at')) {
      context.handle(
        _syncedAtMeta,
        syncedAt.isAcceptableOrUnknown(data['synced_at']!, _syncedAtMeta),
      );
    }
    if (data.containsKey('purchase_id')) {
      context.handle(
        _purchaseIdMeta,
        purchaseId.isAcceptableOrUnknown(data['purchase_id']!, _purchaseIdMeta),
      );
    } else if (isInserting) {
      context.missing(_purchaseIdMeta);
    }
    if (data.containsKey('purchase_no')) {
      context.handle(
        _purchaseNoMeta,
        purchaseNo.isAcceptableOrUnknown(data['purchase_no']!, _purchaseNoMeta),
      );
    } else if (isInserting) {
      context.missing(_purchaseNoMeta);
    }
    if (data.containsKey('supplier_id')) {
      context.handle(
        _supplierIdMeta,
        supplierId.isAcceptableOrUnknown(data['supplier_id']!, _supplierIdMeta),
      );
    }
    if (data.containsKey('supplier_name')) {
      context.handle(
        _supplierNameMeta,
        supplierName.isAcceptableOrUnknown(
          data['supplier_name']!,
          _supplierNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_supplierNameMeta);
    }
    if (data.containsKey('reason')) {
      context.handle(
        _reasonMeta,
        reason.isAcceptableOrUnknown(data['reason']!, _reasonMeta),
      );
    } else if (isInserting) {
      context.missing(_reasonMeta);
    }
    if (data.containsKey('total')) {
      context.handle(
        _totalMeta,
        total.isAcceptableOrUnknown(data['total']!, _totalMeta),
      );
    } else if (isInserting) {
      context.missing(_totalMeta);
    }
    if (data.containsKey('lines_json')) {
      context.handle(
        _linesJsonMeta,
        linesJson.isAcceptableOrUnknown(data['lines_json']!, _linesJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_linesJsonMeta);
    }
    if (data.containsKey('line_count')) {
      context.handle(
        _lineCountMeta,
        lineCount.isAcceptableOrUnknown(data['line_count']!, _lineCountMeta),
      );
    } else if (isInserting) {
      context.missing(_lineCountMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PurchaseVoidRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PurchaseVoidRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      branchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}branch_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      deviceSeq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_seq'],
      )!,
      deviceTime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}device_time'],
      )!,
      businessDay: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}business_day'],
      )!,
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      payloadHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_hash'],
      )!,
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      syncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}synced_at'],
      ),
      purchaseId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}purchase_id'],
      )!,
      purchaseNo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}purchase_no'],
      )!,
      supplierId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}supplier_id'],
      ),
      supplierName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}supplier_name'],
      )!,
      reason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason'],
      )!,
      total: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total'],
      )!,
      linesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}lines_json'],
      )!,
      lineCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}line_count'],
      )!,
    );
  }

  @override
  $PurchaseVoidsTable createAlias(String alias) {
    return $PurchaseVoidsTable(attachedDatabase, alias);
  }
}

class PurchaseVoidRow extends DataClass implements Insertable<PurchaseVoidRow> {
  /// Monotonic 26-char Crockford ULID minted at commit.
  final String id;
  final String branchId;
  final String deviceId;

  /// Outbox sequence number (`= sync_outbox.seq`).
  final int deviceSeq;

  /// Business timestamp (epoch ms UTC).
  final int deviceTime;

  /// `yyyyMMdd` business day in company timezone (`Africa/Cairo`).
  final String businessDay;

  /// Acting member ULID (`core-schema §1.6(b)`).
  final String createdBy;

  /// SHA-256 hex digest of canonical JSON (`hash_v1`).
  final String payloadHash;

  /// Local mirror of outbox status: `pending | synced | poison`.
  final String syncStatus;

  /// Server ACK timestamp (epoch ms UTC) once synced.
  final int? syncedAt;

  /// ULID of the voided `purchases` document (`UNIQUE` blocks second void).
  final String purchaseId;

  /// Printed number snapshot of the voided purchase (e.g. `PUR-D1-00001`).
  final String purchaseNo;

  /// Optional supplier ULID snapshot from the voided purchase.
  final String? supplierId;

  /// Supplier display name snapshot from the voided purchase.
  final String supplierName;

  /// Mandatory audit reason for cancelling the receiving invoice.
  final String reason;

  /// Grand total snapshot of the voided purchase in integer piastres.
  final int total;

  /// Canonical JSON array of reversed line snapshots.
  final String linesJson;
  final int lineCount;
  const PurchaseVoidRow({
    required this.id,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTime,
    required this.businessDay,
    required this.createdBy,
    required this.payloadHash,
    required this.syncStatus,
    this.syncedAt,
    required this.purchaseId,
    required this.purchaseNo,
    this.supplierId,
    required this.supplierName,
    required this.reason,
    required this.total,
    required this.linesJson,
    required this.lineCount,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['branch_id'] = Variable<String>(branchId);
    map['device_id'] = Variable<String>(deviceId);
    map['device_seq'] = Variable<int>(deviceSeq);
    map['device_time'] = Variable<int>(deviceTime);
    map['business_day'] = Variable<String>(businessDay);
    map['created_by'] = Variable<String>(createdBy);
    map['payload_hash'] = Variable<String>(payloadHash);
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || syncedAt != null) {
      map['synced_at'] = Variable<int>(syncedAt);
    }
    map['purchase_id'] = Variable<String>(purchaseId);
    map['purchase_no'] = Variable<String>(purchaseNo);
    if (!nullToAbsent || supplierId != null) {
      map['supplier_id'] = Variable<String>(supplierId);
    }
    map['supplier_name'] = Variable<String>(supplierName);
    map['reason'] = Variable<String>(reason);
    map['total'] = Variable<int>(total);
    map['lines_json'] = Variable<String>(linesJson);
    map['line_count'] = Variable<int>(lineCount);
    return map;
  }

  PurchaseVoidsCompanion toCompanion(bool nullToAbsent) {
    return PurchaseVoidsCompanion(
      id: Value(id),
      branchId: Value(branchId),
      deviceId: Value(deviceId),
      deviceSeq: Value(deviceSeq),
      deviceTime: Value(deviceTime),
      businessDay: Value(businessDay),
      createdBy: Value(createdBy),
      payloadHash: Value(payloadHash),
      syncStatus: Value(syncStatus),
      syncedAt: syncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(syncedAt),
      purchaseId: Value(purchaseId),
      purchaseNo: Value(purchaseNo),
      supplierId: supplierId == null && nullToAbsent
          ? const Value.absent()
          : Value(supplierId),
      supplierName: Value(supplierName),
      reason: Value(reason),
      total: Value(total),
      linesJson: Value(linesJson),
      lineCount: Value(lineCount),
    );
  }

  factory PurchaseVoidRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PurchaseVoidRow(
      id: serializer.fromJson<String>(json['id']),
      branchId: serializer.fromJson<String>(json['branchId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      deviceSeq: serializer.fromJson<int>(json['deviceSeq']),
      deviceTime: serializer.fromJson<int>(json['deviceTime']),
      businessDay: serializer.fromJson<String>(json['businessDay']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      payloadHash: serializer.fromJson<String>(json['payloadHash']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      syncedAt: serializer.fromJson<int?>(json['syncedAt']),
      purchaseId: serializer.fromJson<String>(json['purchaseId']),
      purchaseNo: serializer.fromJson<String>(json['purchaseNo']),
      supplierId: serializer.fromJson<String?>(json['supplierId']),
      supplierName: serializer.fromJson<String>(json['supplierName']),
      reason: serializer.fromJson<String>(json['reason']),
      total: serializer.fromJson<int>(json['total']),
      linesJson: serializer.fromJson<String>(json['linesJson']),
      lineCount: serializer.fromJson<int>(json['lineCount']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'branchId': serializer.toJson<String>(branchId),
      'deviceId': serializer.toJson<String>(deviceId),
      'deviceSeq': serializer.toJson<int>(deviceSeq),
      'deviceTime': serializer.toJson<int>(deviceTime),
      'businessDay': serializer.toJson<String>(businessDay),
      'createdBy': serializer.toJson<String>(createdBy),
      'payloadHash': serializer.toJson<String>(payloadHash),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'syncedAt': serializer.toJson<int?>(syncedAt),
      'purchaseId': serializer.toJson<String>(purchaseId),
      'purchaseNo': serializer.toJson<String>(purchaseNo),
      'supplierId': serializer.toJson<String?>(supplierId),
      'supplierName': serializer.toJson<String>(supplierName),
      'reason': serializer.toJson<String>(reason),
      'total': serializer.toJson<int>(total),
      'linesJson': serializer.toJson<String>(linesJson),
      'lineCount': serializer.toJson<int>(lineCount),
    };
  }

  PurchaseVoidRow copyWith({
    String? id,
    String? branchId,
    String? deviceId,
    int? deviceSeq,
    int? deviceTime,
    String? businessDay,
    String? createdBy,
    String? payloadHash,
    String? syncStatus,
    Value<int?> syncedAt = const Value.absent(),
    String? purchaseId,
    String? purchaseNo,
    Value<String?> supplierId = const Value.absent(),
    String? supplierName,
    String? reason,
    int? total,
    String? linesJson,
    int? lineCount,
  }) => PurchaseVoidRow(
    id: id ?? this.id,
    branchId: branchId ?? this.branchId,
    deviceId: deviceId ?? this.deviceId,
    deviceSeq: deviceSeq ?? this.deviceSeq,
    deviceTime: deviceTime ?? this.deviceTime,
    businessDay: businessDay ?? this.businessDay,
    createdBy: createdBy ?? this.createdBy,
    payloadHash: payloadHash ?? this.payloadHash,
    syncStatus: syncStatus ?? this.syncStatus,
    syncedAt: syncedAt.present ? syncedAt.value : this.syncedAt,
    purchaseId: purchaseId ?? this.purchaseId,
    purchaseNo: purchaseNo ?? this.purchaseNo,
    supplierId: supplierId.present ? supplierId.value : this.supplierId,
    supplierName: supplierName ?? this.supplierName,
    reason: reason ?? this.reason,
    total: total ?? this.total,
    linesJson: linesJson ?? this.linesJson,
    lineCount: lineCount ?? this.lineCount,
  );
  PurchaseVoidRow copyWithCompanion(PurchaseVoidsCompanion data) {
    return PurchaseVoidRow(
      id: data.id.present ? data.id.value : this.id,
      branchId: data.branchId.present ? data.branchId.value : this.branchId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      deviceSeq: data.deviceSeq.present ? data.deviceSeq.value : this.deviceSeq,
      deviceTime: data.deviceTime.present
          ? data.deviceTime.value
          : this.deviceTime,
      businessDay: data.businessDay.present
          ? data.businessDay.value
          : this.businessDay,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      payloadHash: data.payloadHash.present
          ? data.payloadHash.value
          : this.payloadHash,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      syncedAt: data.syncedAt.present ? data.syncedAt.value : this.syncedAt,
      purchaseId: data.purchaseId.present
          ? data.purchaseId.value
          : this.purchaseId,
      purchaseNo: data.purchaseNo.present
          ? data.purchaseNo.value
          : this.purchaseNo,
      supplierId: data.supplierId.present
          ? data.supplierId.value
          : this.supplierId,
      supplierName: data.supplierName.present
          ? data.supplierName.value
          : this.supplierName,
      reason: data.reason.present ? data.reason.value : this.reason,
      total: data.total.present ? data.total.value : this.total,
      linesJson: data.linesJson.present ? data.linesJson.value : this.linesJson,
      lineCount: data.lineCount.present ? data.lineCount.value : this.lineCount,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PurchaseVoidRow(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('purchaseId: $purchaseId, ')
          ..write('purchaseNo: $purchaseNo, ')
          ..write('supplierId: $supplierId, ')
          ..write('supplierName: $supplierName, ')
          ..write('reason: $reason, ')
          ..write('total: $total, ')
          ..write('linesJson: $linesJson, ')
          ..write('lineCount: $lineCount')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    branchId,
    deviceId,
    deviceSeq,
    deviceTime,
    businessDay,
    createdBy,
    payloadHash,
    syncStatus,
    syncedAt,
    purchaseId,
    purchaseNo,
    supplierId,
    supplierName,
    reason,
    total,
    linesJson,
    lineCount,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PurchaseVoidRow &&
          other.id == this.id &&
          other.branchId == this.branchId &&
          other.deviceId == this.deviceId &&
          other.deviceSeq == this.deviceSeq &&
          other.deviceTime == this.deviceTime &&
          other.businessDay == this.businessDay &&
          other.createdBy == this.createdBy &&
          other.payloadHash == this.payloadHash &&
          other.syncStatus == this.syncStatus &&
          other.syncedAt == this.syncedAt &&
          other.purchaseId == this.purchaseId &&
          other.purchaseNo == this.purchaseNo &&
          other.supplierId == this.supplierId &&
          other.supplierName == this.supplierName &&
          other.reason == this.reason &&
          other.total == this.total &&
          other.linesJson == this.linesJson &&
          other.lineCount == this.lineCount);
}

class PurchaseVoidsCompanion extends UpdateCompanion<PurchaseVoidRow> {
  final Value<String> id;
  final Value<String> branchId;
  final Value<String> deviceId;
  final Value<int> deviceSeq;
  final Value<int> deviceTime;
  final Value<String> businessDay;
  final Value<String> createdBy;
  final Value<String> payloadHash;
  final Value<String> syncStatus;
  final Value<int?> syncedAt;
  final Value<String> purchaseId;
  final Value<String> purchaseNo;
  final Value<String?> supplierId;
  final Value<String> supplierName;
  final Value<String> reason;
  final Value<int> total;
  final Value<String> linesJson;
  final Value<int> lineCount;
  final Value<int> rowid;
  const PurchaseVoidsCompanion({
    this.id = const Value.absent(),
    this.branchId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.deviceSeq = const Value.absent(),
    this.deviceTime = const Value.absent(),
    this.businessDay = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.payloadHash = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    this.purchaseId = const Value.absent(),
    this.purchaseNo = const Value.absent(),
    this.supplierId = const Value.absent(),
    this.supplierName = const Value.absent(),
    this.reason = const Value.absent(),
    this.total = const Value.absent(),
    this.linesJson = const Value.absent(),
    this.lineCount = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PurchaseVoidsCompanion.insert({
    required String id,
    required String branchId,
    required String deviceId,
    required int deviceSeq,
    required int deviceTime,
    required String businessDay,
    required String createdBy,
    required String payloadHash,
    this.syncStatus = const Value.absent(),
    this.syncedAt = const Value.absent(),
    required String purchaseId,
    required String purchaseNo,
    this.supplierId = const Value.absent(),
    required String supplierName,
    required String reason,
    required int total,
    required String linesJson,
    required int lineCount,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       branchId = Value(branchId),
       deviceId = Value(deviceId),
       deviceSeq = Value(deviceSeq),
       deviceTime = Value(deviceTime),
       businessDay = Value(businessDay),
       createdBy = Value(createdBy),
       payloadHash = Value(payloadHash),
       purchaseId = Value(purchaseId),
       purchaseNo = Value(purchaseNo),
       supplierName = Value(supplierName),
       reason = Value(reason),
       total = Value(total),
       linesJson = Value(linesJson),
       lineCount = Value(lineCount);
  static Insertable<PurchaseVoidRow> custom({
    Expression<String>? id,
    Expression<String>? branchId,
    Expression<String>? deviceId,
    Expression<int>? deviceSeq,
    Expression<int>? deviceTime,
    Expression<String>? businessDay,
    Expression<String>? createdBy,
    Expression<String>? payloadHash,
    Expression<String>? syncStatus,
    Expression<int>? syncedAt,
    Expression<String>? purchaseId,
    Expression<String>? purchaseNo,
    Expression<String>? supplierId,
    Expression<String>? supplierName,
    Expression<String>? reason,
    Expression<int>? total,
    Expression<String>? linesJson,
    Expression<int>? lineCount,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (branchId != null) 'branch_id': branchId,
      if (deviceId != null) 'device_id': deviceId,
      if (deviceSeq != null) 'device_seq': deviceSeq,
      if (deviceTime != null) 'device_time': deviceTime,
      if (businessDay != null) 'business_day': businessDay,
      if (createdBy != null) 'created_by': createdBy,
      if (payloadHash != null) 'payload_hash': payloadHash,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (syncedAt != null) 'synced_at': syncedAt,
      if (purchaseId != null) 'purchase_id': purchaseId,
      if (purchaseNo != null) 'purchase_no': purchaseNo,
      if (supplierId != null) 'supplier_id': supplierId,
      if (supplierName != null) 'supplier_name': supplierName,
      if (reason != null) 'reason': reason,
      if (total != null) 'total': total,
      if (linesJson != null) 'lines_json': linesJson,
      if (lineCount != null) 'line_count': lineCount,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PurchaseVoidsCompanion copyWith({
    Value<String>? id,
    Value<String>? branchId,
    Value<String>? deviceId,
    Value<int>? deviceSeq,
    Value<int>? deviceTime,
    Value<String>? businessDay,
    Value<String>? createdBy,
    Value<String>? payloadHash,
    Value<String>? syncStatus,
    Value<int?>? syncedAt,
    Value<String>? purchaseId,
    Value<String>? purchaseNo,
    Value<String?>? supplierId,
    Value<String>? supplierName,
    Value<String>? reason,
    Value<int>? total,
    Value<String>? linesJson,
    Value<int>? lineCount,
    Value<int>? rowid,
  }) {
    return PurchaseVoidsCompanion(
      id: id ?? this.id,
      branchId: branchId ?? this.branchId,
      deviceId: deviceId ?? this.deviceId,
      deviceSeq: deviceSeq ?? this.deviceSeq,
      deviceTime: deviceTime ?? this.deviceTime,
      businessDay: businessDay ?? this.businessDay,
      createdBy: createdBy ?? this.createdBy,
      payloadHash: payloadHash ?? this.payloadHash,
      syncStatus: syncStatus ?? this.syncStatus,
      syncedAt: syncedAt ?? this.syncedAt,
      purchaseId: purchaseId ?? this.purchaseId,
      purchaseNo: purchaseNo ?? this.purchaseNo,
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      reason: reason ?? this.reason,
      total: total ?? this.total,
      linesJson: linesJson ?? this.linesJson,
      lineCount: lineCount ?? this.lineCount,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (branchId.present) {
      map['branch_id'] = Variable<String>(branchId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (deviceSeq.present) {
      map['device_seq'] = Variable<int>(deviceSeq.value);
    }
    if (deviceTime.present) {
      map['device_time'] = Variable<int>(deviceTime.value);
    }
    if (businessDay.present) {
      map['business_day'] = Variable<String>(businessDay.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (payloadHash.present) {
      map['payload_hash'] = Variable<String>(payloadHash.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (syncedAt.present) {
      map['synced_at'] = Variable<int>(syncedAt.value);
    }
    if (purchaseId.present) {
      map['purchase_id'] = Variable<String>(purchaseId.value);
    }
    if (purchaseNo.present) {
      map['purchase_no'] = Variable<String>(purchaseNo.value);
    }
    if (supplierId.present) {
      map['supplier_id'] = Variable<String>(supplierId.value);
    }
    if (supplierName.present) {
      map['supplier_name'] = Variable<String>(supplierName.value);
    }
    if (reason.present) {
      map['reason'] = Variable<String>(reason.value);
    }
    if (total.present) {
      map['total'] = Variable<int>(total.value);
    }
    if (linesJson.present) {
      map['lines_json'] = Variable<String>(linesJson.value);
    }
    if (lineCount.present) {
      map['line_count'] = Variable<int>(lineCount.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PurchaseVoidsCompanion(')
          ..write('id: $id, ')
          ..write('branchId: $branchId, ')
          ..write('deviceId: $deviceId, ')
          ..write('deviceSeq: $deviceSeq, ')
          ..write('deviceTime: $deviceTime, ')
          ..write('businessDay: $businessDay, ')
          ..write('createdBy: $createdBy, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('syncedAt: $syncedAt, ')
          ..write('purchaseId: $purchaseId, ')
          ..write('purchaseNo: $purchaseNo, ')
          ..write('supplierId: $supplierId, ')
          ..write('supplierName: $supplierName, ')
          ..write('reason: $reason, ')
          ..write('total: $total, ')
          ..write('linesJson: $linesJson, ')
          ..write('lineCount: $lineCount, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncOutboxTable extends SyncOutbox
    with TableInfo<$SyncOutboxTable, OutboxRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncOutboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _seqMeta = const VerificationMeta('seq');
  @override
  late final GeneratedColumn<int> seq = GeneratedColumn<int>(
    'seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _docTypeMeta = const VerificationMeta(
    'docType',
  );
  @override
  late final GeneratedColumn<String> docType = GeneratedColumn<String>(
    'doc_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _collectionMeta = const VerificationMeta(
    'collection',
  );
  @override
  late final GeneratedColumn<String> collection = GeneratedColumn<String>(
    'collection',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _docIdMeta = const VerificationMeta('docId');
  @override
  late final GeneratedColumn<String> docId = GeneratedColumn<String>(
    'doc_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadHashMeta = const VerificationMeta(
    'payloadHash',
  );
  @override
  late final GeneratedColumn<String> payloadHash = GeneratedColumn<String>(
    'payload_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _prevHashMeta = const VerificationMeta(
    'prevHash',
  );
  @override
  late final GeneratedColumn<String> prevHash = GeneratedColumn<String>(
    'prev_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _attemptsMeta = const VerificationMeta(
    'attempts',
  );
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _nextAttemptAtMeta = const VerificationMeta(
    'nextAttemptAt',
  );
  @override
  late final GeneratedColumn<int> nextAttemptAt = GeneratedColumn<int>(
    'next_attempt_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ackedAtMeta = const VerificationMeta(
    'ackedAt',
  );
  @override
  late final GeneratedColumn<int> ackedAt = GeneratedColumn<int>(
    'acked_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    seq,
    docType,
    collection,
    docId,
    payloadJson,
    payloadHash,
    prevHash,
    status,
    attempts,
    nextAttemptAt,
    lastError,
    createdAt,
    ackedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_outbox';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('seq')) {
      context.handle(
        _seqMeta,
        seq.isAcceptableOrUnknown(data['seq']!, _seqMeta),
      );
    }
    if (data.containsKey('doc_type')) {
      context.handle(
        _docTypeMeta,
        docType.isAcceptableOrUnknown(data['doc_type']!, _docTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_docTypeMeta);
    }
    if (data.containsKey('collection')) {
      context.handle(
        _collectionMeta,
        collection.isAcceptableOrUnknown(data['collection']!, _collectionMeta),
      );
    } else if (isInserting) {
      context.missing(_collectionMeta);
    }
    if (data.containsKey('doc_id')) {
      context.handle(
        _docIdMeta,
        docId.isAcceptableOrUnknown(data['doc_id']!, _docIdMeta),
      );
    } else if (isInserting) {
      context.missing(_docIdMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('payload_hash')) {
      context.handle(
        _payloadHashMeta,
        payloadHash.isAcceptableOrUnknown(
          data['payload_hash']!,
          _payloadHashMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadHashMeta);
    }
    if (data.containsKey('prev_hash')) {
      context.handle(
        _prevHashMeta,
        prevHash.isAcceptableOrUnknown(data['prev_hash']!, _prevHashMeta),
      );
    } else if (isInserting) {
      context.missing(_prevHashMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('attempts')) {
      context.handle(
        _attemptsMeta,
        attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta),
      );
    }
    if (data.containsKey('next_attempt_at')) {
      context.handle(
        _nextAttemptAtMeta,
        nextAttemptAt.isAcceptableOrUnknown(
          data['next_attempt_at']!,
          _nextAttemptAtMeta,
        ),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('acked_at')) {
      context.handle(
        _ackedAtMeta,
        ackedAt.isAcceptableOrUnknown(data['acked_at']!, _ackedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {seq};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {collection, docId},
  ];
  @override
  OutboxRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxRow(
      seq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seq'],
      )!,
      docType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}doc_type'],
      )!,
      collection: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}collection'],
      )!,
      docId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}doc_id'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      payloadHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_hash'],
      )!,
      prevHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prev_hash'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      attempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}attempts'],
      )!,
      nextAttemptAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}next_attempt_at'],
      ),
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      ackedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}acked_at'],
      ),
    );
  }

  @override
  $SyncOutboxTable createAlias(String alias) {
    return $SyncOutboxTable(attachedDatabase, alias);
  }
}

class OutboxRow extends DataClass implements Insertable<OutboxRow> {
  /// Monotonic device sequence from `sync_state.next_seq` (never reused).
  final int seq;

  /// Document kind: `sale`, `sale_return`, `shift`, `shift_close`,
  /// `customer_create`, `audit_log`, etc.
  final String docType;

  /// Target Firestore collection under `companies/{cid}/`.
  final String collection;

  /// ULID or deterministic document ID.
  final String docId;

  /// Canonical JSON (`hash_v1`).
  final String payloadJson;

  /// SHA-256 hex digest of [payloadJson].
  final String payloadHash;

  /// Hash chain linking to the previous outbox row (`''` for seq 1).
  final String prevHash;

  /// `pending | in_flight | synced | poison | failed`.
  final String status;
  final int attempts;
  final int? nextAttemptAt;
  final String? lastError;
  final int createdAt;
  final int? ackedAt;
  const OutboxRow({
    required this.seq,
    required this.docType,
    required this.collection,
    required this.docId,
    required this.payloadJson,
    required this.payloadHash,
    required this.prevHash,
    required this.status,
    required this.attempts,
    this.nextAttemptAt,
    this.lastError,
    required this.createdAt,
    this.ackedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['seq'] = Variable<int>(seq);
    map['doc_type'] = Variable<String>(docType);
    map['collection'] = Variable<String>(collection);
    map['doc_id'] = Variable<String>(docId);
    map['payload_json'] = Variable<String>(payloadJson);
    map['payload_hash'] = Variable<String>(payloadHash);
    map['prev_hash'] = Variable<String>(prevHash);
    map['status'] = Variable<String>(status);
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || nextAttemptAt != null) {
      map['next_attempt_at'] = Variable<int>(nextAttemptAt);
    }
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    map['created_at'] = Variable<int>(createdAt);
    if (!nullToAbsent || ackedAt != null) {
      map['acked_at'] = Variable<int>(ackedAt);
    }
    return map;
  }

  SyncOutboxCompanion toCompanion(bool nullToAbsent) {
    return SyncOutboxCompanion(
      seq: Value(seq),
      docType: Value(docType),
      collection: Value(collection),
      docId: Value(docId),
      payloadJson: Value(payloadJson),
      payloadHash: Value(payloadHash),
      prevHash: Value(prevHash),
      status: Value(status),
      attempts: Value(attempts),
      nextAttemptAt: nextAttemptAt == null && nullToAbsent
          ? const Value.absent()
          : Value(nextAttemptAt),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
      createdAt: Value(createdAt),
      ackedAt: ackedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(ackedAt),
    );
  }

  factory OutboxRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxRow(
      seq: serializer.fromJson<int>(json['seq']),
      docType: serializer.fromJson<String>(json['docType']),
      collection: serializer.fromJson<String>(json['collection']),
      docId: serializer.fromJson<String>(json['docId']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      payloadHash: serializer.fromJson<String>(json['payloadHash']),
      prevHash: serializer.fromJson<String>(json['prevHash']),
      status: serializer.fromJson<String>(json['status']),
      attempts: serializer.fromJson<int>(json['attempts']),
      nextAttemptAt: serializer.fromJson<int?>(json['nextAttemptAt']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      ackedAt: serializer.fromJson<int?>(json['ackedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'seq': serializer.toJson<int>(seq),
      'docType': serializer.toJson<String>(docType),
      'collection': serializer.toJson<String>(collection),
      'docId': serializer.toJson<String>(docId),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'payloadHash': serializer.toJson<String>(payloadHash),
      'prevHash': serializer.toJson<String>(prevHash),
      'status': serializer.toJson<String>(status),
      'attempts': serializer.toJson<int>(attempts),
      'nextAttemptAt': serializer.toJson<int?>(nextAttemptAt),
      'lastError': serializer.toJson<String?>(lastError),
      'createdAt': serializer.toJson<int>(createdAt),
      'ackedAt': serializer.toJson<int?>(ackedAt),
    };
  }

  OutboxRow copyWith({
    int? seq,
    String? docType,
    String? collection,
    String? docId,
    String? payloadJson,
    String? payloadHash,
    String? prevHash,
    String? status,
    int? attempts,
    Value<int?> nextAttemptAt = const Value.absent(),
    Value<String?> lastError = const Value.absent(),
    int? createdAt,
    Value<int?> ackedAt = const Value.absent(),
  }) => OutboxRow(
    seq: seq ?? this.seq,
    docType: docType ?? this.docType,
    collection: collection ?? this.collection,
    docId: docId ?? this.docId,
    payloadJson: payloadJson ?? this.payloadJson,
    payloadHash: payloadHash ?? this.payloadHash,
    prevHash: prevHash ?? this.prevHash,
    status: status ?? this.status,
    attempts: attempts ?? this.attempts,
    nextAttemptAt: nextAttemptAt.present
        ? nextAttemptAt.value
        : this.nextAttemptAt,
    lastError: lastError.present ? lastError.value : this.lastError,
    createdAt: createdAt ?? this.createdAt,
    ackedAt: ackedAt.present ? ackedAt.value : this.ackedAt,
  );
  OutboxRow copyWithCompanion(SyncOutboxCompanion data) {
    return OutboxRow(
      seq: data.seq.present ? data.seq.value : this.seq,
      docType: data.docType.present ? data.docType.value : this.docType,
      collection: data.collection.present
          ? data.collection.value
          : this.collection,
      docId: data.docId.present ? data.docId.value : this.docId,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      payloadHash: data.payloadHash.present
          ? data.payloadHash.value
          : this.payloadHash,
      prevHash: data.prevHash.present ? data.prevHash.value : this.prevHash,
      status: data.status.present ? data.status.value : this.status,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      nextAttemptAt: data.nextAttemptAt.present
          ? data.nextAttemptAt.value
          : this.nextAttemptAt,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      ackedAt: data.ackedAt.present ? data.ackedAt.value : this.ackedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxRow(')
          ..write('seq: $seq, ')
          ..write('docType: $docType, ')
          ..write('collection: $collection, ')
          ..write('docId: $docId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('prevHash: $prevHash, ')
          ..write('status: $status, ')
          ..write('attempts: $attempts, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('ackedAt: $ackedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    seq,
    docType,
    collection,
    docId,
    payloadJson,
    payloadHash,
    prevHash,
    status,
    attempts,
    nextAttemptAt,
    lastError,
    createdAt,
    ackedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxRow &&
          other.seq == this.seq &&
          other.docType == this.docType &&
          other.collection == this.collection &&
          other.docId == this.docId &&
          other.payloadJson == this.payloadJson &&
          other.payloadHash == this.payloadHash &&
          other.prevHash == this.prevHash &&
          other.status == this.status &&
          other.attempts == this.attempts &&
          other.nextAttemptAt == this.nextAttemptAt &&
          other.lastError == this.lastError &&
          other.createdAt == this.createdAt &&
          other.ackedAt == this.ackedAt);
}

class SyncOutboxCompanion extends UpdateCompanion<OutboxRow> {
  final Value<int> seq;
  final Value<String> docType;
  final Value<String> collection;
  final Value<String> docId;
  final Value<String> payloadJson;
  final Value<String> payloadHash;
  final Value<String> prevHash;
  final Value<String> status;
  final Value<int> attempts;
  final Value<int?> nextAttemptAt;
  final Value<String?> lastError;
  final Value<int> createdAt;
  final Value<int?> ackedAt;
  const SyncOutboxCompanion({
    this.seq = const Value.absent(),
    this.docType = const Value.absent(),
    this.collection = const Value.absent(),
    this.docId = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.payloadHash = const Value.absent(),
    this.prevHash = const Value.absent(),
    this.status = const Value.absent(),
    this.attempts = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.lastError = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.ackedAt = const Value.absent(),
  });
  SyncOutboxCompanion.insert({
    this.seq = const Value.absent(),
    required String docType,
    required String collection,
    required String docId,
    required String payloadJson,
    required String payloadHash,
    required String prevHash,
    this.status = const Value.absent(),
    this.attempts = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.lastError = const Value.absent(),
    required int createdAt,
    this.ackedAt = const Value.absent(),
  }) : docType = Value(docType),
       collection = Value(collection),
       docId = Value(docId),
       payloadJson = Value(payloadJson),
       payloadHash = Value(payloadHash),
       prevHash = Value(prevHash),
       createdAt = Value(createdAt);
  static Insertable<OutboxRow> custom({
    Expression<int>? seq,
    Expression<String>? docType,
    Expression<String>? collection,
    Expression<String>? docId,
    Expression<String>? payloadJson,
    Expression<String>? payloadHash,
    Expression<String>? prevHash,
    Expression<String>? status,
    Expression<int>? attempts,
    Expression<int>? nextAttemptAt,
    Expression<String>? lastError,
    Expression<int>? createdAt,
    Expression<int>? ackedAt,
  }) {
    return RawValuesInsertable({
      if (seq != null) 'seq': seq,
      if (docType != null) 'doc_type': docType,
      if (collection != null) 'collection': collection,
      if (docId != null) 'doc_id': docId,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (payloadHash != null) 'payload_hash': payloadHash,
      if (prevHash != null) 'prev_hash': prevHash,
      if (status != null) 'status': status,
      if (attempts != null) 'attempts': attempts,
      if (nextAttemptAt != null) 'next_attempt_at': nextAttemptAt,
      if (lastError != null) 'last_error': lastError,
      if (createdAt != null) 'created_at': createdAt,
      if (ackedAt != null) 'acked_at': ackedAt,
    });
  }

  SyncOutboxCompanion copyWith({
    Value<int>? seq,
    Value<String>? docType,
    Value<String>? collection,
    Value<String>? docId,
    Value<String>? payloadJson,
    Value<String>? payloadHash,
    Value<String>? prevHash,
    Value<String>? status,
    Value<int>? attempts,
    Value<int?>? nextAttemptAt,
    Value<String?>? lastError,
    Value<int>? createdAt,
    Value<int?>? ackedAt,
  }) {
    return SyncOutboxCompanion(
      seq: seq ?? this.seq,
      docType: docType ?? this.docType,
      collection: collection ?? this.collection,
      docId: docId ?? this.docId,
      payloadJson: payloadJson ?? this.payloadJson,
      payloadHash: payloadHash ?? this.payloadHash,
      prevHash: prevHash ?? this.prevHash,
      status: status ?? this.status,
      attempts: attempts ?? this.attempts,
      nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
      lastError: lastError ?? this.lastError,
      createdAt: createdAt ?? this.createdAt,
      ackedAt: ackedAt ?? this.ackedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (seq.present) {
      map['seq'] = Variable<int>(seq.value);
    }
    if (docType.present) {
      map['doc_type'] = Variable<String>(docType.value);
    }
    if (collection.present) {
      map['collection'] = Variable<String>(collection.value);
    }
    if (docId.present) {
      map['doc_id'] = Variable<String>(docId.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (payloadHash.present) {
      map['payload_hash'] = Variable<String>(payloadHash.value);
    }
    if (prevHash.present) {
      map['prev_hash'] = Variable<String>(prevHash.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (nextAttemptAt.present) {
      map['next_attempt_at'] = Variable<int>(nextAttemptAt.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (ackedAt.present) {
      map['acked_at'] = Variable<int>(ackedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncOutboxCompanion(')
          ..write('seq: $seq, ')
          ..write('docType: $docType, ')
          ..write('collection: $collection, ')
          ..write('docId: $docId, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('payloadHash: $payloadHash, ')
          ..write('prevHash: $prevHash, ')
          ..write('status: $status, ')
          ..write('attempts: $attempts, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('ackedAt: $ackedAt')
          ..write(')'))
        .toString();
  }
}

class $SyncCursorsTable extends SyncCursors
    with TableInfo<$SyncCursorsTable, SyncCursorRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncCursorsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _collectionMeta = const VerificationMeta(
    'collection',
  );
  @override
  late final GeneratedColumn<String> collection = GeneratedColumn<String>(
    'collection',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _docIdMeta = const VerificationMeta('docId');
  @override
  late final GeneratedColumn<String> docId = GeneratedColumn<String>(
    'doc_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [collection, updatedAt, docId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_cursors';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncCursorRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('collection')) {
      context.handle(
        _collectionMeta,
        collection.isAcceptableOrUnknown(data['collection']!, _collectionMeta),
      );
    } else if (isInserting) {
      context.missing(_collectionMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    }
    if (data.containsKey('doc_id')) {
      context.handle(
        _docIdMeta,
        docId.isAcceptableOrUnknown(data['doc_id']!, _docIdMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {collection};
  @override
  SyncCursorRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncCursorRow(
      collection: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}collection'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      docId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}doc_id'],
      )!,
    );
  }

  @override
  $SyncCursorsTable createAlias(String alias) {
    return $SyncCursorsTable(attachedDatabase, alias);
  }
}

class SyncCursorRow extends DataClass implements Insertable<SyncCursorRow> {
  final String collection;
  final int updatedAt;
  final String docId;
  const SyncCursorRow({
    required this.collection,
    required this.updatedAt,
    required this.docId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['collection'] = Variable<String>(collection);
    map['updated_at'] = Variable<int>(updatedAt);
    map['doc_id'] = Variable<String>(docId);
    return map;
  }

  SyncCursorsCompanion toCompanion(bool nullToAbsent) {
    return SyncCursorsCompanion(
      collection: Value(collection),
      updatedAt: Value(updatedAt),
      docId: Value(docId),
    );
  }

  factory SyncCursorRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncCursorRow(
      collection: serializer.fromJson<String>(json['collection']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      docId: serializer.fromJson<String>(json['docId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'collection': serializer.toJson<String>(collection),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'docId': serializer.toJson<String>(docId),
    };
  }

  SyncCursorRow copyWith({String? collection, int? updatedAt, String? docId}) =>
      SyncCursorRow(
        collection: collection ?? this.collection,
        updatedAt: updatedAt ?? this.updatedAt,
        docId: docId ?? this.docId,
      );
  SyncCursorRow copyWithCompanion(SyncCursorsCompanion data) {
    return SyncCursorRow(
      collection: data.collection.present
          ? data.collection.value
          : this.collection,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      docId: data.docId.present ? data.docId.value : this.docId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncCursorRow(')
          ..write('collection: $collection, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('docId: $docId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(collection, updatedAt, docId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncCursorRow &&
          other.collection == this.collection &&
          other.updatedAt == this.updatedAt &&
          other.docId == this.docId);
}

class SyncCursorsCompanion extends UpdateCompanion<SyncCursorRow> {
  final Value<String> collection;
  final Value<int> updatedAt;
  final Value<String> docId;
  final Value<int> rowid;
  const SyncCursorsCompanion({
    this.collection = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.docId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncCursorsCompanion.insert({
    required String collection,
    this.updatedAt = const Value.absent(),
    this.docId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : collection = Value(collection);
  static Insertable<SyncCursorRow> custom({
    Expression<String>? collection,
    Expression<int>? updatedAt,
    Expression<String>? docId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (collection != null) 'collection': collection,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (docId != null) 'doc_id': docId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncCursorsCompanion copyWith({
    Value<String>? collection,
    Value<int>? updatedAt,
    Value<String>? docId,
    Value<int>? rowid,
  }) {
    return SyncCursorsCompanion(
      collection: collection ?? this.collection,
      updatedAt: updatedAt ?? this.updatedAt,
      docId: docId ?? this.docId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (collection.present) {
      map['collection'] = Variable<String>(collection.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (docId.present) {
      map['doc_id'] = Variable<String>(docId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncCursorsCompanion(')
          ..write('collection: $collection, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('docId: $docId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncStateTable extends SyncState
    with TableInfo<$SyncStateTable, SyncStateRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncStateTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_state';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncStateRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  SyncStateRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncStateRow(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SyncStateTable createAlias(String alias) {
    return $SyncStateTable(attachedDatabase, alias);
  }
}

class SyncStateRow extends DataClass implements Insertable<SyncStateRow> {
  final String key;
  final String value;
  final int updatedAt;
  const SyncStateRow({
    required this.key,
    required this.value,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SyncStateCompanion toCompanion(bool nullToAbsent) {
    return SyncStateCompanion(
      key: Value(key),
      value: Value(value),
      updatedAt: Value(updatedAt),
    );
  }

  factory SyncStateRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncStateRow(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SyncStateRow copyWith({String? key, String? value, int? updatedAt}) =>
      SyncStateRow(
        key: key ?? this.key,
        value: value ?? this.value,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  SyncStateRow copyWithCompanion(SyncStateCompanion data) {
    return SyncStateRow(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncStateRow(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncStateRow &&
          other.key == this.key &&
          other.value == this.value &&
          other.updatedAt == this.updatedAt);
}

class SyncStateCompanion extends UpdateCompanion<SyncStateRow> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SyncStateCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncStateCompanion.insert({
    required String key,
    required String value,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value),
       updatedAt = Value(updatedAt);
  static Insertable<SyncStateRow> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncStateCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return SyncStateCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncStateCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalSettingsTable extends LocalSettings
    with TableInfo<$LocalSettingsTable, LocalSettingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalSettingRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  LocalSettingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalSettingRow(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $LocalSettingsTable createAlias(String alias) {
    return $LocalSettingsTable(attachedDatabase, alias);
  }
}

class LocalSettingRow extends DataClass implements Insertable<LocalSettingRow> {
  final String key;
  final String value;
  final int updatedAt;
  const LocalSettingRow({
    required this.key,
    required this.value,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  LocalSettingsCompanion toCompanion(bool nullToAbsent) {
    return LocalSettingsCompanion(
      key: Value(key),
      value: Value(value),
      updatedAt: Value(updatedAt),
    );
  }

  factory LocalSettingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalSettingRow(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  LocalSettingRow copyWith({String? key, String? value, int? updatedAt}) =>
      LocalSettingRow(
        key: key ?? this.key,
        value: value ?? this.value,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  LocalSettingRow copyWithCompanion(LocalSettingsCompanion data) {
    return LocalSettingRow(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalSettingRow(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalSettingRow &&
          other.key == this.key &&
          other.value == this.value &&
          other.updatedAt == this.updatedAt);
}

class LocalSettingsCompanion extends UpdateCompanion<LocalSettingRow> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const LocalSettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalSettingsCompanion.insert({
    required String key,
    required String value,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value),
       updatedAt = Value(updatedAt);
  static Insertable<LocalSettingRow> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalSettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return LocalSettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalSettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final ProductsFts productsFts = ProductsFts(this);
  late final $CompanyTable company = $CompanyTable(this);
  late final $BranchesTable branches = $BranchesTable(this);
  late final $RolesTable roles = $RolesTable(this);
  late final $MembersTable members = $MembersTable(this);
  late final $PinLockoutsTable pinLockouts = $PinLockoutsTable(this);
  late final $SensitiveAuditLogsTable sensitiveAuditLogs =
      $SensitiveAuditLogsTable(this);
  late final $CategoriesTable categories = $CategoriesTable(this);
  late final $UnitsTable units = $UnitsTable(this);
  late final $ProductsTable products = $ProductsTable(this);
  late final $ProductUnitsTable productUnits = $ProductUnitsTable(this);
  late final $ProductBarcodesTable productBarcodes = $ProductBarcodesTable(
    this,
  );
  late final $ProductBranchPricesTable productBranchPrices =
      $ProductBranchPricesTable(this);
  late final $CustomersTable customers = $CustomersTable(this);
  late final $SuppliersTable suppliers = $SuppliersTable(this);
  late final $PartyBalancesTable partyBalances = $PartyBalancesTable(this);
  late final $StockSnapshotTable stockSnapshot = $StockSnapshotTable(this);
  late final $LocalStockMovementsTable localStockMovements =
      $LocalStockMovementsTable(this);
  late final $OpeningBalancesTable openingBalances = $OpeningBalancesTable(
    this,
  );
  late final $StockCountsTable stockCounts = $StockCountsTable(this);
  late final $StockWasteTable stockWaste = $StockWasteTable(this);
  late final $StockCountDraftsTable stockCountDrafts = $StockCountDraftsTable(
    this,
  );
  late final $StockAlertsTable stockAlerts = $StockAlertsTable(this);
  late final $PurchasesTable purchases = $PurchasesTable(this);
  late final $PurchaseDraftsTable purchaseDrafts = $PurchaseDraftsTable(this);
  late final $PurchaseVoidsTable purchaseVoids = $PurchaseVoidsTable(this);
  late final $SyncOutboxTable syncOutbox = $SyncOutboxTable(this);
  late final $SyncCursorsTable syncCursors = $SyncCursorsTable(this);
  late final $SyncStateTable syncState = $SyncStateTable(this);
  late final $LocalSettingsTable localSettings = $LocalSettingsTable(this);
  late final Index idxSensitiveAuditOccurred = Index(
    'idx_sensitive_audit_occurred',
    'CREATE INDEX idx_sensitive_audit_occurred ON sensitive_audit_logs (device_time DESC, id DESC)',
  );
  late final Index idxProductsCategory = Index(
    'idx_products_category',
    'CREATE INDEX idx_products_category ON products (category_id, is_active)',
  );
  late final Index idxProductUnitsProduct = Index(
    'idx_product_units_product',
    'CREATE INDEX idx_product_units_product ON product_units (product_id)',
  );
  late final Index idxProductBarcodesProduct = Index(
    'idx_product_barcodes_product',
    'CREATE INDEX idx_product_barcodes_product ON product_barcodes (product_id)',
  );
  late final Index idxBranchPricesLookup = Index(
    'idx_branch_prices_lookup',
    'CREATE INDEX idx_branch_prices_lookup ON product_branch_prices (branch_id, product_id, product_unit_id)',
  );
  late final Index idxCustomersPhone = Index(
    'idx_customers_phone',
    'CREATE INDEX idx_customers_phone ON customers (phone)',
  );
  late final Index idxLocalMovementsProductSeq = Index(
    'idx_local_movements_product_seq',
    'CREATE INDEX idx_local_movements_product_seq ON local_stock_movements (branch_id, product_id, device_seq)',
  );
  late final Index idxOpeningBalancesBranchTime = Index(
    'idx_opening_balances_branch_time',
    'CREATE INDEX idx_opening_balances_branch_time ON opening_balances (branch_id, device_time)',
  );
  late final Index idxStockCountsBranchTime = Index(
    'idx_stock_counts_branch_time',
    'CREATE INDEX idx_stock_counts_branch_time ON stock_counts (branch_id, device_time)',
  );
  late final Index idxStockWasteBranchTime = Index(
    'idx_stock_waste_branch_time',
    'CREATE INDEX idx_stock_waste_branch_time ON stock_waste (branch_id, device_time)',
  );
  late final Index idxStockCountDraftsBranchUpdated = Index(
    'idx_stock_count_drafts_branch_updated',
    'CREATE INDEX idx_stock_count_drafts_branch_updated ON stock_count_drafts (branch_id, updated_at)',
  );
  late final Index idxStockAlertsBranchResolved = Index(
    'idx_stock_alerts_branch_resolved',
    'CREATE INDEX idx_stock_alerts_branch_resolved ON stock_alerts (branch_id, resolved)',
  );
  late final Index idxPurchasesBranchTime = Index(
    'idx_purchases_branch_time',
    'CREATE INDEX idx_purchases_branch_time ON purchases (branch_id, device_time)',
  );
  late final Index idxPurchasesSupplierTime = Index(
    'idx_purchases_supplier_time',
    'CREATE INDEX idx_purchases_supplier_time ON purchases (supplier_id, device_time)',
  );
  late final Index idxPurchaseDraftsBranchUpdated = Index(
    'idx_purchase_drafts_branch_updated',
    'CREATE INDEX idx_purchase_drafts_branch_updated ON purchase_drafts (branch_id, updated_at)',
  );
  late final Index idxPurchaseVoidsBranchTime = Index(
    'idx_purchase_voids_branch_time',
    'CREATE INDEX idx_purchase_voids_branch_time ON purchase_voids (branch_id, device_time)',
  );
  late final Index idxOutboxStatusSeq = Index(
    'idx_outbox_status_seq',
    'CREATE INDEX idx_outbox_status_seq ON sync_outbox (status, seq)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    productsFts,
    company,
    branches,
    roles,
    members,
    pinLockouts,
    sensitiveAuditLogs,
    categories,
    units,
    products,
    productUnits,
    productBarcodes,
    productBranchPrices,
    customers,
    suppliers,
    partyBalances,
    stockSnapshot,
    localStockMovements,
    openingBalances,
    stockCounts,
    stockWaste,
    stockCountDrafts,
    stockAlerts,
    purchases,
    purchaseDrafts,
    purchaseVoids,
    syncOutbox,
    syncCursors,
    syncState,
    localSettings,
    idxSensitiveAuditOccurred,
    idxProductsCategory,
    idxProductUnitsProduct,
    idxProductBarcodesProduct,
    idxBranchPricesLookup,
    idxCustomersPhone,
    idxLocalMovementsProductSeq,
    idxOpeningBalancesBranchTime,
    idxStockCountsBranchTime,
    idxStockWasteBranchTime,
    idxStockCountDraftsBranchUpdated,
    idxStockAlertsBranchResolved,
    idxPurchasesBranchTime,
    idxPurchasesSupplierTime,
    idxPurchaseDraftsBranchUpdated,
    idxPurchaseVoidsBranchTime,
    idxOutboxStatusSeq,
  ];
}

typedef $ProductsFtsCreateCompanionBuilder = ProductsFtsCompanion Function({
  required String productId,
  required String name,
  required String nameEn,
  required String sku,
  Value<int> rowid,
});
typedef $ProductsFtsUpdateCompanionBuilder = ProductsFtsCompanion Function({
  Value<String> productId,
  Value<String> name,
  Value<String> nameEn,
  Value<String> sku,
  Value<int> rowid,
});

class $ProductsFtsFilterComposer extends Composer<_$AppDatabase, ProductsFts> {
  $ProductsFtsFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sku => $composableBuilder(
    column: $table.sku,
    builder: (column) => ColumnFilters(column),
  );
}

class $ProductsFtsOrderingComposer
    extends Composer<_$AppDatabase, ProductsFts> {
  $ProductsFtsOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sku => $composableBuilder(
    column: $table.sku,
    builder: (column) => ColumnOrderings(column),
  );
}

class $ProductsFtsAnnotationComposer
    extends Composer<_$AppDatabase, ProductsFts> {
  $ProductsFtsAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get nameEn =>
      $composableBuilder(column: $table.nameEn, builder: (column) => column);

  GeneratedColumn<String> get sku =>
      $composableBuilder(column: $table.sku, builder: (column) => column);
}

class $ProductsFtsTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          ProductsFts,
          ProductsFt,
          $ProductsFtsFilterComposer,
          $ProductsFtsOrderingComposer,
          $ProductsFtsAnnotationComposer,
          $ProductsFtsCreateCompanionBuilder,
          $ProductsFtsUpdateCompanionBuilder,
          (ProductsFt, BaseReferences<_$AppDatabase, ProductsFts, ProductsFt>),
          ProductsFt,
          PrefetchHooks Function()
        > {
  $ProductsFtsTableManager(_$AppDatabase db, ProductsFts table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $ProductsFtsFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $ProductsFtsOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $ProductsFtsAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> productId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> nameEn = const Value.absent(),
                Value<String> sku = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProductsFtsCompanion(
                productId: productId,
                name: name,
                nameEn: nameEn,
                sku: sku,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String productId,
                required String name,
                required String nameEn,
                required String sku,
                Value<int> rowid = const Value.absent(),
              }) => ProductsFtsCompanion.insert(
                productId: productId,
                name: name,
                nameEn: nameEn,
                sku: sku,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<ProductsFts, ProductsFt>(table),
                  BaseReferences<_$AppDatabase, ProductsFts, ProductsFt>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $ProductsFtsProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      ProductsFts,
      ProductsFt,
      $ProductsFtsFilterComposer,
      $ProductsFtsOrderingComposer,
      $ProductsFtsAnnotationComposer,
      $ProductsFtsCreateCompanionBuilder,
      $ProductsFtsUpdateCompanionBuilder,
      (ProductsFt, BaseReferences<_$AppDatabase, ProductsFts, ProductsFt>),
      ProductsFt,
      PrefetchHooks Function()
    >;
typedef $$CompanyTableCreateCompanionBuilder = CompanyCompanion Function({
  required String id,
  required String code,
  required String legalName,
  required String tradeName,
  Value<String?> taxRegistrationNo,
  Value<String?> commercialRegisterNo,
  Value<String?> addressJson,
  Value<String> status,
  Value<String> currency,
  Value<String> timezone,
  Value<bool> pricesIncludeVat,
  Value<int> defaultVatRateBp,
  Value<int> maxOfflineHours,
  Value<String> databaseId,
  Value<String?> receiptHeader,
  Value<String?> receiptFooter,
  Value<int> revision,
  required int createdAt,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$CompanyTableUpdateCompanionBuilder = CompanyCompanion Function({
  Value<String> id,
  Value<String> code,
  Value<String> legalName,
  Value<String> tradeName,
  Value<String?> taxRegistrationNo,
  Value<String?> commercialRegisterNo,
  Value<String?> addressJson,
  Value<String> status,
  Value<String> currency,
  Value<String> timezone,
  Value<bool> pricesIncludeVat,
  Value<int> defaultVatRateBp,
  Value<int> maxOfflineHours,
  Value<String> databaseId,
  Value<String?> receiptHeader,
  Value<String?> receiptFooter,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$CompanyTableFilterComposer
    extends Composer<_$AppDatabase, $CompanyTable> {
  $$CompanyTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get legalName => $composableBuilder(
    column: $table.legalName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tradeName => $composableBuilder(
    column: $table.tradeName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get taxRegistrationNo => $composableBuilder(
    column: $table.taxRegistrationNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get commercialRegisterNo => $composableBuilder(
    column: $table.commercialRegisterNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get timezone => $composableBuilder(
    column: $table.timezone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get pricesIncludeVat => $composableBuilder(
    column: $table.pricesIncludeVat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get defaultVatRateBp => $composableBuilder(
    column: $table.defaultVatRateBp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get maxOfflineHours => $composableBuilder(
    column: $table.maxOfflineHours,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get databaseId => $composableBuilder(
    column: $table.databaseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get receiptHeader => $composableBuilder(
    column: $table.receiptHeader,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get receiptFooter => $composableBuilder(
    column: $table.receiptFooter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CompanyTableOrderingComposer
    extends Composer<_$AppDatabase, $CompanyTable> {
  $$CompanyTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get legalName => $composableBuilder(
    column: $table.legalName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tradeName => $composableBuilder(
    column: $table.tradeName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get taxRegistrationNo => $composableBuilder(
    column: $table.taxRegistrationNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get commercialRegisterNo => $composableBuilder(
    column: $table.commercialRegisterNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get timezone => $composableBuilder(
    column: $table.timezone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get pricesIncludeVat => $composableBuilder(
    column: $table.pricesIncludeVat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get defaultVatRateBp => $composableBuilder(
    column: $table.defaultVatRateBp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get maxOfflineHours => $composableBuilder(
    column: $table.maxOfflineHours,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get databaseId => $composableBuilder(
    column: $table.databaseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get receiptHeader => $composableBuilder(
    column: $table.receiptHeader,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get receiptFooter => $composableBuilder(
    column: $table.receiptFooter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CompanyTableAnnotationComposer
    extends Composer<_$AppDatabase, $CompanyTable> {
  $$CompanyTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<String> get legalName =>
      $composableBuilder(column: $table.legalName, builder: (column) => column);

  GeneratedColumn<String> get tradeName =>
      $composableBuilder(column: $table.tradeName, builder: (column) => column);

  GeneratedColumn<String> get taxRegistrationNo => $composableBuilder(
    column: $table.taxRegistrationNo,
    builder: (column) => column,
  );

  GeneratedColumn<String> get commercialRegisterNo => $composableBuilder(
    column: $table.commercialRegisterNo,
    builder: (column) => column,
  );

  GeneratedColumn<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get currency =>
      $composableBuilder(column: $table.currency, builder: (column) => column);

  GeneratedColumn<String> get timezone =>
      $composableBuilder(column: $table.timezone, builder: (column) => column);

  GeneratedColumn<bool> get pricesIncludeVat => $composableBuilder(
    column: $table.pricesIncludeVat,
    builder: (column) => column,
  );

  GeneratedColumn<int> get defaultVatRateBp => $composableBuilder(
    column: $table.defaultVatRateBp,
    builder: (column) => column,
  );

  GeneratedColumn<int> get maxOfflineHours => $composableBuilder(
    column: $table.maxOfflineHours,
    builder: (column) => column,
  );

  GeneratedColumn<String> get databaseId => $composableBuilder(
    column: $table.databaseId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get receiptHeader => $composableBuilder(
    column: $table.receiptHeader,
    builder: (column) => column,
  );

  GeneratedColumn<String> get receiptFooter => $composableBuilder(
    column: $table.receiptFooter,
    builder: (column) => column,
  );

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$CompanyTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CompanyTable,
          CompanyRow,
          $$CompanyTableFilterComposer,
          $$CompanyTableOrderingComposer,
          $$CompanyTableAnnotationComposer,
          $$CompanyTableCreateCompanionBuilder,
          $$CompanyTableUpdateCompanionBuilder,
          (
            CompanyRow,
            BaseReferences<_$AppDatabase, $CompanyTable, CompanyRow>,
          ),
          CompanyRow,
          PrefetchHooks Function()
        > {
  $$CompanyTableTableManager(_$AppDatabase db, $CompanyTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CompanyTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CompanyTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CompanyTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> code = const Value.absent(),
                Value<String> legalName = const Value.absent(),
                Value<String> tradeName = const Value.absent(),
                Value<String?> taxRegistrationNo = const Value.absent(),
                Value<String?> commercialRegisterNo = const Value.absent(),
                Value<String?> addressJson = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> currency = const Value.absent(),
                Value<String> timezone = const Value.absent(),
                Value<bool> pricesIncludeVat = const Value.absent(),
                Value<int> defaultVatRateBp = const Value.absent(),
                Value<int> maxOfflineHours = const Value.absent(),
                Value<String> databaseId = const Value.absent(),
                Value<String?> receiptHeader = const Value.absent(),
                Value<String?> receiptFooter = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CompanyCompanion(
                id: id,
                code: code,
                legalName: legalName,
                tradeName: tradeName,
                taxRegistrationNo: taxRegistrationNo,
                commercialRegisterNo: commercialRegisterNo,
                addressJson: addressJson,
                status: status,
                currency: currency,
                timezone: timezone,
                pricesIncludeVat: pricesIncludeVat,
                defaultVatRateBp: defaultVatRateBp,
                maxOfflineHours: maxOfflineHours,
                databaseId: databaseId,
                receiptHeader: receiptHeader,
                receiptFooter: receiptFooter,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String code,
                required String legalName,
                required String tradeName,
                Value<String?> taxRegistrationNo = const Value.absent(),
                Value<String?> commercialRegisterNo = const Value.absent(),
                Value<String?> addressJson = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> currency = const Value.absent(),
                Value<String> timezone = const Value.absent(),
                Value<bool> pricesIncludeVat = const Value.absent(),
                Value<int> defaultVatRateBp = const Value.absent(),
                Value<int> maxOfflineHours = const Value.absent(),
                Value<String> databaseId = const Value.absent(),
                Value<String?> receiptHeader = const Value.absent(),
                Value<String?> receiptFooter = const Value.absent(),
                Value<int> revision = const Value.absent(),
                required int createdAt,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => CompanyCompanion.insert(
                id: id,
                code: code,
                legalName: legalName,
                tradeName: tradeName,
                taxRegistrationNo: taxRegistrationNo,
                commercialRegisterNo: commercialRegisterNo,
                addressJson: addressJson,
                status: status,
                currency: currency,
                timezone: timezone,
                pricesIncludeVat: pricesIncludeVat,
                defaultVatRateBp: defaultVatRateBp,
                maxOfflineHours: maxOfflineHours,
                databaseId: databaseId,
                receiptHeader: receiptHeader,
                receiptFooter: receiptFooter,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CompanyTable, CompanyRow>(table),
                  BaseReferences<_$AppDatabase, $CompanyTable, CompanyRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CompanyTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CompanyTable,
      CompanyRow,
      $$CompanyTableFilterComposer,
      $$CompanyTableOrderingComposer,
      $$CompanyTableAnnotationComposer,
      $$CompanyTableCreateCompanionBuilder,
      $$CompanyTableUpdateCompanionBuilder,
      (CompanyRow, BaseReferences<_$AppDatabase, $CompanyTable, CompanyRow>),
      CompanyRow,
      PrefetchHooks Function()
    >;
typedef $$BranchesTableCreateCompanionBuilder = BranchesCompanion Function({
  required String id,
  required int revision,
  required int createdAt,
  required int updatedAt,
  Value<int?> deletedAt,
  required String name,
  required String code,
  Value<String> kind,
  Value<String?> addressJson,
  Value<String?> etaBranchId,
  Value<String?> phone,
  Value<bool> isActive,
  Value<int> rowid,
});
typedef $$BranchesTableUpdateCompanionBuilder = BranchesCompanion Function({
  Value<String> id,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int?> deletedAt,
  Value<String> name,
  Value<String> code,
  Value<String> kind,
  Value<String?> addressJson,
  Value<String?> etaBranchId,
  Value<String?> phone,
  Value<bool> isActive,
  Value<int> rowid,
});

class $$BranchesTableFilterComposer
    extends Composer<_$AppDatabase, $BranchesTable> {
  $$BranchesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get etaBranchId => $composableBuilder(
    column: $table.etaBranchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnFilters(column),
  );
}

class $$BranchesTableOrderingComposer
    extends Composer<_$AppDatabase, $BranchesTable> {
  $$BranchesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get code => $composableBuilder(
    column: $table.code,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get etaBranchId => $composableBuilder(
    column: $table.etaBranchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$BranchesTableAnnotationComposer
    extends Composer<_$AppDatabase, $BranchesTable> {
  $$BranchesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get etaBranchId => $composableBuilder(
    column: $table.etaBranchId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get phone =>
      $composableBuilder(column: $table.phone, builder: (column) => column);

  GeneratedColumn<bool> get isActive =>
      $composableBuilder(column: $table.isActive, builder: (column) => column);
}

class $$BranchesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $BranchesTable,
          BranchRow,
          $$BranchesTableFilterComposer,
          $$BranchesTableOrderingComposer,
          $$BranchesTableAnnotationComposer,
          $$BranchesTableCreateCompanionBuilder,
          $$BranchesTableUpdateCompanionBuilder,
          (BranchRow, BaseReferences<_$AppDatabase, $BranchesTable, BranchRow>),
          BranchRow,
          PrefetchHooks Function()
        > {
  $$BranchesTableTableManager(_$AppDatabase db, $BranchesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BranchesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BranchesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BranchesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> code = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String?> addressJson = const Value.absent(),
                Value<String?> etaBranchId = const Value.absent(),
                Value<String?> phone = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BranchesCompanion(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                code: code,
                kind: kind,
                addressJson: addressJson,
                etaBranchId: etaBranchId,
                phone: phone,
                isActive: isActive,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                required String name,
                required String code,
                Value<String> kind = const Value.absent(),
                Value<String?> addressJson = const Value.absent(),
                Value<String?> etaBranchId = const Value.absent(),
                Value<String?> phone = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BranchesCompanion.insert(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                code: code,
                kind: kind,
                addressJson: addressJson,
                etaBranchId: etaBranchId,
                phone: phone,
                isActive: isActive,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BranchesTable, BranchRow>(table),
                  BaseReferences<_$AppDatabase, $BranchesTable, BranchRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$BranchesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $BranchesTable,
      BranchRow,
      $$BranchesTableFilterComposer,
      $$BranchesTableOrderingComposer,
      $$BranchesTableAnnotationComposer,
      $$BranchesTableCreateCompanionBuilder,
      $$BranchesTableUpdateCompanionBuilder,
      (BranchRow, BaseReferences<_$AppDatabase, $BranchesTable, BranchRow>),
      BranchRow,
      PrefetchHooks Function()
    >;
typedef $$RolesTableCreateCompanionBuilder = RolesCompanion Function({
  required String id,
  required int revision,
  required int createdAt,
  required int updatedAt,
  Value<int?> deletedAt,
  required String name,
  Value<String?> nameEn,
  Value<bool> isSystem,
  Value<String> permissionsJson,
  Value<int> maxDiscountBp,
  Value<int> rowid,
});
typedef $$RolesTableUpdateCompanionBuilder = RolesCompanion Function({
  Value<String> id,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int?> deletedAt,
  Value<String> name,
  Value<String?> nameEn,
  Value<bool> isSystem,
  Value<String> permissionsJson,
  Value<int> maxDiscountBp,
  Value<int> rowid,
});

class $$RolesTableFilterComposer extends Composer<_$AppDatabase, $RolesTable> {
  $$RolesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isSystem => $composableBuilder(
    column: $table.isSystem,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get permissionsJson => $composableBuilder(
    column: $table.permissionsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get maxDiscountBp => $composableBuilder(
    column: $table.maxDiscountBp,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RolesTableOrderingComposer
    extends Composer<_$AppDatabase, $RolesTable> {
  $$RolesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isSystem => $composableBuilder(
    column: $table.isSystem,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get permissionsJson => $composableBuilder(
    column: $table.permissionsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get maxDiscountBp => $composableBuilder(
    column: $table.maxDiscountBp,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RolesTableAnnotationComposer
    extends Composer<_$AppDatabase, $RolesTable> {
  $$RolesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get nameEn =>
      $composableBuilder(column: $table.nameEn, builder: (column) => column);

  GeneratedColumn<bool> get isSystem =>
      $composableBuilder(column: $table.isSystem, builder: (column) => column);

  GeneratedColumn<String> get permissionsJson => $composableBuilder(
    column: $table.permissionsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get maxDiscountBp => $composableBuilder(
    column: $table.maxDiscountBp,
    builder: (column) => column,
  );
}

class $$RolesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RolesTable,
          RoleRow,
          $$RolesTableFilterComposer,
          $$RolesTableOrderingComposer,
          $$RolesTableAnnotationComposer,
          $$RolesTableCreateCompanionBuilder,
          $$RolesTableUpdateCompanionBuilder,
          (RoleRow, BaseReferences<_$AppDatabase, $RolesTable, RoleRow>),
          RoleRow,
          PrefetchHooks Function()
        > {
  $$RolesTableTableManager(_$AppDatabase db, $RolesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RolesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RolesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RolesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> nameEn = const Value.absent(),
                Value<bool> isSystem = const Value.absent(),
                Value<String> permissionsJson = const Value.absent(),
                Value<int> maxDiscountBp = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RolesCompanion(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                nameEn: nameEn,
                isSystem: isSystem,
                permissionsJson: permissionsJson,
                maxDiscountBp: maxDiscountBp,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                required String name,
                Value<String?> nameEn = const Value.absent(),
                Value<bool> isSystem = const Value.absent(),
                Value<String> permissionsJson = const Value.absent(),
                Value<int> maxDiscountBp = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RolesCompanion.insert(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                nameEn: nameEn,
                isSystem: isSystem,
                permissionsJson: permissionsJson,
                maxDiscountBp: maxDiscountBp,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RolesTable, RoleRow>(table),
                  BaseReferences<_$AppDatabase, $RolesTable, RoleRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RolesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RolesTable,
      RoleRow,
      $$RolesTableFilterComposer,
      $$RolesTableOrderingComposer,
      $$RolesTableAnnotationComposer,
      $$RolesTableCreateCompanionBuilder,
      $$RolesTableUpdateCompanionBuilder,
      (RoleRow, BaseReferences<_$AppDatabase, $RolesTable, RoleRow>),
      RoleRow,
      PrefetchHooks Function()
    >;
typedef $$MembersTableCreateCompanionBuilder = MembersCompanion Function({
  required String id,
  required int revision,
  required int createdAt,
  required int updatedAt,
  Value<int?> deletedAt,
  Value<String?> uid,
  required String displayName,
  Value<String?> phone,
  required String roleId,
  Value<String> branchIdsJson,
  Value<String?> pinHash,
  Value<String> status,
  Value<int> rowid,
});
typedef $$MembersTableUpdateCompanionBuilder = MembersCompanion Function({
  Value<String> id,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int?> deletedAt,
  Value<String?> uid,
  Value<String> displayName,
  Value<String?> phone,
  Value<String> roleId,
  Value<String> branchIdsJson,
  Value<String?> pinHash,
  Value<String> status,
  Value<int> rowid,
});

class $$MembersTableFilterComposer
    extends Composer<_$AppDatabase, $MembersTable> {
  $$MembersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uid => $composableBuilder(
    column: $table.uid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get roleId => $composableBuilder(
    column: $table.roleId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchIdsJson => $composableBuilder(
    column: $table.branchIdsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pinHash => $composableBuilder(
    column: $table.pinHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MembersTableOrderingComposer
    extends Composer<_$AppDatabase, $MembersTable> {
  $$MembersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uid => $composableBuilder(
    column: $table.uid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get roleId => $composableBuilder(
    column: $table.roleId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchIdsJson => $composableBuilder(
    column: $table.branchIdsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pinHash => $composableBuilder(
    column: $table.pinHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MembersTableAnnotationComposer
    extends Composer<_$AppDatabase, $MembersTable> {
  $$MembersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get uid =>
      $composableBuilder(column: $table.uid, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get phone =>
      $composableBuilder(column: $table.phone, builder: (column) => column);

  GeneratedColumn<String> get roleId =>
      $composableBuilder(column: $table.roleId, builder: (column) => column);

  GeneratedColumn<String> get branchIdsJson => $composableBuilder(
    column: $table.branchIdsJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get pinHash =>
      $composableBuilder(column: $table.pinHash, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);
}

class $$MembersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MembersTable,
          MemberRow,
          $$MembersTableFilterComposer,
          $$MembersTableOrderingComposer,
          $$MembersTableAnnotationComposer,
          $$MembersTableCreateCompanionBuilder,
          $$MembersTableUpdateCompanionBuilder,
          (MemberRow, BaseReferences<_$AppDatabase, $MembersTable, MemberRow>),
          MemberRow,
          PrefetchHooks Function()
        > {
  $$MembersTableTableManager(_$AppDatabase db, $MembersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MembersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MembersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MembersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String?> uid = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<String?> phone = const Value.absent(),
                Value<String> roleId = const Value.absent(),
                Value<String> branchIdsJson = const Value.absent(),
                Value<String?> pinHash = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MembersCompanion(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                uid: uid,
                displayName: displayName,
                phone: phone,
                roleId: roleId,
                branchIdsJson: branchIdsJson,
                pinHash: pinHash,
                status: status,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                Value<String?> uid = const Value.absent(),
                required String displayName,
                Value<String?> phone = const Value.absent(),
                required String roleId,
                Value<String> branchIdsJson = const Value.absent(),
                Value<String?> pinHash = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MembersCompanion.insert(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                uid: uid,
                displayName: displayName,
                phone: phone,
                roleId: roleId,
                branchIdsJson: branchIdsJson,
                pinHash: pinHash,
                status: status,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MembersTable, MemberRow>(table),
                  BaseReferences<_$AppDatabase, $MembersTable, MemberRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MembersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MembersTable,
      MemberRow,
      $$MembersTableFilterComposer,
      $$MembersTableOrderingComposer,
      $$MembersTableAnnotationComposer,
      $$MembersTableCreateCompanionBuilder,
      $$MembersTableUpdateCompanionBuilder,
      (MemberRow, BaseReferences<_$AppDatabase, $MembersTable, MemberRow>),
      MemberRow,
      PrefetchHooks Function()
    >;
typedef $$PinLockoutsTableCreateCompanionBuilder =
    PinLockoutsCompanion Function({
      required String memberId,
      Value<int> failedAttempts,
      Value<int?> lockedUntilMs,
      Value<int> rowid,
    });
typedef $$PinLockoutsTableUpdateCompanionBuilder =
    PinLockoutsCompanion Function({
      Value<String> memberId,
      Value<int> failedAttempts,
      Value<int?> lockedUntilMs,
      Value<int> rowid,
    });

class $$PinLockoutsTableFilterComposer
    extends Composer<_$AppDatabase, $PinLockoutsTable> {
  $$PinLockoutsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get memberId => $composableBuilder(
    column: $table.memberId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get failedAttempts => $composableBuilder(
    column: $table.failedAttempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lockedUntilMs => $composableBuilder(
    column: $table.lockedUntilMs,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PinLockoutsTableOrderingComposer
    extends Composer<_$AppDatabase, $PinLockoutsTable> {
  $$PinLockoutsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get memberId => $composableBuilder(
    column: $table.memberId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get failedAttempts => $composableBuilder(
    column: $table.failedAttempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lockedUntilMs => $composableBuilder(
    column: $table.lockedUntilMs,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PinLockoutsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PinLockoutsTable> {
  $$PinLockoutsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get memberId =>
      $composableBuilder(column: $table.memberId, builder: (column) => column);

  GeneratedColumn<int> get failedAttempts => $composableBuilder(
    column: $table.failedAttempts,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lockedUntilMs => $composableBuilder(
    column: $table.lockedUntilMs,
    builder: (column) => column,
  );
}

class $$PinLockoutsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PinLockoutsTable,
          PinLockoutRow,
          $$PinLockoutsTableFilterComposer,
          $$PinLockoutsTableOrderingComposer,
          $$PinLockoutsTableAnnotationComposer,
          $$PinLockoutsTableCreateCompanionBuilder,
          $$PinLockoutsTableUpdateCompanionBuilder,
          (
            PinLockoutRow,
            BaseReferences<_$AppDatabase, $PinLockoutsTable, PinLockoutRow>,
          ),
          PinLockoutRow,
          PrefetchHooks Function()
        > {
  $$PinLockoutsTableTableManager(_$AppDatabase db, $PinLockoutsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PinLockoutsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PinLockoutsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PinLockoutsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> memberId = const Value.absent(),
                Value<int> failedAttempts = const Value.absent(),
                Value<int?> lockedUntilMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PinLockoutsCompanion(
                memberId: memberId,
                failedAttempts: failedAttempts,
                lockedUntilMs: lockedUntilMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String memberId,
                Value<int> failedAttempts = const Value.absent(),
                Value<int?> lockedUntilMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PinLockoutsCompanion.insert(
                memberId: memberId,
                failedAttempts: failedAttempts,
                lockedUntilMs: lockedUntilMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PinLockoutsTable, PinLockoutRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PinLockoutsTable,
                    PinLockoutRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PinLockoutsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PinLockoutsTable,
      PinLockoutRow,
      $$PinLockoutsTableFilterComposer,
      $$PinLockoutsTableOrderingComposer,
      $$PinLockoutsTableAnnotationComposer,
      $$PinLockoutsTableCreateCompanionBuilder,
      $$PinLockoutsTableUpdateCompanionBuilder,
      (
        PinLockoutRow,
        BaseReferences<_$AppDatabase, $PinLockoutsTable, PinLockoutRow>,
      ),
      PinLockoutRow,
      PrefetchHooks Function()
    >;
typedef $$SensitiveAuditLogsTableCreateCompanionBuilder =
    SensitiveAuditLogsCompanion Function({
      required String id,
      required String branchId,
      required String deviceId,
      required int deviceSeq,
      required int deviceTime,
      required String businessDay,
      required String createdBy,
      required String payloadHash,
      Value<String> syncStatus,
      Value<int?> syncedAt,
      required String action,
      required String permission,
      required String actorMemberId,
      required String actorName,
      Value<String?> approvedByMemberId,
      Value<String?> approvedByName,
      Value<String?> entityType,
      Value<String?> entityId,
      Value<String?> detailsJson,
      Value<int> rowid,
    });
typedef $$SensitiveAuditLogsTableUpdateCompanionBuilder =
    SensitiveAuditLogsCompanion Function({
      Value<String> id,
      Value<String> branchId,
      Value<String> deviceId,
      Value<int> deviceSeq,
      Value<int> deviceTime,
      Value<String> businessDay,
      Value<String> createdBy,
      Value<String> payloadHash,
      Value<String> syncStatus,
      Value<int?> syncedAt,
      Value<String> action,
      Value<String> permission,
      Value<String> actorMemberId,
      Value<String> actorName,
      Value<String?> approvedByMemberId,
      Value<String?> approvedByName,
      Value<String?> entityType,
      Value<String?> entityId,
      Value<String?> detailsJson,
      Value<int> rowid,
    });

class $$SensitiveAuditLogsTableFilterComposer
    extends Composer<_$AppDatabase, $SensitiveAuditLogsTable> {
  $$SensitiveAuditLogsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get permission => $composableBuilder(
    column: $table.permission,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get actorMemberId => $composableBuilder(
    column: $table.actorMemberId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get actorName => $composableBuilder(
    column: $table.actorName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get approvedByMemberId => $composableBuilder(
    column: $table.approvedByMemberId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get approvedByName => $composableBuilder(
    column: $table.approvedByName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get detailsJson => $composableBuilder(
    column: $table.detailsJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SensitiveAuditLogsTableOrderingComposer
    extends Composer<_$AppDatabase, $SensitiveAuditLogsTable> {
  $$SensitiveAuditLogsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get permission => $composableBuilder(
    column: $table.permission,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get actorMemberId => $composableBuilder(
    column: $table.actorMemberId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get actorName => $composableBuilder(
    column: $table.actorName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get approvedByMemberId => $composableBuilder(
    column: $table.approvedByMemberId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get approvedByName => $composableBuilder(
    column: $table.approvedByName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get detailsJson => $composableBuilder(
    column: $table.detailsJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SensitiveAuditLogsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SensitiveAuditLogsTable> {
  $$SensitiveAuditLogsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<int> get deviceSeq =>
      $composableBuilder(column: $table.deviceSeq, builder: (column) => column);

  GeneratedColumn<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => column,
  );

  GeneratedColumn<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  GeneratedColumn<String> get action =>
      $composableBuilder(column: $table.action, builder: (column) => column);

  GeneratedColumn<String> get permission => $composableBuilder(
    column: $table.permission,
    builder: (column) => column,
  );

  GeneratedColumn<String> get actorMemberId => $composableBuilder(
    column: $table.actorMemberId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get actorName =>
      $composableBuilder(column: $table.actorName, builder: (column) => column);

  GeneratedColumn<String> get approvedByMemberId => $composableBuilder(
    column: $table.approvedByMemberId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get approvedByName => $composableBuilder(
    column: $table.approvedByName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get detailsJson => $composableBuilder(
    column: $table.detailsJson,
    builder: (column) => column,
  );
}

class $$SensitiveAuditLogsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SensitiveAuditLogsTable,
          SensitiveAuditLogRow,
          $$SensitiveAuditLogsTableFilterComposer,
          $$SensitiveAuditLogsTableOrderingComposer,
          $$SensitiveAuditLogsTableAnnotationComposer,
          $$SensitiveAuditLogsTableCreateCompanionBuilder,
          $$SensitiveAuditLogsTableUpdateCompanionBuilder,
          (
            SensitiveAuditLogRow,
            BaseReferences<
              _$AppDatabase,
              $SensitiveAuditLogsTable,
              SensitiveAuditLogRow
            >,
          ),
          SensitiveAuditLogRow,
          PrefetchHooks Function()
        > {
  $$SensitiveAuditLogsTableTableManager(
    _$AppDatabase db,
    $SensitiveAuditLogsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SensitiveAuditLogsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SensitiveAuditLogsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SensitiveAuditLogsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<int> deviceSeq = const Value.absent(),
                Value<int> deviceTime = const Value.absent(),
                Value<String> businessDay = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<String> payloadHash = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                Value<String> action = const Value.absent(),
                Value<String> permission = const Value.absent(),
                Value<String> actorMemberId = const Value.absent(),
                Value<String> actorName = const Value.absent(),
                Value<String?> approvedByMemberId = const Value.absent(),
                Value<String?> approvedByName = const Value.absent(),
                Value<String?> entityType = const Value.absent(),
                Value<String?> entityId = const Value.absent(),
                Value<String?> detailsJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SensitiveAuditLogsCompanion(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                action: action,
                permission: permission,
                actorMemberId: actorMemberId,
                actorName: actorName,
                approvedByMemberId: approvedByMemberId,
                approvedByName: approvedByName,
                entityType: entityType,
                entityId: entityId,
                detailsJson: detailsJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                required String deviceId,
                required int deviceSeq,
                required int deviceTime,
                required String businessDay,
                required String createdBy,
                required String payloadHash,
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                required String action,
                required String permission,
                required String actorMemberId,
                required String actorName,
                Value<String?> approvedByMemberId = const Value.absent(),
                Value<String?> approvedByName = const Value.absent(),
                Value<String?> entityType = const Value.absent(),
                Value<String?> entityId = const Value.absent(),
                Value<String?> detailsJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SensitiveAuditLogsCompanion.insert(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                action: action,
                permission: permission,
                actorMemberId: actorMemberId,
                actorName: actorName,
                approvedByMemberId: approvedByMemberId,
                approvedByName: approvedByName,
                entityType: entityType,
                entityId: entityId,
                detailsJson: detailsJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SensitiveAuditLogsTable, SensitiveAuditLogRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $SensitiveAuditLogsTable,
                    SensitiveAuditLogRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SensitiveAuditLogsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SensitiveAuditLogsTable,
      SensitiveAuditLogRow,
      $$SensitiveAuditLogsTableFilterComposer,
      $$SensitiveAuditLogsTableOrderingComposer,
      $$SensitiveAuditLogsTableAnnotationComposer,
      $$SensitiveAuditLogsTableCreateCompanionBuilder,
      $$SensitiveAuditLogsTableUpdateCompanionBuilder,
      (
        SensitiveAuditLogRow,
        BaseReferences<
          _$AppDatabase,
          $SensitiveAuditLogsTable,
          SensitiveAuditLogRow
        >,
      ),
      SensitiveAuditLogRow,
      PrefetchHooks Function()
    >;
typedef $$CategoriesTableCreateCompanionBuilder = CategoriesCompanion Function({
  required String id,
  required int revision,
  required int createdAt,
  required int updatedAt,
  Value<int?> deletedAt,
  required String name,
  Value<String?> parentId,
  Value<int> sortOrder,
  Value<bool> isActive,
  Value<int> rowid,
});
typedef $$CategoriesTableUpdateCompanionBuilder = CategoriesCompanion Function({
  Value<String> id,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int?> deletedAt,
  Value<String> name,
  Value<String?> parentId,
  Value<int> sortOrder,
  Value<bool> isActive,
  Value<int> rowid,
});

class $$CategoriesTableFilterComposer
    extends Composer<_$AppDatabase, $CategoriesTable> {
  $$CategoriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get parentId => $composableBuilder(
    column: $table.parentId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CategoriesTableOrderingComposer
    extends Composer<_$AppDatabase, $CategoriesTable> {
  $$CategoriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get parentId => $composableBuilder(
    column: $table.parentId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CategoriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $CategoriesTable> {
  $$CategoriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get parentId =>
      $composableBuilder(column: $table.parentId, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<bool> get isActive =>
      $composableBuilder(column: $table.isActive, builder: (column) => column);
}

class $$CategoriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CategoriesTable,
          CategoryRow,
          $$CategoriesTableFilterComposer,
          $$CategoriesTableOrderingComposer,
          $$CategoriesTableAnnotationComposer,
          $$CategoriesTableCreateCompanionBuilder,
          $$CategoriesTableUpdateCompanionBuilder,
          (
            CategoryRow,
            BaseReferences<_$AppDatabase, $CategoriesTable, CategoryRow>,
          ),
          CategoryRow,
          PrefetchHooks Function()
        > {
  $$CategoriesTableTableManager(_$AppDatabase db, $CategoriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CategoriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CategoriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CategoriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> parentId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CategoriesCompanion(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                parentId: parentId,
                sortOrder: sortOrder,
                isActive: isActive,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                required String name,
                Value<String?> parentId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CategoriesCompanion.insert(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                parentId: parentId,
                sortOrder: sortOrder,
                isActive: isActive,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CategoriesTable, CategoryRow>(table),
                  BaseReferences<_$AppDatabase, $CategoriesTable, CategoryRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CategoriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CategoriesTable,
      CategoryRow,
      $$CategoriesTableFilterComposer,
      $$CategoriesTableOrderingComposer,
      $$CategoriesTableAnnotationComposer,
      $$CategoriesTableCreateCompanionBuilder,
      $$CategoriesTableUpdateCompanionBuilder,
      (
        CategoryRow,
        BaseReferences<_$AppDatabase, $CategoriesTable, CategoryRow>,
      ),
      CategoryRow,
      PrefetchHooks Function()
    >;
typedef $$UnitsTableCreateCompanionBuilder = UnitsCompanion Function({
  required String id,
  required int revision,
  required int createdAt,
  required int updatedAt,
  Value<int?> deletedAt,
  required String name,
  Value<String?> etaUnitCode,
  Value<int> decimals,
  Value<int> rowid,
});
typedef $$UnitsTableUpdateCompanionBuilder = UnitsCompanion Function({
  Value<String> id,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int?> deletedAt,
  Value<String> name,
  Value<String?> etaUnitCode,
  Value<int> decimals,
  Value<int> rowid,
});

class $$UnitsTableFilterComposer extends Composer<_$AppDatabase, $UnitsTable> {
  $$UnitsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get etaUnitCode => $composableBuilder(
    column: $table.etaUnitCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get decimals => $composableBuilder(
    column: $table.decimals,
    builder: (column) => ColumnFilters(column),
  );
}

class $$UnitsTableOrderingComposer
    extends Composer<_$AppDatabase, $UnitsTable> {
  $$UnitsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get etaUnitCode => $composableBuilder(
    column: $table.etaUnitCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get decimals => $composableBuilder(
    column: $table.decimals,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$UnitsTableAnnotationComposer
    extends Composer<_$AppDatabase, $UnitsTable> {
  $$UnitsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get etaUnitCode => $composableBuilder(
    column: $table.etaUnitCode,
    builder: (column) => column,
  );

  GeneratedColumn<int> get decimals =>
      $composableBuilder(column: $table.decimals, builder: (column) => column);
}

class $$UnitsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $UnitsTable,
          UnitRow,
          $$UnitsTableFilterComposer,
          $$UnitsTableOrderingComposer,
          $$UnitsTableAnnotationComposer,
          $$UnitsTableCreateCompanionBuilder,
          $$UnitsTableUpdateCompanionBuilder,
          (UnitRow, BaseReferences<_$AppDatabase, $UnitsTable, UnitRow>),
          UnitRow,
          PrefetchHooks Function()
        > {
  $$UnitsTableTableManager(_$AppDatabase db, $UnitsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$UnitsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$UnitsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$UnitsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> etaUnitCode = const Value.absent(),
                Value<int> decimals = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UnitsCompanion(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                etaUnitCode: etaUnitCode,
                decimals: decimals,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                required String name,
                Value<String?> etaUnitCode = const Value.absent(),
                Value<int> decimals = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UnitsCompanion.insert(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                etaUnitCode: etaUnitCode,
                decimals: decimals,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$UnitsTable, UnitRow>(table),
                  BaseReferences<_$AppDatabase, $UnitsTable, UnitRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$UnitsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $UnitsTable,
      UnitRow,
      $$UnitsTableFilterComposer,
      $$UnitsTableOrderingComposer,
      $$UnitsTableAnnotationComposer,
      $$UnitsTableCreateCompanionBuilder,
      $$UnitsTableUpdateCompanionBuilder,
      (UnitRow, BaseReferences<_$AppDatabase, $UnitsTable, UnitRow>),
      UnitRow,
      PrefetchHooks Function()
    >;
typedef $$ProductsTableCreateCompanionBuilder = ProductsCompanion Function({
  required String id,
  required int revision,
  required int createdAt,
  required int updatedAt,
  Value<int?> deletedAt,
  required String name,
  Value<String?> nameEn,
  Value<String?> categoryId,
  required String baseUnitId,
  Value<String?> sku,
  required int sellingPrice,
  Value<int> costPrice,
  Value<int?> vatRateBp,
  Value<String?> etaItemType,
  Value<String?> etaItemCode,
  Value<String?> etaTaxType,
  Value<String?> etaTaxSubtype,
  Value<int> minStockMilli,
  Value<bool> trackStock,
  Value<bool> allowNegativeStock,
  Value<bool> isWeighed,
  Value<bool> isActive,
  Value<int> rowid,
});
typedef $$ProductsTableUpdateCompanionBuilder = ProductsCompanion Function({
  Value<String> id,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int?> deletedAt,
  Value<String> name,
  Value<String?> nameEn,
  Value<String?> categoryId,
  Value<String> baseUnitId,
  Value<String?> sku,
  Value<int> sellingPrice,
  Value<int> costPrice,
  Value<int?> vatRateBp,
  Value<String?> etaItemType,
  Value<String?> etaItemCode,
  Value<String?> etaTaxType,
  Value<String?> etaTaxSubtype,
  Value<int> minStockMilli,
  Value<bool> trackStock,
  Value<bool> allowNegativeStock,
  Value<bool> isWeighed,
  Value<bool> isActive,
  Value<int> rowid,
});

class $$ProductsTableFilterComposer
    extends Composer<_$AppDatabase, $ProductsTable> {
  $$ProductsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get baseUnitId => $composableBuilder(
    column: $table.baseUnitId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sku => $composableBuilder(
    column: $table.sku,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sellingPrice => $composableBuilder(
    column: $table.sellingPrice,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get costPrice => $composableBuilder(
    column: $table.costPrice,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get vatRateBp => $composableBuilder(
    column: $table.vatRateBp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get etaItemType => $composableBuilder(
    column: $table.etaItemType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get etaItemCode => $composableBuilder(
    column: $table.etaItemCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get etaTaxType => $composableBuilder(
    column: $table.etaTaxType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get etaTaxSubtype => $composableBuilder(
    column: $table.etaTaxSubtype,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get minStockMilli => $composableBuilder(
    column: $table.minStockMilli,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get trackStock => $composableBuilder(
    column: $table.trackStock,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get allowNegativeStock => $composableBuilder(
    column: $table.allowNegativeStock,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isWeighed => $composableBuilder(
    column: $table.isWeighed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ProductsTableOrderingComposer
    extends Composer<_$AppDatabase, $ProductsTable> {
  $$ProductsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameEn => $composableBuilder(
    column: $table.nameEn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get baseUnitId => $composableBuilder(
    column: $table.baseUnitId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sku => $composableBuilder(
    column: $table.sku,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sellingPrice => $composableBuilder(
    column: $table.sellingPrice,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get costPrice => $composableBuilder(
    column: $table.costPrice,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get vatRateBp => $composableBuilder(
    column: $table.vatRateBp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get etaItemType => $composableBuilder(
    column: $table.etaItemType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get etaItemCode => $composableBuilder(
    column: $table.etaItemCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get etaTaxType => $composableBuilder(
    column: $table.etaTaxType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get etaTaxSubtype => $composableBuilder(
    column: $table.etaTaxSubtype,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get minStockMilli => $composableBuilder(
    column: $table.minStockMilli,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get trackStock => $composableBuilder(
    column: $table.trackStock,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get allowNegativeStock => $composableBuilder(
    column: $table.allowNegativeStock,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isWeighed => $composableBuilder(
    column: $table.isWeighed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProductsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProductsTable> {
  $$ProductsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get nameEn =>
      $composableBuilder(column: $table.nameEn, builder: (column) => column);

  GeneratedColumn<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get baseUnitId => $composableBuilder(
    column: $table.baseUnitId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sku =>
      $composableBuilder(column: $table.sku, builder: (column) => column);

  GeneratedColumn<int> get sellingPrice => $composableBuilder(
    column: $table.sellingPrice,
    builder: (column) => column,
  );

  GeneratedColumn<int> get costPrice =>
      $composableBuilder(column: $table.costPrice, builder: (column) => column);

  GeneratedColumn<int> get vatRateBp =>
      $composableBuilder(column: $table.vatRateBp, builder: (column) => column);

  GeneratedColumn<String> get etaItemType => $composableBuilder(
    column: $table.etaItemType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get etaItemCode => $composableBuilder(
    column: $table.etaItemCode,
    builder: (column) => column,
  );

  GeneratedColumn<String> get etaTaxType => $composableBuilder(
    column: $table.etaTaxType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get etaTaxSubtype => $composableBuilder(
    column: $table.etaTaxSubtype,
    builder: (column) => column,
  );

  GeneratedColumn<int> get minStockMilli => $composableBuilder(
    column: $table.minStockMilli,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get trackStock => $composableBuilder(
    column: $table.trackStock,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get allowNegativeStock => $composableBuilder(
    column: $table.allowNegativeStock,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isWeighed =>
      $composableBuilder(column: $table.isWeighed, builder: (column) => column);

  GeneratedColumn<bool> get isActive =>
      $composableBuilder(column: $table.isActive, builder: (column) => column);
}

class $$ProductsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProductsTable,
          ProductRow,
          $$ProductsTableFilterComposer,
          $$ProductsTableOrderingComposer,
          $$ProductsTableAnnotationComposer,
          $$ProductsTableCreateCompanionBuilder,
          $$ProductsTableUpdateCompanionBuilder,
          (
            ProductRow,
            BaseReferences<_$AppDatabase, $ProductsTable, ProductRow>,
          ),
          ProductRow,
          PrefetchHooks Function()
        > {
  $$ProductsTableTableManager(_$AppDatabase db, $ProductsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProductsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProductsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProductsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> nameEn = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<String> baseUnitId = const Value.absent(),
                Value<String?> sku = const Value.absent(),
                Value<int> sellingPrice = const Value.absent(),
                Value<int> costPrice = const Value.absent(),
                Value<int?> vatRateBp = const Value.absent(),
                Value<String?> etaItemType = const Value.absent(),
                Value<String?> etaItemCode = const Value.absent(),
                Value<String?> etaTaxType = const Value.absent(),
                Value<String?> etaTaxSubtype = const Value.absent(),
                Value<int> minStockMilli = const Value.absent(),
                Value<bool> trackStock = const Value.absent(),
                Value<bool> allowNegativeStock = const Value.absent(),
                Value<bool> isWeighed = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProductsCompanion(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                nameEn: nameEn,
                categoryId: categoryId,
                baseUnitId: baseUnitId,
                sku: sku,
                sellingPrice: sellingPrice,
                costPrice: costPrice,
                vatRateBp: vatRateBp,
                etaItemType: etaItemType,
                etaItemCode: etaItemCode,
                etaTaxType: etaTaxType,
                etaTaxSubtype: etaTaxSubtype,
                minStockMilli: minStockMilli,
                trackStock: trackStock,
                allowNegativeStock: allowNegativeStock,
                isWeighed: isWeighed,
                isActive: isActive,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                required String name,
                Value<String?> nameEn = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                required String baseUnitId,
                Value<String?> sku = const Value.absent(),
                required int sellingPrice,
                Value<int> costPrice = const Value.absent(),
                Value<int?> vatRateBp = const Value.absent(),
                Value<String?> etaItemType = const Value.absent(),
                Value<String?> etaItemCode = const Value.absent(),
                Value<String?> etaTaxType = const Value.absent(),
                Value<String?> etaTaxSubtype = const Value.absent(),
                Value<int> minStockMilli = const Value.absent(),
                Value<bool> trackStock = const Value.absent(),
                Value<bool> allowNegativeStock = const Value.absent(),
                Value<bool> isWeighed = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProductsCompanion.insert(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                nameEn: nameEn,
                categoryId: categoryId,
                baseUnitId: baseUnitId,
                sku: sku,
                sellingPrice: sellingPrice,
                costPrice: costPrice,
                vatRateBp: vatRateBp,
                etaItemType: etaItemType,
                etaItemCode: etaItemCode,
                etaTaxType: etaTaxType,
                etaTaxSubtype: etaTaxSubtype,
                minStockMilli: minStockMilli,
                trackStock: trackStock,
                allowNegativeStock: allowNegativeStock,
                isWeighed: isWeighed,
                isActive: isActive,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProductsTable, ProductRow>(table),
                  BaseReferences<_$AppDatabase, $ProductsTable, ProductRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ProductsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProductsTable,
      ProductRow,
      $$ProductsTableFilterComposer,
      $$ProductsTableOrderingComposer,
      $$ProductsTableAnnotationComposer,
      $$ProductsTableCreateCompanionBuilder,
      $$ProductsTableUpdateCompanionBuilder,
      (ProductRow, BaseReferences<_$AppDatabase, $ProductsTable, ProductRow>),
      ProductRow,
      PrefetchHooks Function()
    >;
typedef $$ProductUnitsTableCreateCompanionBuilder =
    ProductUnitsCompanion Function({
      required String id,
      required String productId,
      required String name,
      required int factorMilli,
      Value<int?> sellingPrice,
      Value<bool> isDefaultSale,
      Value<bool> isDefaultPurchase,
      Value<int> rowid,
    });
typedef $$ProductUnitsTableUpdateCompanionBuilder =
    ProductUnitsCompanion Function({
      Value<String> id,
      Value<String> productId,
      Value<String> name,
      Value<int> factorMilli,
      Value<int?> sellingPrice,
      Value<bool> isDefaultSale,
      Value<bool> isDefaultPurchase,
      Value<int> rowid,
    });

class $$ProductUnitsTableFilterComposer
    extends Composer<_$AppDatabase, $ProductUnitsTable> {
  $$ProductUnitsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get factorMilli => $composableBuilder(
    column: $table.factorMilli,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sellingPrice => $composableBuilder(
    column: $table.sellingPrice,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDefaultSale => $composableBuilder(
    column: $table.isDefaultSale,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDefaultPurchase => $composableBuilder(
    column: $table.isDefaultPurchase,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ProductUnitsTableOrderingComposer
    extends Composer<_$AppDatabase, $ProductUnitsTable> {
  $$ProductUnitsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get factorMilli => $composableBuilder(
    column: $table.factorMilli,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sellingPrice => $composableBuilder(
    column: $table.sellingPrice,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDefaultSale => $composableBuilder(
    column: $table.isDefaultSale,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDefaultPurchase => $composableBuilder(
    column: $table.isDefaultPurchase,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProductUnitsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProductUnitsTable> {
  $$ProductUnitsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get factorMilli => $composableBuilder(
    column: $table.factorMilli,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sellingPrice => $composableBuilder(
    column: $table.sellingPrice,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isDefaultSale => $composableBuilder(
    column: $table.isDefaultSale,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isDefaultPurchase => $composableBuilder(
    column: $table.isDefaultPurchase,
    builder: (column) => column,
  );
}

class $$ProductUnitsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProductUnitsTable,
          ProductUnitRow,
          $$ProductUnitsTableFilterComposer,
          $$ProductUnitsTableOrderingComposer,
          $$ProductUnitsTableAnnotationComposer,
          $$ProductUnitsTableCreateCompanionBuilder,
          $$ProductUnitsTableUpdateCompanionBuilder,
          (
            ProductUnitRow,
            BaseReferences<_$AppDatabase, $ProductUnitsTable, ProductUnitRow>,
          ),
          ProductUnitRow,
          PrefetchHooks Function()
        > {
  $$ProductUnitsTableTableManager(_$AppDatabase db, $ProductUnitsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProductUnitsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProductUnitsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProductUnitsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> productId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> factorMilli = const Value.absent(),
                Value<int?> sellingPrice = const Value.absent(),
                Value<bool> isDefaultSale = const Value.absent(),
                Value<bool> isDefaultPurchase = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProductUnitsCompanion(
                id: id,
                productId: productId,
                name: name,
                factorMilli: factorMilli,
                sellingPrice: sellingPrice,
                isDefaultSale: isDefaultSale,
                isDefaultPurchase: isDefaultPurchase,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String productId,
                required String name,
                required int factorMilli,
                Value<int?> sellingPrice = const Value.absent(),
                Value<bool> isDefaultSale = const Value.absent(),
                Value<bool> isDefaultPurchase = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProductUnitsCompanion.insert(
                id: id,
                productId: productId,
                name: name,
                factorMilli: factorMilli,
                sellingPrice: sellingPrice,
                isDefaultSale: isDefaultSale,
                isDefaultPurchase: isDefaultPurchase,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProductUnitsTable, ProductUnitRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $ProductUnitsTable,
                    ProductUnitRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ProductUnitsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProductUnitsTable,
      ProductUnitRow,
      $$ProductUnitsTableFilterComposer,
      $$ProductUnitsTableOrderingComposer,
      $$ProductUnitsTableAnnotationComposer,
      $$ProductUnitsTableCreateCompanionBuilder,
      $$ProductUnitsTableUpdateCompanionBuilder,
      (
        ProductUnitRow,
        BaseReferences<_$AppDatabase, $ProductUnitsTable, ProductUnitRow>,
      ),
      ProductUnitRow,
      PrefetchHooks Function()
    >;
typedef $$ProductBarcodesTableCreateCompanionBuilder =
    ProductBarcodesCompanion Function({
      required String barcode,
      required String productId,
      Value<String?> productUnitId,
      Value<int> revision,
      required int createdAt,
      required int updatedAt,
      Value<int?> deletedAt,
      Value<int> rowid,
    });
typedef $$ProductBarcodesTableUpdateCompanionBuilder =
    ProductBarcodesCompanion Function({
      Value<String> barcode,
      Value<String> productId,
      Value<String?> productUnitId,
      Value<int> revision,
      Value<int> createdAt,
      Value<int> updatedAt,
      Value<int?> deletedAt,
      Value<int> rowid,
    });

class $$ProductBarcodesTableFilterComposer
    extends Composer<_$AppDatabase, $ProductBarcodesTable> {
  $$ProductBarcodesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get barcode => $composableBuilder(
    column: $table.barcode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productUnitId => $composableBuilder(
    column: $table.productUnitId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ProductBarcodesTableOrderingComposer
    extends Composer<_$AppDatabase, $ProductBarcodesTable> {
  $$ProductBarcodesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get barcode => $composableBuilder(
    column: $table.barcode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productUnitId => $composableBuilder(
    column: $table.productUnitId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProductBarcodesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProductBarcodesTable> {
  $$ProductBarcodesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get barcode =>
      $composableBuilder(column: $table.barcode, builder: (column) => column);

  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<String> get productUnitId => $composableBuilder(
    column: $table.productUnitId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);
}

class $$ProductBarcodesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProductBarcodesTable,
          ProductBarcodeRow,
          $$ProductBarcodesTableFilterComposer,
          $$ProductBarcodesTableOrderingComposer,
          $$ProductBarcodesTableAnnotationComposer,
          $$ProductBarcodesTableCreateCompanionBuilder,
          $$ProductBarcodesTableUpdateCompanionBuilder,
          (
            ProductBarcodeRow,
            BaseReferences<
              _$AppDatabase,
              $ProductBarcodesTable,
              ProductBarcodeRow
            >,
          ),
          ProductBarcodeRow,
          PrefetchHooks Function()
        > {
  $$ProductBarcodesTableTableManager(
    _$AppDatabase db,
    $ProductBarcodesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProductBarcodesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProductBarcodesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProductBarcodesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> barcode = const Value.absent(),
                Value<String> productId = const Value.absent(),
                Value<String?> productUnitId = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProductBarcodesCompanion(
                barcode: barcode,
                productId: productId,
                productUnitId: productUnitId,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String barcode,
                required String productId,
                Value<String?> productUnitId = const Value.absent(),
                Value<int> revision = const Value.absent(),
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProductBarcodesCompanion.insert(
                barcode: barcode,
                productId: productId,
                productUnitId: productUnitId,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProductBarcodesTable, ProductBarcodeRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $ProductBarcodesTable,
                    ProductBarcodeRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ProductBarcodesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProductBarcodesTable,
      ProductBarcodeRow,
      $$ProductBarcodesTableFilterComposer,
      $$ProductBarcodesTableOrderingComposer,
      $$ProductBarcodesTableAnnotationComposer,
      $$ProductBarcodesTableCreateCompanionBuilder,
      $$ProductBarcodesTableUpdateCompanionBuilder,
      (
        ProductBarcodeRow,
        BaseReferences<_$AppDatabase, $ProductBarcodesTable, ProductBarcodeRow>,
      ),
      ProductBarcodeRow,
      PrefetchHooks Function()
    >;
typedef $$ProductBranchPricesTableCreateCompanionBuilder =
    ProductBranchPricesCompanion Function({
      required String id,
      required int revision,
      required int createdAt,
      required int updatedAt,
      Value<int?> deletedAt,
      required String branchId,
      required String productId,
      Value<String?> productUnitId,
      required int sellingPrice,
      Value<int> rowid,
    });
typedef $$ProductBranchPricesTableUpdateCompanionBuilder =
    ProductBranchPricesCompanion Function({
      Value<String> id,
      Value<int> revision,
      Value<int> createdAt,
      Value<int> updatedAt,
      Value<int?> deletedAt,
      Value<String> branchId,
      Value<String> productId,
      Value<String?> productUnitId,
      Value<int> sellingPrice,
      Value<int> rowid,
    });

class $$ProductBranchPricesTableFilterComposer
    extends Composer<_$AppDatabase, $ProductBranchPricesTable> {
  $$ProductBranchPricesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productUnitId => $composableBuilder(
    column: $table.productUnitId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sellingPrice => $composableBuilder(
    column: $table.sellingPrice,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ProductBranchPricesTableOrderingComposer
    extends Composer<_$AppDatabase, $ProductBranchPricesTable> {
  $$ProductBranchPricesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productUnitId => $composableBuilder(
    column: $table.productUnitId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sellingPrice => $composableBuilder(
    column: $table.sellingPrice,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProductBranchPricesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ProductBranchPricesTable> {
  $$ProductBranchPricesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<String> get productUnitId => $composableBuilder(
    column: $table.productUnitId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sellingPrice => $composableBuilder(
    column: $table.sellingPrice,
    builder: (column) => column,
  );
}

class $$ProductBranchPricesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ProductBranchPricesTable,
          ProductBranchPriceRow,
          $$ProductBranchPricesTableFilterComposer,
          $$ProductBranchPricesTableOrderingComposer,
          $$ProductBranchPricesTableAnnotationComposer,
          $$ProductBranchPricesTableCreateCompanionBuilder,
          $$ProductBranchPricesTableUpdateCompanionBuilder,
          (
            ProductBranchPriceRow,
            BaseReferences<
              _$AppDatabase,
              $ProductBranchPricesTable,
              ProductBranchPriceRow
            >,
          ),
          ProductBranchPriceRow,
          PrefetchHooks Function()
        > {
  $$ProductBranchPricesTableTableManager(
    _$AppDatabase db,
    $ProductBranchPricesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProductBranchPricesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProductBranchPricesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$ProductBranchPricesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> productId = const Value.absent(),
                Value<String?> productUnitId = const Value.absent(),
                Value<int> sellingPrice = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProductBranchPricesCompanion(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                branchId: branchId,
                productId: productId,
                productUnitId: productUnitId,
                sellingPrice: sellingPrice,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                required String branchId,
                required String productId,
                Value<String?> productUnitId = const Value.absent(),
                required int sellingPrice,
                Value<int> rowid = const Value.absent(),
              }) => ProductBranchPricesCompanion.insert(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                branchId: branchId,
                productId: productId,
                productUnitId: productUnitId,
                sellingPrice: sellingPrice,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProductBranchPricesTable, ProductBranchPriceRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $ProductBranchPricesTable,
                    ProductBranchPriceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ProductBranchPricesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ProductBranchPricesTable,
      ProductBranchPriceRow,
      $$ProductBranchPricesTableFilterComposer,
      $$ProductBranchPricesTableOrderingComposer,
      $$ProductBranchPricesTableAnnotationComposer,
      $$ProductBranchPricesTableCreateCompanionBuilder,
      $$ProductBranchPricesTableUpdateCompanionBuilder,
      (
        ProductBranchPriceRow,
        BaseReferences<
          _$AppDatabase,
          $ProductBranchPricesTable,
          ProductBranchPriceRow
        >,
      ),
      ProductBranchPriceRow,
      PrefetchHooks Function()
    >;
typedef $$CustomersTableCreateCompanionBuilder = CustomersCompanion Function({
  required String id,
  required int revision,
  required int createdAt,
  required int updatedAt,
  Value<int?> deletedAt,
  required String name,
  required String phone,
  Value<String> buyerType,
  Value<String?> taxId,
  Value<String?> nationalId,
  Value<String?> addressJson,
  Value<int> creditLimit,
  Value<bool> isActive,
  Value<int> rowid,
});
typedef $$CustomersTableUpdateCompanionBuilder = CustomersCompanion Function({
  Value<String> id,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int?> deletedAt,
  Value<String> name,
  Value<String> phone,
  Value<String> buyerType,
  Value<String?> taxId,
  Value<String?> nationalId,
  Value<String?> addressJson,
  Value<int> creditLimit,
  Value<bool> isActive,
  Value<int> rowid,
});

class $$CustomersTableFilterComposer
    extends Composer<_$AppDatabase, $CustomersTable> {
  $$CustomersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get buyerType => $composableBuilder(
    column: $table.buyerType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get taxId => $composableBuilder(
    column: $table.taxId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nationalId => $composableBuilder(
    column: $table.nationalId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get creditLimit => $composableBuilder(
    column: $table.creditLimit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CustomersTableOrderingComposer
    extends Composer<_$AppDatabase, $CustomersTable> {
  $$CustomersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get buyerType => $composableBuilder(
    column: $table.buyerType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get taxId => $composableBuilder(
    column: $table.taxId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nationalId => $composableBuilder(
    column: $table.nationalId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get creditLimit => $composableBuilder(
    column: $table.creditLimit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CustomersTableAnnotationComposer
    extends Composer<_$AppDatabase, $CustomersTable> {
  $$CustomersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get phone =>
      $composableBuilder(column: $table.phone, builder: (column) => column);

  GeneratedColumn<String> get buyerType =>
      $composableBuilder(column: $table.buyerType, builder: (column) => column);

  GeneratedColumn<String> get taxId =>
      $composableBuilder(column: $table.taxId, builder: (column) => column);

  GeneratedColumn<String> get nationalId => $composableBuilder(
    column: $table.nationalId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get creditLimit => $composableBuilder(
    column: $table.creditLimit,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isActive =>
      $composableBuilder(column: $table.isActive, builder: (column) => column);
}

class $$CustomersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CustomersTable,
          CustomerRow,
          $$CustomersTableFilterComposer,
          $$CustomersTableOrderingComposer,
          $$CustomersTableAnnotationComposer,
          $$CustomersTableCreateCompanionBuilder,
          $$CustomersTableUpdateCompanionBuilder,
          (
            CustomerRow,
            BaseReferences<_$AppDatabase, $CustomersTable, CustomerRow>,
          ),
          CustomerRow,
          PrefetchHooks Function()
        > {
  $$CustomersTableTableManager(_$AppDatabase db, $CustomersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CustomersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CustomersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CustomersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> phone = const Value.absent(),
                Value<String> buyerType = const Value.absent(),
                Value<String?> taxId = const Value.absent(),
                Value<String?> nationalId = const Value.absent(),
                Value<String?> addressJson = const Value.absent(),
                Value<int> creditLimit = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CustomersCompanion(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                phone: phone,
                buyerType: buyerType,
                taxId: taxId,
                nationalId: nationalId,
                addressJson: addressJson,
                creditLimit: creditLimit,
                isActive: isActive,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                required String name,
                required String phone,
                Value<String> buyerType = const Value.absent(),
                Value<String?> taxId = const Value.absent(),
                Value<String?> nationalId = const Value.absent(),
                Value<String?> addressJson = const Value.absent(),
                Value<int> creditLimit = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CustomersCompanion.insert(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                phone: phone,
                buyerType: buyerType,
                taxId: taxId,
                nationalId: nationalId,
                addressJson: addressJson,
                creditLimit: creditLimit,
                isActive: isActive,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CustomersTable, CustomerRow>(table),
                  BaseReferences<_$AppDatabase, $CustomersTable, CustomerRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CustomersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CustomersTable,
      CustomerRow,
      $$CustomersTableFilterComposer,
      $$CustomersTableOrderingComposer,
      $$CustomersTableAnnotationComposer,
      $$CustomersTableCreateCompanionBuilder,
      $$CustomersTableUpdateCompanionBuilder,
      (
        CustomerRow,
        BaseReferences<_$AppDatabase, $CustomersTable, CustomerRow>,
      ),
      CustomerRow,
      PrefetchHooks Function()
    >;
typedef $$SuppliersTableCreateCompanionBuilder = SuppliersCompanion Function({
  required String id,
  required int revision,
  required int createdAt,
  required int updatedAt,
  Value<int?> deletedAt,
  required String name,
  required String phone,
  Value<String?> taxId,
  Value<String?> addressJson,
  Value<bool> isActive,
  Value<int> rowid,
});
typedef $$SuppliersTableUpdateCompanionBuilder = SuppliersCompanion Function({
  Value<String> id,
  Value<int> revision,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int?> deletedAt,
  Value<String> name,
  Value<String> phone,
  Value<String?> taxId,
  Value<String?> addressJson,
  Value<bool> isActive,
  Value<int> rowid,
});

class $$SuppliersTableFilterComposer
    extends Composer<_$AppDatabase, $SuppliersTable> {
  $$SuppliersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get taxId => $composableBuilder(
    column: $table.taxId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SuppliersTableOrderingComposer
    extends Composer<_$AppDatabase, $SuppliersTable> {
  $$SuppliersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get taxId => $composableBuilder(
    column: $table.taxId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isActive => $composableBuilder(
    column: $table.isActive,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SuppliersTableAnnotationComposer
    extends Composer<_$AppDatabase, $SuppliersTable> {
  $$SuppliersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get phone =>
      $composableBuilder(column: $table.phone, builder: (column) => column);

  GeneratedColumn<String> get taxId =>
      $composableBuilder(column: $table.taxId, builder: (column) => column);

  GeneratedColumn<String> get addressJson => $composableBuilder(
    column: $table.addressJson,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isActive =>
      $composableBuilder(column: $table.isActive, builder: (column) => column);
}

class $$SuppliersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SuppliersTable,
          SupplierRow,
          $$SuppliersTableFilterComposer,
          $$SuppliersTableOrderingComposer,
          $$SuppliersTableAnnotationComposer,
          $$SuppliersTableCreateCompanionBuilder,
          $$SuppliersTableUpdateCompanionBuilder,
          (
            SupplierRow,
            BaseReferences<_$AppDatabase, $SuppliersTable, SupplierRow>,
          ),
          SupplierRow,
          PrefetchHooks Function()
        > {
  $$SuppliersTableTableManager(_$AppDatabase db, $SuppliersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SuppliersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SuppliersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SuppliersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> phone = const Value.absent(),
                Value<String?> taxId = const Value.absent(),
                Value<String?> addressJson = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SuppliersCompanion(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                phone: phone,
                taxId: taxId,
                addressJson: addressJson,
                isActive: isActive,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int revision,
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
                required String name,
                required String phone,
                Value<String?> taxId = const Value.absent(),
                Value<String?> addressJson = const Value.absent(),
                Value<bool> isActive = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SuppliersCompanion.insert(
                id: id,
                revision: revision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
                name: name,
                phone: phone,
                taxId: taxId,
                addressJson: addressJson,
                isActive: isActive,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SuppliersTable, SupplierRow>(table),
                  BaseReferences<_$AppDatabase, $SuppliersTable, SupplierRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SuppliersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SuppliersTable,
      SupplierRow,
      $$SuppliersTableFilterComposer,
      $$SuppliersTableOrderingComposer,
      $$SuppliersTableAnnotationComposer,
      $$SuppliersTableCreateCompanionBuilder,
      $$SuppliersTableUpdateCompanionBuilder,
      (
        SupplierRow,
        BaseReferences<_$AppDatabase, $SuppliersTable, SupplierRow>,
      ),
      SupplierRow,
      PrefetchHooks Function()
    >;
typedef $$PartyBalancesTableCreateCompanionBuilder =
    PartyBalancesCompanion Function({
      required String id,
      required String partyType,
      required String partyId,
      Value<int> balance,
      Value<int> revision,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$PartyBalancesTableUpdateCompanionBuilder =
    PartyBalancesCompanion Function({
      Value<String> id,
      Value<String> partyType,
      Value<String> partyId,
      Value<int> balance,
      Value<int> revision,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$PartyBalancesTableFilterComposer
    extends Composer<_$AppDatabase, $PartyBalancesTable> {
  $$PartyBalancesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get partyType => $composableBuilder(
    column: $table.partyType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get partyId => $composableBuilder(
    column: $table.partyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get balance => $composableBuilder(
    column: $table.balance,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PartyBalancesTableOrderingComposer
    extends Composer<_$AppDatabase, $PartyBalancesTable> {
  $$PartyBalancesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get partyType => $composableBuilder(
    column: $table.partyType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get partyId => $composableBuilder(
    column: $table.partyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get balance => $composableBuilder(
    column: $table.balance,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PartyBalancesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PartyBalancesTable> {
  $$PartyBalancesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get partyType =>
      $composableBuilder(column: $table.partyType, builder: (column) => column);

  GeneratedColumn<String> get partyId =>
      $composableBuilder(column: $table.partyId, builder: (column) => column);

  GeneratedColumn<int> get balance =>
      $composableBuilder(column: $table.balance, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$PartyBalancesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PartyBalancesTable,
          PartyBalanceRow,
          $$PartyBalancesTableFilterComposer,
          $$PartyBalancesTableOrderingComposer,
          $$PartyBalancesTableAnnotationComposer,
          $$PartyBalancesTableCreateCompanionBuilder,
          $$PartyBalancesTableUpdateCompanionBuilder,
          (
            PartyBalanceRow,
            BaseReferences<_$AppDatabase, $PartyBalancesTable, PartyBalanceRow>,
          ),
          PartyBalanceRow,
          PrefetchHooks Function()
        > {
  $$PartyBalancesTableTableManager(_$AppDatabase db, $PartyBalancesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PartyBalancesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PartyBalancesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PartyBalancesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> partyType = const Value.absent(),
                Value<String> partyId = const Value.absent(),
                Value<int> balance = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PartyBalancesCompanion(
                id: id,
                partyType: partyType,
                partyId: partyId,
                balance: balance,
                revision: revision,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String partyType,
                required String partyId,
                Value<int> balance = const Value.absent(),
                Value<int> revision = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => PartyBalancesCompanion.insert(
                id: id,
                partyType: partyType,
                partyId: partyId,
                balance: balance,
                revision: revision,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PartyBalancesTable, PartyBalanceRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PartyBalancesTable,
                    PartyBalanceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PartyBalancesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PartyBalancesTable,
      PartyBalanceRow,
      $$PartyBalancesTableFilterComposer,
      $$PartyBalancesTableOrderingComposer,
      $$PartyBalancesTableAnnotationComposer,
      $$PartyBalancesTableCreateCompanionBuilder,
      $$PartyBalancesTableUpdateCompanionBuilder,
      (
        PartyBalanceRow,
        BaseReferences<_$AppDatabase, $PartyBalancesTable, PartyBalanceRow>,
      ),
      PartyBalanceRow,
      PrefetchHooks Function()
    >;
typedef $$StockSnapshotTableCreateCompanionBuilder =
    StockSnapshotCompanion Function({
      required String branchId,
      required String productId,
      Value<int> quantityMilli,
      Value<int> appliedSeq,
      Value<int> revision,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$StockSnapshotTableUpdateCompanionBuilder =
    StockSnapshotCompanion Function({
      Value<String> branchId,
      Value<String> productId,
      Value<int> quantityMilli,
      Value<int> appliedSeq,
      Value<int> revision,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$StockSnapshotTableFilterComposer
    extends Composer<_$AppDatabase, $StockSnapshotTable> {
  $$StockSnapshotTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get quantityMilli => $composableBuilder(
    column: $table.quantityMilli,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get appliedSeq => $composableBuilder(
    column: $table.appliedSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StockSnapshotTableOrderingComposer
    extends Composer<_$AppDatabase, $StockSnapshotTable> {
  $$StockSnapshotTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get quantityMilli => $composableBuilder(
    column: $table.quantityMilli,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get appliedSeq => $composableBuilder(
    column: $table.appliedSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StockSnapshotTableAnnotationComposer
    extends Composer<_$AppDatabase, $StockSnapshotTable> {
  $$StockSnapshotTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<int> get quantityMilli => $composableBuilder(
    column: $table.quantityMilli,
    builder: (column) => column,
  );

  GeneratedColumn<int> get appliedSeq => $composableBuilder(
    column: $table.appliedSeq,
    builder: (column) => column,
  );

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$StockSnapshotTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $StockSnapshotTable,
          StockSnapshotRow,
          $$StockSnapshotTableFilterComposer,
          $$StockSnapshotTableOrderingComposer,
          $$StockSnapshotTableAnnotationComposer,
          $$StockSnapshotTableCreateCompanionBuilder,
          $$StockSnapshotTableUpdateCompanionBuilder,
          (
            StockSnapshotRow,
            BaseReferences<
              _$AppDatabase,
              $StockSnapshotTable,
              StockSnapshotRow
            >,
          ),
          StockSnapshotRow,
          PrefetchHooks Function()
        > {
  $$StockSnapshotTableTableManager(_$AppDatabase db, $StockSnapshotTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StockSnapshotTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StockSnapshotTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StockSnapshotTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> branchId = const Value.absent(),
                Value<String> productId = const Value.absent(),
                Value<int> quantityMilli = const Value.absent(),
                Value<int> appliedSeq = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StockSnapshotCompanion(
                branchId: branchId,
                productId: productId,
                quantityMilli: quantityMilli,
                appliedSeq: appliedSeq,
                revision: revision,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String branchId,
                required String productId,
                Value<int> quantityMilli = const Value.absent(),
                Value<int> appliedSeq = const Value.absent(),
                Value<int> revision = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => StockSnapshotCompanion.insert(
                branchId: branchId,
                productId: productId,
                quantityMilli: quantityMilli,
                appliedSeq: appliedSeq,
                revision: revision,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StockSnapshotTable, StockSnapshotRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $StockSnapshotTable,
                    StockSnapshotRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StockSnapshotTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $StockSnapshotTable,
      StockSnapshotRow,
      $$StockSnapshotTableFilterComposer,
      $$StockSnapshotTableOrderingComposer,
      $$StockSnapshotTableAnnotationComposer,
      $$StockSnapshotTableCreateCompanionBuilder,
      $$StockSnapshotTableUpdateCompanionBuilder,
      (
        StockSnapshotRow,
        BaseReferences<_$AppDatabase, $StockSnapshotTable, StockSnapshotRow>,
      ),
      StockSnapshotRow,
      PrefetchHooks Function()
    >;
typedef $$LocalStockMovementsTableCreateCompanionBuilder =
    LocalStockMovementsCompanion Function({
      required String id,
      required String branchId,
      required String productId,
      required int quantityMilli,
      required String sourceType,
      required String sourceId,
      required int lineNo,
      required int deviceSeq,
      required int deviceTime,
      Value<String?> createdBy,
      Value<int> rowid,
    });
typedef $$LocalStockMovementsTableUpdateCompanionBuilder =
    LocalStockMovementsCompanion Function({
      Value<String> id,
      Value<String> branchId,
      Value<String> productId,
      Value<int> quantityMilli,
      Value<String> sourceType,
      Value<String> sourceId,
      Value<int> lineNo,
      Value<int> deviceSeq,
      Value<int> deviceTime,
      Value<String?> createdBy,
      Value<int> rowid,
    });

class $$LocalStockMovementsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalStockMovementsTable> {
  $$LocalStockMovementsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get quantityMilli => $composableBuilder(
    column: $table.quantityMilli,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceType => $composableBuilder(
    column: $table.sourceType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lineNo => $composableBuilder(
    column: $table.lineNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalStockMovementsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalStockMovementsTable> {
  $$LocalStockMovementsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get quantityMilli => $composableBuilder(
    column: $table.quantityMilli,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceType => $composableBuilder(
    column: $table.sourceType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lineNo => $composableBuilder(
    column: $table.lineNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalStockMovementsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalStockMovementsTable> {
  $$LocalStockMovementsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<int> get quantityMilli => $composableBuilder(
    column: $table.quantityMilli,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceType => $composableBuilder(
    column: $table.sourceType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceId =>
      $composableBuilder(column: $table.sourceId, builder: (column) => column);

  GeneratedColumn<int> get lineNo =>
      $composableBuilder(column: $table.lineNo, builder: (column) => column);

  GeneratedColumn<int> get deviceSeq =>
      $composableBuilder(column: $table.deviceSeq, builder: (column) => column);

  GeneratedColumn<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);
}

class $$LocalStockMovementsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalStockMovementsTable,
          LocalStockMovementRow,
          $$LocalStockMovementsTableFilterComposer,
          $$LocalStockMovementsTableOrderingComposer,
          $$LocalStockMovementsTableAnnotationComposer,
          $$LocalStockMovementsTableCreateCompanionBuilder,
          $$LocalStockMovementsTableUpdateCompanionBuilder,
          (
            LocalStockMovementRow,
            BaseReferences<
              _$AppDatabase,
              $LocalStockMovementsTable,
              LocalStockMovementRow
            >,
          ),
          LocalStockMovementRow,
          PrefetchHooks Function()
        > {
  $$LocalStockMovementsTableTableManager(
    _$AppDatabase db,
    $LocalStockMovementsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalStockMovementsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalStockMovementsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$LocalStockMovementsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> productId = const Value.absent(),
                Value<int> quantityMilli = const Value.absent(),
                Value<String> sourceType = const Value.absent(),
                Value<String> sourceId = const Value.absent(),
                Value<int> lineNo = const Value.absent(),
                Value<int> deviceSeq = const Value.absent(),
                Value<int> deviceTime = const Value.absent(),
                Value<String?> createdBy = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalStockMovementsCompanion(
                id: id,
                branchId: branchId,
                productId: productId,
                quantityMilli: quantityMilli,
                sourceType: sourceType,
                sourceId: sourceId,
                lineNo: lineNo,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                createdBy: createdBy,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                required String productId,
                required int quantityMilli,
                required String sourceType,
                required String sourceId,
                required int lineNo,
                required int deviceSeq,
                required int deviceTime,
                Value<String?> createdBy = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalStockMovementsCompanion.insert(
                id: id,
                branchId: branchId,
                productId: productId,
                quantityMilli: quantityMilli,
                sourceType: sourceType,
                sourceId: sourceId,
                lineNo: lineNo,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                createdBy: createdBy,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalStockMovementsTable, LocalStockMovementRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalStockMovementsTable,
                    LocalStockMovementRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalStockMovementsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalStockMovementsTable,
      LocalStockMovementRow,
      $$LocalStockMovementsTableFilterComposer,
      $$LocalStockMovementsTableOrderingComposer,
      $$LocalStockMovementsTableAnnotationComposer,
      $$LocalStockMovementsTableCreateCompanionBuilder,
      $$LocalStockMovementsTableUpdateCompanionBuilder,
      (
        LocalStockMovementRow,
        BaseReferences<
          _$AppDatabase,
          $LocalStockMovementsTable,
          LocalStockMovementRow
        >,
      ),
      LocalStockMovementRow,
      PrefetchHooks Function()
    >;
typedef $$OpeningBalancesTableCreateCompanionBuilder =
    OpeningBalancesCompanion Function({
      required String id,
      required String branchId,
      required String deviceId,
      required int deviceSeq,
      required int deviceTime,
      required String businessDay,
      required String createdBy,
      required String payloadHash,
      Value<String> syncStatus,
      Value<int?> syncedAt,
      Value<String?> notes,
      required String linesJson,
      required int lineCount,
      Value<int> rowid,
    });
typedef $$OpeningBalancesTableUpdateCompanionBuilder =
    OpeningBalancesCompanion Function({
      Value<String> id,
      Value<String> branchId,
      Value<String> deviceId,
      Value<int> deviceSeq,
      Value<int> deviceTime,
      Value<String> businessDay,
      Value<String> createdBy,
      Value<String> payloadHash,
      Value<String> syncStatus,
      Value<int?> syncedAt,
      Value<String?> notes,
      Value<String> linesJson,
      Value<int> lineCount,
      Value<int> rowid,
    });

class $$OpeningBalancesTableFilterComposer
    extends Composer<_$AppDatabase, $OpeningBalancesTable> {
  $$OpeningBalancesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lineCount => $composableBuilder(
    column: $table.lineCount,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OpeningBalancesTableOrderingComposer
    extends Composer<_$AppDatabase, $OpeningBalancesTable> {
  $$OpeningBalancesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lineCount => $composableBuilder(
    column: $table.lineCount,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OpeningBalancesTableAnnotationComposer
    extends Composer<_$AppDatabase, $OpeningBalancesTable> {
  $$OpeningBalancesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<int> get deviceSeq =>
      $composableBuilder(column: $table.deviceSeq, builder: (column) => column);

  GeneratedColumn<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => column,
  );

  GeneratedColumn<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get linesJson =>
      $composableBuilder(column: $table.linesJson, builder: (column) => column);

  GeneratedColumn<int> get lineCount =>
      $composableBuilder(column: $table.lineCount, builder: (column) => column);
}

class $$OpeningBalancesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $OpeningBalancesTable,
          OpeningBalanceRow,
          $$OpeningBalancesTableFilterComposer,
          $$OpeningBalancesTableOrderingComposer,
          $$OpeningBalancesTableAnnotationComposer,
          $$OpeningBalancesTableCreateCompanionBuilder,
          $$OpeningBalancesTableUpdateCompanionBuilder,
          (
            OpeningBalanceRow,
            BaseReferences<
              _$AppDatabase,
              $OpeningBalancesTable,
              OpeningBalanceRow
            >,
          ),
          OpeningBalanceRow,
          PrefetchHooks Function()
        > {
  $$OpeningBalancesTableTableManager(
    _$AppDatabase db,
    $OpeningBalancesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OpeningBalancesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OpeningBalancesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OpeningBalancesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<int> deviceSeq = const Value.absent(),
                Value<int> deviceTime = const Value.absent(),
                Value<String> businessDay = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<String> payloadHash = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String> linesJson = const Value.absent(),
                Value<int> lineCount = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OpeningBalancesCompanion(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                notes: notes,
                linesJson: linesJson,
                lineCount: lineCount,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                required String deviceId,
                required int deviceSeq,
                required int deviceTime,
                required String businessDay,
                required String createdBy,
                required String payloadHash,
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                required String linesJson,
                required int lineCount,
                Value<int> rowid = const Value.absent(),
              }) => OpeningBalancesCompanion.insert(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                notes: notes,
                linesJson: linesJson,
                lineCount: lineCount,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OpeningBalancesTable, OpeningBalanceRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $OpeningBalancesTable,
                    OpeningBalanceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OpeningBalancesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $OpeningBalancesTable,
      OpeningBalanceRow,
      $$OpeningBalancesTableFilterComposer,
      $$OpeningBalancesTableOrderingComposer,
      $$OpeningBalancesTableAnnotationComposer,
      $$OpeningBalancesTableCreateCompanionBuilder,
      $$OpeningBalancesTableUpdateCompanionBuilder,
      (
        OpeningBalanceRow,
        BaseReferences<_$AppDatabase, $OpeningBalancesTable, OpeningBalanceRow>,
      ),
      OpeningBalanceRow,
      PrefetchHooks Function()
    >;
typedef $$StockCountsTableCreateCompanionBuilder =
    StockCountsCompanion Function({
      required String id,
      required String branchId,
      required String deviceId,
      required int deviceSeq,
      required int deviceTime,
      required String businessDay,
      required String createdBy,
      required String payloadHash,
      Value<String> syncStatus,
      Value<int?> syncedAt,
      Value<String?> categoryId,
      Value<String?> notes,
      required String linesJson,
      Value<int> diffLineCount,
      Value<int> totalDiffValuePiastres,
      Value<int> rowid,
    });
typedef $$StockCountsTableUpdateCompanionBuilder =
    StockCountsCompanion Function({
      Value<String> id,
      Value<String> branchId,
      Value<String> deviceId,
      Value<int> deviceSeq,
      Value<int> deviceTime,
      Value<String> businessDay,
      Value<String> createdBy,
      Value<String> payloadHash,
      Value<String> syncStatus,
      Value<int?> syncedAt,
      Value<String?> categoryId,
      Value<String?> notes,
      Value<String> linesJson,
      Value<int> diffLineCount,
      Value<int> totalDiffValuePiastres,
      Value<int> rowid,
    });

class $$StockCountsTableFilterComposer
    extends Composer<_$AppDatabase, $StockCountsTable> {
  $$StockCountsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get diffLineCount => $composableBuilder(
    column: $table.diffLineCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalDiffValuePiastres => $composableBuilder(
    column: $table.totalDiffValuePiastres,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StockCountsTableOrderingComposer
    extends Composer<_$AppDatabase, $StockCountsTable> {
  $$StockCountsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get diffLineCount => $composableBuilder(
    column: $table.diffLineCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalDiffValuePiastres => $composableBuilder(
    column: $table.totalDiffValuePiastres,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StockCountsTableAnnotationComposer
    extends Composer<_$AppDatabase, $StockCountsTable> {
  $$StockCountsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<int> get deviceSeq =>
      $composableBuilder(column: $table.deviceSeq, builder: (column) => column);

  GeneratedColumn<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => column,
  );

  GeneratedColumn<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  GeneratedColumn<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get linesJson =>
      $composableBuilder(column: $table.linesJson, builder: (column) => column);

  GeneratedColumn<int> get diffLineCount => $composableBuilder(
    column: $table.diffLineCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get totalDiffValuePiastres => $composableBuilder(
    column: $table.totalDiffValuePiastres,
    builder: (column) => column,
  );
}

class $$StockCountsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $StockCountsTable,
          StockCountRow,
          $$StockCountsTableFilterComposer,
          $$StockCountsTableOrderingComposer,
          $$StockCountsTableAnnotationComposer,
          $$StockCountsTableCreateCompanionBuilder,
          $$StockCountsTableUpdateCompanionBuilder,
          (
            StockCountRow,
            BaseReferences<_$AppDatabase, $StockCountsTable, StockCountRow>,
          ),
          StockCountRow,
          PrefetchHooks Function()
        > {
  $$StockCountsTableTableManager(_$AppDatabase db, $StockCountsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StockCountsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StockCountsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StockCountsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<int> deviceSeq = const Value.absent(),
                Value<int> deviceTime = const Value.absent(),
                Value<String> businessDay = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<String> payloadHash = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String> linesJson = const Value.absent(),
                Value<int> diffLineCount = const Value.absent(),
                Value<int> totalDiffValuePiastres = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StockCountsCompanion(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                categoryId: categoryId,
                notes: notes,
                linesJson: linesJson,
                diffLineCount: diffLineCount,
                totalDiffValuePiastres: totalDiffValuePiastres,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                required String deviceId,
                required int deviceSeq,
                required int deviceTime,
                required String businessDay,
                required String createdBy,
                required String payloadHash,
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                required String linesJson,
                Value<int> diffLineCount = const Value.absent(),
                Value<int> totalDiffValuePiastres = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StockCountsCompanion.insert(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                categoryId: categoryId,
                notes: notes,
                linesJson: linesJson,
                diffLineCount: diffLineCount,
                totalDiffValuePiastres: totalDiffValuePiastres,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StockCountsTable, StockCountRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $StockCountsTable,
                    StockCountRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StockCountsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $StockCountsTable,
      StockCountRow,
      $$StockCountsTableFilterComposer,
      $$StockCountsTableOrderingComposer,
      $$StockCountsTableAnnotationComposer,
      $$StockCountsTableCreateCompanionBuilder,
      $$StockCountsTableUpdateCompanionBuilder,
      (
        StockCountRow,
        BaseReferences<_$AppDatabase, $StockCountsTable, StockCountRow>,
      ),
      StockCountRow,
      PrefetchHooks Function()
    >;
typedef $$StockWasteTableCreateCompanionBuilder = StockWasteCompanion Function({
  required String id,
  required String branchId,
  required String deviceId,
  required int deviceSeq,
  required int deviceTime,
  required String businessDay,
  required String createdBy,
  required String payloadHash,
  Value<String> syncStatus,
  Value<int?> syncedAt,
  required String reason,
  Value<String?> notes,
  required String linesJson,
  Value<int> totalCostPiastres,
  Value<int> rowid,
});
typedef $$StockWasteTableUpdateCompanionBuilder = StockWasteCompanion Function({
  Value<String> id,
  Value<String> branchId,
  Value<String> deviceId,
  Value<int> deviceSeq,
  Value<int> deviceTime,
  Value<String> businessDay,
  Value<String> createdBy,
  Value<String> payloadHash,
  Value<String> syncStatus,
  Value<int?> syncedAt,
  Value<String> reason,
  Value<String?> notes,
  Value<String> linesJson,
  Value<int> totalCostPiastres,
  Value<int> rowid,
});

class $$StockWasteTableFilterComposer
    extends Composer<_$AppDatabase, $StockWasteTable> {
  $$StockWasteTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalCostPiastres => $composableBuilder(
    column: $table.totalCostPiastres,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StockWasteTableOrderingComposer
    extends Composer<_$AppDatabase, $StockWasteTable> {
  $$StockWasteTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalCostPiastres => $composableBuilder(
    column: $table.totalCostPiastres,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StockWasteTableAnnotationComposer
    extends Composer<_$AppDatabase, $StockWasteTable> {
  $$StockWasteTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<int> get deviceSeq =>
      $composableBuilder(column: $table.deviceSeq, builder: (column) => column);

  GeneratedColumn<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => column,
  );

  GeneratedColumn<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  GeneratedColumn<String> get reason =>
      $composableBuilder(column: $table.reason, builder: (column) => column);

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get linesJson =>
      $composableBuilder(column: $table.linesJson, builder: (column) => column);

  GeneratedColumn<int> get totalCostPiastres => $composableBuilder(
    column: $table.totalCostPiastres,
    builder: (column) => column,
  );
}

class $$StockWasteTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $StockWasteTable,
          StockWasteRow,
          $$StockWasteTableFilterComposer,
          $$StockWasteTableOrderingComposer,
          $$StockWasteTableAnnotationComposer,
          $$StockWasteTableCreateCompanionBuilder,
          $$StockWasteTableUpdateCompanionBuilder,
          (
            StockWasteRow,
            BaseReferences<_$AppDatabase, $StockWasteTable, StockWasteRow>,
          ),
          StockWasteRow,
          PrefetchHooks Function()
        > {
  $$StockWasteTableTableManager(_$AppDatabase db, $StockWasteTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StockWasteTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StockWasteTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StockWasteTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<int> deviceSeq = const Value.absent(),
                Value<int> deviceTime = const Value.absent(),
                Value<String> businessDay = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<String> payloadHash = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                Value<String> reason = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String> linesJson = const Value.absent(),
                Value<int> totalCostPiastres = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StockWasteCompanion(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                reason: reason,
                notes: notes,
                linesJson: linesJson,
                totalCostPiastres: totalCostPiastres,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                required String deviceId,
                required int deviceSeq,
                required int deviceTime,
                required String businessDay,
                required String createdBy,
                required String payloadHash,
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                required String reason,
                Value<String?> notes = const Value.absent(),
                required String linesJson,
                Value<int> totalCostPiastres = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StockWasteCompanion.insert(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                reason: reason,
                notes: notes,
                linesJson: linesJson,
                totalCostPiastres: totalCostPiastres,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StockWasteTable, StockWasteRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $StockWasteTable,
                    StockWasteRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StockWasteTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $StockWasteTable,
      StockWasteRow,
      $$StockWasteTableFilterComposer,
      $$StockWasteTableOrderingComposer,
      $$StockWasteTableAnnotationComposer,
      $$StockWasteTableCreateCompanionBuilder,
      $$StockWasteTableUpdateCompanionBuilder,
      (
        StockWasteRow,
        BaseReferences<_$AppDatabase, $StockWasteTable, StockWasteRow>,
      ),
      StockWasteRow,
      PrefetchHooks Function()
    >;
typedef $$StockCountDraftsTableCreateCompanionBuilder =
    StockCountDraftsCompanion Function({
      required String id,
      required String branchId,
      Value<String?> categoryId,
      Value<String?> notes,
      required String createdBy,
      required int createdAt,
      required int updatedAt,
      Value<String> itemsJson,
      Value<int> rowid,
    });
typedef $$StockCountDraftsTableUpdateCompanionBuilder =
    StockCountDraftsCompanion Function({
      Value<String> id,
      Value<String> branchId,
      Value<String?> categoryId,
      Value<String?> notes,
      Value<String> createdBy,
      Value<int> createdAt,
      Value<int> updatedAt,
      Value<String> itemsJson,
      Value<int> rowid,
    });

class $$StockCountDraftsTableFilterComposer
    extends Composer<_$AppDatabase, $StockCountDraftsTable> {
  $$StockCountDraftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemsJson => $composableBuilder(
    column: $table.itemsJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StockCountDraftsTableOrderingComposer
    extends Composer<_$AppDatabase, $StockCountDraftsTable> {
  $$StockCountDraftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemsJson => $composableBuilder(
    column: $table.itemsJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StockCountDraftsTableAnnotationComposer
    extends Composer<_$AppDatabase, $StockCountDraftsTable> {
  $$StockCountDraftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get itemsJson =>
      $composableBuilder(column: $table.itemsJson, builder: (column) => column);
}

class $$StockCountDraftsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $StockCountDraftsTable,
          StockCountDraftRow,
          $$StockCountDraftsTableFilterComposer,
          $$StockCountDraftsTableOrderingComposer,
          $$StockCountDraftsTableAnnotationComposer,
          $$StockCountDraftsTableCreateCompanionBuilder,
          $$StockCountDraftsTableUpdateCompanionBuilder,
          (
            StockCountDraftRow,
            BaseReferences<
              _$AppDatabase,
              $StockCountDraftsTable,
              StockCountDraftRow
            >,
          ),
          StockCountDraftRow,
          PrefetchHooks Function()
        > {
  $$StockCountDraftsTableTableManager(
    _$AppDatabase db,
    $StockCountDraftsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StockCountDraftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StockCountDraftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StockCountDraftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String?> categoryId = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<String> itemsJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StockCountDraftsCompanion(
                id: id,
                branchId: branchId,
                categoryId: categoryId,
                notes: notes,
                createdBy: createdBy,
                createdAt: createdAt,
                updatedAt: updatedAt,
                itemsJson: itemsJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                Value<String?> categoryId = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                required String createdBy,
                required int createdAt,
                required int updatedAt,
                Value<String> itemsJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StockCountDraftsCompanion.insert(
                id: id,
                branchId: branchId,
                categoryId: categoryId,
                notes: notes,
                createdBy: createdBy,
                createdAt: createdAt,
                updatedAt: updatedAt,
                itemsJson: itemsJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StockCountDraftsTable, StockCountDraftRow>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $StockCountDraftsTable,
                    StockCountDraftRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StockCountDraftsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $StockCountDraftsTable,
      StockCountDraftRow,
      $$StockCountDraftsTableFilterComposer,
      $$StockCountDraftsTableOrderingComposer,
      $$StockCountDraftsTableAnnotationComposer,
      $$StockCountDraftsTableCreateCompanionBuilder,
      $$StockCountDraftsTableUpdateCompanionBuilder,
      (
        StockCountDraftRow,
        BaseReferences<
          _$AppDatabase,
          $StockCountDraftsTable,
          StockCountDraftRow
        >,
      ),
      StockCountDraftRow,
      PrefetchHooks Function()
    >;
typedef $$StockAlertsTableCreateCompanionBuilder =
    StockAlertsCompanion Function({
      required String id,
      required String branchId,
      required String productId,
      required String type,
      required String flag,
      required int quantityMilli,
      Value<String?> triggeredByDocId,
      Value<String?> triggeredByDeviceId,
      Value<int?> triggeredByDeviceSeq,
      Value<bool> resolved,
      Value<int?> resolvedAt,
      required int createdAt,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$StockAlertsTableUpdateCompanionBuilder =
    StockAlertsCompanion Function({
      Value<String> id,
      Value<String> branchId,
      Value<String> productId,
      Value<String> type,
      Value<String> flag,
      Value<int> quantityMilli,
      Value<String?> triggeredByDocId,
      Value<String?> triggeredByDeviceId,
      Value<int?> triggeredByDeviceSeq,
      Value<bool> resolved,
      Value<int?> resolvedAt,
      Value<int> createdAt,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$StockAlertsTableFilterComposer
    extends Composer<_$AppDatabase, $StockAlertsTable> {
  $$StockAlertsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get flag => $composableBuilder(
    column: $table.flag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get quantityMilli => $composableBuilder(
    column: $table.quantityMilli,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get triggeredByDocId => $composableBuilder(
    column: $table.triggeredByDocId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get triggeredByDeviceId => $composableBuilder(
    column: $table.triggeredByDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get triggeredByDeviceSeq => $composableBuilder(
    column: $table.triggeredByDeviceSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get resolved => $composableBuilder(
    column: $table.resolved,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get resolvedAt => $composableBuilder(
    column: $table.resolvedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StockAlertsTableOrderingComposer
    extends Composer<_$AppDatabase, $StockAlertsTable> {
  $$StockAlertsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get productId => $composableBuilder(
    column: $table.productId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get flag => $composableBuilder(
    column: $table.flag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get quantityMilli => $composableBuilder(
    column: $table.quantityMilli,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get triggeredByDocId => $composableBuilder(
    column: $table.triggeredByDocId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get triggeredByDeviceId => $composableBuilder(
    column: $table.triggeredByDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get triggeredByDeviceSeq => $composableBuilder(
    column: $table.triggeredByDeviceSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get resolved => $composableBuilder(
    column: $table.resolved,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get resolvedAt => $composableBuilder(
    column: $table.resolvedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StockAlertsTableAnnotationComposer
    extends Composer<_$AppDatabase, $StockAlertsTable> {
  $$StockAlertsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get flag =>
      $composableBuilder(column: $table.flag, builder: (column) => column);

  GeneratedColumn<int> get quantityMilli => $composableBuilder(
    column: $table.quantityMilli,
    builder: (column) => column,
  );

  GeneratedColumn<String> get triggeredByDocId => $composableBuilder(
    column: $table.triggeredByDocId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get triggeredByDeviceId => $composableBuilder(
    column: $table.triggeredByDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get triggeredByDeviceSeq => $composableBuilder(
    column: $table.triggeredByDeviceSeq,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get resolved =>
      $composableBuilder(column: $table.resolved, builder: (column) => column);

  GeneratedColumn<int> get resolvedAt => $composableBuilder(
    column: $table.resolvedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$StockAlertsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $StockAlertsTable,
          StockAlertRow,
          $$StockAlertsTableFilterComposer,
          $$StockAlertsTableOrderingComposer,
          $$StockAlertsTableAnnotationComposer,
          $$StockAlertsTableCreateCompanionBuilder,
          $$StockAlertsTableUpdateCompanionBuilder,
          (
            StockAlertRow,
            BaseReferences<_$AppDatabase, $StockAlertsTable, StockAlertRow>,
          ),
          StockAlertRow,
          PrefetchHooks Function()
        > {
  $$StockAlertsTableTableManager(_$AppDatabase db, $StockAlertsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StockAlertsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StockAlertsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StockAlertsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> productId = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> flag = const Value.absent(),
                Value<int> quantityMilli = const Value.absent(),
                Value<String?> triggeredByDocId = const Value.absent(),
                Value<String?> triggeredByDeviceId = const Value.absent(),
                Value<int?> triggeredByDeviceSeq = const Value.absent(),
                Value<bool> resolved = const Value.absent(),
                Value<int?> resolvedAt = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StockAlertsCompanion(
                id: id,
                branchId: branchId,
                productId: productId,
                type: type,
                flag: flag,
                quantityMilli: quantityMilli,
                triggeredByDocId: triggeredByDocId,
                triggeredByDeviceId: triggeredByDeviceId,
                triggeredByDeviceSeq: triggeredByDeviceSeq,
                resolved: resolved,
                resolvedAt: resolvedAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                required String productId,
                required String type,
                required String flag,
                required int quantityMilli,
                Value<String?> triggeredByDocId = const Value.absent(),
                Value<String?> triggeredByDeviceId = const Value.absent(),
                Value<int?> triggeredByDeviceSeq = const Value.absent(),
                Value<bool> resolved = const Value.absent(),
                Value<int?> resolvedAt = const Value.absent(),
                required int createdAt,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => StockAlertsCompanion.insert(
                id: id,
                branchId: branchId,
                productId: productId,
                type: type,
                flag: flag,
                quantityMilli: quantityMilli,
                triggeredByDocId: triggeredByDocId,
                triggeredByDeviceId: triggeredByDeviceId,
                triggeredByDeviceSeq: triggeredByDeviceSeq,
                resolved: resolved,
                resolvedAt: resolvedAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StockAlertsTable, StockAlertRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $StockAlertsTable,
                    StockAlertRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StockAlertsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $StockAlertsTable,
      StockAlertRow,
      $$StockAlertsTableFilterComposer,
      $$StockAlertsTableOrderingComposer,
      $$StockAlertsTableAnnotationComposer,
      $$StockAlertsTableCreateCompanionBuilder,
      $$StockAlertsTableUpdateCompanionBuilder,
      (
        StockAlertRow,
        BaseReferences<_$AppDatabase, $StockAlertsTable, StockAlertRow>,
      ),
      StockAlertRow,
      PrefetchHooks Function()
    >;
typedef $$PurchasesTableCreateCompanionBuilder = PurchasesCompanion Function({
  required String id,
  required String branchId,
  required String deviceId,
  required int deviceSeq,
  required int deviceTime,
  required String businessDay,
  required String createdBy,
  required String payloadHash,
  Value<String> syncStatus,
  Value<int?> syncedAt,
  required String purchaseNo,
  Value<String?> supplierId,
  required String supplierName,
  Value<String?> supplierInvoiceNo,
  Value<String> paymentMethod,
  required int subTotal,
  Value<int> discount,
  Value<int> tax,
  required int total,
  Value<String?> notes,
  required String linesJson,
  required int lineCount,
  Value<int> rowid,
});
typedef $$PurchasesTableUpdateCompanionBuilder = PurchasesCompanion Function({
  Value<String> id,
  Value<String> branchId,
  Value<String> deviceId,
  Value<int> deviceSeq,
  Value<int> deviceTime,
  Value<String> businessDay,
  Value<String> createdBy,
  Value<String> payloadHash,
  Value<String> syncStatus,
  Value<int?> syncedAt,
  Value<String> purchaseNo,
  Value<String?> supplierId,
  Value<String> supplierName,
  Value<String?> supplierInvoiceNo,
  Value<String> paymentMethod,
  Value<int> subTotal,
  Value<int> discount,
  Value<int> tax,
  Value<int> total,
  Value<String?> notes,
  Value<String> linesJson,
  Value<int> lineCount,
  Value<int> rowid,
});

class $$PurchasesTableFilterComposer
    extends Composer<_$AppDatabase, $PurchasesTable> {
  $$PurchasesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get purchaseNo => $composableBuilder(
    column: $table.purchaseNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get supplierId => $composableBuilder(
    column: $table.supplierId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get supplierName => $composableBuilder(
    column: $table.supplierName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get supplierInvoiceNo => $composableBuilder(
    column: $table.supplierInvoiceNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get paymentMethod => $composableBuilder(
    column: $table.paymentMethod,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get subTotal => $composableBuilder(
    column: $table.subTotal,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get discount => $composableBuilder(
    column: $table.discount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get tax => $composableBuilder(
    column: $table.tax,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get total => $composableBuilder(
    column: $table.total,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lineCount => $composableBuilder(
    column: $table.lineCount,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PurchasesTableOrderingComposer
    extends Composer<_$AppDatabase, $PurchasesTable> {
  $$PurchasesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get purchaseNo => $composableBuilder(
    column: $table.purchaseNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get supplierId => $composableBuilder(
    column: $table.supplierId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get supplierName => $composableBuilder(
    column: $table.supplierName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get supplierInvoiceNo => $composableBuilder(
    column: $table.supplierInvoiceNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get paymentMethod => $composableBuilder(
    column: $table.paymentMethod,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get subTotal => $composableBuilder(
    column: $table.subTotal,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get discount => $composableBuilder(
    column: $table.discount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get tax => $composableBuilder(
    column: $table.tax,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get total => $composableBuilder(
    column: $table.total,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lineCount => $composableBuilder(
    column: $table.lineCount,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PurchasesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PurchasesTable> {
  $$PurchasesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<int> get deviceSeq =>
      $composableBuilder(column: $table.deviceSeq, builder: (column) => column);

  GeneratedColumn<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => column,
  );

  GeneratedColumn<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  GeneratedColumn<String> get purchaseNo => $composableBuilder(
    column: $table.purchaseNo,
    builder: (column) => column,
  );

  GeneratedColumn<String> get supplierId => $composableBuilder(
    column: $table.supplierId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get supplierName => $composableBuilder(
    column: $table.supplierName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get supplierInvoiceNo => $composableBuilder(
    column: $table.supplierInvoiceNo,
    builder: (column) => column,
  );

  GeneratedColumn<String> get paymentMethod => $composableBuilder(
    column: $table.paymentMethod,
    builder: (column) => column,
  );

  GeneratedColumn<int> get subTotal =>
      $composableBuilder(column: $table.subTotal, builder: (column) => column);

  GeneratedColumn<int> get discount =>
      $composableBuilder(column: $table.discount, builder: (column) => column);

  GeneratedColumn<int> get tax =>
      $composableBuilder(column: $table.tax, builder: (column) => column);

  GeneratedColumn<int> get total =>
      $composableBuilder(column: $table.total, builder: (column) => column);

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get linesJson =>
      $composableBuilder(column: $table.linesJson, builder: (column) => column);

  GeneratedColumn<int> get lineCount =>
      $composableBuilder(column: $table.lineCount, builder: (column) => column);
}

class $$PurchasesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PurchasesTable,
          PurchaseRow,
          $$PurchasesTableFilterComposer,
          $$PurchasesTableOrderingComposer,
          $$PurchasesTableAnnotationComposer,
          $$PurchasesTableCreateCompanionBuilder,
          $$PurchasesTableUpdateCompanionBuilder,
          (
            PurchaseRow,
            BaseReferences<_$AppDatabase, $PurchasesTable, PurchaseRow>,
          ),
          PurchaseRow,
          PrefetchHooks Function()
        > {
  $$PurchasesTableTableManager(_$AppDatabase db, $PurchasesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PurchasesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PurchasesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PurchasesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<int> deviceSeq = const Value.absent(),
                Value<int> deviceTime = const Value.absent(),
                Value<String> businessDay = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<String> payloadHash = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                Value<String> purchaseNo = const Value.absent(),
                Value<String?> supplierId = const Value.absent(),
                Value<String> supplierName = const Value.absent(),
                Value<String?> supplierInvoiceNo = const Value.absent(),
                Value<String> paymentMethod = const Value.absent(),
                Value<int> subTotal = const Value.absent(),
                Value<int> discount = const Value.absent(),
                Value<int> tax = const Value.absent(),
                Value<int> total = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String> linesJson = const Value.absent(),
                Value<int> lineCount = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PurchasesCompanion(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                purchaseNo: purchaseNo,
                supplierId: supplierId,
                supplierName: supplierName,
                supplierInvoiceNo: supplierInvoiceNo,
                paymentMethod: paymentMethod,
                subTotal: subTotal,
                discount: discount,
                tax: tax,
                total: total,
                notes: notes,
                linesJson: linesJson,
                lineCount: lineCount,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                required String deviceId,
                required int deviceSeq,
                required int deviceTime,
                required String businessDay,
                required String createdBy,
                required String payloadHash,
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                required String purchaseNo,
                Value<String?> supplierId = const Value.absent(),
                required String supplierName,
                Value<String?> supplierInvoiceNo = const Value.absent(),
                Value<String> paymentMethod = const Value.absent(),
                required int subTotal,
                Value<int> discount = const Value.absent(),
                Value<int> tax = const Value.absent(),
                required int total,
                Value<String?> notes = const Value.absent(),
                required String linesJson,
                required int lineCount,
                Value<int> rowid = const Value.absent(),
              }) => PurchasesCompanion.insert(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                purchaseNo: purchaseNo,
                supplierId: supplierId,
                supplierName: supplierName,
                supplierInvoiceNo: supplierInvoiceNo,
                paymentMethod: paymentMethod,
                subTotal: subTotal,
                discount: discount,
                tax: tax,
                total: total,
                notes: notes,
                linesJson: linesJson,
                lineCount: lineCount,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PurchasesTable, PurchaseRow>(table),
                  BaseReferences<_$AppDatabase, $PurchasesTable, PurchaseRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PurchasesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PurchasesTable,
      PurchaseRow,
      $$PurchasesTableFilterComposer,
      $$PurchasesTableOrderingComposer,
      $$PurchasesTableAnnotationComposer,
      $$PurchasesTableCreateCompanionBuilder,
      $$PurchasesTableUpdateCompanionBuilder,
      (
        PurchaseRow,
        BaseReferences<_$AppDatabase, $PurchasesTable, PurchaseRow>,
      ),
      PurchaseRow,
      PrefetchHooks Function()
    >;
typedef $$PurchaseDraftsTableCreateCompanionBuilder =
    PurchaseDraftsCompanion Function({
      required String id,
      required String branchId,
      Value<String?> supplierId,
      Value<String> supplierName,
      Value<String?> supplierInvoiceNo,
      Value<String> paymentMethod,
      Value<int> invoiceDiscount,
      Value<String?> notes,
      required String createdBy,
      required int createdAt,
      required int updatedAt,
      Value<String> linesJson,
      Value<int> rowid,
    });
typedef $$PurchaseDraftsTableUpdateCompanionBuilder =
    PurchaseDraftsCompanion Function({
      Value<String> id,
      Value<String> branchId,
      Value<String?> supplierId,
      Value<String> supplierName,
      Value<String?> supplierInvoiceNo,
      Value<String> paymentMethod,
      Value<int> invoiceDiscount,
      Value<String?> notes,
      Value<String> createdBy,
      Value<int> createdAt,
      Value<int> updatedAt,
      Value<String> linesJson,
      Value<int> rowid,
    });

class $$PurchaseDraftsTableFilterComposer
    extends Composer<_$AppDatabase, $PurchaseDraftsTable> {
  $$PurchaseDraftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get supplierId => $composableBuilder(
    column: $table.supplierId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get supplierName => $composableBuilder(
    column: $table.supplierName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get supplierInvoiceNo => $composableBuilder(
    column: $table.supplierInvoiceNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get paymentMethod => $composableBuilder(
    column: $table.paymentMethod,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get invoiceDiscount => $composableBuilder(
    column: $table.invoiceDiscount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PurchaseDraftsTableOrderingComposer
    extends Composer<_$AppDatabase, $PurchaseDraftsTable> {
  $$PurchaseDraftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get supplierId => $composableBuilder(
    column: $table.supplierId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get supplierName => $composableBuilder(
    column: $table.supplierName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get supplierInvoiceNo => $composableBuilder(
    column: $table.supplierInvoiceNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get paymentMethod => $composableBuilder(
    column: $table.paymentMethod,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get invoiceDiscount => $composableBuilder(
    column: $table.invoiceDiscount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PurchaseDraftsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PurchaseDraftsTable> {
  $$PurchaseDraftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get supplierId => $composableBuilder(
    column: $table.supplierId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get supplierName => $composableBuilder(
    column: $table.supplierName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get supplierInvoiceNo => $composableBuilder(
    column: $table.supplierInvoiceNo,
    builder: (column) => column,
  );

  GeneratedColumn<String> get paymentMethod => $composableBuilder(
    column: $table.paymentMethod,
    builder: (column) => column,
  );

  GeneratedColumn<int> get invoiceDiscount => $composableBuilder(
    column: $table.invoiceDiscount,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get linesJson =>
      $composableBuilder(column: $table.linesJson, builder: (column) => column);
}

class $$PurchaseDraftsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PurchaseDraftsTable,
          PurchaseDraftRow,
          $$PurchaseDraftsTableFilterComposer,
          $$PurchaseDraftsTableOrderingComposer,
          $$PurchaseDraftsTableAnnotationComposer,
          $$PurchaseDraftsTableCreateCompanionBuilder,
          $$PurchaseDraftsTableUpdateCompanionBuilder,
          (
            PurchaseDraftRow,
            BaseReferences<
              _$AppDatabase,
              $PurchaseDraftsTable,
              PurchaseDraftRow
            >,
          ),
          PurchaseDraftRow,
          PrefetchHooks Function()
        > {
  $$PurchaseDraftsTableTableManager(
    _$AppDatabase db,
    $PurchaseDraftsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PurchaseDraftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PurchaseDraftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PurchaseDraftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String?> supplierId = const Value.absent(),
                Value<String> supplierName = const Value.absent(),
                Value<String?> supplierInvoiceNo = const Value.absent(),
                Value<String> paymentMethod = const Value.absent(),
                Value<int> invoiceDiscount = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<String> linesJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PurchaseDraftsCompanion(
                id: id,
                branchId: branchId,
                supplierId: supplierId,
                supplierName: supplierName,
                supplierInvoiceNo: supplierInvoiceNo,
                paymentMethod: paymentMethod,
                invoiceDiscount: invoiceDiscount,
                notes: notes,
                createdBy: createdBy,
                createdAt: createdAt,
                updatedAt: updatedAt,
                linesJson: linesJson,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                Value<String?> supplierId = const Value.absent(),
                Value<String> supplierName = const Value.absent(),
                Value<String?> supplierInvoiceNo = const Value.absent(),
                Value<String> paymentMethod = const Value.absent(),
                Value<int> invoiceDiscount = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                required String createdBy,
                required int createdAt,
                required int updatedAt,
                Value<String> linesJson = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PurchaseDraftsCompanion.insert(
                id: id,
                branchId: branchId,
                supplierId: supplierId,
                supplierName: supplierName,
                supplierInvoiceNo: supplierInvoiceNo,
                paymentMethod: paymentMethod,
                invoiceDiscount: invoiceDiscount,
                notes: notes,
                createdBy: createdBy,
                createdAt: createdAt,
                updatedAt: updatedAt,
                linesJson: linesJson,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PurchaseDraftsTable, PurchaseDraftRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PurchaseDraftsTable,
                    PurchaseDraftRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PurchaseDraftsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PurchaseDraftsTable,
      PurchaseDraftRow,
      $$PurchaseDraftsTableFilterComposer,
      $$PurchaseDraftsTableOrderingComposer,
      $$PurchaseDraftsTableAnnotationComposer,
      $$PurchaseDraftsTableCreateCompanionBuilder,
      $$PurchaseDraftsTableUpdateCompanionBuilder,
      (
        PurchaseDraftRow,
        BaseReferences<_$AppDatabase, $PurchaseDraftsTable, PurchaseDraftRow>,
      ),
      PurchaseDraftRow,
      PrefetchHooks Function()
    >;
typedef $$PurchaseVoidsTableCreateCompanionBuilder =
    PurchaseVoidsCompanion Function({
      required String id,
      required String branchId,
      required String deviceId,
      required int deviceSeq,
      required int deviceTime,
      required String businessDay,
      required String createdBy,
      required String payloadHash,
      Value<String> syncStatus,
      Value<int?> syncedAt,
      required String purchaseId,
      required String purchaseNo,
      Value<String?> supplierId,
      required String supplierName,
      required String reason,
      required int total,
      required String linesJson,
      required int lineCount,
      Value<int> rowid,
    });
typedef $$PurchaseVoidsTableUpdateCompanionBuilder =
    PurchaseVoidsCompanion Function({
      Value<String> id,
      Value<String> branchId,
      Value<String> deviceId,
      Value<int> deviceSeq,
      Value<int> deviceTime,
      Value<String> businessDay,
      Value<String> createdBy,
      Value<String> payloadHash,
      Value<String> syncStatus,
      Value<int?> syncedAt,
      Value<String> purchaseId,
      Value<String> purchaseNo,
      Value<String?> supplierId,
      Value<String> supplierName,
      Value<String> reason,
      Value<int> total,
      Value<String> linesJson,
      Value<int> lineCount,
      Value<int> rowid,
    });

class $$PurchaseVoidsTableFilterComposer
    extends Composer<_$AppDatabase, $PurchaseVoidsTable> {
  $$PurchaseVoidsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get purchaseId => $composableBuilder(
    column: $table.purchaseId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get purchaseNo => $composableBuilder(
    column: $table.purchaseNo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get supplierId => $composableBuilder(
    column: $table.supplierId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get supplierName => $composableBuilder(
    column: $table.supplierName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get total => $composableBuilder(
    column: $table.total,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lineCount => $composableBuilder(
    column: $table.lineCount,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PurchaseVoidsTableOrderingComposer
    extends Composer<_$AppDatabase, $PurchaseVoidsTable> {
  $$PurchaseVoidsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get branchId => $composableBuilder(
    column: $table.branchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceSeq => $composableBuilder(
    column: $table.deviceSeq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get syncedAt => $composableBuilder(
    column: $table.syncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get purchaseId => $composableBuilder(
    column: $table.purchaseId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get purchaseNo => $composableBuilder(
    column: $table.purchaseNo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get supplierId => $composableBuilder(
    column: $table.supplierId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get supplierName => $composableBuilder(
    column: $table.supplierName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get total => $composableBuilder(
    column: $table.total,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lineCount => $composableBuilder(
    column: $table.lineCount,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PurchaseVoidsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PurchaseVoidsTable> {
  $$PurchaseVoidsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get branchId =>
      $composableBuilder(column: $table.branchId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<int> get deviceSeq =>
      $composableBuilder(column: $table.deviceSeq, builder: (column) => column);

  GeneratedColumn<int> get deviceTime => $composableBuilder(
    column: $table.deviceTime,
    builder: (column) => column,
  );

  GeneratedColumn<String> get businessDay => $composableBuilder(
    column: $table.businessDay,
    builder: (column) => column,
  );

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get syncedAt =>
      $composableBuilder(column: $table.syncedAt, builder: (column) => column);

  GeneratedColumn<String> get purchaseId => $composableBuilder(
    column: $table.purchaseId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get purchaseNo => $composableBuilder(
    column: $table.purchaseNo,
    builder: (column) => column,
  );

  GeneratedColumn<String> get supplierId => $composableBuilder(
    column: $table.supplierId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get supplierName => $composableBuilder(
    column: $table.supplierName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reason =>
      $composableBuilder(column: $table.reason, builder: (column) => column);

  GeneratedColumn<int> get total =>
      $composableBuilder(column: $table.total, builder: (column) => column);

  GeneratedColumn<String> get linesJson =>
      $composableBuilder(column: $table.linesJson, builder: (column) => column);

  GeneratedColumn<int> get lineCount =>
      $composableBuilder(column: $table.lineCount, builder: (column) => column);
}

class $$PurchaseVoidsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PurchaseVoidsTable,
          PurchaseVoidRow,
          $$PurchaseVoidsTableFilterComposer,
          $$PurchaseVoidsTableOrderingComposer,
          $$PurchaseVoidsTableAnnotationComposer,
          $$PurchaseVoidsTableCreateCompanionBuilder,
          $$PurchaseVoidsTableUpdateCompanionBuilder,
          (
            PurchaseVoidRow,
            BaseReferences<_$AppDatabase, $PurchaseVoidsTable, PurchaseVoidRow>,
          ),
          PurchaseVoidRow,
          PrefetchHooks Function()
        > {
  $$PurchaseVoidsTableTableManager(_$AppDatabase db, $PurchaseVoidsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PurchaseVoidsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PurchaseVoidsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PurchaseVoidsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> branchId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<int> deviceSeq = const Value.absent(),
                Value<int> deviceTime = const Value.absent(),
                Value<String> businessDay = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<String> payloadHash = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                Value<String> purchaseId = const Value.absent(),
                Value<String> purchaseNo = const Value.absent(),
                Value<String?> supplierId = const Value.absent(),
                Value<String> supplierName = const Value.absent(),
                Value<String> reason = const Value.absent(),
                Value<int> total = const Value.absent(),
                Value<String> linesJson = const Value.absent(),
                Value<int> lineCount = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PurchaseVoidsCompanion(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                purchaseId: purchaseId,
                purchaseNo: purchaseNo,
                supplierId: supplierId,
                supplierName: supplierName,
                reason: reason,
                total: total,
                linesJson: linesJson,
                lineCount: lineCount,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String branchId,
                required String deviceId,
                required int deviceSeq,
                required int deviceTime,
                required String businessDay,
                required String createdBy,
                required String payloadHash,
                Value<String> syncStatus = const Value.absent(),
                Value<int?> syncedAt = const Value.absent(),
                required String purchaseId,
                required String purchaseNo,
                Value<String?> supplierId = const Value.absent(),
                required String supplierName,
                required String reason,
                required int total,
                required String linesJson,
                required int lineCount,
                Value<int> rowid = const Value.absent(),
              }) => PurchaseVoidsCompanion.insert(
                id: id,
                branchId: branchId,
                deviceId: deviceId,
                deviceSeq: deviceSeq,
                deviceTime: deviceTime,
                businessDay: businessDay,
                createdBy: createdBy,
                payloadHash: payloadHash,
                syncStatus: syncStatus,
                syncedAt: syncedAt,
                purchaseId: purchaseId,
                purchaseNo: purchaseNo,
                supplierId: supplierId,
                supplierName: supplierName,
                reason: reason,
                total: total,
                linesJson: linesJson,
                lineCount: lineCount,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PurchaseVoidsTable, PurchaseVoidRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PurchaseVoidsTable,
                    PurchaseVoidRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PurchaseVoidsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PurchaseVoidsTable,
      PurchaseVoidRow,
      $$PurchaseVoidsTableFilterComposer,
      $$PurchaseVoidsTableOrderingComposer,
      $$PurchaseVoidsTableAnnotationComposer,
      $$PurchaseVoidsTableCreateCompanionBuilder,
      $$PurchaseVoidsTableUpdateCompanionBuilder,
      (
        PurchaseVoidRow,
        BaseReferences<_$AppDatabase, $PurchaseVoidsTable, PurchaseVoidRow>,
      ),
      PurchaseVoidRow,
      PrefetchHooks Function()
    >;
typedef $$SyncOutboxTableCreateCompanionBuilder = SyncOutboxCompanion Function({
  Value<int> seq,
  required String docType,
  required String collection,
  required String docId,
  required String payloadJson,
  required String payloadHash,
  required String prevHash,
  Value<String> status,
  Value<int> attempts,
  Value<int?> nextAttemptAt,
  Value<String?> lastError,
  required int createdAt,
  Value<int?> ackedAt,
});
typedef $$SyncOutboxTableUpdateCompanionBuilder = SyncOutboxCompanion Function({
  Value<int> seq,
  Value<String> docType,
  Value<String> collection,
  Value<String> docId,
  Value<String> payloadJson,
  Value<String> payloadHash,
  Value<String> prevHash,
  Value<String> status,
  Value<int> attempts,
  Value<int?> nextAttemptAt,
  Value<String?> lastError,
  Value<int> createdAt,
  Value<int?> ackedAt,
});

class $$SyncOutboxTableFilterComposer
    extends Composer<_$AppDatabase, $SyncOutboxTable> {
  $$SyncOutboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get docType => $composableBuilder(
    column: $table.docType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get collection => $composableBuilder(
    column: $table.collection,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get docId => $composableBuilder(
    column: $table.docId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get prevHash => $composableBuilder(
    column: $table.prevHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get ackedAt => $composableBuilder(
    column: $table.ackedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncOutboxTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncOutboxTable> {
  $$SyncOutboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get docType => $composableBuilder(
    column: $table.docType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get collection => $composableBuilder(
    column: $table.collection,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get docId => $composableBuilder(
    column: $table.docId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get prevHash => $composableBuilder(
    column: $table.prevHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get ackedAt => $composableBuilder(
    column: $table.ackedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncOutboxTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncOutboxTable> {
  $$SyncOutboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get seq =>
      $composableBuilder(column: $table.seq, builder: (column) => column);

  GeneratedColumn<String> get docType =>
      $composableBuilder(column: $table.docType, builder: (column) => column);

  GeneratedColumn<String> get collection => $composableBuilder(
    column: $table.collection,
    builder: (column) => column,
  );

  GeneratedColumn<String> get docId =>
      $composableBuilder(column: $table.docId, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payloadHash => $composableBuilder(
    column: $table.payloadHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get prevHash =>
      $composableBuilder(column: $table.prevHash, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<int> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get ackedAt =>
      $composableBuilder(column: $table.ackedAt, builder: (column) => column);
}

class $$SyncOutboxTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncOutboxTable,
          OutboxRow,
          $$SyncOutboxTableFilterComposer,
          $$SyncOutboxTableOrderingComposer,
          $$SyncOutboxTableAnnotationComposer,
          $$SyncOutboxTableCreateCompanionBuilder,
          $$SyncOutboxTableUpdateCompanionBuilder,
          (
            OutboxRow,
            BaseReferences<_$AppDatabase, $SyncOutboxTable, OutboxRow>,
          ),
          OutboxRow,
          PrefetchHooks Function()
        > {
  $$SyncOutboxTableTableManager(_$AppDatabase db, $SyncOutboxTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncOutboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncOutboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncOutboxTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> seq = const Value.absent(),
                Value<String> docType = const Value.absent(),
                Value<String> collection = const Value.absent(),
                Value<String> docId = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<String> payloadHash = const Value.absent(),
                Value<String> prevHash = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<int?> nextAttemptAt = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int?> ackedAt = const Value.absent(),
              }) => SyncOutboxCompanion(
                seq: seq,
                docType: docType,
                collection: collection,
                docId: docId,
                payloadJson: payloadJson,
                payloadHash: payloadHash,
                prevHash: prevHash,
                status: status,
                attempts: attempts,
                nextAttemptAt: nextAttemptAt,
                lastError: lastError,
                createdAt: createdAt,
                ackedAt: ackedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> seq = const Value.absent(),
                required String docType,
                required String collection,
                required String docId,
                required String payloadJson,
                required String payloadHash,
                required String prevHash,
                Value<String> status = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<int?> nextAttemptAt = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                required int createdAt,
                Value<int?> ackedAt = const Value.absent(),
              }) => SyncOutboxCompanion.insert(
                seq: seq,
                docType: docType,
                collection: collection,
                docId: docId,
                payloadJson: payloadJson,
                payloadHash: payloadHash,
                prevHash: prevHash,
                status: status,
                attempts: attempts,
                nextAttemptAt: nextAttemptAt,
                lastError: lastError,
                createdAt: createdAt,
                ackedAt: ackedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncOutboxTable, OutboxRow>(table),
                  BaseReferences<_$AppDatabase, $SyncOutboxTable, OutboxRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncOutboxTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncOutboxTable,
      OutboxRow,
      $$SyncOutboxTableFilterComposer,
      $$SyncOutboxTableOrderingComposer,
      $$SyncOutboxTableAnnotationComposer,
      $$SyncOutboxTableCreateCompanionBuilder,
      $$SyncOutboxTableUpdateCompanionBuilder,
      (OutboxRow, BaseReferences<_$AppDatabase, $SyncOutboxTable, OutboxRow>),
      OutboxRow,
      PrefetchHooks Function()
    >;
typedef $$SyncCursorsTableCreateCompanionBuilder =
    SyncCursorsCompanion Function({
      required String collection,
      Value<int> updatedAt,
      Value<String> docId,
      Value<int> rowid,
    });
typedef $$SyncCursorsTableUpdateCompanionBuilder =
    SyncCursorsCompanion Function({
      Value<String> collection,
      Value<int> updatedAt,
      Value<String> docId,
      Value<int> rowid,
    });

class $$SyncCursorsTableFilterComposer
    extends Composer<_$AppDatabase, $SyncCursorsTable> {
  $$SyncCursorsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get collection => $composableBuilder(
    column: $table.collection,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get docId => $composableBuilder(
    column: $table.docId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncCursorsTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncCursorsTable> {
  $$SyncCursorsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get collection => $composableBuilder(
    column: $table.collection,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get docId => $composableBuilder(
    column: $table.docId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncCursorsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncCursorsTable> {
  $$SyncCursorsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get collection => $composableBuilder(
    column: $table.collection,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get docId =>
      $composableBuilder(column: $table.docId, builder: (column) => column);
}

class $$SyncCursorsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncCursorsTable,
          SyncCursorRow,
          $$SyncCursorsTableFilterComposer,
          $$SyncCursorsTableOrderingComposer,
          $$SyncCursorsTableAnnotationComposer,
          $$SyncCursorsTableCreateCompanionBuilder,
          $$SyncCursorsTableUpdateCompanionBuilder,
          (
            SyncCursorRow,
            BaseReferences<_$AppDatabase, $SyncCursorsTable, SyncCursorRow>,
          ),
          SyncCursorRow,
          PrefetchHooks Function()
        > {
  $$SyncCursorsTableTableManager(_$AppDatabase db, $SyncCursorsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncCursorsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncCursorsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncCursorsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> collection = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<String> docId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncCursorsCompanion(
                collection: collection,
                updatedAt: updatedAt,
                docId: docId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String collection,
                Value<int> updatedAt = const Value.absent(),
                Value<String> docId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncCursorsCompanion.insert(
                collection: collection,
                updatedAt: updatedAt,
                docId: docId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncCursorsTable, SyncCursorRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $SyncCursorsTable,
                    SyncCursorRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncCursorsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncCursorsTable,
      SyncCursorRow,
      $$SyncCursorsTableFilterComposer,
      $$SyncCursorsTableOrderingComposer,
      $$SyncCursorsTableAnnotationComposer,
      $$SyncCursorsTableCreateCompanionBuilder,
      $$SyncCursorsTableUpdateCompanionBuilder,
      (
        SyncCursorRow,
        BaseReferences<_$AppDatabase, $SyncCursorsTable, SyncCursorRow>,
      ),
      SyncCursorRow,
      PrefetchHooks Function()
    >;
typedef $$SyncStateTableCreateCompanionBuilder = SyncStateCompanion Function({
  required String key,
  required String value,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$SyncStateTableUpdateCompanionBuilder = SyncStateCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$SyncStateTableFilterComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncStateTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncStateTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncStateTable> {
  $$SyncStateTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$SyncStateTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncStateTable,
          SyncStateRow,
          $$SyncStateTableFilterComposer,
          $$SyncStateTableOrderingComposer,
          $$SyncStateTableAnnotationComposer,
          $$SyncStateTableCreateCompanionBuilder,
          $$SyncStateTableUpdateCompanionBuilder,
          (
            SyncStateRow,
            BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateRow>,
          ),
          SyncStateRow,
          PrefetchHooks Function()
        > {
  $$SyncStateTableTableManager(_$AppDatabase db, $SyncStateTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncStateTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncStateTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncStateTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncStateCompanion(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => SyncStateCompanion.insert(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncStateTable, SyncStateRow>(table),
                  BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncStateTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncStateTable,
      SyncStateRow,
      $$SyncStateTableFilterComposer,
      $$SyncStateTableOrderingComposer,
      $$SyncStateTableAnnotationComposer,
      $$SyncStateTableCreateCompanionBuilder,
      $$SyncStateTableUpdateCompanionBuilder,
      (
        SyncStateRow,
        BaseReferences<_$AppDatabase, $SyncStateTable, SyncStateRow>,
      ),
      SyncStateRow,
      PrefetchHooks Function()
    >;
typedef $$LocalSettingsTableCreateCompanionBuilder =
    LocalSettingsCompanion Function({
      required String key,
      required String value,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$LocalSettingsTableUpdateCompanionBuilder =
    LocalSettingsCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$LocalSettingsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalSettingsTable> {
  $$LocalSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalSettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalSettingsTable> {
  $$LocalSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalSettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalSettingsTable> {
  $$LocalSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$LocalSettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalSettingsTable,
          LocalSettingRow,
          $$LocalSettingsTableFilterComposer,
          $$LocalSettingsTableOrderingComposer,
          $$LocalSettingsTableAnnotationComposer,
          $$LocalSettingsTableCreateCompanionBuilder,
          $$LocalSettingsTableUpdateCompanionBuilder,
          (
            LocalSettingRow,
            BaseReferences<_$AppDatabase, $LocalSettingsTable, LocalSettingRow>,
          ),
          LocalSettingRow,
          PrefetchHooks Function()
        > {
  $$LocalSettingsTableTableManager(_$AppDatabase db, $LocalSettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalSettingsCompanion(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => LocalSettingsCompanion.insert(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalSettingsTable, LocalSettingRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalSettingsTable,
                    LocalSettingRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalSettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalSettingsTable,
      LocalSettingRow,
      $$LocalSettingsTableFilterComposer,
      $$LocalSettingsTableOrderingComposer,
      $$LocalSettingsTableAnnotationComposer,
      $$LocalSettingsTableCreateCompanionBuilder,
      $$LocalSettingsTableUpdateCompanionBuilder,
      (
        LocalSettingRow,
        BaseReferences<_$AppDatabase, $LocalSettingsTable, LocalSettingRow>,
      ),
      LocalSettingRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $ProductsFtsTableManager get productsFts =>
      $ProductsFtsTableManager(_db, _db.productsFts);
  $$CompanyTableTableManager get company =>
      $$CompanyTableTableManager(_db, _db.company);
  $$BranchesTableTableManager get branches =>
      $$BranchesTableTableManager(_db, _db.branches);
  $$RolesTableTableManager get roles =>
      $$RolesTableTableManager(_db, _db.roles);
  $$MembersTableTableManager get members =>
      $$MembersTableTableManager(_db, _db.members);
  $$PinLockoutsTableTableManager get pinLockouts =>
      $$PinLockoutsTableTableManager(_db, _db.pinLockouts);
  $$SensitiveAuditLogsTableTableManager get sensitiveAuditLogs =>
      $$SensitiveAuditLogsTableTableManager(_db, _db.sensitiveAuditLogs);
  $$CategoriesTableTableManager get categories =>
      $$CategoriesTableTableManager(_db, _db.categories);
  $$UnitsTableTableManager get units =>
      $$UnitsTableTableManager(_db, _db.units);
  $$ProductsTableTableManager get products =>
      $$ProductsTableTableManager(_db, _db.products);
  $$ProductUnitsTableTableManager get productUnits =>
      $$ProductUnitsTableTableManager(_db, _db.productUnits);
  $$ProductBarcodesTableTableManager get productBarcodes =>
      $$ProductBarcodesTableTableManager(_db, _db.productBarcodes);
  $$ProductBranchPricesTableTableManager get productBranchPrices =>
      $$ProductBranchPricesTableTableManager(_db, _db.productBranchPrices);
  $$CustomersTableTableManager get customers =>
      $$CustomersTableTableManager(_db, _db.customers);
  $$SuppliersTableTableManager get suppliers =>
      $$SuppliersTableTableManager(_db, _db.suppliers);
  $$PartyBalancesTableTableManager get partyBalances =>
      $$PartyBalancesTableTableManager(_db, _db.partyBalances);
  $$StockSnapshotTableTableManager get stockSnapshot =>
      $$StockSnapshotTableTableManager(_db, _db.stockSnapshot);
  $$LocalStockMovementsTableTableManager get localStockMovements =>
      $$LocalStockMovementsTableTableManager(_db, _db.localStockMovements);
  $$OpeningBalancesTableTableManager get openingBalances =>
      $$OpeningBalancesTableTableManager(_db, _db.openingBalances);
  $$StockCountsTableTableManager get stockCounts =>
      $$StockCountsTableTableManager(_db, _db.stockCounts);
  $$StockWasteTableTableManager get stockWaste =>
      $$StockWasteTableTableManager(_db, _db.stockWaste);
  $$StockCountDraftsTableTableManager get stockCountDrafts =>
      $$StockCountDraftsTableTableManager(_db, _db.stockCountDrafts);
  $$StockAlertsTableTableManager get stockAlerts =>
      $$StockAlertsTableTableManager(_db, _db.stockAlerts);
  $$PurchasesTableTableManager get purchases =>
      $$PurchasesTableTableManager(_db, _db.purchases);
  $$PurchaseDraftsTableTableManager get purchaseDrafts =>
      $$PurchaseDraftsTableTableManager(_db, _db.purchaseDrafts);
  $$PurchaseVoidsTableTableManager get purchaseVoids =>
      $$PurchaseVoidsTableTableManager(_db, _db.purchaseVoids);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db, _db.syncOutbox);
  $$SyncCursorsTableTableManager get syncCursors =>
      $$SyncCursorsTableTableManager(_db, _db.syncCursors);
  $$SyncStateTableTableManager get syncState =>
      $$SyncStateTableTableManager(_db, _db.syncState);
  $$LocalSettingsTableTableManager get localSettings =>
      $$LocalSettingsTableTableManager(_db, _db.localSettings);
}
