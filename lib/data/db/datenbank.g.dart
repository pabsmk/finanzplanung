// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'datenbank.dart';

// ignore_for_file: type=lint
class $EinnahmenTable extends Einnahmen
    with TableInfo<$EinnahmenTable, EinnahmeZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $EinnahmenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _bezeichnungMeta = const VerificationMeta(
    'bezeichnung',
  );
  @override
  late final GeneratedColumn<String> bezeichnung = GeneratedColumn<String>(
    'bezeichnung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kategorieMeta = const VerificationMeta(
    'kategorie',
  );
  @override
  late final GeneratedColumn<String> kategorie = GeneratedColumn<String>(
    'kategorie',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _betragMeta = const VerificationMeta('betrag');
  @override
  late final GeneratedColumn<double> betrag = GeneratedColumn<double>(
    'betrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _intervallMeta = const VerificationMeta(
    'intervall',
  );
  @override
  late final GeneratedColumn<String> intervall = GeneratedColumn<String>(
    'intervall',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> beginn =
      GeneratedColumn<String>(
        'beginn',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($EinnahmenTable.$converterbeginnn);
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> ende =
      GeneratedColumn<String>(
        'ende',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($EinnahmenTable.$converterenden);
  static const VerificationMeta _notizMeta = const VerificationMeta('notiz');
  @override
  late final GeneratedColumn<String> notiz = GeneratedColumn<String>(
    'notiz',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bezeichnung,
    kategorie,
    betrag,
    intervall,
    beginn,
    ende,
    notiz,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'einnahmen';
  @override
  VerificationContext validateIntegrity(
    Insertable<EinnahmeZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('bezeichnung')) {
      context.handle(
        _bezeichnungMeta,
        bezeichnung.isAcceptableOrUnknown(
          data['bezeichnung']!,
          _bezeichnungMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bezeichnungMeta);
    }
    if (data.containsKey('kategorie')) {
      context.handle(
        _kategorieMeta,
        kategorie.isAcceptableOrUnknown(data['kategorie']!, _kategorieMeta),
      );
    } else if (isInserting) {
      context.missing(_kategorieMeta);
    }
    if (data.containsKey('betrag')) {
      context.handle(
        _betragMeta,
        betrag.isAcceptableOrUnknown(data['betrag']!, _betragMeta),
      );
    } else if (isInserting) {
      context.missing(_betragMeta);
    }
    if (data.containsKey('intervall')) {
      context.handle(
        _intervallMeta,
        intervall.isAcceptableOrUnknown(data['intervall']!, _intervallMeta),
      );
    } else if (isInserting) {
      context.missing(_intervallMeta);
    }
    if (data.containsKey('notiz')) {
      context.handle(
        _notizMeta,
        notiz.isAcceptableOrUnknown(data['notiz']!, _notizMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  EinnahmeZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return EinnahmeZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      bezeichnung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bezeichnung'],
      )!,
      kategorie: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kategorie'],
      )!,
      betrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betrag'],
      )!,
      intervall: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}intervall'],
      )!,
      beginn: $EinnahmenTable.$converterbeginnn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}beginn'],
        ),
      ),
      ende: $EinnahmenTable.$converterenden.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}ende'],
        ),
      ),
      notiz: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notiz'],
      )!,
    );
  }

  @override
  $EinnahmenTable createAlias(String alias) {
    return $EinnahmenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterbeginn =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterbeginnn =
      NullAwareTypeConverter.wrap($converterbeginn);
  static TypeConverter<DateTime, String> $converterende =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterenden =
      NullAwareTypeConverter.wrap($converterende);
}

class EinnahmeZeile extends DataClass implements Insertable<EinnahmeZeile> {
  final int id;
  final String bezeichnung;
  final String kategorie;
  final double betrag;
  final String intervall;
  final DateTime? beginn;
  final DateTime? ende;
  final String notiz;
  const EinnahmeZeile({
    required this.id,
    required this.bezeichnung,
    required this.kategorie,
    required this.betrag,
    required this.intervall,
    this.beginn,
    this.ende,
    required this.notiz,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['bezeichnung'] = Variable<String>(bezeichnung);
    map['kategorie'] = Variable<String>(kategorie);
    map['betrag'] = Variable<double>(betrag);
    map['intervall'] = Variable<String>(intervall);
    if (!nullToAbsent || beginn != null) {
      map['beginn'] = Variable<String>(
        $EinnahmenTable.$converterbeginnn.toSql(beginn),
      );
    }
    if (!nullToAbsent || ende != null) {
      map['ende'] = Variable<String>(
        $EinnahmenTable.$converterenden.toSql(ende),
      );
    }
    map['notiz'] = Variable<String>(notiz);
    return map;
  }

  EinnahmenCompanion toCompanion(bool nullToAbsent) {
    return EinnahmenCompanion(
      id: Value(id),
      bezeichnung: Value(bezeichnung),
      kategorie: Value(kategorie),
      betrag: Value(betrag),
      intervall: Value(intervall),
      beginn: beginn == null && nullToAbsent
          ? const Value.absent()
          : Value(beginn),
      ende: ende == null && nullToAbsent ? const Value.absent() : Value(ende),
      notiz: Value(notiz),
    );
  }

  factory EinnahmeZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return EinnahmeZeile(
      id: serializer.fromJson<int>(json['id']),
      bezeichnung: serializer.fromJson<String>(json['bezeichnung']),
      kategorie: serializer.fromJson<String>(json['kategorie']),
      betrag: serializer.fromJson<double>(json['betrag']),
      intervall: serializer.fromJson<String>(json['intervall']),
      beginn: serializer.fromJson<DateTime?>(json['beginn']),
      ende: serializer.fromJson<DateTime?>(json['ende']),
      notiz: serializer.fromJson<String>(json['notiz']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'bezeichnung': serializer.toJson<String>(bezeichnung),
      'kategorie': serializer.toJson<String>(kategorie),
      'betrag': serializer.toJson<double>(betrag),
      'intervall': serializer.toJson<String>(intervall),
      'beginn': serializer.toJson<DateTime?>(beginn),
      'ende': serializer.toJson<DateTime?>(ende),
      'notiz': serializer.toJson<String>(notiz),
    };
  }

  EinnahmeZeile copyWith({
    int? id,
    String? bezeichnung,
    String? kategorie,
    double? betrag,
    String? intervall,
    Value<DateTime?> beginn = const Value.absent(),
    Value<DateTime?> ende = const Value.absent(),
    String? notiz,
  }) => EinnahmeZeile(
    id: id ?? this.id,
    bezeichnung: bezeichnung ?? this.bezeichnung,
    kategorie: kategorie ?? this.kategorie,
    betrag: betrag ?? this.betrag,
    intervall: intervall ?? this.intervall,
    beginn: beginn.present ? beginn.value : this.beginn,
    ende: ende.present ? ende.value : this.ende,
    notiz: notiz ?? this.notiz,
  );
  EinnahmeZeile copyWithCompanion(EinnahmenCompanion data) {
    return EinnahmeZeile(
      id: data.id.present ? data.id.value : this.id,
      bezeichnung: data.bezeichnung.present
          ? data.bezeichnung.value
          : this.bezeichnung,
      kategorie: data.kategorie.present ? data.kategorie.value : this.kategorie,
      betrag: data.betrag.present ? data.betrag.value : this.betrag,
      intervall: data.intervall.present ? data.intervall.value : this.intervall,
      beginn: data.beginn.present ? data.beginn.value : this.beginn,
      ende: data.ende.present ? data.ende.value : this.ende,
      notiz: data.notiz.present ? data.notiz.value : this.notiz,
    );
  }

  @override
  String toString() {
    return (StringBuffer('EinnahmeZeile(')
          ..write('id: $id, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('kategorie: $kategorie, ')
          ..write('betrag: $betrag, ')
          ..write('intervall: $intervall, ')
          ..write('beginn: $beginn, ')
          ..write('ende: $ende, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    bezeichnung,
    kategorie,
    betrag,
    intervall,
    beginn,
    ende,
    notiz,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is EinnahmeZeile &&
          other.id == this.id &&
          other.bezeichnung == this.bezeichnung &&
          other.kategorie == this.kategorie &&
          other.betrag == this.betrag &&
          other.intervall == this.intervall &&
          other.beginn == this.beginn &&
          other.ende == this.ende &&
          other.notiz == this.notiz);
}

class EinnahmenCompanion extends UpdateCompanion<EinnahmeZeile> {
  final Value<int> id;
  final Value<String> bezeichnung;
  final Value<String> kategorie;
  final Value<double> betrag;
  final Value<String> intervall;
  final Value<DateTime?> beginn;
  final Value<DateTime?> ende;
  final Value<String> notiz;
  const EinnahmenCompanion({
    this.id = const Value.absent(),
    this.bezeichnung = const Value.absent(),
    this.kategorie = const Value.absent(),
    this.betrag = const Value.absent(),
    this.intervall = const Value.absent(),
    this.beginn = const Value.absent(),
    this.ende = const Value.absent(),
    this.notiz = const Value.absent(),
  });
  EinnahmenCompanion.insert({
    this.id = const Value.absent(),
    required String bezeichnung,
    required String kategorie,
    required double betrag,
    required String intervall,
    this.beginn = const Value.absent(),
    this.ende = const Value.absent(),
    this.notiz = const Value.absent(),
  }) : bezeichnung = Value(bezeichnung),
       kategorie = Value(kategorie),
       betrag = Value(betrag),
       intervall = Value(intervall);
  static Insertable<EinnahmeZeile> custom({
    Expression<int>? id,
    Expression<String>? bezeichnung,
    Expression<String>? kategorie,
    Expression<double>? betrag,
    Expression<String>? intervall,
    Expression<String>? beginn,
    Expression<String>? ende,
    Expression<String>? notiz,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bezeichnung != null) 'bezeichnung': bezeichnung,
      if (kategorie != null) 'kategorie': kategorie,
      if (betrag != null) 'betrag': betrag,
      if (intervall != null) 'intervall': intervall,
      if (beginn != null) 'beginn': beginn,
      if (ende != null) 'ende': ende,
      if (notiz != null) 'notiz': notiz,
    });
  }

  EinnahmenCompanion copyWith({
    Value<int>? id,
    Value<String>? bezeichnung,
    Value<String>? kategorie,
    Value<double>? betrag,
    Value<String>? intervall,
    Value<DateTime?>? beginn,
    Value<DateTime?>? ende,
    Value<String>? notiz,
  }) {
    return EinnahmenCompanion(
      id: id ?? this.id,
      bezeichnung: bezeichnung ?? this.bezeichnung,
      kategorie: kategorie ?? this.kategorie,
      betrag: betrag ?? this.betrag,
      intervall: intervall ?? this.intervall,
      beginn: beginn ?? this.beginn,
      ende: ende ?? this.ende,
      notiz: notiz ?? this.notiz,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (bezeichnung.present) {
      map['bezeichnung'] = Variable<String>(bezeichnung.value);
    }
    if (kategorie.present) {
      map['kategorie'] = Variable<String>(kategorie.value);
    }
    if (betrag.present) {
      map['betrag'] = Variable<double>(betrag.value);
    }
    if (intervall.present) {
      map['intervall'] = Variable<String>(intervall.value);
    }
    if (beginn.present) {
      map['beginn'] = Variable<String>(
        $EinnahmenTable.$converterbeginnn.toSql(beginn.value),
      );
    }
    if (ende.present) {
      map['ende'] = Variable<String>(
        $EinnahmenTable.$converterenden.toSql(ende.value),
      );
    }
    if (notiz.present) {
      map['notiz'] = Variable<String>(notiz.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('EinnahmenCompanion(')
          ..write('id: $id, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('kategorie: $kategorie, ')
          ..write('betrag: $betrag, ')
          ..write('intervall: $intervall, ')
          ..write('beginn: $beginn, ')
          ..write('ende: $ende, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }
}

class $AusgabenTable extends Ausgaben
    with TableInfo<$AusgabenTable, AusgabeZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AusgabenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _bezeichnungMeta = const VerificationMeta(
    'bezeichnung',
  );
  @override
  late final GeneratedColumn<String> bezeichnung = GeneratedColumn<String>(
    'bezeichnung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kategorieMeta = const VerificationMeta(
    'kategorie',
  );
  @override
  late final GeneratedColumn<String> kategorie = GeneratedColumn<String>(
    'kategorie',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artMeta = const VerificationMeta('art');
  @override
  late final GeneratedColumn<String> art = GeneratedColumn<String>(
    'art',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _betragMeta = const VerificationMeta('betrag');
  @override
  late final GeneratedColumn<double> betrag = GeneratedColumn<double>(
    'betrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _intervallMeta = const VerificationMeta(
    'intervall',
  );
  @override
  late final GeneratedColumn<String> intervall = GeneratedColumn<String>(
    'intervall',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> beginn =
      GeneratedColumn<String>(
        'beginn',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($AusgabenTable.$converterbeginnn);
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> ende =
      GeneratedColumn<String>(
        'ende',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($AusgabenTable.$converterenden);
  static const VerificationMeta _notizMeta = const VerificationMeta('notiz');
  @override
  late final GeneratedColumn<String> notiz = GeneratedColumn<String>(
    'notiz',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bezeichnung,
    kategorie,
    art,
    betrag,
    intervall,
    beginn,
    ende,
    notiz,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ausgaben';
  @override
  VerificationContext validateIntegrity(
    Insertable<AusgabeZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('bezeichnung')) {
      context.handle(
        _bezeichnungMeta,
        bezeichnung.isAcceptableOrUnknown(
          data['bezeichnung']!,
          _bezeichnungMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bezeichnungMeta);
    }
    if (data.containsKey('kategorie')) {
      context.handle(
        _kategorieMeta,
        kategorie.isAcceptableOrUnknown(data['kategorie']!, _kategorieMeta),
      );
    } else if (isInserting) {
      context.missing(_kategorieMeta);
    }
    if (data.containsKey('art')) {
      context.handle(
        _artMeta,
        art.isAcceptableOrUnknown(data['art']!, _artMeta),
      );
    } else if (isInserting) {
      context.missing(_artMeta);
    }
    if (data.containsKey('betrag')) {
      context.handle(
        _betragMeta,
        betrag.isAcceptableOrUnknown(data['betrag']!, _betragMeta),
      );
    } else if (isInserting) {
      context.missing(_betragMeta);
    }
    if (data.containsKey('intervall')) {
      context.handle(
        _intervallMeta,
        intervall.isAcceptableOrUnknown(data['intervall']!, _intervallMeta),
      );
    } else if (isInserting) {
      context.missing(_intervallMeta);
    }
    if (data.containsKey('notiz')) {
      context.handle(
        _notizMeta,
        notiz.isAcceptableOrUnknown(data['notiz']!, _notizMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AusgabeZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AusgabeZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      bezeichnung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bezeichnung'],
      )!,
      kategorie: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kategorie'],
      )!,
      art: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}art'],
      )!,
      betrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betrag'],
      )!,
      intervall: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}intervall'],
      )!,
      beginn: $AusgabenTable.$converterbeginnn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}beginn'],
        ),
      ),
      ende: $AusgabenTable.$converterenden.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}ende'],
        ),
      ),
      notiz: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notiz'],
      )!,
    );
  }

  @override
  $AusgabenTable createAlias(String alias) {
    return $AusgabenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterbeginn =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterbeginnn =
      NullAwareTypeConverter.wrap($converterbeginn);
  static TypeConverter<DateTime, String> $converterende =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterenden =
      NullAwareTypeConverter.wrap($converterende);
}

class AusgabeZeile extends DataClass implements Insertable<AusgabeZeile> {
  final int id;
  final String bezeichnung;
  final String kategorie;

  /// „Fix“ oder „Variabel“.
  final String art;
  final double betrag;
  final String intervall;
  final DateTime? beginn;
  final DateTime? ende;
  final String notiz;
  const AusgabeZeile({
    required this.id,
    required this.bezeichnung,
    required this.kategorie,
    required this.art,
    required this.betrag,
    required this.intervall,
    this.beginn,
    this.ende,
    required this.notiz,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['bezeichnung'] = Variable<String>(bezeichnung);
    map['kategorie'] = Variable<String>(kategorie);
    map['art'] = Variable<String>(art);
    map['betrag'] = Variable<double>(betrag);
    map['intervall'] = Variable<String>(intervall);
    if (!nullToAbsent || beginn != null) {
      map['beginn'] = Variable<String>(
        $AusgabenTable.$converterbeginnn.toSql(beginn),
      );
    }
    if (!nullToAbsent || ende != null) {
      map['ende'] = Variable<String>(
        $AusgabenTable.$converterenden.toSql(ende),
      );
    }
    map['notiz'] = Variable<String>(notiz);
    return map;
  }

  AusgabenCompanion toCompanion(bool nullToAbsent) {
    return AusgabenCompanion(
      id: Value(id),
      bezeichnung: Value(bezeichnung),
      kategorie: Value(kategorie),
      art: Value(art),
      betrag: Value(betrag),
      intervall: Value(intervall),
      beginn: beginn == null && nullToAbsent
          ? const Value.absent()
          : Value(beginn),
      ende: ende == null && nullToAbsent ? const Value.absent() : Value(ende),
      notiz: Value(notiz),
    );
  }

  factory AusgabeZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AusgabeZeile(
      id: serializer.fromJson<int>(json['id']),
      bezeichnung: serializer.fromJson<String>(json['bezeichnung']),
      kategorie: serializer.fromJson<String>(json['kategorie']),
      art: serializer.fromJson<String>(json['art']),
      betrag: serializer.fromJson<double>(json['betrag']),
      intervall: serializer.fromJson<String>(json['intervall']),
      beginn: serializer.fromJson<DateTime?>(json['beginn']),
      ende: serializer.fromJson<DateTime?>(json['ende']),
      notiz: serializer.fromJson<String>(json['notiz']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'bezeichnung': serializer.toJson<String>(bezeichnung),
      'kategorie': serializer.toJson<String>(kategorie),
      'art': serializer.toJson<String>(art),
      'betrag': serializer.toJson<double>(betrag),
      'intervall': serializer.toJson<String>(intervall),
      'beginn': serializer.toJson<DateTime?>(beginn),
      'ende': serializer.toJson<DateTime?>(ende),
      'notiz': serializer.toJson<String>(notiz),
    };
  }

  AusgabeZeile copyWith({
    int? id,
    String? bezeichnung,
    String? kategorie,
    String? art,
    double? betrag,
    String? intervall,
    Value<DateTime?> beginn = const Value.absent(),
    Value<DateTime?> ende = const Value.absent(),
    String? notiz,
  }) => AusgabeZeile(
    id: id ?? this.id,
    bezeichnung: bezeichnung ?? this.bezeichnung,
    kategorie: kategorie ?? this.kategorie,
    art: art ?? this.art,
    betrag: betrag ?? this.betrag,
    intervall: intervall ?? this.intervall,
    beginn: beginn.present ? beginn.value : this.beginn,
    ende: ende.present ? ende.value : this.ende,
    notiz: notiz ?? this.notiz,
  );
  AusgabeZeile copyWithCompanion(AusgabenCompanion data) {
    return AusgabeZeile(
      id: data.id.present ? data.id.value : this.id,
      bezeichnung: data.bezeichnung.present
          ? data.bezeichnung.value
          : this.bezeichnung,
      kategorie: data.kategorie.present ? data.kategorie.value : this.kategorie,
      art: data.art.present ? data.art.value : this.art,
      betrag: data.betrag.present ? data.betrag.value : this.betrag,
      intervall: data.intervall.present ? data.intervall.value : this.intervall,
      beginn: data.beginn.present ? data.beginn.value : this.beginn,
      ende: data.ende.present ? data.ende.value : this.ende,
      notiz: data.notiz.present ? data.notiz.value : this.notiz,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AusgabeZeile(')
          ..write('id: $id, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('kategorie: $kategorie, ')
          ..write('art: $art, ')
          ..write('betrag: $betrag, ')
          ..write('intervall: $intervall, ')
          ..write('beginn: $beginn, ')
          ..write('ende: $ende, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    bezeichnung,
    kategorie,
    art,
    betrag,
    intervall,
    beginn,
    ende,
    notiz,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AusgabeZeile &&
          other.id == this.id &&
          other.bezeichnung == this.bezeichnung &&
          other.kategorie == this.kategorie &&
          other.art == this.art &&
          other.betrag == this.betrag &&
          other.intervall == this.intervall &&
          other.beginn == this.beginn &&
          other.ende == this.ende &&
          other.notiz == this.notiz);
}

class AusgabenCompanion extends UpdateCompanion<AusgabeZeile> {
  final Value<int> id;
  final Value<String> bezeichnung;
  final Value<String> kategorie;
  final Value<String> art;
  final Value<double> betrag;
  final Value<String> intervall;
  final Value<DateTime?> beginn;
  final Value<DateTime?> ende;
  final Value<String> notiz;
  const AusgabenCompanion({
    this.id = const Value.absent(),
    this.bezeichnung = const Value.absent(),
    this.kategorie = const Value.absent(),
    this.art = const Value.absent(),
    this.betrag = const Value.absent(),
    this.intervall = const Value.absent(),
    this.beginn = const Value.absent(),
    this.ende = const Value.absent(),
    this.notiz = const Value.absent(),
  });
  AusgabenCompanion.insert({
    this.id = const Value.absent(),
    required String bezeichnung,
    required String kategorie,
    required String art,
    required double betrag,
    required String intervall,
    this.beginn = const Value.absent(),
    this.ende = const Value.absent(),
    this.notiz = const Value.absent(),
  }) : bezeichnung = Value(bezeichnung),
       kategorie = Value(kategorie),
       art = Value(art),
       betrag = Value(betrag),
       intervall = Value(intervall);
  static Insertable<AusgabeZeile> custom({
    Expression<int>? id,
    Expression<String>? bezeichnung,
    Expression<String>? kategorie,
    Expression<String>? art,
    Expression<double>? betrag,
    Expression<String>? intervall,
    Expression<String>? beginn,
    Expression<String>? ende,
    Expression<String>? notiz,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bezeichnung != null) 'bezeichnung': bezeichnung,
      if (kategorie != null) 'kategorie': kategorie,
      if (art != null) 'art': art,
      if (betrag != null) 'betrag': betrag,
      if (intervall != null) 'intervall': intervall,
      if (beginn != null) 'beginn': beginn,
      if (ende != null) 'ende': ende,
      if (notiz != null) 'notiz': notiz,
    });
  }

  AusgabenCompanion copyWith({
    Value<int>? id,
    Value<String>? bezeichnung,
    Value<String>? kategorie,
    Value<String>? art,
    Value<double>? betrag,
    Value<String>? intervall,
    Value<DateTime?>? beginn,
    Value<DateTime?>? ende,
    Value<String>? notiz,
  }) {
    return AusgabenCompanion(
      id: id ?? this.id,
      bezeichnung: bezeichnung ?? this.bezeichnung,
      kategorie: kategorie ?? this.kategorie,
      art: art ?? this.art,
      betrag: betrag ?? this.betrag,
      intervall: intervall ?? this.intervall,
      beginn: beginn ?? this.beginn,
      ende: ende ?? this.ende,
      notiz: notiz ?? this.notiz,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (bezeichnung.present) {
      map['bezeichnung'] = Variable<String>(bezeichnung.value);
    }
    if (kategorie.present) {
      map['kategorie'] = Variable<String>(kategorie.value);
    }
    if (art.present) {
      map['art'] = Variable<String>(art.value);
    }
    if (betrag.present) {
      map['betrag'] = Variable<double>(betrag.value);
    }
    if (intervall.present) {
      map['intervall'] = Variable<String>(intervall.value);
    }
    if (beginn.present) {
      map['beginn'] = Variable<String>(
        $AusgabenTable.$converterbeginnn.toSql(beginn.value),
      );
    }
    if (ende.present) {
      map['ende'] = Variable<String>(
        $AusgabenTable.$converterenden.toSql(ende.value),
      );
    }
    if (notiz.present) {
      map['notiz'] = Variable<String>(notiz.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AusgabenCompanion(')
          ..write('id: $id, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('kategorie: $kategorie, ')
          ..write('art: $art, ')
          ..write('betrag: $betrag, ')
          ..write('intervall: $intervall, ')
          ..write('beginn: $beginn, ')
          ..write('ende: $ende, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }
}

class $VertraegeTable extends Vertraege
    with TableInfo<$VertraegeTable, VertragZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VertraegeTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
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
  static const VerificationMeta _anbieterMeta = const VerificationMeta(
    'anbieter',
  );
  @override
  late final GeneratedColumn<String> anbieter = GeneratedColumn<String>(
    'anbieter',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _kategorieMeta = const VerificationMeta(
    'kategorie',
  );
  @override
  late final GeneratedColumn<String> kategorie = GeneratedColumn<String>(
    'kategorie',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _vertragsnummerMeta = const VerificationMeta(
    'vertragsnummer',
  );
  @override
  late final GeneratedColumn<String> vertragsnummer = GeneratedColumn<String>(
    'vertragsnummer',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _betragMeta = const VerificationMeta('betrag');
  @override
  late final GeneratedColumn<double> betrag = GeneratedColumn<double>(
    'betrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _intervallMeta = const VerificationMeta(
    'intervall',
  );
  @override
  late final GeneratedColumn<String> intervall = GeneratedColumn<String>(
    'intervall',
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
    defaultValue: const Constant('Aktiv'),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> beginn =
      GeneratedColumn<String>(
        'beginn',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($VertraegeTable.$converterbeginnn);
  static const VerificationMeta _mindestlaufzeitMonateMeta =
      const VerificationMeta('mindestlaufzeitMonate');
  @override
  late final GeneratedColumn<int> mindestlaufzeitMonate = GeneratedColumn<int>(
    'mindestlaufzeit_monate',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _verlaengerungMonateMeta =
      const VerificationMeta('verlaengerungMonate');
  @override
  late final GeneratedColumn<int> verlaengerungMonate = GeneratedColumn<int>(
    'verlaengerung_monate',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _kuendigungsfristMonateMeta =
      const VerificationMeta('kuendigungsfristMonate');
  @override
  late final GeneratedColumn<int> kuendigungsfristMonate = GeneratedColumn<int>(
    'kuendigungsfrist_monate',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    anbieter,
    kategorie,
    vertragsnummer,
    betrag,
    intervall,
    status,
    beginn,
    mindestlaufzeitMonate,
    verlaengerungMonate,
    kuendigungsfristMonate,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'vertraege';
  @override
  VerificationContext validateIntegrity(
    Insertable<VertragZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('anbieter')) {
      context.handle(
        _anbieterMeta,
        anbieter.isAcceptableOrUnknown(data['anbieter']!, _anbieterMeta),
      );
    }
    if (data.containsKey('kategorie')) {
      context.handle(
        _kategorieMeta,
        kategorie.isAcceptableOrUnknown(data['kategorie']!, _kategorieMeta),
      );
    } else if (isInserting) {
      context.missing(_kategorieMeta);
    }
    if (data.containsKey('vertragsnummer')) {
      context.handle(
        _vertragsnummerMeta,
        vertragsnummer.isAcceptableOrUnknown(
          data['vertragsnummer']!,
          _vertragsnummerMeta,
        ),
      );
    }
    if (data.containsKey('betrag')) {
      context.handle(
        _betragMeta,
        betrag.isAcceptableOrUnknown(data['betrag']!, _betragMeta),
      );
    } else if (isInserting) {
      context.missing(_betragMeta);
    }
    if (data.containsKey('intervall')) {
      context.handle(
        _intervallMeta,
        intervall.isAcceptableOrUnknown(data['intervall']!, _intervallMeta),
      );
    } else if (isInserting) {
      context.missing(_intervallMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('mindestlaufzeit_monate')) {
      context.handle(
        _mindestlaufzeitMonateMeta,
        mindestlaufzeitMonate.isAcceptableOrUnknown(
          data['mindestlaufzeit_monate']!,
          _mindestlaufzeitMonateMeta,
        ),
      );
    }
    if (data.containsKey('verlaengerung_monate')) {
      context.handle(
        _verlaengerungMonateMeta,
        verlaengerungMonate.isAcceptableOrUnknown(
          data['verlaengerung_monate']!,
          _verlaengerungMonateMeta,
        ),
      );
    }
    if (data.containsKey('kuendigungsfrist_monate')) {
      context.handle(
        _kuendigungsfristMonateMeta,
        kuendigungsfristMonate.isAcceptableOrUnknown(
          data['kuendigungsfrist_monate']!,
          _kuendigungsfristMonateMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  VertragZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VertragZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      anbieter: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}anbieter'],
      )!,
      kategorie: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kategorie'],
      )!,
      vertragsnummer: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}vertragsnummer'],
      )!,
      betrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betrag'],
      )!,
      intervall: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}intervall'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      beginn: $VertraegeTable.$converterbeginnn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}beginn'],
        ),
      ),
      mindestlaufzeitMonate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}mindestlaufzeit_monate'],
      )!,
      verlaengerungMonate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}verlaengerung_monate'],
      )!,
      kuendigungsfristMonate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}kuendigungsfrist_monate'],
      )!,
    );
  }

  @override
  $VertraegeTable createAlias(String alias) {
    return $VertraegeTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterbeginn =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterbeginnn =
      NullAwareTypeConverter.wrap($converterbeginn);
}

class VertragZeile extends DataClass implements Insertable<VertragZeile> {
  final int id;
  final String name;
  final String anbieter;
  final String kategorie;
  final String vertragsnummer;
  final double betrag;
  final String intervall;

  /// „Aktiv“ oder „Gekündigt“.
  final String status;
  final DateTime? beginn;
  final int mindestlaufzeitMonate;
  final int verlaengerungMonate;
  final int kuendigungsfristMonate;
  const VertragZeile({
    required this.id,
    required this.name,
    required this.anbieter,
    required this.kategorie,
    required this.vertragsnummer,
    required this.betrag,
    required this.intervall,
    required this.status,
    this.beginn,
    required this.mindestlaufzeitMonate,
    required this.verlaengerungMonate,
    required this.kuendigungsfristMonate,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['anbieter'] = Variable<String>(anbieter);
    map['kategorie'] = Variable<String>(kategorie);
    map['vertragsnummer'] = Variable<String>(vertragsnummer);
    map['betrag'] = Variable<double>(betrag);
    map['intervall'] = Variable<String>(intervall);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || beginn != null) {
      map['beginn'] = Variable<String>(
        $VertraegeTable.$converterbeginnn.toSql(beginn),
      );
    }
    map['mindestlaufzeit_monate'] = Variable<int>(mindestlaufzeitMonate);
    map['verlaengerung_monate'] = Variable<int>(verlaengerungMonate);
    map['kuendigungsfrist_monate'] = Variable<int>(kuendigungsfristMonate);
    return map;
  }

  VertraegeCompanion toCompanion(bool nullToAbsent) {
    return VertraegeCompanion(
      id: Value(id),
      name: Value(name),
      anbieter: Value(anbieter),
      kategorie: Value(kategorie),
      vertragsnummer: Value(vertragsnummer),
      betrag: Value(betrag),
      intervall: Value(intervall),
      status: Value(status),
      beginn: beginn == null && nullToAbsent
          ? const Value.absent()
          : Value(beginn),
      mindestlaufzeitMonate: Value(mindestlaufzeitMonate),
      verlaengerungMonate: Value(verlaengerungMonate),
      kuendigungsfristMonate: Value(kuendigungsfristMonate),
    );
  }

  factory VertragZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VertragZeile(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      anbieter: serializer.fromJson<String>(json['anbieter']),
      kategorie: serializer.fromJson<String>(json['kategorie']),
      vertragsnummer: serializer.fromJson<String>(json['vertragsnummer']),
      betrag: serializer.fromJson<double>(json['betrag']),
      intervall: serializer.fromJson<String>(json['intervall']),
      status: serializer.fromJson<String>(json['status']),
      beginn: serializer.fromJson<DateTime?>(json['beginn']),
      mindestlaufzeitMonate: serializer.fromJson<int>(
        json['mindestlaufzeitMonate'],
      ),
      verlaengerungMonate: serializer.fromJson<int>(
        json['verlaengerungMonate'],
      ),
      kuendigungsfristMonate: serializer.fromJson<int>(
        json['kuendigungsfristMonate'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'anbieter': serializer.toJson<String>(anbieter),
      'kategorie': serializer.toJson<String>(kategorie),
      'vertragsnummer': serializer.toJson<String>(vertragsnummer),
      'betrag': serializer.toJson<double>(betrag),
      'intervall': serializer.toJson<String>(intervall),
      'status': serializer.toJson<String>(status),
      'beginn': serializer.toJson<DateTime?>(beginn),
      'mindestlaufzeitMonate': serializer.toJson<int>(mindestlaufzeitMonate),
      'verlaengerungMonate': serializer.toJson<int>(verlaengerungMonate),
      'kuendigungsfristMonate': serializer.toJson<int>(kuendigungsfristMonate),
    };
  }

  VertragZeile copyWith({
    int? id,
    String? name,
    String? anbieter,
    String? kategorie,
    String? vertragsnummer,
    double? betrag,
    String? intervall,
    String? status,
    Value<DateTime?> beginn = const Value.absent(),
    int? mindestlaufzeitMonate,
    int? verlaengerungMonate,
    int? kuendigungsfristMonate,
  }) => VertragZeile(
    id: id ?? this.id,
    name: name ?? this.name,
    anbieter: anbieter ?? this.anbieter,
    kategorie: kategorie ?? this.kategorie,
    vertragsnummer: vertragsnummer ?? this.vertragsnummer,
    betrag: betrag ?? this.betrag,
    intervall: intervall ?? this.intervall,
    status: status ?? this.status,
    beginn: beginn.present ? beginn.value : this.beginn,
    mindestlaufzeitMonate: mindestlaufzeitMonate ?? this.mindestlaufzeitMonate,
    verlaengerungMonate: verlaengerungMonate ?? this.verlaengerungMonate,
    kuendigungsfristMonate:
        kuendigungsfristMonate ?? this.kuendigungsfristMonate,
  );
  VertragZeile copyWithCompanion(VertraegeCompanion data) {
    return VertragZeile(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      anbieter: data.anbieter.present ? data.anbieter.value : this.anbieter,
      kategorie: data.kategorie.present ? data.kategorie.value : this.kategorie,
      vertragsnummer: data.vertragsnummer.present
          ? data.vertragsnummer.value
          : this.vertragsnummer,
      betrag: data.betrag.present ? data.betrag.value : this.betrag,
      intervall: data.intervall.present ? data.intervall.value : this.intervall,
      status: data.status.present ? data.status.value : this.status,
      beginn: data.beginn.present ? data.beginn.value : this.beginn,
      mindestlaufzeitMonate: data.mindestlaufzeitMonate.present
          ? data.mindestlaufzeitMonate.value
          : this.mindestlaufzeitMonate,
      verlaengerungMonate: data.verlaengerungMonate.present
          ? data.verlaengerungMonate.value
          : this.verlaengerungMonate,
      kuendigungsfristMonate: data.kuendigungsfristMonate.present
          ? data.kuendigungsfristMonate.value
          : this.kuendigungsfristMonate,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VertragZeile(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('anbieter: $anbieter, ')
          ..write('kategorie: $kategorie, ')
          ..write('vertragsnummer: $vertragsnummer, ')
          ..write('betrag: $betrag, ')
          ..write('intervall: $intervall, ')
          ..write('status: $status, ')
          ..write('beginn: $beginn, ')
          ..write('mindestlaufzeitMonate: $mindestlaufzeitMonate, ')
          ..write('verlaengerungMonate: $verlaengerungMonate, ')
          ..write('kuendigungsfristMonate: $kuendigungsfristMonate')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    anbieter,
    kategorie,
    vertragsnummer,
    betrag,
    intervall,
    status,
    beginn,
    mindestlaufzeitMonate,
    verlaengerungMonate,
    kuendigungsfristMonate,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VertragZeile &&
          other.id == this.id &&
          other.name == this.name &&
          other.anbieter == this.anbieter &&
          other.kategorie == this.kategorie &&
          other.vertragsnummer == this.vertragsnummer &&
          other.betrag == this.betrag &&
          other.intervall == this.intervall &&
          other.status == this.status &&
          other.beginn == this.beginn &&
          other.mindestlaufzeitMonate == this.mindestlaufzeitMonate &&
          other.verlaengerungMonate == this.verlaengerungMonate &&
          other.kuendigungsfristMonate == this.kuendigungsfristMonate);
}

class VertraegeCompanion extends UpdateCompanion<VertragZeile> {
  final Value<int> id;
  final Value<String> name;
  final Value<String> anbieter;
  final Value<String> kategorie;
  final Value<String> vertragsnummer;
  final Value<double> betrag;
  final Value<String> intervall;
  final Value<String> status;
  final Value<DateTime?> beginn;
  final Value<int> mindestlaufzeitMonate;
  final Value<int> verlaengerungMonate;
  final Value<int> kuendigungsfristMonate;
  const VertraegeCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.anbieter = const Value.absent(),
    this.kategorie = const Value.absent(),
    this.vertragsnummer = const Value.absent(),
    this.betrag = const Value.absent(),
    this.intervall = const Value.absent(),
    this.status = const Value.absent(),
    this.beginn = const Value.absent(),
    this.mindestlaufzeitMonate = const Value.absent(),
    this.verlaengerungMonate = const Value.absent(),
    this.kuendigungsfristMonate = const Value.absent(),
  });
  VertraegeCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.anbieter = const Value.absent(),
    required String kategorie,
    this.vertragsnummer = const Value.absent(),
    required double betrag,
    required String intervall,
    this.status = const Value.absent(),
    this.beginn = const Value.absent(),
    this.mindestlaufzeitMonate = const Value.absent(),
    this.verlaengerungMonate = const Value.absent(),
    this.kuendigungsfristMonate = const Value.absent(),
  }) : name = Value(name),
       kategorie = Value(kategorie),
       betrag = Value(betrag),
       intervall = Value(intervall);
  static Insertable<VertragZeile> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? anbieter,
    Expression<String>? kategorie,
    Expression<String>? vertragsnummer,
    Expression<double>? betrag,
    Expression<String>? intervall,
    Expression<String>? status,
    Expression<String>? beginn,
    Expression<int>? mindestlaufzeitMonate,
    Expression<int>? verlaengerungMonate,
    Expression<int>? kuendigungsfristMonate,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (anbieter != null) 'anbieter': anbieter,
      if (kategorie != null) 'kategorie': kategorie,
      if (vertragsnummer != null) 'vertragsnummer': vertragsnummer,
      if (betrag != null) 'betrag': betrag,
      if (intervall != null) 'intervall': intervall,
      if (status != null) 'status': status,
      if (beginn != null) 'beginn': beginn,
      if (mindestlaufzeitMonate != null)
        'mindestlaufzeit_monate': mindestlaufzeitMonate,
      if (verlaengerungMonate != null)
        'verlaengerung_monate': verlaengerungMonate,
      if (kuendigungsfristMonate != null)
        'kuendigungsfrist_monate': kuendigungsfristMonate,
    });
  }

  VertraegeCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String>? anbieter,
    Value<String>? kategorie,
    Value<String>? vertragsnummer,
    Value<double>? betrag,
    Value<String>? intervall,
    Value<String>? status,
    Value<DateTime?>? beginn,
    Value<int>? mindestlaufzeitMonate,
    Value<int>? verlaengerungMonate,
    Value<int>? kuendigungsfristMonate,
  }) {
    return VertraegeCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      anbieter: anbieter ?? this.anbieter,
      kategorie: kategorie ?? this.kategorie,
      vertragsnummer: vertragsnummer ?? this.vertragsnummer,
      betrag: betrag ?? this.betrag,
      intervall: intervall ?? this.intervall,
      status: status ?? this.status,
      beginn: beginn ?? this.beginn,
      mindestlaufzeitMonate:
          mindestlaufzeitMonate ?? this.mindestlaufzeitMonate,
      verlaengerungMonate: verlaengerungMonate ?? this.verlaengerungMonate,
      kuendigungsfristMonate:
          kuendigungsfristMonate ?? this.kuendigungsfristMonate,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (anbieter.present) {
      map['anbieter'] = Variable<String>(anbieter.value);
    }
    if (kategorie.present) {
      map['kategorie'] = Variable<String>(kategorie.value);
    }
    if (vertragsnummer.present) {
      map['vertragsnummer'] = Variable<String>(vertragsnummer.value);
    }
    if (betrag.present) {
      map['betrag'] = Variable<double>(betrag.value);
    }
    if (intervall.present) {
      map['intervall'] = Variable<String>(intervall.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (beginn.present) {
      map['beginn'] = Variable<String>(
        $VertraegeTable.$converterbeginnn.toSql(beginn.value),
      );
    }
    if (mindestlaufzeitMonate.present) {
      map['mindestlaufzeit_monate'] = Variable<int>(
        mindestlaufzeitMonate.value,
      );
    }
    if (verlaengerungMonate.present) {
      map['verlaengerung_monate'] = Variable<int>(verlaengerungMonate.value);
    }
    if (kuendigungsfristMonate.present) {
      map['kuendigungsfrist_monate'] = Variable<int>(
        kuendigungsfristMonate.value,
      );
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('VertraegeCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('anbieter: $anbieter, ')
          ..write('kategorie: $kategorie, ')
          ..write('vertragsnummer: $vertragsnummer, ')
          ..write('betrag: $betrag, ')
          ..write('intervall: $intervall, ')
          ..write('status: $status, ')
          ..write('beginn: $beginn, ')
          ..write('mindestlaufzeitMonate: $mindestlaufzeitMonate, ')
          ..write('verlaengerungMonate: $verlaengerungMonate, ')
          ..write('kuendigungsfristMonate: $kuendigungsfristMonate')
          ..write(')'))
        .toString();
  }
}

class $KrediteTable extends Kredite with TableInfo<$KrediteTable, KreditZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $KrediteTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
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
  static const VerificationMeta _bankMeta = const VerificationMeta('bank');
  @override
  late final GeneratedColumn<String> bank = GeneratedColumn<String>(
    'bank',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _kreditsummeMeta = const VerificationMeta(
    'kreditsumme',
  );
  @override
  late final GeneratedColumn<double> kreditsumme = GeneratedColumn<double>(
    'kreditsumme',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _zinssatzMeta = const VerificationMeta(
    'zinssatz',
  );
  @override
  late final GeneratedColumn<double> zinssatz = GeneratedColumn<double>(
    'zinssatz',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _laufzeitMonateMeta = const VerificationMeta(
    'laufzeitMonate',
  );
  @override
  late final GeneratedColumn<int> laufzeitMonate = GeneratedColumn<int>(
    'laufzeit_monate',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> ersteRate =
      GeneratedColumn<String>(
        'erste_rate',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($KrediteTable.$converterersteRate);
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> erfasstAb =
      GeneratedColumn<String>(
        'erfasst_ab',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($KrediteTable.$convertererfasstAbn);
  static const VerificationMeta _anteilPerson1Meta = const VerificationMeta(
    'anteilPerson1',
  );
  @override
  late final GeneratedColumn<double> anteilPerson1 = GeneratedColumn<double>(
    'anteil_person1',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _verwendungMeta = const VerificationMeta(
    'verwendung',
  );
  @override
  late final GeneratedColumn<String> verwendung = GeneratedColumn<String>(
    'verwendung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Konsum'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    bank,
    kreditsumme,
    zinssatz,
    laufzeitMonate,
    ersteRate,
    erfasstAb,
    anteilPerson1,
    verwendung,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'kredite';
  @override
  VerificationContext validateIntegrity(
    Insertable<KreditZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('bank')) {
      context.handle(
        _bankMeta,
        bank.isAcceptableOrUnknown(data['bank']!, _bankMeta),
      );
    }
    if (data.containsKey('kreditsumme')) {
      context.handle(
        _kreditsummeMeta,
        kreditsumme.isAcceptableOrUnknown(
          data['kreditsumme']!,
          _kreditsummeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_kreditsummeMeta);
    }
    if (data.containsKey('zinssatz')) {
      context.handle(
        _zinssatzMeta,
        zinssatz.isAcceptableOrUnknown(data['zinssatz']!, _zinssatzMeta),
      );
    } else if (isInserting) {
      context.missing(_zinssatzMeta);
    }
    if (data.containsKey('laufzeit_monate')) {
      context.handle(
        _laufzeitMonateMeta,
        laufzeitMonate.isAcceptableOrUnknown(
          data['laufzeit_monate']!,
          _laufzeitMonateMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_laufzeitMonateMeta);
    }
    if (data.containsKey('anteil_person1')) {
      context.handle(
        _anteilPerson1Meta,
        anteilPerson1.isAcceptableOrUnknown(
          data['anteil_person1']!,
          _anteilPerson1Meta,
        ),
      );
    }
    if (data.containsKey('verwendung')) {
      context.handle(
        _verwendungMeta,
        verwendung.isAcceptableOrUnknown(data['verwendung']!, _verwendungMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  KreditZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return KreditZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      bank: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bank'],
      )!,
      kreditsumme: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}kreditsumme'],
      )!,
      zinssatz: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}zinssatz'],
      )!,
      laufzeitMonate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}laufzeit_monate'],
      )!,
      ersteRate: $KrediteTable.$converterersteRate.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}erste_rate'],
        )!,
      ),
      erfasstAb: $KrediteTable.$convertererfasstAbn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}erfasst_ab'],
        ),
      ),
      anteilPerson1: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}anteil_person1'],
      )!,
      verwendung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}verwendung'],
      )!,
    );
  }

  @override
  $KrediteTable createAlias(String alias) {
    return $KrediteTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterersteRate =
      const DatumConverter();
  static TypeConverter<DateTime, String> $convertererfasstAb =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $convertererfasstAbn =
      NullAwareTypeConverter.wrap($convertererfasstAb);
}

class KreditZeile extends DataClass implements Insertable<KreditZeile> {
  final int id;
  final String name;
  final String bank;
  final double kreditsumme;

  /// Sollzins pro Jahr als Anteil (0.049 = 4,9 %).
  final double zinssatz;
  final int laufzeitMonate;
  final DateTime ersteRate;
  final DateTime? erfasstAb;

  /// Anteil von Person 1 an der Rate (0..1); Person 2 trägt den Rest.
  final double anteilPerson1;
  final String verwendung;
  const KreditZeile({
    required this.id,
    required this.name,
    required this.bank,
    required this.kreditsumme,
    required this.zinssatz,
    required this.laufzeitMonate,
    required this.ersteRate,
    this.erfasstAb,
    required this.anteilPerson1,
    required this.verwendung,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['bank'] = Variable<String>(bank);
    map['kreditsumme'] = Variable<double>(kreditsumme);
    map['zinssatz'] = Variable<double>(zinssatz);
    map['laufzeit_monate'] = Variable<int>(laufzeitMonate);
    {
      map['erste_rate'] = Variable<String>(
        $KrediteTable.$converterersteRate.toSql(ersteRate),
      );
    }
    if (!nullToAbsent || erfasstAb != null) {
      map['erfasst_ab'] = Variable<String>(
        $KrediteTable.$convertererfasstAbn.toSql(erfasstAb),
      );
    }
    map['anteil_person1'] = Variable<double>(anteilPerson1);
    map['verwendung'] = Variable<String>(verwendung);
    return map;
  }

  KrediteCompanion toCompanion(bool nullToAbsent) {
    return KrediteCompanion(
      id: Value(id),
      name: Value(name),
      bank: Value(bank),
      kreditsumme: Value(kreditsumme),
      zinssatz: Value(zinssatz),
      laufzeitMonate: Value(laufzeitMonate),
      ersteRate: Value(ersteRate),
      erfasstAb: erfasstAb == null && nullToAbsent
          ? const Value.absent()
          : Value(erfasstAb),
      anteilPerson1: Value(anteilPerson1),
      verwendung: Value(verwendung),
    );
  }

  factory KreditZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return KreditZeile(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      bank: serializer.fromJson<String>(json['bank']),
      kreditsumme: serializer.fromJson<double>(json['kreditsumme']),
      zinssatz: serializer.fromJson<double>(json['zinssatz']),
      laufzeitMonate: serializer.fromJson<int>(json['laufzeitMonate']),
      ersteRate: serializer.fromJson<DateTime>(json['ersteRate']),
      erfasstAb: serializer.fromJson<DateTime?>(json['erfasstAb']),
      anteilPerson1: serializer.fromJson<double>(json['anteilPerson1']),
      verwendung: serializer.fromJson<String>(json['verwendung']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'bank': serializer.toJson<String>(bank),
      'kreditsumme': serializer.toJson<double>(kreditsumme),
      'zinssatz': serializer.toJson<double>(zinssatz),
      'laufzeitMonate': serializer.toJson<int>(laufzeitMonate),
      'ersteRate': serializer.toJson<DateTime>(ersteRate),
      'erfasstAb': serializer.toJson<DateTime?>(erfasstAb),
      'anteilPerson1': serializer.toJson<double>(anteilPerson1),
      'verwendung': serializer.toJson<String>(verwendung),
    };
  }

  KreditZeile copyWith({
    int? id,
    String? name,
    String? bank,
    double? kreditsumme,
    double? zinssatz,
    int? laufzeitMonate,
    DateTime? ersteRate,
    Value<DateTime?> erfasstAb = const Value.absent(),
    double? anteilPerson1,
    String? verwendung,
  }) => KreditZeile(
    id: id ?? this.id,
    name: name ?? this.name,
    bank: bank ?? this.bank,
    kreditsumme: kreditsumme ?? this.kreditsumme,
    zinssatz: zinssatz ?? this.zinssatz,
    laufzeitMonate: laufzeitMonate ?? this.laufzeitMonate,
    ersteRate: ersteRate ?? this.ersteRate,
    erfasstAb: erfasstAb.present ? erfasstAb.value : this.erfasstAb,
    anteilPerson1: anteilPerson1 ?? this.anteilPerson1,
    verwendung: verwendung ?? this.verwendung,
  );
  KreditZeile copyWithCompanion(KrediteCompanion data) {
    return KreditZeile(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      bank: data.bank.present ? data.bank.value : this.bank,
      kreditsumme: data.kreditsumme.present
          ? data.kreditsumme.value
          : this.kreditsumme,
      zinssatz: data.zinssatz.present ? data.zinssatz.value : this.zinssatz,
      laufzeitMonate: data.laufzeitMonate.present
          ? data.laufzeitMonate.value
          : this.laufzeitMonate,
      ersteRate: data.ersteRate.present ? data.ersteRate.value : this.ersteRate,
      erfasstAb: data.erfasstAb.present ? data.erfasstAb.value : this.erfasstAb,
      anteilPerson1: data.anteilPerson1.present
          ? data.anteilPerson1.value
          : this.anteilPerson1,
      verwendung: data.verwendung.present
          ? data.verwendung.value
          : this.verwendung,
    );
  }

  @override
  String toString() {
    return (StringBuffer('KreditZeile(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('bank: $bank, ')
          ..write('kreditsumme: $kreditsumme, ')
          ..write('zinssatz: $zinssatz, ')
          ..write('laufzeitMonate: $laufzeitMonate, ')
          ..write('ersteRate: $ersteRate, ')
          ..write('erfasstAb: $erfasstAb, ')
          ..write('anteilPerson1: $anteilPerson1, ')
          ..write('verwendung: $verwendung')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    bank,
    kreditsumme,
    zinssatz,
    laufzeitMonate,
    ersteRate,
    erfasstAb,
    anteilPerson1,
    verwendung,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is KreditZeile &&
          other.id == this.id &&
          other.name == this.name &&
          other.bank == this.bank &&
          other.kreditsumme == this.kreditsumme &&
          other.zinssatz == this.zinssatz &&
          other.laufzeitMonate == this.laufzeitMonate &&
          other.ersteRate == this.ersteRate &&
          other.erfasstAb == this.erfasstAb &&
          other.anteilPerson1 == this.anteilPerson1 &&
          other.verwendung == this.verwendung);
}

class KrediteCompanion extends UpdateCompanion<KreditZeile> {
  final Value<int> id;
  final Value<String> name;
  final Value<String> bank;
  final Value<double> kreditsumme;
  final Value<double> zinssatz;
  final Value<int> laufzeitMonate;
  final Value<DateTime> ersteRate;
  final Value<DateTime?> erfasstAb;
  final Value<double> anteilPerson1;
  final Value<String> verwendung;
  const KrediteCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.bank = const Value.absent(),
    this.kreditsumme = const Value.absent(),
    this.zinssatz = const Value.absent(),
    this.laufzeitMonate = const Value.absent(),
    this.ersteRate = const Value.absent(),
    this.erfasstAb = const Value.absent(),
    this.anteilPerson1 = const Value.absent(),
    this.verwendung = const Value.absent(),
  });
  KrediteCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.bank = const Value.absent(),
    required double kreditsumme,
    required double zinssatz,
    required int laufzeitMonate,
    required DateTime ersteRate,
    this.erfasstAb = const Value.absent(),
    this.anteilPerson1 = const Value.absent(),
    this.verwendung = const Value.absent(),
  }) : name = Value(name),
       kreditsumme = Value(kreditsumme),
       zinssatz = Value(zinssatz),
       laufzeitMonate = Value(laufzeitMonate),
       ersteRate = Value(ersteRate);
  static Insertable<KreditZeile> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? bank,
    Expression<double>? kreditsumme,
    Expression<double>? zinssatz,
    Expression<int>? laufzeitMonate,
    Expression<String>? ersteRate,
    Expression<String>? erfasstAb,
    Expression<double>? anteilPerson1,
    Expression<String>? verwendung,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (bank != null) 'bank': bank,
      if (kreditsumme != null) 'kreditsumme': kreditsumme,
      if (zinssatz != null) 'zinssatz': zinssatz,
      if (laufzeitMonate != null) 'laufzeit_monate': laufzeitMonate,
      if (ersteRate != null) 'erste_rate': ersteRate,
      if (erfasstAb != null) 'erfasst_ab': erfasstAb,
      if (anteilPerson1 != null) 'anteil_person1': anteilPerson1,
      if (verwendung != null) 'verwendung': verwendung,
    });
  }

  KrediteCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String>? bank,
    Value<double>? kreditsumme,
    Value<double>? zinssatz,
    Value<int>? laufzeitMonate,
    Value<DateTime>? ersteRate,
    Value<DateTime?>? erfasstAb,
    Value<double>? anteilPerson1,
    Value<String>? verwendung,
  }) {
    return KrediteCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      bank: bank ?? this.bank,
      kreditsumme: kreditsumme ?? this.kreditsumme,
      zinssatz: zinssatz ?? this.zinssatz,
      laufzeitMonate: laufzeitMonate ?? this.laufzeitMonate,
      ersteRate: ersteRate ?? this.ersteRate,
      erfasstAb: erfasstAb ?? this.erfasstAb,
      anteilPerson1: anteilPerson1 ?? this.anteilPerson1,
      verwendung: verwendung ?? this.verwendung,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (bank.present) {
      map['bank'] = Variable<String>(bank.value);
    }
    if (kreditsumme.present) {
      map['kreditsumme'] = Variable<double>(kreditsumme.value);
    }
    if (zinssatz.present) {
      map['zinssatz'] = Variable<double>(zinssatz.value);
    }
    if (laufzeitMonate.present) {
      map['laufzeit_monate'] = Variable<int>(laufzeitMonate.value);
    }
    if (ersteRate.present) {
      map['erste_rate'] = Variable<String>(
        $KrediteTable.$converterersteRate.toSql(ersteRate.value),
      );
    }
    if (erfasstAb.present) {
      map['erfasst_ab'] = Variable<String>(
        $KrediteTable.$convertererfasstAbn.toSql(erfasstAb.value),
      );
    }
    if (anteilPerson1.present) {
      map['anteil_person1'] = Variable<double>(anteilPerson1.value);
    }
    if (verwendung.present) {
      map['verwendung'] = Variable<String>(verwendung.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('KrediteCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('bank: $bank, ')
          ..write('kreditsumme: $kreditsumme, ')
          ..write('zinssatz: $zinssatz, ')
          ..write('laufzeitMonate: $laufzeitMonate, ')
          ..write('ersteRate: $ersteRate, ')
          ..write('erfasstAb: $erfasstAb, ')
          ..write('anteilPerson1: $anteilPerson1, ')
          ..write('verwendung: $verwendung')
          ..write(')'))
        .toString();
  }
}

class $ZahlungenTable extends Zahlungen
    with TableInfo<$ZahlungenTable, ZahlungZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ZahlungenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> datum =
      GeneratedColumn<String>(
        'datum',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($ZahlungenTable.$converterdatum);
  static const VerificationMeta _zahlungsartMeta = const VerificationMeta(
    'zahlungsart',
  );
  @override
  late final GeneratedColumn<String> zahlungsart = GeneratedColumn<String>(
    'zahlungsart',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _zuordnungMeta = const VerificationMeta(
    'zuordnung',
  );
  @override
  late final GeneratedColumn<String> zuordnung = GeneratedColumn<String>(
    'zuordnung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _betragMeta = const VerificationMeta('betrag');
  @override
  late final GeneratedColumn<double> betrag = GeneratedColumn<double>(
    'betrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notizMeta = const VerificationMeta('notiz');
  @override
  late final GeneratedColumn<String> notiz = GeneratedColumn<String>(
    'notiz',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _gezahltVonMeta = const VerificationMeta(
    'gezahltVon',
  );
  @override
  late final GeneratedColumn<String> gezahltVon = GeneratedColumn<String>(
    'gezahlt_von',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Gemeinsam'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    datum,
    zahlungsart,
    zuordnung,
    betrag,
    notiz,
    gezahltVon,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'zahlungen';
  @override
  VerificationContext validateIntegrity(
    Insertable<ZahlungZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('zahlungsart')) {
      context.handle(
        _zahlungsartMeta,
        zahlungsart.isAcceptableOrUnknown(
          data['zahlungsart']!,
          _zahlungsartMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_zahlungsartMeta);
    }
    if (data.containsKey('zuordnung')) {
      context.handle(
        _zuordnungMeta,
        zuordnung.isAcceptableOrUnknown(data['zuordnung']!, _zuordnungMeta),
      );
    } else if (isInserting) {
      context.missing(_zuordnungMeta);
    }
    if (data.containsKey('betrag')) {
      context.handle(
        _betragMeta,
        betrag.isAcceptableOrUnknown(data['betrag']!, _betragMeta),
      );
    } else if (isInserting) {
      context.missing(_betragMeta);
    }
    if (data.containsKey('notiz')) {
      context.handle(
        _notizMeta,
        notiz.isAcceptableOrUnknown(data['notiz']!, _notizMeta),
      );
    }
    if (data.containsKey('gezahlt_von')) {
      context.handle(
        _gezahltVonMeta,
        gezahltVon.isAcceptableOrUnknown(data['gezahlt_von']!, _gezahltVonMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ZahlungZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ZahlungZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      datum: $ZahlungenTable.$converterdatum.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}datum'],
        )!,
      ),
      zahlungsart: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}zahlungsart'],
      )!,
      zuordnung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}zuordnung'],
      )!,
      betrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betrag'],
      )!,
      notiz: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notiz'],
      )!,
      gezahltVon: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}gezahlt_von'],
      )!,
    );
  }

  @override
  $ZahlungenTable createAlias(String alias) {
    return $ZahlungenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterdatum =
      const DatumConverter();
}

class ZahlungZeile extends DataClass implements Insertable<ZahlungZeile> {
  final int id;
  final DateTime datum;

  /// „Kreditrate“, „Sondertilgung“ oder „Vertragszahlung“.
  final String zahlungsart;

  /// Name des Vertrags bzw. Kredits.
  final String zuordnung;
  final double betrag;
  final String notiz;
  final String gezahltVon;
  const ZahlungZeile({
    required this.id,
    required this.datum,
    required this.zahlungsart,
    required this.zuordnung,
    required this.betrag,
    required this.notiz,
    required this.gezahltVon,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    {
      map['datum'] = Variable<String>(
        $ZahlungenTable.$converterdatum.toSql(datum),
      );
    }
    map['zahlungsart'] = Variable<String>(zahlungsart);
    map['zuordnung'] = Variable<String>(zuordnung);
    map['betrag'] = Variable<double>(betrag);
    map['notiz'] = Variable<String>(notiz);
    map['gezahlt_von'] = Variable<String>(gezahltVon);
    return map;
  }

  ZahlungenCompanion toCompanion(bool nullToAbsent) {
    return ZahlungenCompanion(
      id: Value(id),
      datum: Value(datum),
      zahlungsart: Value(zahlungsart),
      zuordnung: Value(zuordnung),
      betrag: Value(betrag),
      notiz: Value(notiz),
      gezahltVon: Value(gezahltVon),
    );
  }

  factory ZahlungZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ZahlungZeile(
      id: serializer.fromJson<int>(json['id']),
      datum: serializer.fromJson<DateTime>(json['datum']),
      zahlungsart: serializer.fromJson<String>(json['zahlungsart']),
      zuordnung: serializer.fromJson<String>(json['zuordnung']),
      betrag: serializer.fromJson<double>(json['betrag']),
      notiz: serializer.fromJson<String>(json['notiz']),
      gezahltVon: serializer.fromJson<String>(json['gezahltVon']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'datum': serializer.toJson<DateTime>(datum),
      'zahlungsart': serializer.toJson<String>(zahlungsart),
      'zuordnung': serializer.toJson<String>(zuordnung),
      'betrag': serializer.toJson<double>(betrag),
      'notiz': serializer.toJson<String>(notiz),
      'gezahltVon': serializer.toJson<String>(gezahltVon),
    };
  }

  ZahlungZeile copyWith({
    int? id,
    DateTime? datum,
    String? zahlungsart,
    String? zuordnung,
    double? betrag,
    String? notiz,
    String? gezahltVon,
  }) => ZahlungZeile(
    id: id ?? this.id,
    datum: datum ?? this.datum,
    zahlungsart: zahlungsart ?? this.zahlungsart,
    zuordnung: zuordnung ?? this.zuordnung,
    betrag: betrag ?? this.betrag,
    notiz: notiz ?? this.notiz,
    gezahltVon: gezahltVon ?? this.gezahltVon,
  );
  ZahlungZeile copyWithCompanion(ZahlungenCompanion data) {
    return ZahlungZeile(
      id: data.id.present ? data.id.value : this.id,
      datum: data.datum.present ? data.datum.value : this.datum,
      zahlungsart: data.zahlungsart.present
          ? data.zahlungsart.value
          : this.zahlungsart,
      zuordnung: data.zuordnung.present ? data.zuordnung.value : this.zuordnung,
      betrag: data.betrag.present ? data.betrag.value : this.betrag,
      notiz: data.notiz.present ? data.notiz.value : this.notiz,
      gezahltVon: data.gezahltVon.present
          ? data.gezahltVon.value
          : this.gezahltVon,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ZahlungZeile(')
          ..write('id: $id, ')
          ..write('datum: $datum, ')
          ..write('zahlungsart: $zahlungsart, ')
          ..write('zuordnung: $zuordnung, ')
          ..write('betrag: $betrag, ')
          ..write('notiz: $notiz, ')
          ..write('gezahltVon: $gezahltVon')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, datum, zahlungsart, zuordnung, betrag, notiz, gezahltVon);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ZahlungZeile &&
          other.id == this.id &&
          other.datum == this.datum &&
          other.zahlungsart == this.zahlungsart &&
          other.zuordnung == this.zuordnung &&
          other.betrag == this.betrag &&
          other.notiz == this.notiz &&
          other.gezahltVon == this.gezahltVon);
}

class ZahlungenCompanion extends UpdateCompanion<ZahlungZeile> {
  final Value<int> id;
  final Value<DateTime> datum;
  final Value<String> zahlungsart;
  final Value<String> zuordnung;
  final Value<double> betrag;
  final Value<String> notiz;
  final Value<String> gezahltVon;
  const ZahlungenCompanion({
    this.id = const Value.absent(),
    this.datum = const Value.absent(),
    this.zahlungsart = const Value.absent(),
    this.zuordnung = const Value.absent(),
    this.betrag = const Value.absent(),
    this.notiz = const Value.absent(),
    this.gezahltVon = const Value.absent(),
  });
  ZahlungenCompanion.insert({
    this.id = const Value.absent(),
    required DateTime datum,
    required String zahlungsart,
    required String zuordnung,
    required double betrag,
    this.notiz = const Value.absent(),
    this.gezahltVon = const Value.absent(),
  }) : datum = Value(datum),
       zahlungsart = Value(zahlungsart),
       zuordnung = Value(zuordnung),
       betrag = Value(betrag);
  static Insertable<ZahlungZeile> custom({
    Expression<int>? id,
    Expression<String>? datum,
    Expression<String>? zahlungsart,
    Expression<String>? zuordnung,
    Expression<double>? betrag,
    Expression<String>? notiz,
    Expression<String>? gezahltVon,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (datum != null) 'datum': datum,
      if (zahlungsart != null) 'zahlungsart': zahlungsart,
      if (zuordnung != null) 'zuordnung': zuordnung,
      if (betrag != null) 'betrag': betrag,
      if (notiz != null) 'notiz': notiz,
      if (gezahltVon != null) 'gezahlt_von': gezahltVon,
    });
  }

  ZahlungenCompanion copyWith({
    Value<int>? id,
    Value<DateTime>? datum,
    Value<String>? zahlungsart,
    Value<String>? zuordnung,
    Value<double>? betrag,
    Value<String>? notiz,
    Value<String>? gezahltVon,
  }) {
    return ZahlungenCompanion(
      id: id ?? this.id,
      datum: datum ?? this.datum,
      zahlungsart: zahlungsart ?? this.zahlungsart,
      zuordnung: zuordnung ?? this.zuordnung,
      betrag: betrag ?? this.betrag,
      notiz: notiz ?? this.notiz,
      gezahltVon: gezahltVon ?? this.gezahltVon,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (datum.present) {
      map['datum'] = Variable<String>(
        $ZahlungenTable.$converterdatum.toSql(datum.value),
      );
    }
    if (zahlungsart.present) {
      map['zahlungsart'] = Variable<String>(zahlungsart.value);
    }
    if (zuordnung.present) {
      map['zuordnung'] = Variable<String>(zuordnung.value);
    }
    if (betrag.present) {
      map['betrag'] = Variable<double>(betrag.value);
    }
    if (notiz.present) {
      map['notiz'] = Variable<String>(notiz.value);
    }
    if (gezahltVon.present) {
      map['gezahlt_von'] = Variable<String>(gezahltVon.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ZahlungenCompanion(')
          ..write('id: $id, ')
          ..write('datum: $datum, ')
          ..write('zahlungsart: $zahlungsart, ')
          ..write('zuordnung: $zuordnung, ')
          ..write('betrag: $betrag, ')
          ..write('notiz: $notiz, ')
          ..write('gezahltVon: $gezahltVon')
          ..write(')'))
        .toString();
  }
}

class $BuchungenTable extends Buchungen
    with TableInfo<$BuchungenTable, BuchungZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BuchungenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> datum =
      GeneratedColumn<String>(
        'datum',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($BuchungenTable.$converterdatum);
  static const VerificationMeta _beschreibungMeta = const VerificationMeta(
    'beschreibung',
  );
  @override
  late final GeneratedColumn<String> beschreibung = GeneratedColumn<String>(
    'beschreibung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kategorieMeta = const VerificationMeta(
    'kategorie',
  );
  @override
  late final GeneratedColumn<String> kategorie = GeneratedColumn<String>(
    'kategorie',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typMeta = const VerificationMeta('typ');
  @override
  late final GeneratedColumn<String> typ = GeneratedColumn<String>(
    'typ',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _betragMeta = const VerificationMeta('betrag');
  @override
  late final GeneratedColumn<double> betrag = GeneratedColumn<double>(
    'betrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    datum,
    beschreibung,
    kategorie,
    typ,
    betrag,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'buchungen';
  @override
  VerificationContext validateIntegrity(
    Insertable<BuchungZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('beschreibung')) {
      context.handle(
        _beschreibungMeta,
        beschreibung.isAcceptableOrUnknown(
          data['beschreibung']!,
          _beschreibungMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_beschreibungMeta);
    }
    if (data.containsKey('kategorie')) {
      context.handle(
        _kategorieMeta,
        kategorie.isAcceptableOrUnknown(data['kategorie']!, _kategorieMeta),
      );
    } else if (isInserting) {
      context.missing(_kategorieMeta);
    }
    if (data.containsKey('typ')) {
      context.handle(
        _typMeta,
        typ.isAcceptableOrUnknown(data['typ']!, _typMeta),
      );
    } else if (isInserting) {
      context.missing(_typMeta);
    }
    if (data.containsKey('betrag')) {
      context.handle(
        _betragMeta,
        betrag.isAcceptableOrUnknown(data['betrag']!, _betragMeta),
      );
    } else if (isInserting) {
      context.missing(_betragMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  BuchungZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BuchungZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      datum: $BuchungenTable.$converterdatum.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}datum'],
        )!,
      ),
      beschreibung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}beschreibung'],
      )!,
      kategorie: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kategorie'],
      )!,
      typ: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}typ'],
      )!,
      betrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betrag'],
      )!,
    );
  }

  @override
  $BuchungenTable createAlias(String alias) {
    return $BuchungenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterdatum =
      const DatumConverter();
}

class BuchungZeile extends DataClass implements Insertable<BuchungZeile> {
  final int id;
  final DateTime datum;
  final String beschreibung;
  final String kategorie;

  /// „Einnahme“ oder „Ausgabe“.
  final String typ;
  final double betrag;
  const BuchungZeile({
    required this.id,
    required this.datum,
    required this.beschreibung,
    required this.kategorie,
    required this.typ,
    required this.betrag,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    {
      map['datum'] = Variable<String>(
        $BuchungenTable.$converterdatum.toSql(datum),
      );
    }
    map['beschreibung'] = Variable<String>(beschreibung);
    map['kategorie'] = Variable<String>(kategorie);
    map['typ'] = Variable<String>(typ);
    map['betrag'] = Variable<double>(betrag);
    return map;
  }

  BuchungenCompanion toCompanion(bool nullToAbsent) {
    return BuchungenCompanion(
      id: Value(id),
      datum: Value(datum),
      beschreibung: Value(beschreibung),
      kategorie: Value(kategorie),
      typ: Value(typ),
      betrag: Value(betrag),
    );
  }

  factory BuchungZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BuchungZeile(
      id: serializer.fromJson<int>(json['id']),
      datum: serializer.fromJson<DateTime>(json['datum']),
      beschreibung: serializer.fromJson<String>(json['beschreibung']),
      kategorie: serializer.fromJson<String>(json['kategorie']),
      typ: serializer.fromJson<String>(json['typ']),
      betrag: serializer.fromJson<double>(json['betrag']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'datum': serializer.toJson<DateTime>(datum),
      'beschreibung': serializer.toJson<String>(beschreibung),
      'kategorie': serializer.toJson<String>(kategorie),
      'typ': serializer.toJson<String>(typ),
      'betrag': serializer.toJson<double>(betrag),
    };
  }

  BuchungZeile copyWith({
    int? id,
    DateTime? datum,
    String? beschreibung,
    String? kategorie,
    String? typ,
    double? betrag,
  }) => BuchungZeile(
    id: id ?? this.id,
    datum: datum ?? this.datum,
    beschreibung: beschreibung ?? this.beschreibung,
    kategorie: kategorie ?? this.kategorie,
    typ: typ ?? this.typ,
    betrag: betrag ?? this.betrag,
  );
  BuchungZeile copyWithCompanion(BuchungenCompanion data) {
    return BuchungZeile(
      id: data.id.present ? data.id.value : this.id,
      datum: data.datum.present ? data.datum.value : this.datum,
      beschreibung: data.beschreibung.present
          ? data.beschreibung.value
          : this.beschreibung,
      kategorie: data.kategorie.present ? data.kategorie.value : this.kategorie,
      typ: data.typ.present ? data.typ.value : this.typ,
      betrag: data.betrag.present ? data.betrag.value : this.betrag,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BuchungZeile(')
          ..write('id: $id, ')
          ..write('datum: $datum, ')
          ..write('beschreibung: $beschreibung, ')
          ..write('kategorie: $kategorie, ')
          ..write('typ: $typ, ')
          ..write('betrag: $betrag')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, datum, beschreibung, kategorie, typ, betrag);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BuchungZeile &&
          other.id == this.id &&
          other.datum == this.datum &&
          other.beschreibung == this.beschreibung &&
          other.kategorie == this.kategorie &&
          other.typ == this.typ &&
          other.betrag == this.betrag);
}

class BuchungenCompanion extends UpdateCompanion<BuchungZeile> {
  final Value<int> id;
  final Value<DateTime> datum;
  final Value<String> beschreibung;
  final Value<String> kategorie;
  final Value<String> typ;
  final Value<double> betrag;
  const BuchungenCompanion({
    this.id = const Value.absent(),
    this.datum = const Value.absent(),
    this.beschreibung = const Value.absent(),
    this.kategorie = const Value.absent(),
    this.typ = const Value.absent(),
    this.betrag = const Value.absent(),
  });
  BuchungenCompanion.insert({
    this.id = const Value.absent(),
    required DateTime datum,
    required String beschreibung,
    required String kategorie,
    required String typ,
    required double betrag,
  }) : datum = Value(datum),
       beschreibung = Value(beschreibung),
       kategorie = Value(kategorie),
       typ = Value(typ),
       betrag = Value(betrag);
  static Insertable<BuchungZeile> custom({
    Expression<int>? id,
    Expression<String>? datum,
    Expression<String>? beschreibung,
    Expression<String>? kategorie,
    Expression<String>? typ,
    Expression<double>? betrag,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (datum != null) 'datum': datum,
      if (beschreibung != null) 'beschreibung': beschreibung,
      if (kategorie != null) 'kategorie': kategorie,
      if (typ != null) 'typ': typ,
      if (betrag != null) 'betrag': betrag,
    });
  }

  BuchungenCompanion copyWith({
    Value<int>? id,
    Value<DateTime>? datum,
    Value<String>? beschreibung,
    Value<String>? kategorie,
    Value<String>? typ,
    Value<double>? betrag,
  }) {
    return BuchungenCompanion(
      id: id ?? this.id,
      datum: datum ?? this.datum,
      beschreibung: beschreibung ?? this.beschreibung,
      kategorie: kategorie ?? this.kategorie,
      typ: typ ?? this.typ,
      betrag: betrag ?? this.betrag,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (datum.present) {
      map['datum'] = Variable<String>(
        $BuchungenTable.$converterdatum.toSql(datum.value),
      );
    }
    if (beschreibung.present) {
      map['beschreibung'] = Variable<String>(beschreibung.value);
    }
    if (kategorie.present) {
      map['kategorie'] = Variable<String>(kategorie.value);
    }
    if (typ.present) {
      map['typ'] = Variable<String>(typ.value);
    }
    if (betrag.present) {
      map['betrag'] = Variable<double>(betrag.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BuchungenCompanion(')
          ..write('id: $id, ')
          ..write('datum: $datum, ')
          ..write('beschreibung: $beschreibung, ')
          ..write('kategorie: $kategorie, ')
          ..write('typ: $typ, ')
          ..write('betrag: $betrag')
          ..write(')'))
        .toString();
  }
}

class $TermineTable extends Termine with TableInfo<$TermineTable, TerminZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TermineTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> datum =
      GeneratedColumn<String>(
        'datum',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($TermineTable.$converterdatum);
  static const VerificationMeta _terminMeta = const VerificationMeta('termin');
  @override
  late final GeneratedColumn<String> termin = GeneratedColumn<String>(
    'termin',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bereichMeta = const VerificationMeta(
    'bereich',
  );
  @override
  late final GeneratedColumn<String> bereich = GeneratedColumn<String>(
    'bereich',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Sonstiges'),
  );
  @override
  List<GeneratedColumn> get $columns => [id, datum, termin, bereich];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'termine';
  @override
  VerificationContext validateIntegrity(
    Insertable<TerminZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('termin')) {
      context.handle(
        _terminMeta,
        termin.isAcceptableOrUnknown(data['termin']!, _terminMeta),
      );
    } else if (isInserting) {
      context.missing(_terminMeta);
    }
    if (data.containsKey('bereich')) {
      context.handle(
        _bereichMeta,
        bereich.isAcceptableOrUnknown(data['bereich']!, _bereichMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TerminZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TerminZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      datum: $TermineTable.$converterdatum.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}datum'],
        )!,
      ),
      termin: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}termin'],
      )!,
      bereich: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bereich'],
      )!,
    );
  }

  @override
  $TermineTable createAlias(String alias) {
    return $TermineTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterdatum =
      const DatumConverter();
}

class TerminZeile extends DataClass implements Insertable<TerminZeile> {
  final int id;
  final DateTime datum;
  final String termin;
  final String bereich;
  const TerminZeile({
    required this.id,
    required this.datum,
    required this.termin,
    required this.bereich,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    {
      map['datum'] = Variable<String>(
        $TermineTable.$converterdatum.toSql(datum),
      );
    }
    map['termin'] = Variable<String>(termin);
    map['bereich'] = Variable<String>(bereich);
    return map;
  }

  TermineCompanion toCompanion(bool nullToAbsent) {
    return TermineCompanion(
      id: Value(id),
      datum: Value(datum),
      termin: Value(termin),
      bereich: Value(bereich),
    );
  }

  factory TerminZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TerminZeile(
      id: serializer.fromJson<int>(json['id']),
      datum: serializer.fromJson<DateTime>(json['datum']),
      termin: serializer.fromJson<String>(json['termin']),
      bereich: serializer.fromJson<String>(json['bereich']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'datum': serializer.toJson<DateTime>(datum),
      'termin': serializer.toJson<String>(termin),
      'bereich': serializer.toJson<String>(bereich),
    };
  }

  TerminZeile copyWith({
    int? id,
    DateTime? datum,
    String? termin,
    String? bereich,
  }) => TerminZeile(
    id: id ?? this.id,
    datum: datum ?? this.datum,
    termin: termin ?? this.termin,
    bereich: bereich ?? this.bereich,
  );
  TerminZeile copyWithCompanion(TermineCompanion data) {
    return TerminZeile(
      id: data.id.present ? data.id.value : this.id,
      datum: data.datum.present ? data.datum.value : this.datum,
      termin: data.termin.present ? data.termin.value : this.termin,
      bereich: data.bereich.present ? data.bereich.value : this.bereich,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TerminZeile(')
          ..write('id: $id, ')
          ..write('datum: $datum, ')
          ..write('termin: $termin, ')
          ..write('bereich: $bereich')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, datum, termin, bereich);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TerminZeile &&
          other.id == this.id &&
          other.datum == this.datum &&
          other.termin == this.termin &&
          other.bereich == this.bereich);
}

class TermineCompanion extends UpdateCompanion<TerminZeile> {
  final Value<int> id;
  final Value<DateTime> datum;
  final Value<String> termin;
  final Value<String> bereich;
  const TermineCompanion({
    this.id = const Value.absent(),
    this.datum = const Value.absent(),
    this.termin = const Value.absent(),
    this.bereich = const Value.absent(),
  });
  TermineCompanion.insert({
    this.id = const Value.absent(),
    required DateTime datum,
    required String termin,
    this.bereich = const Value.absent(),
  }) : datum = Value(datum),
       termin = Value(termin);
  static Insertable<TerminZeile> custom({
    Expression<int>? id,
    Expression<String>? datum,
    Expression<String>? termin,
    Expression<String>? bereich,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (datum != null) 'datum': datum,
      if (termin != null) 'termin': termin,
      if (bereich != null) 'bereich': bereich,
    });
  }

  TermineCompanion copyWith({
    Value<int>? id,
    Value<DateTime>? datum,
    Value<String>? termin,
    Value<String>? bereich,
  }) {
    return TermineCompanion(
      id: id ?? this.id,
      datum: datum ?? this.datum,
      termin: termin ?? this.termin,
      bereich: bereich ?? this.bereich,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (datum.present) {
      map['datum'] = Variable<String>(
        $TermineTable.$converterdatum.toSql(datum.value),
      );
    }
    if (termin.present) {
      map['termin'] = Variable<String>(termin.value);
    }
    if (bereich.present) {
      map['bereich'] = Variable<String>(bereich.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TermineCompanion(')
          ..write('id: $id, ')
          ..write('datum: $datum, ')
          ..write('termin: $termin, ')
          ..write('bereich: $bereich')
          ..write(')'))
        .toString();
  }
}

class $AbrechnungenTable extends Abrechnungen
    with TableInfo<$AbrechnungenTable, AbrechnungZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AbrechnungenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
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
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> faelligAm =
      GeneratedColumn<String>(
        'faellig_am',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($AbrechnungenTable.$converterfaelligAmn);
  static const VerificationMeta _betragMeta = const VerificationMeta('betrag');
  @override
  late final GeneratedColumn<double> betrag = GeneratedColumn<double>(
    'betrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _quelleMeta = const VerificationMeta('quelle');
  @override
  late final GeneratedColumn<String> quelle = GeneratedColumn<String>(
    'quelle',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _beruecksichtigenMeta = const VerificationMeta(
    'beruecksichtigen',
  );
  @override
  late final GeneratedColumn<bool> beruecksichtigen = GeneratedColumn<bool>(
    'beruecksichtigen',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("beruecksichtigen" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    faelligAm,
    betrag,
    quelle,
    beruecksichtigen,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'abrechnungen';
  @override
  VerificationContext validateIntegrity(
    Insertable<AbrechnungZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('betrag')) {
      context.handle(
        _betragMeta,
        betrag.isAcceptableOrUnknown(data['betrag']!, _betragMeta),
      );
    } else if (isInserting) {
      context.missing(_betragMeta);
    }
    if (data.containsKey('quelle')) {
      context.handle(
        _quelleMeta,
        quelle.isAcceptableOrUnknown(data['quelle']!, _quelleMeta),
      );
    }
    if (data.containsKey('beruecksichtigen')) {
      context.handle(
        _beruecksichtigenMeta,
        beruecksichtigen.isAcceptableOrUnknown(
          data['beruecksichtigen']!,
          _beruecksichtigenMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AbrechnungZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AbrechnungZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      faelligAm: $AbrechnungenTable.$converterfaelligAmn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}faellig_am'],
        ),
      ),
      betrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betrag'],
      )!,
      quelle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}quelle'],
      )!,
      beruecksichtigen: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}beruecksichtigen'],
      )!,
    );
  }

  @override
  $AbrechnungenTable createAlias(String alias) {
    return $AbrechnungenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterfaelligAm =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterfaelligAmn =
      NullAwareTypeConverter.wrap($converterfaelligAm);
}

class AbrechnungZeile extends DataClass implements Insertable<AbrechnungZeile> {
  final int id;
  final String name;
  final DateTime? faelligAm;
  final double betrag;
  final String quelle;
  final bool beruecksichtigen;
  const AbrechnungZeile({
    required this.id,
    required this.name,
    this.faelligAm,
    required this.betrag,
    required this.quelle,
    required this.beruecksichtigen,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || faelligAm != null) {
      map['faellig_am'] = Variable<String>(
        $AbrechnungenTable.$converterfaelligAmn.toSql(faelligAm),
      );
    }
    map['betrag'] = Variable<double>(betrag);
    map['quelle'] = Variable<String>(quelle);
    map['beruecksichtigen'] = Variable<bool>(beruecksichtigen);
    return map;
  }

  AbrechnungenCompanion toCompanion(bool nullToAbsent) {
    return AbrechnungenCompanion(
      id: Value(id),
      name: Value(name),
      faelligAm: faelligAm == null && nullToAbsent
          ? const Value.absent()
          : Value(faelligAm),
      betrag: Value(betrag),
      quelle: Value(quelle),
      beruecksichtigen: Value(beruecksichtigen),
    );
  }

  factory AbrechnungZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AbrechnungZeile(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      faelligAm: serializer.fromJson<DateTime?>(json['faelligAm']),
      betrag: serializer.fromJson<double>(json['betrag']),
      quelle: serializer.fromJson<String>(json['quelle']),
      beruecksichtigen: serializer.fromJson<bool>(json['beruecksichtigen']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'faelligAm': serializer.toJson<DateTime?>(faelligAm),
      'betrag': serializer.toJson<double>(betrag),
      'quelle': serializer.toJson<String>(quelle),
      'beruecksichtigen': serializer.toJson<bool>(beruecksichtigen),
    };
  }

  AbrechnungZeile copyWith({
    int? id,
    String? name,
    Value<DateTime?> faelligAm = const Value.absent(),
    double? betrag,
    String? quelle,
    bool? beruecksichtigen,
  }) => AbrechnungZeile(
    id: id ?? this.id,
    name: name ?? this.name,
    faelligAm: faelligAm.present ? faelligAm.value : this.faelligAm,
    betrag: betrag ?? this.betrag,
    quelle: quelle ?? this.quelle,
    beruecksichtigen: beruecksichtigen ?? this.beruecksichtigen,
  );
  AbrechnungZeile copyWithCompanion(AbrechnungenCompanion data) {
    return AbrechnungZeile(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      faelligAm: data.faelligAm.present ? data.faelligAm.value : this.faelligAm,
      betrag: data.betrag.present ? data.betrag.value : this.betrag,
      quelle: data.quelle.present ? data.quelle.value : this.quelle,
      beruecksichtigen: data.beruecksichtigen.present
          ? data.beruecksichtigen.value
          : this.beruecksichtigen,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AbrechnungZeile(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('faelligAm: $faelligAm, ')
          ..write('betrag: $betrag, ')
          ..write('quelle: $quelle, ')
          ..write('beruecksichtigen: $beruecksichtigen')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, faelligAm, betrag, quelle, beruecksichtigen);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AbrechnungZeile &&
          other.id == this.id &&
          other.name == this.name &&
          other.faelligAm == this.faelligAm &&
          other.betrag == this.betrag &&
          other.quelle == this.quelle &&
          other.beruecksichtigen == this.beruecksichtigen);
}

class AbrechnungenCompanion extends UpdateCompanion<AbrechnungZeile> {
  final Value<int> id;
  final Value<String> name;
  final Value<DateTime?> faelligAm;
  final Value<double> betrag;
  final Value<String> quelle;
  final Value<bool> beruecksichtigen;
  const AbrechnungenCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.faelligAm = const Value.absent(),
    this.betrag = const Value.absent(),
    this.quelle = const Value.absent(),
    this.beruecksichtigen = const Value.absent(),
  });
  AbrechnungenCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.faelligAm = const Value.absent(),
    required double betrag,
    this.quelle = const Value.absent(),
    this.beruecksichtigen = const Value.absent(),
  }) : name = Value(name),
       betrag = Value(betrag);
  static Insertable<AbrechnungZeile> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? faelligAm,
    Expression<double>? betrag,
    Expression<String>? quelle,
    Expression<bool>? beruecksichtigen,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (faelligAm != null) 'faellig_am': faelligAm,
      if (betrag != null) 'betrag': betrag,
      if (quelle != null) 'quelle': quelle,
      if (beruecksichtigen != null) 'beruecksichtigen': beruecksichtigen,
    });
  }

  AbrechnungenCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<DateTime?>? faelligAm,
    Value<double>? betrag,
    Value<String>? quelle,
    Value<bool>? beruecksichtigen,
  }) {
    return AbrechnungenCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      faelligAm: faelligAm ?? this.faelligAm,
      betrag: betrag ?? this.betrag,
      quelle: quelle ?? this.quelle,
      beruecksichtigen: beruecksichtigen ?? this.beruecksichtigen,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (faelligAm.present) {
      map['faellig_am'] = Variable<String>(
        $AbrechnungenTable.$converterfaelligAmn.toSql(faelligAm.value),
      );
    }
    if (betrag.present) {
      map['betrag'] = Variable<double>(betrag.value);
    }
    if (quelle.present) {
      map['quelle'] = Variable<String>(quelle.value);
    }
    if (beruecksichtigen.present) {
      map['beruecksichtigen'] = Variable<bool>(beruecksichtigen.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AbrechnungenCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('faelligAm: $faelligAm, ')
          ..write('betrag: $betrag, ')
          ..write('quelle: $quelle, ')
          ..write('beruecksichtigen: $beruecksichtigen')
          ..write(')'))
        .toString();
  }
}

class $BudgetsTable extends Budgets with TableInfo<$BudgetsTable, BudgetZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BudgetsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _kategorieMeta = const VerificationMeta(
    'kategorie',
  );
  @override
  late final GeneratedColumn<String> kategorie = GeneratedColumn<String>(
    'kategorie',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _betragMeta = const VerificationMeta('betrag');
  @override
  late final GeneratedColumn<double> betrag = GeneratedColumn<double>(
    'betrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [kategorie, betrag];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'budgets';
  @override
  VerificationContext validateIntegrity(
    Insertable<BudgetZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('kategorie')) {
      context.handle(
        _kategorieMeta,
        kategorie.isAcceptableOrUnknown(data['kategorie']!, _kategorieMeta),
      );
    } else if (isInserting) {
      context.missing(_kategorieMeta);
    }
    if (data.containsKey('betrag')) {
      context.handle(
        _betragMeta,
        betrag.isAcceptableOrUnknown(data['betrag']!, _betragMeta),
      );
    } else if (isInserting) {
      context.missing(_betragMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {kategorie};
  @override
  BudgetZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BudgetZeile(
      kategorie: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kategorie'],
      )!,
      betrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betrag'],
      )!,
    );
  }

  @override
  $BudgetsTable createAlias(String alias) {
    return $BudgetsTable(attachedDatabase, alias);
  }
}

class BudgetZeile extends DataClass implements Insertable<BudgetZeile> {
  /// Kategorie der Ausgaben oder „Kreditraten“.
  final String kategorie;
  final double betrag;
  const BudgetZeile({required this.kategorie, required this.betrag});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['kategorie'] = Variable<String>(kategorie);
    map['betrag'] = Variable<double>(betrag);
    return map;
  }

  BudgetsCompanion toCompanion(bool nullToAbsent) {
    return BudgetsCompanion(kategorie: Value(kategorie), betrag: Value(betrag));
  }

  factory BudgetZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BudgetZeile(
      kategorie: serializer.fromJson<String>(json['kategorie']),
      betrag: serializer.fromJson<double>(json['betrag']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'kategorie': serializer.toJson<String>(kategorie),
      'betrag': serializer.toJson<double>(betrag),
    };
  }

  BudgetZeile copyWith({String? kategorie, double? betrag}) => BudgetZeile(
    kategorie: kategorie ?? this.kategorie,
    betrag: betrag ?? this.betrag,
  );
  BudgetZeile copyWithCompanion(BudgetsCompanion data) {
    return BudgetZeile(
      kategorie: data.kategorie.present ? data.kategorie.value : this.kategorie,
      betrag: data.betrag.present ? data.betrag.value : this.betrag,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BudgetZeile(')
          ..write('kategorie: $kategorie, ')
          ..write('betrag: $betrag')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(kategorie, betrag);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BudgetZeile &&
          other.kategorie == this.kategorie &&
          other.betrag == this.betrag);
}

class BudgetsCompanion extends UpdateCompanion<BudgetZeile> {
  final Value<String> kategorie;
  final Value<double> betrag;
  final Value<int> rowid;
  const BudgetsCompanion({
    this.kategorie = const Value.absent(),
    this.betrag = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BudgetsCompanion.insert({
    required String kategorie,
    required double betrag,
    this.rowid = const Value.absent(),
  }) : kategorie = Value(kategorie),
       betrag = Value(betrag);
  static Insertable<BudgetZeile> custom({
    Expression<String>? kategorie,
    Expression<double>? betrag,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (kategorie != null) 'kategorie': kategorie,
      if (betrag != null) 'betrag': betrag,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BudgetsCompanion copyWith({
    Value<String>? kategorie,
    Value<double>? betrag,
    Value<int>? rowid,
  }) {
    return BudgetsCompanion(
      kategorie: kategorie ?? this.kategorie,
      betrag: betrag ?? this.betrag,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (kategorie.present) {
      map['kategorie'] = Variable<String>(kategorie.value);
    }
    if (betrag.present) {
      map['betrag'] = Variable<double>(betrag.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BudgetsCompanion(')
          ..write('kategorie: $kategorie, ')
          ..write('betrag: $betrag, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $VermoegenspositionenTable extends Vermoegenspositionen
    with TableInfo<$VermoegenspositionenTable, VermoegenZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VermoegenspositionenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _bezeichnungMeta = const VerificationMeta(
    'bezeichnung',
  );
  @override
  late final GeneratedColumn<String> bezeichnung = GeneratedColumn<String>(
    'bezeichnung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _artMeta = const VerificationMeta('art');
  @override
  late final GeneratedColumn<String> art = GeneratedColumn<String>(
    'art',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _institutMeta = const VerificationMeta(
    'institut',
  );
  @override
  late final GeneratedColumn<String> institut = GeneratedColumn<String>(
    'institut',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _standMeta = const VerificationMeta('stand');
  @override
  late final GeneratedColumn<double> stand = GeneratedColumn<double>(
    'stand',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> standPer =
      GeneratedColumn<String>(
        'stand_per',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>(
        $VermoegenspositionenTable.$converterstandPern,
      );
  static const VerificationMeta _liquideMeta = const VerificationMeta(
    'liquide',
  );
  @override
  late final GeneratedColumn<bool> liquide = GeneratedColumn<bool>(
    'liquide',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("liquide" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _notizMeta = const VerificationMeta('notiz');
  @override
  late final GeneratedColumn<String> notiz = GeneratedColumn<String>(
    'notiz',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bezeichnung,
    art,
    institut,
    stand,
    standPer,
    liquide,
    notiz,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'vermoegenspositionen';
  @override
  VerificationContext validateIntegrity(
    Insertable<VermoegenZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('bezeichnung')) {
      context.handle(
        _bezeichnungMeta,
        bezeichnung.isAcceptableOrUnknown(
          data['bezeichnung']!,
          _bezeichnungMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bezeichnungMeta);
    }
    if (data.containsKey('art')) {
      context.handle(
        _artMeta,
        art.isAcceptableOrUnknown(data['art']!, _artMeta),
      );
    } else if (isInserting) {
      context.missing(_artMeta);
    }
    if (data.containsKey('institut')) {
      context.handle(
        _institutMeta,
        institut.isAcceptableOrUnknown(data['institut']!, _institutMeta),
      );
    }
    if (data.containsKey('stand')) {
      context.handle(
        _standMeta,
        stand.isAcceptableOrUnknown(data['stand']!, _standMeta),
      );
    } else if (isInserting) {
      context.missing(_standMeta);
    }
    if (data.containsKey('liquide')) {
      context.handle(
        _liquideMeta,
        liquide.isAcceptableOrUnknown(data['liquide']!, _liquideMeta),
      );
    }
    if (data.containsKey('notiz')) {
      context.handle(
        _notizMeta,
        notiz.isAcceptableOrUnknown(data['notiz']!, _notizMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  VermoegenZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VermoegenZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      bezeichnung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bezeichnung'],
      )!,
      art: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}art'],
      )!,
      institut: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}institut'],
      )!,
      stand: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}stand'],
      )!,
      standPer: $VermoegenspositionenTable.$converterstandPern.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}stand_per'],
        ),
      ),
      liquide: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}liquide'],
      )!,
      notiz: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notiz'],
      )!,
    );
  }

  @override
  $VermoegenspositionenTable createAlias(String alias) {
    return $VermoegenspositionenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterstandPer =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterstandPern =
      NullAwareTypeConverter.wrap($converterstandPer);
}

class VermoegenZeile extends DataClass implements Insertable<VermoegenZeile> {
  final int id;
  final String bezeichnung;

  /// Vermögensart, z. B. „Tagesgeld“ – sie zählt als Notgroschen.
  final String art;
  final String institut;
  final double stand;
  final DateTime? standPer;

  /// Kurzfristig verfügbar.
  final bool liquide;
  final String notiz;
  const VermoegenZeile({
    required this.id,
    required this.bezeichnung,
    required this.art,
    required this.institut,
    required this.stand,
    this.standPer,
    required this.liquide,
    required this.notiz,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['bezeichnung'] = Variable<String>(bezeichnung);
    map['art'] = Variable<String>(art);
    map['institut'] = Variable<String>(institut);
    map['stand'] = Variable<double>(stand);
    if (!nullToAbsent || standPer != null) {
      map['stand_per'] = Variable<String>(
        $VermoegenspositionenTable.$converterstandPern.toSql(standPer),
      );
    }
    map['liquide'] = Variable<bool>(liquide);
    map['notiz'] = Variable<String>(notiz);
    return map;
  }

  VermoegenspositionenCompanion toCompanion(bool nullToAbsent) {
    return VermoegenspositionenCompanion(
      id: Value(id),
      bezeichnung: Value(bezeichnung),
      art: Value(art),
      institut: Value(institut),
      stand: Value(stand),
      standPer: standPer == null && nullToAbsent
          ? const Value.absent()
          : Value(standPer),
      liquide: Value(liquide),
      notiz: Value(notiz),
    );
  }

  factory VermoegenZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VermoegenZeile(
      id: serializer.fromJson<int>(json['id']),
      bezeichnung: serializer.fromJson<String>(json['bezeichnung']),
      art: serializer.fromJson<String>(json['art']),
      institut: serializer.fromJson<String>(json['institut']),
      stand: serializer.fromJson<double>(json['stand']),
      standPer: serializer.fromJson<DateTime?>(json['standPer']),
      liquide: serializer.fromJson<bool>(json['liquide']),
      notiz: serializer.fromJson<String>(json['notiz']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'bezeichnung': serializer.toJson<String>(bezeichnung),
      'art': serializer.toJson<String>(art),
      'institut': serializer.toJson<String>(institut),
      'stand': serializer.toJson<double>(stand),
      'standPer': serializer.toJson<DateTime?>(standPer),
      'liquide': serializer.toJson<bool>(liquide),
      'notiz': serializer.toJson<String>(notiz),
    };
  }

  VermoegenZeile copyWith({
    int? id,
    String? bezeichnung,
    String? art,
    String? institut,
    double? stand,
    Value<DateTime?> standPer = const Value.absent(),
    bool? liquide,
    String? notiz,
  }) => VermoegenZeile(
    id: id ?? this.id,
    bezeichnung: bezeichnung ?? this.bezeichnung,
    art: art ?? this.art,
    institut: institut ?? this.institut,
    stand: stand ?? this.stand,
    standPer: standPer.present ? standPer.value : this.standPer,
    liquide: liquide ?? this.liquide,
    notiz: notiz ?? this.notiz,
  );
  VermoegenZeile copyWithCompanion(VermoegenspositionenCompanion data) {
    return VermoegenZeile(
      id: data.id.present ? data.id.value : this.id,
      bezeichnung: data.bezeichnung.present
          ? data.bezeichnung.value
          : this.bezeichnung,
      art: data.art.present ? data.art.value : this.art,
      institut: data.institut.present ? data.institut.value : this.institut,
      stand: data.stand.present ? data.stand.value : this.stand,
      standPer: data.standPer.present ? data.standPer.value : this.standPer,
      liquide: data.liquide.present ? data.liquide.value : this.liquide,
      notiz: data.notiz.present ? data.notiz.value : this.notiz,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VermoegenZeile(')
          ..write('id: $id, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('art: $art, ')
          ..write('institut: $institut, ')
          ..write('stand: $stand, ')
          ..write('standPer: $standPer, ')
          ..write('liquide: $liquide, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    bezeichnung,
    art,
    institut,
    stand,
    standPer,
    liquide,
    notiz,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VermoegenZeile &&
          other.id == this.id &&
          other.bezeichnung == this.bezeichnung &&
          other.art == this.art &&
          other.institut == this.institut &&
          other.stand == this.stand &&
          other.standPer == this.standPer &&
          other.liquide == this.liquide &&
          other.notiz == this.notiz);
}

class VermoegenspositionenCompanion extends UpdateCompanion<VermoegenZeile> {
  final Value<int> id;
  final Value<String> bezeichnung;
  final Value<String> art;
  final Value<String> institut;
  final Value<double> stand;
  final Value<DateTime?> standPer;
  final Value<bool> liquide;
  final Value<String> notiz;
  const VermoegenspositionenCompanion({
    this.id = const Value.absent(),
    this.bezeichnung = const Value.absent(),
    this.art = const Value.absent(),
    this.institut = const Value.absent(),
    this.stand = const Value.absent(),
    this.standPer = const Value.absent(),
    this.liquide = const Value.absent(),
    this.notiz = const Value.absent(),
  });
  VermoegenspositionenCompanion.insert({
    this.id = const Value.absent(),
    required String bezeichnung,
    required String art,
    this.institut = const Value.absent(),
    required double stand,
    this.standPer = const Value.absent(),
    this.liquide = const Value.absent(),
    this.notiz = const Value.absent(),
  }) : bezeichnung = Value(bezeichnung),
       art = Value(art),
       stand = Value(stand);
  static Insertable<VermoegenZeile> custom({
    Expression<int>? id,
    Expression<String>? bezeichnung,
    Expression<String>? art,
    Expression<String>? institut,
    Expression<double>? stand,
    Expression<String>? standPer,
    Expression<bool>? liquide,
    Expression<String>? notiz,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bezeichnung != null) 'bezeichnung': bezeichnung,
      if (art != null) 'art': art,
      if (institut != null) 'institut': institut,
      if (stand != null) 'stand': stand,
      if (standPer != null) 'stand_per': standPer,
      if (liquide != null) 'liquide': liquide,
      if (notiz != null) 'notiz': notiz,
    });
  }

  VermoegenspositionenCompanion copyWith({
    Value<int>? id,
    Value<String>? bezeichnung,
    Value<String>? art,
    Value<String>? institut,
    Value<double>? stand,
    Value<DateTime?>? standPer,
    Value<bool>? liquide,
    Value<String>? notiz,
  }) {
    return VermoegenspositionenCompanion(
      id: id ?? this.id,
      bezeichnung: bezeichnung ?? this.bezeichnung,
      art: art ?? this.art,
      institut: institut ?? this.institut,
      stand: stand ?? this.stand,
      standPer: standPer ?? this.standPer,
      liquide: liquide ?? this.liquide,
      notiz: notiz ?? this.notiz,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (bezeichnung.present) {
      map['bezeichnung'] = Variable<String>(bezeichnung.value);
    }
    if (art.present) {
      map['art'] = Variable<String>(art.value);
    }
    if (institut.present) {
      map['institut'] = Variable<String>(institut.value);
    }
    if (stand.present) {
      map['stand'] = Variable<double>(stand.value);
    }
    if (standPer.present) {
      map['stand_per'] = Variable<String>(
        $VermoegenspositionenTable.$converterstandPern.toSql(standPer.value),
      );
    }
    if (liquide.present) {
      map['liquide'] = Variable<bool>(liquide.value);
    }
    if (notiz.present) {
      map['notiz'] = Variable<String>(notiz.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('VermoegenspositionenCompanion(')
          ..write('id: $id, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('art: $art, ')
          ..write('institut: $institut, ')
          ..write('stand: $stand, ')
          ..write('standPer: $standPer, ')
          ..write('liquide: $liquide, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }
}

class $SparzieleTable extends Sparziele
    with TableInfo<$SparzieleTable, SparzielZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SparzieleTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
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
  static const VerificationMeta _prioritaetMeta = const VerificationMeta(
    'prioritaet',
  );
  @override
  late final GeneratedColumn<String> prioritaet = GeneratedColumn<String>(
    'prioritaet',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Mittel'),
  );
  static const VerificationMeta _zielbetragMeta = const VerificationMeta(
    'zielbetrag',
  );
  @override
  late final GeneratedColumn<double> zielbetrag = GeneratedColumn<double>(
    'zielbetrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> zieldatum =
      GeneratedColumn<String>(
        'zieldatum',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($SparzieleTable.$converterzieldatumn);
  static const VerificationMeta _bereitsGespartMeta = const VerificationMeta(
    'bereitsGespart',
  );
  @override
  late final GeneratedColumn<double> bereitsGespart = GeneratedColumn<double>(
    'bereits_gespart',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _geplanteRateMeta = const VerificationMeta(
    'geplanteRate',
  );
  @override
  late final GeneratedColumn<double> geplanteRate = GeneratedColumn<double>(
    'geplante_rate',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    prioritaet,
    zielbetrag,
    zieldatum,
    bereitsGespart,
    geplanteRate,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sparziele';
  @override
  VerificationContext validateIntegrity(
    Insertable<SparzielZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('prioritaet')) {
      context.handle(
        _prioritaetMeta,
        prioritaet.isAcceptableOrUnknown(data['prioritaet']!, _prioritaetMeta),
      );
    }
    if (data.containsKey('zielbetrag')) {
      context.handle(
        _zielbetragMeta,
        zielbetrag.isAcceptableOrUnknown(data['zielbetrag']!, _zielbetragMeta),
      );
    } else if (isInserting) {
      context.missing(_zielbetragMeta);
    }
    if (data.containsKey('bereits_gespart')) {
      context.handle(
        _bereitsGespartMeta,
        bereitsGespart.isAcceptableOrUnknown(
          data['bereits_gespart']!,
          _bereitsGespartMeta,
        ),
      );
    }
    if (data.containsKey('geplante_rate')) {
      context.handle(
        _geplanteRateMeta,
        geplanteRate.isAcceptableOrUnknown(
          data['geplante_rate']!,
          _geplanteRateMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SparzielZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SparzielZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      prioritaet: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prioritaet'],
      )!,
      zielbetrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}zielbetrag'],
      )!,
      zieldatum: $SparzieleTable.$converterzieldatumn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}zieldatum'],
        ),
      ),
      bereitsGespart: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}bereits_gespart'],
      )!,
      geplanteRate: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}geplante_rate'],
      )!,
    );
  }

  @override
  $SparzieleTable createAlias(String alias) {
    return $SparzieleTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterzieldatum =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterzieldatumn =
      NullAwareTypeConverter.wrap($converterzieldatum);
}

class SparzielZeile extends DataClass implements Insertable<SparzielZeile> {
  final int id;
  final String name;
  final String prioritaet;
  final double zielbetrag;
  final DateTime? zieldatum;
  final double bereitsGespart;
  final double geplanteRate;
  const SparzielZeile({
    required this.id,
    required this.name,
    required this.prioritaet,
    required this.zielbetrag,
    this.zieldatum,
    required this.bereitsGespart,
    required this.geplanteRate,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['prioritaet'] = Variable<String>(prioritaet);
    map['zielbetrag'] = Variable<double>(zielbetrag);
    if (!nullToAbsent || zieldatum != null) {
      map['zieldatum'] = Variable<String>(
        $SparzieleTable.$converterzieldatumn.toSql(zieldatum),
      );
    }
    map['bereits_gespart'] = Variable<double>(bereitsGespart);
    map['geplante_rate'] = Variable<double>(geplanteRate);
    return map;
  }

  SparzieleCompanion toCompanion(bool nullToAbsent) {
    return SparzieleCompanion(
      id: Value(id),
      name: Value(name),
      prioritaet: Value(prioritaet),
      zielbetrag: Value(zielbetrag),
      zieldatum: zieldatum == null && nullToAbsent
          ? const Value.absent()
          : Value(zieldatum),
      bereitsGespart: Value(bereitsGespart),
      geplanteRate: Value(geplanteRate),
    );
  }

  factory SparzielZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SparzielZeile(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      prioritaet: serializer.fromJson<String>(json['prioritaet']),
      zielbetrag: serializer.fromJson<double>(json['zielbetrag']),
      zieldatum: serializer.fromJson<DateTime?>(json['zieldatum']),
      bereitsGespart: serializer.fromJson<double>(json['bereitsGespart']),
      geplanteRate: serializer.fromJson<double>(json['geplanteRate']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'prioritaet': serializer.toJson<String>(prioritaet),
      'zielbetrag': serializer.toJson<double>(zielbetrag),
      'zieldatum': serializer.toJson<DateTime?>(zieldatum),
      'bereitsGespart': serializer.toJson<double>(bereitsGespart),
      'geplanteRate': serializer.toJson<double>(geplanteRate),
    };
  }

  SparzielZeile copyWith({
    int? id,
    String? name,
    String? prioritaet,
    double? zielbetrag,
    Value<DateTime?> zieldatum = const Value.absent(),
    double? bereitsGespart,
    double? geplanteRate,
  }) => SparzielZeile(
    id: id ?? this.id,
    name: name ?? this.name,
    prioritaet: prioritaet ?? this.prioritaet,
    zielbetrag: zielbetrag ?? this.zielbetrag,
    zieldatum: zieldatum.present ? zieldatum.value : this.zieldatum,
    bereitsGespart: bereitsGespart ?? this.bereitsGespart,
    geplanteRate: geplanteRate ?? this.geplanteRate,
  );
  SparzielZeile copyWithCompanion(SparzieleCompanion data) {
    return SparzielZeile(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      prioritaet: data.prioritaet.present
          ? data.prioritaet.value
          : this.prioritaet,
      zielbetrag: data.zielbetrag.present
          ? data.zielbetrag.value
          : this.zielbetrag,
      zieldatum: data.zieldatum.present ? data.zieldatum.value : this.zieldatum,
      bereitsGespart: data.bereitsGespart.present
          ? data.bereitsGespart.value
          : this.bereitsGespart,
      geplanteRate: data.geplanteRate.present
          ? data.geplanteRate.value
          : this.geplanteRate,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SparzielZeile(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('prioritaet: $prioritaet, ')
          ..write('zielbetrag: $zielbetrag, ')
          ..write('zieldatum: $zieldatum, ')
          ..write('bereitsGespart: $bereitsGespart, ')
          ..write('geplanteRate: $geplanteRate')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    prioritaet,
    zielbetrag,
    zieldatum,
    bereitsGespart,
    geplanteRate,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SparzielZeile &&
          other.id == this.id &&
          other.name == this.name &&
          other.prioritaet == this.prioritaet &&
          other.zielbetrag == this.zielbetrag &&
          other.zieldatum == this.zieldatum &&
          other.bereitsGespart == this.bereitsGespart &&
          other.geplanteRate == this.geplanteRate);
}

class SparzieleCompanion extends UpdateCompanion<SparzielZeile> {
  final Value<int> id;
  final Value<String> name;
  final Value<String> prioritaet;
  final Value<double> zielbetrag;
  final Value<DateTime?> zieldatum;
  final Value<double> bereitsGespart;
  final Value<double> geplanteRate;
  const SparzieleCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.prioritaet = const Value.absent(),
    this.zielbetrag = const Value.absent(),
    this.zieldatum = const Value.absent(),
    this.bereitsGespart = const Value.absent(),
    this.geplanteRate = const Value.absent(),
  });
  SparzieleCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.prioritaet = const Value.absent(),
    required double zielbetrag,
    this.zieldatum = const Value.absent(),
    this.bereitsGespart = const Value.absent(),
    this.geplanteRate = const Value.absent(),
  }) : name = Value(name),
       zielbetrag = Value(zielbetrag);
  static Insertable<SparzielZeile> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? prioritaet,
    Expression<double>? zielbetrag,
    Expression<String>? zieldatum,
    Expression<double>? bereitsGespart,
    Expression<double>? geplanteRate,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (prioritaet != null) 'prioritaet': prioritaet,
      if (zielbetrag != null) 'zielbetrag': zielbetrag,
      if (zieldatum != null) 'zieldatum': zieldatum,
      if (bereitsGespart != null) 'bereits_gespart': bereitsGespart,
      if (geplanteRate != null) 'geplante_rate': geplanteRate,
    });
  }

  SparzieleCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String>? prioritaet,
    Value<double>? zielbetrag,
    Value<DateTime?>? zieldatum,
    Value<double>? bereitsGespart,
    Value<double>? geplanteRate,
  }) {
    return SparzieleCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      prioritaet: prioritaet ?? this.prioritaet,
      zielbetrag: zielbetrag ?? this.zielbetrag,
      zieldatum: zieldatum ?? this.zieldatum,
      bereitsGespart: bereitsGespart ?? this.bereitsGespart,
      geplanteRate: geplanteRate ?? this.geplanteRate,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (prioritaet.present) {
      map['prioritaet'] = Variable<String>(prioritaet.value);
    }
    if (zielbetrag.present) {
      map['zielbetrag'] = Variable<double>(zielbetrag.value);
    }
    if (zieldatum.present) {
      map['zieldatum'] = Variable<String>(
        $SparzieleTable.$converterzieldatumn.toSql(zieldatum.value),
      );
    }
    if (bereitsGespart.present) {
      map['bereits_gespart'] = Variable<double>(bereitsGespart.value);
    }
    if (geplanteRate.present) {
      map['geplante_rate'] = Variable<double>(geplanteRate.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SparzieleCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('prioritaet: $prioritaet, ')
          ..write('zielbetrag: $zielbetrag, ')
          ..write('zieldatum: $zieldatum, ')
          ..write('bereitsGespart: $bereitsGespart, ')
          ..write('geplanteRate: $geplanteRate')
          ..write(')'))
        .toString();
  }
}

class $VermoegensstaendeTable extends Vermoegensstaende
    with TableInfo<$VermoegensstaendeTable, VermoegensstandZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VermoegensstaendeTable(this.attachedDatabase, [this._alias]);
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> monat =
      GeneratedColumn<String>(
        'monat',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($VermoegensstaendeTable.$convertermonat);
  static const VerificationMeta _vermoegenMeta = const VerificationMeta(
    'vermoegen',
  );
  @override
  late final GeneratedColumn<double> vermoegen = GeneratedColumn<double>(
    'vermoegen',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _schuldenMeta = const VerificationMeta(
    'schulden',
  );
  @override
  late final GeneratedColumn<double> schulden = GeneratedColumn<double>(
    'schulden',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [monat, vermoegen, schulden];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'vermoegensstaende';
  @override
  VerificationContext validateIntegrity(
    Insertable<VermoegensstandZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('vermoegen')) {
      context.handle(
        _vermoegenMeta,
        vermoegen.isAcceptableOrUnknown(data['vermoegen']!, _vermoegenMeta),
      );
    } else if (isInserting) {
      context.missing(_vermoegenMeta);
    }
    if (data.containsKey('schulden')) {
      context.handle(
        _schuldenMeta,
        schulden.isAcceptableOrUnknown(data['schulden']!, _schuldenMeta),
      );
    } else if (isInserting) {
      context.missing(_schuldenMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {monat};
  @override
  VermoegensstandZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VermoegensstandZeile(
      monat: $VermoegensstaendeTable.$convertermonat.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}monat'],
        )!,
      ),
      vermoegen: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}vermoegen'],
      )!,
      schulden: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}schulden'],
      )!,
    );
  }

  @override
  $VermoegensstaendeTable createAlias(String alias) {
    return $VermoegensstaendeTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $convertermonat =
      const DatumConverter();
}

class VermoegensstandZeile extends DataClass
    implements Insertable<VermoegensstandZeile> {
  /// Letzter Tag des Monats.
  final DateTime monat;
  final double vermoegen;
  final double schulden;
  const VermoegensstandZeile({
    required this.monat,
    required this.vermoegen,
    required this.schulden,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    {
      map['monat'] = Variable<String>(
        $VermoegensstaendeTable.$convertermonat.toSql(monat),
      );
    }
    map['vermoegen'] = Variable<double>(vermoegen);
    map['schulden'] = Variable<double>(schulden);
    return map;
  }

  VermoegensstaendeCompanion toCompanion(bool nullToAbsent) {
    return VermoegensstaendeCompanion(
      monat: Value(monat),
      vermoegen: Value(vermoegen),
      schulden: Value(schulden),
    );
  }

  factory VermoegensstandZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VermoegensstandZeile(
      monat: serializer.fromJson<DateTime>(json['monat']),
      vermoegen: serializer.fromJson<double>(json['vermoegen']),
      schulden: serializer.fromJson<double>(json['schulden']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'monat': serializer.toJson<DateTime>(monat),
      'vermoegen': serializer.toJson<double>(vermoegen),
      'schulden': serializer.toJson<double>(schulden),
    };
  }

  VermoegensstandZeile copyWith({
    DateTime? monat,
    double? vermoegen,
    double? schulden,
  }) => VermoegensstandZeile(
    monat: monat ?? this.monat,
    vermoegen: vermoegen ?? this.vermoegen,
    schulden: schulden ?? this.schulden,
  );
  VermoegensstandZeile copyWithCompanion(VermoegensstaendeCompanion data) {
    return VermoegensstandZeile(
      monat: data.monat.present ? data.monat.value : this.monat,
      vermoegen: data.vermoegen.present ? data.vermoegen.value : this.vermoegen,
      schulden: data.schulden.present ? data.schulden.value : this.schulden,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VermoegensstandZeile(')
          ..write('monat: $monat, ')
          ..write('vermoegen: $vermoegen, ')
          ..write('schulden: $schulden')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(monat, vermoegen, schulden);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VermoegensstandZeile &&
          other.monat == this.monat &&
          other.vermoegen == this.vermoegen &&
          other.schulden == this.schulden);
}

class VermoegensstaendeCompanion extends UpdateCompanion<VermoegensstandZeile> {
  final Value<DateTime> monat;
  final Value<double> vermoegen;
  final Value<double> schulden;
  final Value<int> rowid;
  const VermoegensstaendeCompanion({
    this.monat = const Value.absent(),
    this.vermoegen = const Value.absent(),
    this.schulden = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  VermoegensstaendeCompanion.insert({
    required DateTime monat,
    required double vermoegen,
    required double schulden,
    this.rowid = const Value.absent(),
  }) : monat = Value(monat),
       vermoegen = Value(vermoegen),
       schulden = Value(schulden);
  static Insertable<VermoegensstandZeile> custom({
    Expression<String>? monat,
    Expression<double>? vermoegen,
    Expression<double>? schulden,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (monat != null) 'monat': monat,
      if (vermoegen != null) 'vermoegen': vermoegen,
      if (schulden != null) 'schulden': schulden,
      if (rowid != null) 'rowid': rowid,
    });
  }

  VermoegensstaendeCompanion copyWith({
    Value<DateTime>? monat,
    Value<double>? vermoegen,
    Value<double>? schulden,
    Value<int>? rowid,
  }) {
    return VermoegensstaendeCompanion(
      monat: monat ?? this.monat,
      vermoegen: vermoegen ?? this.vermoegen,
      schulden: schulden ?? this.schulden,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (monat.present) {
      map['monat'] = Variable<String>(
        $VermoegensstaendeTable.$convertermonat.toSql(monat.value),
      );
    }
    if (vermoegen.present) {
      map['vermoegen'] = Variable<double>(vermoegen.value);
    }
    if (schulden.present) {
      map['schulden'] = Variable<double>(schulden.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('VermoegensstaendeCompanion(')
          ..write('monat: $monat, ')
          ..write('vermoegen: $vermoegen, ')
          ..write('schulden: $schulden, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ZaehlerTable extends Zaehler
    with TableInfo<$ZaehlerTable, ZaehlerZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ZaehlerTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _mediumMeta = const VerificationMeta('medium');
  @override
  late final GeneratedColumn<String> medium = GeneratedColumn<String>(
    'medium',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _zaehlernummerMeta = const VerificationMeta(
    'zaehlernummer',
  );
  @override
  late final GeneratedColumn<String> zaehlernummer = GeneratedColumn<String>(
    'zaehlernummer',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _anbieterMeta = const VerificationMeta(
    'anbieter',
  );
  @override
  late final GeneratedColumn<String> anbieter = GeneratedColumn<String>(
    'anbieter',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _einheitMeta = const VerificationMeta(
    'einheit',
  );
  @override
  late final GeneratedColumn<String> einheit = GeneratedColumn<String>(
    'einheit',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _arbeitspreisMeta = const VerificationMeta(
    'arbeitspreis',
  );
  @override
  late final GeneratedColumn<double> arbeitspreis = GeneratedColumn<double>(
    'arbeitspreis',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _grundpreisMonatMeta = const VerificationMeta(
    'grundpreisMonat',
  );
  @override
  late final GeneratedColumn<double> grundpreisMonat = GeneratedColumn<double>(
    'grundpreis_monat',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _abschlagMonatMeta = const VerificationMeta(
    'abschlagMonat',
  );
  @override
  late final GeneratedColumn<double> abschlagMonat = GeneratedColumn<double>(
    'abschlag_monat',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String>
  abrechnungsbeginn = GeneratedColumn<String>(
    'abrechnungsbeginn',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  ).withConverter<DateTime?>($ZaehlerTable.$converterabrechnungsbeginnn);
  static const VerificationMeta _standBeiBeginnMeta = const VerificationMeta(
    'standBeiBeginn',
  );
  @override
  late final GeneratedColumn<double> standBeiBeginn = GeneratedColumn<double>(
    'stand_bei_beginn',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    medium,
    zaehlernummer,
    anbieter,
    einheit,
    arbeitspreis,
    grundpreisMonat,
    abschlagMonat,
    abrechnungsbeginn,
    standBeiBeginn,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'zaehler';
  @override
  VerificationContext validateIntegrity(
    Insertable<ZaehlerZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('medium')) {
      context.handle(
        _mediumMeta,
        medium.isAcceptableOrUnknown(data['medium']!, _mediumMeta),
      );
    } else if (isInserting) {
      context.missing(_mediumMeta);
    }
    if (data.containsKey('zaehlernummer')) {
      context.handle(
        _zaehlernummerMeta,
        zaehlernummer.isAcceptableOrUnknown(
          data['zaehlernummer']!,
          _zaehlernummerMeta,
        ),
      );
    }
    if (data.containsKey('anbieter')) {
      context.handle(
        _anbieterMeta,
        anbieter.isAcceptableOrUnknown(data['anbieter']!, _anbieterMeta),
      );
    }
    if (data.containsKey('einheit')) {
      context.handle(
        _einheitMeta,
        einheit.isAcceptableOrUnknown(data['einheit']!, _einheitMeta),
      );
    }
    if (data.containsKey('arbeitspreis')) {
      context.handle(
        _arbeitspreisMeta,
        arbeitspreis.isAcceptableOrUnknown(
          data['arbeitspreis']!,
          _arbeitspreisMeta,
        ),
      );
    }
    if (data.containsKey('grundpreis_monat')) {
      context.handle(
        _grundpreisMonatMeta,
        grundpreisMonat.isAcceptableOrUnknown(
          data['grundpreis_monat']!,
          _grundpreisMonatMeta,
        ),
      );
    }
    if (data.containsKey('abschlag_monat')) {
      context.handle(
        _abschlagMonatMeta,
        abschlagMonat.isAcceptableOrUnknown(
          data['abschlag_monat']!,
          _abschlagMonatMeta,
        ),
      );
    }
    if (data.containsKey('stand_bei_beginn')) {
      context.handle(
        _standBeiBeginnMeta,
        standBeiBeginn.isAcceptableOrUnknown(
          data['stand_bei_beginn']!,
          _standBeiBeginnMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ZaehlerZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ZaehlerZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      medium: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}medium'],
      )!,
      zaehlernummer: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}zaehlernummer'],
      )!,
      anbieter: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}anbieter'],
      )!,
      einheit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}einheit'],
      )!,
      arbeitspreis: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}arbeitspreis'],
      )!,
      grundpreisMonat: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}grundpreis_monat'],
      )!,
      abschlagMonat: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}abschlag_monat'],
      )!,
      abrechnungsbeginn: $ZaehlerTable.$converterabrechnungsbeginnn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}abrechnungsbeginn'],
        ),
      ),
      standBeiBeginn: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}stand_bei_beginn'],
      ),
    );
  }

  @override
  $ZaehlerTable createAlias(String alias) {
    return $ZaehlerTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterabrechnungsbeginn =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterabrechnungsbeginnn =
      NullAwareTypeConverter.wrap($converterabrechnungsbeginn);
}

class ZaehlerZeile extends DataClass implements Insertable<ZaehlerZeile> {
  final int id;
  final String name;
  final String medium;
  final String zaehlernummer;
  final String anbieter;

  /// Einheit des Zählerstands, z. B. „kWh“ oder „m³“.
  final String einheit;

  /// Preis je Einheit.
  final double arbeitspreis;
  final double grundpreisMonat;
  final double abschlagMonat;
  final DateTime? abrechnungsbeginn;
  final double? standBeiBeginn;
  const ZaehlerZeile({
    required this.id,
    required this.name,
    required this.medium,
    required this.zaehlernummer,
    required this.anbieter,
    required this.einheit,
    required this.arbeitspreis,
    required this.grundpreisMonat,
    required this.abschlagMonat,
    this.abrechnungsbeginn,
    this.standBeiBeginn,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['medium'] = Variable<String>(medium);
    map['zaehlernummer'] = Variable<String>(zaehlernummer);
    map['anbieter'] = Variable<String>(anbieter);
    map['einheit'] = Variable<String>(einheit);
    map['arbeitspreis'] = Variable<double>(arbeitspreis);
    map['grundpreis_monat'] = Variable<double>(grundpreisMonat);
    map['abschlag_monat'] = Variable<double>(abschlagMonat);
    if (!nullToAbsent || abrechnungsbeginn != null) {
      map['abrechnungsbeginn'] = Variable<String>(
        $ZaehlerTable.$converterabrechnungsbeginnn.toSql(abrechnungsbeginn),
      );
    }
    if (!nullToAbsent || standBeiBeginn != null) {
      map['stand_bei_beginn'] = Variable<double>(standBeiBeginn);
    }
    return map;
  }

  ZaehlerCompanion toCompanion(bool nullToAbsent) {
    return ZaehlerCompanion(
      id: Value(id),
      name: Value(name),
      medium: Value(medium),
      zaehlernummer: Value(zaehlernummer),
      anbieter: Value(anbieter),
      einheit: Value(einheit),
      arbeitspreis: Value(arbeitspreis),
      grundpreisMonat: Value(grundpreisMonat),
      abschlagMonat: Value(abschlagMonat),
      abrechnungsbeginn: abrechnungsbeginn == null && nullToAbsent
          ? const Value.absent()
          : Value(abrechnungsbeginn),
      standBeiBeginn: standBeiBeginn == null && nullToAbsent
          ? const Value.absent()
          : Value(standBeiBeginn),
    );
  }

  factory ZaehlerZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ZaehlerZeile(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      medium: serializer.fromJson<String>(json['medium']),
      zaehlernummer: serializer.fromJson<String>(json['zaehlernummer']),
      anbieter: serializer.fromJson<String>(json['anbieter']),
      einheit: serializer.fromJson<String>(json['einheit']),
      arbeitspreis: serializer.fromJson<double>(json['arbeitspreis']),
      grundpreisMonat: serializer.fromJson<double>(json['grundpreisMonat']),
      abschlagMonat: serializer.fromJson<double>(json['abschlagMonat']),
      abrechnungsbeginn: serializer.fromJson<DateTime?>(
        json['abrechnungsbeginn'],
      ),
      standBeiBeginn: serializer.fromJson<double?>(json['standBeiBeginn']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'medium': serializer.toJson<String>(medium),
      'zaehlernummer': serializer.toJson<String>(zaehlernummer),
      'anbieter': serializer.toJson<String>(anbieter),
      'einheit': serializer.toJson<String>(einheit),
      'arbeitspreis': serializer.toJson<double>(arbeitspreis),
      'grundpreisMonat': serializer.toJson<double>(grundpreisMonat),
      'abschlagMonat': serializer.toJson<double>(abschlagMonat),
      'abrechnungsbeginn': serializer.toJson<DateTime?>(abrechnungsbeginn),
      'standBeiBeginn': serializer.toJson<double?>(standBeiBeginn),
    };
  }

  ZaehlerZeile copyWith({
    int? id,
    String? name,
    String? medium,
    String? zaehlernummer,
    String? anbieter,
    String? einheit,
    double? arbeitspreis,
    double? grundpreisMonat,
    double? abschlagMonat,
    Value<DateTime?> abrechnungsbeginn = const Value.absent(),
    Value<double?> standBeiBeginn = const Value.absent(),
  }) => ZaehlerZeile(
    id: id ?? this.id,
    name: name ?? this.name,
    medium: medium ?? this.medium,
    zaehlernummer: zaehlernummer ?? this.zaehlernummer,
    anbieter: anbieter ?? this.anbieter,
    einheit: einheit ?? this.einheit,
    arbeitspreis: arbeitspreis ?? this.arbeitspreis,
    grundpreisMonat: grundpreisMonat ?? this.grundpreisMonat,
    abschlagMonat: abschlagMonat ?? this.abschlagMonat,
    abrechnungsbeginn: abrechnungsbeginn.present
        ? abrechnungsbeginn.value
        : this.abrechnungsbeginn,
    standBeiBeginn: standBeiBeginn.present
        ? standBeiBeginn.value
        : this.standBeiBeginn,
  );
  ZaehlerZeile copyWithCompanion(ZaehlerCompanion data) {
    return ZaehlerZeile(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      medium: data.medium.present ? data.medium.value : this.medium,
      zaehlernummer: data.zaehlernummer.present
          ? data.zaehlernummer.value
          : this.zaehlernummer,
      anbieter: data.anbieter.present ? data.anbieter.value : this.anbieter,
      einheit: data.einheit.present ? data.einheit.value : this.einheit,
      arbeitspreis: data.arbeitspreis.present
          ? data.arbeitspreis.value
          : this.arbeitspreis,
      grundpreisMonat: data.grundpreisMonat.present
          ? data.grundpreisMonat.value
          : this.grundpreisMonat,
      abschlagMonat: data.abschlagMonat.present
          ? data.abschlagMonat.value
          : this.abschlagMonat,
      abrechnungsbeginn: data.abrechnungsbeginn.present
          ? data.abrechnungsbeginn.value
          : this.abrechnungsbeginn,
      standBeiBeginn: data.standBeiBeginn.present
          ? data.standBeiBeginn.value
          : this.standBeiBeginn,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ZaehlerZeile(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('medium: $medium, ')
          ..write('zaehlernummer: $zaehlernummer, ')
          ..write('anbieter: $anbieter, ')
          ..write('einheit: $einheit, ')
          ..write('arbeitspreis: $arbeitspreis, ')
          ..write('grundpreisMonat: $grundpreisMonat, ')
          ..write('abschlagMonat: $abschlagMonat, ')
          ..write('abrechnungsbeginn: $abrechnungsbeginn, ')
          ..write('standBeiBeginn: $standBeiBeginn')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    medium,
    zaehlernummer,
    anbieter,
    einheit,
    arbeitspreis,
    grundpreisMonat,
    abschlagMonat,
    abrechnungsbeginn,
    standBeiBeginn,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ZaehlerZeile &&
          other.id == this.id &&
          other.name == this.name &&
          other.medium == this.medium &&
          other.zaehlernummer == this.zaehlernummer &&
          other.anbieter == this.anbieter &&
          other.einheit == this.einheit &&
          other.arbeitspreis == this.arbeitspreis &&
          other.grundpreisMonat == this.grundpreisMonat &&
          other.abschlagMonat == this.abschlagMonat &&
          other.abrechnungsbeginn == this.abrechnungsbeginn &&
          other.standBeiBeginn == this.standBeiBeginn);
}

class ZaehlerCompanion extends UpdateCompanion<ZaehlerZeile> {
  final Value<int> id;
  final Value<String> name;
  final Value<String> medium;
  final Value<String> zaehlernummer;
  final Value<String> anbieter;
  final Value<String> einheit;
  final Value<double> arbeitspreis;
  final Value<double> grundpreisMonat;
  final Value<double> abschlagMonat;
  final Value<DateTime?> abrechnungsbeginn;
  final Value<double?> standBeiBeginn;
  const ZaehlerCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.medium = const Value.absent(),
    this.zaehlernummer = const Value.absent(),
    this.anbieter = const Value.absent(),
    this.einheit = const Value.absent(),
    this.arbeitspreis = const Value.absent(),
    this.grundpreisMonat = const Value.absent(),
    this.abschlagMonat = const Value.absent(),
    this.abrechnungsbeginn = const Value.absent(),
    this.standBeiBeginn = const Value.absent(),
  });
  ZaehlerCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    required String medium,
    this.zaehlernummer = const Value.absent(),
    this.anbieter = const Value.absent(),
    this.einheit = const Value.absent(),
    this.arbeitspreis = const Value.absent(),
    this.grundpreisMonat = const Value.absent(),
    this.abschlagMonat = const Value.absent(),
    this.abrechnungsbeginn = const Value.absent(),
    this.standBeiBeginn = const Value.absent(),
  }) : name = Value(name),
       medium = Value(medium);
  static Insertable<ZaehlerZeile> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? medium,
    Expression<String>? zaehlernummer,
    Expression<String>? anbieter,
    Expression<String>? einheit,
    Expression<double>? arbeitspreis,
    Expression<double>? grundpreisMonat,
    Expression<double>? abschlagMonat,
    Expression<String>? abrechnungsbeginn,
    Expression<double>? standBeiBeginn,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (medium != null) 'medium': medium,
      if (zaehlernummer != null) 'zaehlernummer': zaehlernummer,
      if (anbieter != null) 'anbieter': anbieter,
      if (einheit != null) 'einheit': einheit,
      if (arbeitspreis != null) 'arbeitspreis': arbeitspreis,
      if (grundpreisMonat != null) 'grundpreis_monat': grundpreisMonat,
      if (abschlagMonat != null) 'abschlag_monat': abschlagMonat,
      if (abrechnungsbeginn != null) 'abrechnungsbeginn': abrechnungsbeginn,
      if (standBeiBeginn != null) 'stand_bei_beginn': standBeiBeginn,
    });
  }

  ZaehlerCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String>? medium,
    Value<String>? zaehlernummer,
    Value<String>? anbieter,
    Value<String>? einheit,
    Value<double>? arbeitspreis,
    Value<double>? grundpreisMonat,
    Value<double>? abschlagMonat,
    Value<DateTime?>? abrechnungsbeginn,
    Value<double?>? standBeiBeginn,
  }) {
    return ZaehlerCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      medium: medium ?? this.medium,
      zaehlernummer: zaehlernummer ?? this.zaehlernummer,
      anbieter: anbieter ?? this.anbieter,
      einheit: einheit ?? this.einheit,
      arbeitspreis: arbeitspreis ?? this.arbeitspreis,
      grundpreisMonat: grundpreisMonat ?? this.grundpreisMonat,
      abschlagMonat: abschlagMonat ?? this.abschlagMonat,
      abrechnungsbeginn: abrechnungsbeginn ?? this.abrechnungsbeginn,
      standBeiBeginn: standBeiBeginn ?? this.standBeiBeginn,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (medium.present) {
      map['medium'] = Variable<String>(medium.value);
    }
    if (zaehlernummer.present) {
      map['zaehlernummer'] = Variable<String>(zaehlernummer.value);
    }
    if (anbieter.present) {
      map['anbieter'] = Variable<String>(anbieter.value);
    }
    if (einheit.present) {
      map['einheit'] = Variable<String>(einheit.value);
    }
    if (arbeitspreis.present) {
      map['arbeitspreis'] = Variable<double>(arbeitspreis.value);
    }
    if (grundpreisMonat.present) {
      map['grundpreis_monat'] = Variable<double>(grundpreisMonat.value);
    }
    if (abschlagMonat.present) {
      map['abschlag_monat'] = Variable<double>(abschlagMonat.value);
    }
    if (abrechnungsbeginn.present) {
      map['abrechnungsbeginn'] = Variable<String>(
        $ZaehlerTable.$converterabrechnungsbeginnn.toSql(
          abrechnungsbeginn.value,
        ),
      );
    }
    if (standBeiBeginn.present) {
      map['stand_bei_beginn'] = Variable<double>(standBeiBeginn.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ZaehlerCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('medium: $medium, ')
          ..write('zaehlernummer: $zaehlernummer, ')
          ..write('anbieter: $anbieter, ')
          ..write('einheit: $einheit, ')
          ..write('arbeitspreis: $arbeitspreis, ')
          ..write('grundpreisMonat: $grundpreisMonat, ')
          ..write('abschlagMonat: $abschlagMonat, ')
          ..write('abrechnungsbeginn: $abrechnungsbeginn, ')
          ..write('standBeiBeginn: $standBeiBeginn')
          ..write(')'))
        .toString();
  }
}

class $ZaehlerstaendeTable extends Zaehlerstaende
    with TableInfo<$ZaehlerstaendeTable, ZaehlerstandZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ZaehlerstaendeTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _zaehlerIdMeta = const VerificationMeta(
    'zaehlerId',
  );
  @override
  late final GeneratedColumn<int> zaehlerId = GeneratedColumn<int>(
    'zaehler_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES zaehler (id)',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> datum =
      GeneratedColumn<String>(
        'datum',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($ZaehlerstaendeTable.$converterdatum);
  static const VerificationMeta _standMeta = const VerificationMeta('stand');
  @override
  late final GeneratedColumn<double> stand = GeneratedColumn<double>(
    'stand',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notizMeta = const VerificationMeta('notiz');
  @override
  late final GeneratedColumn<String> notiz = GeneratedColumn<String>(
    'notiz',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [id, zaehlerId, datum, stand, notiz];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'zaehlerstaende';
  @override
  VerificationContext validateIntegrity(
    Insertable<ZaehlerstandZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('zaehler_id')) {
      context.handle(
        _zaehlerIdMeta,
        zaehlerId.isAcceptableOrUnknown(data['zaehler_id']!, _zaehlerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_zaehlerIdMeta);
    }
    if (data.containsKey('stand')) {
      context.handle(
        _standMeta,
        stand.isAcceptableOrUnknown(data['stand']!, _standMeta),
      );
    } else if (isInserting) {
      context.missing(_standMeta);
    }
    if (data.containsKey('notiz')) {
      context.handle(
        _notizMeta,
        notiz.isAcceptableOrUnknown(data['notiz']!, _notizMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {zaehlerId, datum},
  ];
  @override
  ZaehlerstandZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ZaehlerstandZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      zaehlerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}zaehler_id'],
      )!,
      datum: $ZaehlerstaendeTable.$converterdatum.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}datum'],
        )!,
      ),
      stand: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}stand'],
      )!,
      notiz: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notiz'],
      )!,
    );
  }

  @override
  $ZaehlerstaendeTable createAlias(String alias) {
    return $ZaehlerstaendeTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterdatum =
      const DatumConverter();
}

class ZaehlerstandZeile extends DataClass
    implements Insertable<ZaehlerstandZeile> {
  final int id;
  final int zaehlerId;
  final DateTime datum;
  final double stand;
  final String notiz;
  const ZaehlerstandZeile({
    required this.id,
    required this.zaehlerId,
    required this.datum,
    required this.stand,
    required this.notiz,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['zaehler_id'] = Variable<int>(zaehlerId);
    {
      map['datum'] = Variable<String>(
        $ZaehlerstaendeTable.$converterdatum.toSql(datum),
      );
    }
    map['stand'] = Variable<double>(stand);
    map['notiz'] = Variable<String>(notiz);
    return map;
  }

  ZaehlerstaendeCompanion toCompanion(bool nullToAbsent) {
    return ZaehlerstaendeCompanion(
      id: Value(id),
      zaehlerId: Value(zaehlerId),
      datum: Value(datum),
      stand: Value(stand),
      notiz: Value(notiz),
    );
  }

  factory ZaehlerstandZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ZaehlerstandZeile(
      id: serializer.fromJson<int>(json['id']),
      zaehlerId: serializer.fromJson<int>(json['zaehlerId']),
      datum: serializer.fromJson<DateTime>(json['datum']),
      stand: serializer.fromJson<double>(json['stand']),
      notiz: serializer.fromJson<String>(json['notiz']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'zaehlerId': serializer.toJson<int>(zaehlerId),
      'datum': serializer.toJson<DateTime>(datum),
      'stand': serializer.toJson<double>(stand),
      'notiz': serializer.toJson<String>(notiz),
    };
  }

  ZaehlerstandZeile copyWith({
    int? id,
    int? zaehlerId,
    DateTime? datum,
    double? stand,
    String? notiz,
  }) => ZaehlerstandZeile(
    id: id ?? this.id,
    zaehlerId: zaehlerId ?? this.zaehlerId,
    datum: datum ?? this.datum,
    stand: stand ?? this.stand,
    notiz: notiz ?? this.notiz,
  );
  ZaehlerstandZeile copyWithCompanion(ZaehlerstaendeCompanion data) {
    return ZaehlerstandZeile(
      id: data.id.present ? data.id.value : this.id,
      zaehlerId: data.zaehlerId.present ? data.zaehlerId.value : this.zaehlerId,
      datum: data.datum.present ? data.datum.value : this.datum,
      stand: data.stand.present ? data.stand.value : this.stand,
      notiz: data.notiz.present ? data.notiz.value : this.notiz,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ZaehlerstandZeile(')
          ..write('id: $id, ')
          ..write('zaehlerId: $zaehlerId, ')
          ..write('datum: $datum, ')
          ..write('stand: $stand, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, zaehlerId, datum, stand, notiz);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ZaehlerstandZeile &&
          other.id == this.id &&
          other.zaehlerId == this.zaehlerId &&
          other.datum == this.datum &&
          other.stand == this.stand &&
          other.notiz == this.notiz);
}

class ZaehlerstaendeCompanion extends UpdateCompanion<ZaehlerstandZeile> {
  final Value<int> id;
  final Value<int> zaehlerId;
  final Value<DateTime> datum;
  final Value<double> stand;
  final Value<String> notiz;
  const ZaehlerstaendeCompanion({
    this.id = const Value.absent(),
    this.zaehlerId = const Value.absent(),
    this.datum = const Value.absent(),
    this.stand = const Value.absent(),
    this.notiz = const Value.absent(),
  });
  ZaehlerstaendeCompanion.insert({
    this.id = const Value.absent(),
    required int zaehlerId,
    required DateTime datum,
    required double stand,
    this.notiz = const Value.absent(),
  }) : zaehlerId = Value(zaehlerId),
       datum = Value(datum),
       stand = Value(stand);
  static Insertable<ZaehlerstandZeile> custom({
    Expression<int>? id,
    Expression<int>? zaehlerId,
    Expression<String>? datum,
    Expression<double>? stand,
    Expression<String>? notiz,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (zaehlerId != null) 'zaehler_id': zaehlerId,
      if (datum != null) 'datum': datum,
      if (stand != null) 'stand': stand,
      if (notiz != null) 'notiz': notiz,
    });
  }

  ZaehlerstaendeCompanion copyWith({
    Value<int>? id,
    Value<int>? zaehlerId,
    Value<DateTime>? datum,
    Value<double>? stand,
    Value<String>? notiz,
  }) {
    return ZaehlerstaendeCompanion(
      id: id ?? this.id,
      zaehlerId: zaehlerId ?? this.zaehlerId,
      datum: datum ?? this.datum,
      stand: stand ?? this.stand,
      notiz: notiz ?? this.notiz,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (zaehlerId.present) {
      map['zaehler_id'] = Variable<int>(zaehlerId.value);
    }
    if (datum.present) {
      map['datum'] = Variable<String>(
        $ZaehlerstaendeTable.$converterdatum.toSql(datum.value),
      );
    }
    if (stand.present) {
      map['stand'] = Variable<double>(stand.value);
    }
    if (notiz.present) {
      map['notiz'] = Variable<String>(notiz.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ZaehlerstaendeCompanion(')
          ..write('id: $id, ')
          ..write('zaehlerId: $zaehlerId, ')
          ..write('datum: $datum, ')
          ..write('stand: $stand, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }
}

class $NebenkosteneckdatenTable extends Nebenkosteneckdaten
    with TableInfo<$NebenkosteneckdatenTable, NebenkosteneckdatenZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $NebenkosteneckdatenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _wohnformMeta = const VerificationMeta(
    'wohnform',
  );
  @override
  late final GeneratedColumn<String> wohnform = GeneratedColumn<String>(
    'wohnform',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Miete'),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> von =
      GeneratedColumn<String>(
        'von',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($NebenkosteneckdatenTable.$convertervonn);
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> bis =
      GeneratedColumn<String>(
        'bis',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($NebenkosteneckdatenTable.$converterbisn);
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> erhaltenAm =
      GeneratedColumn<String>(
        'erhalten_am',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>(
        $NebenkosteneckdatenTable.$convertererhaltenAmn,
      );
  static const VerificationMeta _wohnflaecheMeta = const VerificationMeta(
    'wohnflaeche',
  );
  @override
  late final GeneratedColumn<double> wohnflaeche = GeneratedColumn<double>(
    'wohnflaeche',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _wohnflaecheHausMeta = const VerificationMeta(
    'wohnflaecheHaus',
  );
  @override
  late final GeneratedColumn<double> wohnflaecheHaus = GeneratedColumn<double>(
    'wohnflaeche_haus',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _personenMeta = const VerificationMeta(
    'personen',
  );
  @override
  late final GeneratedColumn<int> personen = GeneratedColumn<int>(
    'personen',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _personenHausMeta = const VerificationMeta(
    'personenHaus',
  );
  @override
  late final GeneratedColumn<int> personenHaus = GeneratedColumn<int>(
    'personen_haus',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _einheitenMeta = const VerificationMeta(
    'einheiten',
  );
  @override
  late final GeneratedColumn<int> einheiten = GeneratedColumn<int>(
    'einheiten',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _vorauszahlungMonatMeta =
      const VerificationMeta('vorauszahlungMonat');
  @override
  late final GeneratedColumn<double> vorauszahlungMonat =
      GeneratedColumn<double>(
        'vorauszahlung_monat',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _vergleichswertMeta = const VerificationMeta(
    'vergleichswert',
  );
  @override
  late final GeneratedColumn<double> vergleichswert = GeneratedColumn<double>(
    'vergleichswert',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    wohnform,
    von,
    bis,
    erhaltenAm,
    wohnflaeche,
    wohnflaecheHaus,
    personen,
    personenHaus,
    einheiten,
    vorauszahlungMonat,
    vergleichswert,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'nebenkosteneckdaten';
  @override
  VerificationContext validateIntegrity(
    Insertable<NebenkosteneckdatenZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('wohnform')) {
      context.handle(
        _wohnformMeta,
        wohnform.isAcceptableOrUnknown(data['wohnform']!, _wohnformMeta),
      );
    }
    if (data.containsKey('wohnflaeche')) {
      context.handle(
        _wohnflaecheMeta,
        wohnflaeche.isAcceptableOrUnknown(
          data['wohnflaeche']!,
          _wohnflaecheMeta,
        ),
      );
    }
    if (data.containsKey('wohnflaeche_haus')) {
      context.handle(
        _wohnflaecheHausMeta,
        wohnflaecheHaus.isAcceptableOrUnknown(
          data['wohnflaeche_haus']!,
          _wohnflaecheHausMeta,
        ),
      );
    }
    if (data.containsKey('personen')) {
      context.handle(
        _personenMeta,
        personen.isAcceptableOrUnknown(data['personen']!, _personenMeta),
      );
    }
    if (data.containsKey('personen_haus')) {
      context.handle(
        _personenHausMeta,
        personenHaus.isAcceptableOrUnknown(
          data['personen_haus']!,
          _personenHausMeta,
        ),
      );
    }
    if (data.containsKey('einheiten')) {
      context.handle(
        _einheitenMeta,
        einheiten.isAcceptableOrUnknown(data['einheiten']!, _einheitenMeta),
      );
    }
    if (data.containsKey('vorauszahlung_monat')) {
      context.handle(
        _vorauszahlungMonatMeta,
        vorauszahlungMonat.isAcceptableOrUnknown(
          data['vorauszahlung_monat']!,
          _vorauszahlungMonatMeta,
        ),
      );
    }
    if (data.containsKey('vergleichswert')) {
      context.handle(
        _vergleichswertMeta,
        vergleichswert.isAcceptableOrUnknown(
          data['vergleichswert']!,
          _vergleichswertMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  NebenkosteneckdatenZeile map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return NebenkosteneckdatenZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      wohnform: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}wohnform'],
      )!,
      von: $NebenkosteneckdatenTable.$convertervonn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}von'],
        ),
      ),
      bis: $NebenkosteneckdatenTable.$converterbisn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}bis'],
        ),
      ),
      erhaltenAm: $NebenkosteneckdatenTable.$convertererhaltenAmn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}erhalten_am'],
        ),
      ),
      wohnflaeche: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}wohnflaeche'],
      )!,
      wohnflaecheHaus: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}wohnflaeche_haus'],
      )!,
      personen: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}personen'],
      )!,
      personenHaus: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}personen_haus'],
      )!,
      einheiten: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}einheiten'],
      )!,
      vorauszahlungMonat: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}vorauszahlung_monat'],
      )!,
      vergleichswert: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}vergleichswert'],
      )!,
    );
  }

  @override
  $NebenkosteneckdatenTable createAlias(String alias) {
    return $NebenkosteneckdatenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $convertervon = const DatumConverter();
  static TypeConverter<DateTime?, String?> $convertervonn =
      NullAwareTypeConverter.wrap($convertervon);
  static TypeConverter<DateTime, String> $converterbis = const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterbisn =
      NullAwareTypeConverter.wrap($converterbis);
  static TypeConverter<DateTime, String> $convertererhaltenAm =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $convertererhaltenAmn =
      NullAwareTypeConverter.wrap($convertererhaltenAm);
}

class NebenkosteneckdatenZeile extends DataClass
    implements Insertable<NebenkosteneckdatenZeile> {
  final int id;

  /// „Miete“ oder „Eigenheim“.
  final String wohnform;
  final DateTime? von;
  final DateTime? bis;
  final DateTime? erhaltenAm;
  final double wohnflaeche;
  final double wohnflaecheHaus;
  final int personen;
  final int personenHaus;
  final int einheiten;
  final double vorauszahlungMonat;

  /// Eigener Richtwert in Euro pro m² und Monat.
  final double vergleichswert;
  const NebenkosteneckdatenZeile({
    required this.id,
    required this.wohnform,
    this.von,
    this.bis,
    this.erhaltenAm,
    required this.wohnflaeche,
    required this.wohnflaecheHaus,
    required this.personen,
    required this.personenHaus,
    required this.einheiten,
    required this.vorauszahlungMonat,
    required this.vergleichswert,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['wohnform'] = Variable<String>(wohnform);
    if (!nullToAbsent || von != null) {
      map['von'] = Variable<String>(
        $NebenkosteneckdatenTable.$convertervonn.toSql(von),
      );
    }
    if (!nullToAbsent || bis != null) {
      map['bis'] = Variable<String>(
        $NebenkosteneckdatenTable.$converterbisn.toSql(bis),
      );
    }
    if (!nullToAbsent || erhaltenAm != null) {
      map['erhalten_am'] = Variable<String>(
        $NebenkosteneckdatenTable.$convertererhaltenAmn.toSql(erhaltenAm),
      );
    }
    map['wohnflaeche'] = Variable<double>(wohnflaeche);
    map['wohnflaeche_haus'] = Variable<double>(wohnflaecheHaus);
    map['personen'] = Variable<int>(personen);
    map['personen_haus'] = Variable<int>(personenHaus);
    map['einheiten'] = Variable<int>(einheiten);
    map['vorauszahlung_monat'] = Variable<double>(vorauszahlungMonat);
    map['vergleichswert'] = Variable<double>(vergleichswert);
    return map;
  }

  NebenkosteneckdatenCompanion toCompanion(bool nullToAbsent) {
    return NebenkosteneckdatenCompanion(
      id: Value(id),
      wohnform: Value(wohnform),
      von: von == null && nullToAbsent ? const Value.absent() : Value(von),
      bis: bis == null && nullToAbsent ? const Value.absent() : Value(bis),
      erhaltenAm: erhaltenAm == null && nullToAbsent
          ? const Value.absent()
          : Value(erhaltenAm),
      wohnflaeche: Value(wohnflaeche),
      wohnflaecheHaus: Value(wohnflaecheHaus),
      personen: Value(personen),
      personenHaus: Value(personenHaus),
      einheiten: Value(einheiten),
      vorauszahlungMonat: Value(vorauszahlungMonat),
      vergleichswert: Value(vergleichswert),
    );
  }

  factory NebenkosteneckdatenZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return NebenkosteneckdatenZeile(
      id: serializer.fromJson<int>(json['id']),
      wohnform: serializer.fromJson<String>(json['wohnform']),
      von: serializer.fromJson<DateTime?>(json['von']),
      bis: serializer.fromJson<DateTime?>(json['bis']),
      erhaltenAm: serializer.fromJson<DateTime?>(json['erhaltenAm']),
      wohnflaeche: serializer.fromJson<double>(json['wohnflaeche']),
      wohnflaecheHaus: serializer.fromJson<double>(json['wohnflaecheHaus']),
      personen: serializer.fromJson<int>(json['personen']),
      personenHaus: serializer.fromJson<int>(json['personenHaus']),
      einheiten: serializer.fromJson<int>(json['einheiten']),
      vorauszahlungMonat: serializer.fromJson<double>(
        json['vorauszahlungMonat'],
      ),
      vergleichswert: serializer.fromJson<double>(json['vergleichswert']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'wohnform': serializer.toJson<String>(wohnform),
      'von': serializer.toJson<DateTime?>(von),
      'bis': serializer.toJson<DateTime?>(bis),
      'erhaltenAm': serializer.toJson<DateTime?>(erhaltenAm),
      'wohnflaeche': serializer.toJson<double>(wohnflaeche),
      'wohnflaecheHaus': serializer.toJson<double>(wohnflaecheHaus),
      'personen': serializer.toJson<int>(personen),
      'personenHaus': serializer.toJson<int>(personenHaus),
      'einheiten': serializer.toJson<int>(einheiten),
      'vorauszahlungMonat': serializer.toJson<double>(vorauszahlungMonat),
      'vergleichswert': serializer.toJson<double>(vergleichswert),
    };
  }

  NebenkosteneckdatenZeile copyWith({
    int? id,
    String? wohnform,
    Value<DateTime?> von = const Value.absent(),
    Value<DateTime?> bis = const Value.absent(),
    Value<DateTime?> erhaltenAm = const Value.absent(),
    double? wohnflaeche,
    double? wohnflaecheHaus,
    int? personen,
    int? personenHaus,
    int? einheiten,
    double? vorauszahlungMonat,
    double? vergleichswert,
  }) => NebenkosteneckdatenZeile(
    id: id ?? this.id,
    wohnform: wohnform ?? this.wohnform,
    von: von.present ? von.value : this.von,
    bis: bis.present ? bis.value : this.bis,
    erhaltenAm: erhaltenAm.present ? erhaltenAm.value : this.erhaltenAm,
    wohnflaeche: wohnflaeche ?? this.wohnflaeche,
    wohnflaecheHaus: wohnflaecheHaus ?? this.wohnflaecheHaus,
    personen: personen ?? this.personen,
    personenHaus: personenHaus ?? this.personenHaus,
    einheiten: einheiten ?? this.einheiten,
    vorauszahlungMonat: vorauszahlungMonat ?? this.vorauszahlungMonat,
    vergleichswert: vergleichswert ?? this.vergleichswert,
  );
  NebenkosteneckdatenZeile copyWithCompanion(
    NebenkosteneckdatenCompanion data,
  ) {
    return NebenkosteneckdatenZeile(
      id: data.id.present ? data.id.value : this.id,
      wohnform: data.wohnform.present ? data.wohnform.value : this.wohnform,
      von: data.von.present ? data.von.value : this.von,
      bis: data.bis.present ? data.bis.value : this.bis,
      erhaltenAm: data.erhaltenAm.present
          ? data.erhaltenAm.value
          : this.erhaltenAm,
      wohnflaeche: data.wohnflaeche.present
          ? data.wohnflaeche.value
          : this.wohnflaeche,
      wohnflaecheHaus: data.wohnflaecheHaus.present
          ? data.wohnflaecheHaus.value
          : this.wohnflaecheHaus,
      personen: data.personen.present ? data.personen.value : this.personen,
      personenHaus: data.personenHaus.present
          ? data.personenHaus.value
          : this.personenHaus,
      einheiten: data.einheiten.present ? data.einheiten.value : this.einheiten,
      vorauszahlungMonat: data.vorauszahlungMonat.present
          ? data.vorauszahlungMonat.value
          : this.vorauszahlungMonat,
      vergleichswert: data.vergleichswert.present
          ? data.vergleichswert.value
          : this.vergleichswert,
    );
  }

  @override
  String toString() {
    return (StringBuffer('NebenkosteneckdatenZeile(')
          ..write('id: $id, ')
          ..write('wohnform: $wohnform, ')
          ..write('von: $von, ')
          ..write('bis: $bis, ')
          ..write('erhaltenAm: $erhaltenAm, ')
          ..write('wohnflaeche: $wohnflaeche, ')
          ..write('wohnflaecheHaus: $wohnflaecheHaus, ')
          ..write('personen: $personen, ')
          ..write('personenHaus: $personenHaus, ')
          ..write('einheiten: $einheiten, ')
          ..write('vorauszahlungMonat: $vorauszahlungMonat, ')
          ..write('vergleichswert: $vergleichswert')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    wohnform,
    von,
    bis,
    erhaltenAm,
    wohnflaeche,
    wohnflaecheHaus,
    personen,
    personenHaus,
    einheiten,
    vorauszahlungMonat,
    vergleichswert,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NebenkosteneckdatenZeile &&
          other.id == this.id &&
          other.wohnform == this.wohnform &&
          other.von == this.von &&
          other.bis == this.bis &&
          other.erhaltenAm == this.erhaltenAm &&
          other.wohnflaeche == this.wohnflaeche &&
          other.wohnflaecheHaus == this.wohnflaecheHaus &&
          other.personen == this.personen &&
          other.personenHaus == this.personenHaus &&
          other.einheiten == this.einheiten &&
          other.vorauszahlungMonat == this.vorauszahlungMonat &&
          other.vergleichswert == this.vergleichswert);
}

class NebenkosteneckdatenCompanion
    extends UpdateCompanion<NebenkosteneckdatenZeile> {
  final Value<int> id;
  final Value<String> wohnform;
  final Value<DateTime?> von;
  final Value<DateTime?> bis;
  final Value<DateTime?> erhaltenAm;
  final Value<double> wohnflaeche;
  final Value<double> wohnflaecheHaus;
  final Value<int> personen;
  final Value<int> personenHaus;
  final Value<int> einheiten;
  final Value<double> vorauszahlungMonat;
  final Value<double> vergleichswert;
  const NebenkosteneckdatenCompanion({
    this.id = const Value.absent(),
    this.wohnform = const Value.absent(),
    this.von = const Value.absent(),
    this.bis = const Value.absent(),
    this.erhaltenAm = const Value.absent(),
    this.wohnflaeche = const Value.absent(),
    this.wohnflaecheHaus = const Value.absent(),
    this.personen = const Value.absent(),
    this.personenHaus = const Value.absent(),
    this.einheiten = const Value.absent(),
    this.vorauszahlungMonat = const Value.absent(),
    this.vergleichswert = const Value.absent(),
  });
  NebenkosteneckdatenCompanion.insert({
    this.id = const Value.absent(),
    this.wohnform = const Value.absent(),
    this.von = const Value.absent(),
    this.bis = const Value.absent(),
    this.erhaltenAm = const Value.absent(),
    this.wohnflaeche = const Value.absent(),
    this.wohnflaecheHaus = const Value.absent(),
    this.personen = const Value.absent(),
    this.personenHaus = const Value.absent(),
    this.einheiten = const Value.absent(),
    this.vorauszahlungMonat = const Value.absent(),
    this.vergleichswert = const Value.absent(),
  });
  static Insertable<NebenkosteneckdatenZeile> custom({
    Expression<int>? id,
    Expression<String>? wohnform,
    Expression<String>? von,
    Expression<String>? bis,
    Expression<String>? erhaltenAm,
    Expression<double>? wohnflaeche,
    Expression<double>? wohnflaecheHaus,
    Expression<int>? personen,
    Expression<int>? personenHaus,
    Expression<int>? einheiten,
    Expression<double>? vorauszahlungMonat,
    Expression<double>? vergleichswert,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (wohnform != null) 'wohnform': wohnform,
      if (von != null) 'von': von,
      if (bis != null) 'bis': bis,
      if (erhaltenAm != null) 'erhalten_am': erhaltenAm,
      if (wohnflaeche != null) 'wohnflaeche': wohnflaeche,
      if (wohnflaecheHaus != null) 'wohnflaeche_haus': wohnflaecheHaus,
      if (personen != null) 'personen': personen,
      if (personenHaus != null) 'personen_haus': personenHaus,
      if (einheiten != null) 'einheiten': einheiten,
      if (vorauszahlungMonat != null) 'vorauszahlung_monat': vorauszahlungMonat,
      if (vergleichswert != null) 'vergleichswert': vergleichswert,
    });
  }

  NebenkosteneckdatenCompanion copyWith({
    Value<int>? id,
    Value<String>? wohnform,
    Value<DateTime?>? von,
    Value<DateTime?>? bis,
    Value<DateTime?>? erhaltenAm,
    Value<double>? wohnflaeche,
    Value<double>? wohnflaecheHaus,
    Value<int>? personen,
    Value<int>? personenHaus,
    Value<int>? einheiten,
    Value<double>? vorauszahlungMonat,
    Value<double>? vergleichswert,
  }) {
    return NebenkosteneckdatenCompanion(
      id: id ?? this.id,
      wohnform: wohnform ?? this.wohnform,
      von: von ?? this.von,
      bis: bis ?? this.bis,
      erhaltenAm: erhaltenAm ?? this.erhaltenAm,
      wohnflaeche: wohnflaeche ?? this.wohnflaeche,
      wohnflaecheHaus: wohnflaecheHaus ?? this.wohnflaecheHaus,
      personen: personen ?? this.personen,
      personenHaus: personenHaus ?? this.personenHaus,
      einheiten: einheiten ?? this.einheiten,
      vorauszahlungMonat: vorauszahlungMonat ?? this.vorauszahlungMonat,
      vergleichswert: vergleichswert ?? this.vergleichswert,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (wohnform.present) {
      map['wohnform'] = Variable<String>(wohnform.value);
    }
    if (von.present) {
      map['von'] = Variable<String>(
        $NebenkosteneckdatenTable.$convertervonn.toSql(von.value),
      );
    }
    if (bis.present) {
      map['bis'] = Variable<String>(
        $NebenkosteneckdatenTable.$converterbisn.toSql(bis.value),
      );
    }
    if (erhaltenAm.present) {
      map['erhalten_am'] = Variable<String>(
        $NebenkosteneckdatenTable.$convertererhaltenAmn.toSql(erhaltenAm.value),
      );
    }
    if (wohnflaeche.present) {
      map['wohnflaeche'] = Variable<double>(wohnflaeche.value);
    }
    if (wohnflaecheHaus.present) {
      map['wohnflaeche_haus'] = Variable<double>(wohnflaecheHaus.value);
    }
    if (personen.present) {
      map['personen'] = Variable<int>(personen.value);
    }
    if (personenHaus.present) {
      map['personen_haus'] = Variable<int>(personenHaus.value);
    }
    if (einheiten.present) {
      map['einheiten'] = Variable<int>(einheiten.value);
    }
    if (vorauszahlungMonat.present) {
      map['vorauszahlung_monat'] = Variable<double>(vorauszahlungMonat.value);
    }
    if (vergleichswert.present) {
      map['vergleichswert'] = Variable<double>(vergleichswert.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('NebenkosteneckdatenCompanion(')
          ..write('id: $id, ')
          ..write('wohnform: $wohnform, ')
          ..write('von: $von, ')
          ..write('bis: $bis, ')
          ..write('erhaltenAm: $erhaltenAm, ')
          ..write('wohnflaeche: $wohnflaeche, ')
          ..write('wohnflaecheHaus: $wohnflaecheHaus, ')
          ..write('personen: $personen, ')
          ..write('personenHaus: $personenHaus, ')
          ..write('einheiten: $einheiten, ')
          ..write('vorauszahlungMonat: $vorauszahlungMonat, ')
          ..write('vergleichswert: $vergleichswert')
          ..write(')'))
        .toString();
  }
}

class $NebenkostenpositionenTable extends Nebenkostenpositionen
    with TableInfo<$NebenkostenpositionenTable, NebenkostenpositionZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $NebenkostenpositionenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _kostenartMeta = const VerificationMeta(
    'kostenart',
  );
  @override
  late final GeneratedColumn<String> kostenart = GeneratedColumn<String>(
    'kostenart',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _betrkvMeta = const VerificationMeta('betrkv');
  @override
  late final GeneratedColumn<String> betrkv = GeneratedColumn<String>(
    'betrkv',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _umlagefaehigMeta = const VerificationMeta(
    'umlagefaehig',
  );
  @override
  late final GeneratedColumn<bool> umlagefaehig = GeneratedColumn<bool>(
    'umlagefaehig',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("umlagefaehig" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _schluesselMeta = const VerificationMeta(
    'schluessel',
  );
  @override
  late final GeneratedColumn<String> schluessel = GeneratedColumn<String>(
    'schluessel',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kostenHausMeta = const VerificationMeta(
    'kostenHaus',
  );
  @override
  late final GeneratedColumn<double> kostenHaus = GeneratedColumn<double>(
    'kosten_haus',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _vorjahrAnteilMeta = const VerificationMeta(
    'vorjahrAnteil',
  );
  @override
  late final GeneratedColumn<double> vorjahrAnteil = GeneratedColumn<double>(
    'vorjahr_anteil',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _art35aMeta = const VerificationMeta('art35a');
  @override
  late final GeneratedColumn<String> art35a = GeneratedColumn<String>(
    'art35a',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('–'),
  );
  static const VerificationMeta _anteil35aMeta = const VerificationMeta(
    'anteil35a',
  );
  @override
  late final GeneratedColumn<double> anteil35a = GeneratedColumn<double>(
    'anteil35a',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kostenart,
    betrkv,
    umlagefaehig,
    schluessel,
    kostenHaus,
    vorjahrAnteil,
    art35a,
    anteil35a,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'nebenkostenpositionen';
  @override
  VerificationContext validateIntegrity(
    Insertable<NebenkostenpositionZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('kostenart')) {
      context.handle(
        _kostenartMeta,
        kostenart.isAcceptableOrUnknown(data['kostenart']!, _kostenartMeta),
      );
    } else if (isInserting) {
      context.missing(_kostenartMeta);
    }
    if (data.containsKey('betrkv')) {
      context.handle(
        _betrkvMeta,
        betrkv.isAcceptableOrUnknown(data['betrkv']!, _betrkvMeta),
      );
    }
    if (data.containsKey('umlagefaehig')) {
      context.handle(
        _umlagefaehigMeta,
        umlagefaehig.isAcceptableOrUnknown(
          data['umlagefaehig']!,
          _umlagefaehigMeta,
        ),
      );
    }
    if (data.containsKey('schluessel')) {
      context.handle(
        _schluesselMeta,
        schluessel.isAcceptableOrUnknown(data['schluessel']!, _schluesselMeta),
      );
    } else if (isInserting) {
      context.missing(_schluesselMeta);
    }
    if (data.containsKey('kosten_haus')) {
      context.handle(
        _kostenHausMeta,
        kostenHaus.isAcceptableOrUnknown(data['kosten_haus']!, _kostenHausMeta),
      );
    }
    if (data.containsKey('vorjahr_anteil')) {
      context.handle(
        _vorjahrAnteilMeta,
        vorjahrAnteil.isAcceptableOrUnknown(
          data['vorjahr_anteil']!,
          _vorjahrAnteilMeta,
        ),
      );
    }
    if (data.containsKey('art35a')) {
      context.handle(
        _art35aMeta,
        art35a.isAcceptableOrUnknown(data['art35a']!, _art35aMeta),
      );
    }
    if (data.containsKey('anteil35a')) {
      context.handle(
        _anteil35aMeta,
        anteil35a.isAcceptableOrUnknown(data['anteil35a']!, _anteil35aMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  NebenkostenpositionZeile map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return NebenkostenpositionZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      kostenart: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kostenart'],
      )!,
      betrkv: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}betrkv'],
      )!,
      umlagefaehig: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}umlagefaehig'],
      )!,
      schluessel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}schluessel'],
      )!,
      kostenHaus: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}kosten_haus'],
      )!,
      vorjahrAnteil: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}vorjahr_anteil'],
      ),
      art35a: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}art35a'],
      )!,
      anteil35a: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}anteil35a'],
      )!,
    );
  }

  @override
  $NebenkostenpositionenTable createAlias(String alias) {
    return $NebenkostenpositionenTable(attachedDatabase, alias);
  }
}

class NebenkostenpositionZeile extends DataClass
    implements Insertable<NebenkostenpositionZeile> {
  final int id;
  final String kostenart;

  /// Fundstelle in der Betriebskostenverordnung, z. B. „§ 2 Nr. 1“.
  final String betrkv;
  final bool umlagefaehig;

  /// Umlageschlüssel: „Wohnfläche“, „Personen“, „Einheiten“ oder „Direkt / Verbrauch“.
  final String schluessel;
  final double kostenHaus;
  final double? vorjahrAnteil;

  /// „–“, „Haushaltsnah“ oder „Handwerker“.
  final String art35a;
  final double anteil35a;
  const NebenkostenpositionZeile({
    required this.id,
    required this.kostenart,
    required this.betrkv,
    required this.umlagefaehig,
    required this.schluessel,
    required this.kostenHaus,
    this.vorjahrAnteil,
    required this.art35a,
    required this.anteil35a,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['kostenart'] = Variable<String>(kostenart);
    map['betrkv'] = Variable<String>(betrkv);
    map['umlagefaehig'] = Variable<bool>(umlagefaehig);
    map['schluessel'] = Variable<String>(schluessel);
    map['kosten_haus'] = Variable<double>(kostenHaus);
    if (!nullToAbsent || vorjahrAnteil != null) {
      map['vorjahr_anteil'] = Variable<double>(vorjahrAnteil);
    }
    map['art35a'] = Variable<String>(art35a);
    map['anteil35a'] = Variable<double>(anteil35a);
    return map;
  }

  NebenkostenpositionenCompanion toCompanion(bool nullToAbsent) {
    return NebenkostenpositionenCompanion(
      id: Value(id),
      kostenart: Value(kostenart),
      betrkv: Value(betrkv),
      umlagefaehig: Value(umlagefaehig),
      schluessel: Value(schluessel),
      kostenHaus: Value(kostenHaus),
      vorjahrAnteil: vorjahrAnteil == null && nullToAbsent
          ? const Value.absent()
          : Value(vorjahrAnteil),
      art35a: Value(art35a),
      anteil35a: Value(anteil35a),
    );
  }

  factory NebenkostenpositionZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return NebenkostenpositionZeile(
      id: serializer.fromJson<int>(json['id']),
      kostenart: serializer.fromJson<String>(json['kostenart']),
      betrkv: serializer.fromJson<String>(json['betrkv']),
      umlagefaehig: serializer.fromJson<bool>(json['umlagefaehig']),
      schluessel: serializer.fromJson<String>(json['schluessel']),
      kostenHaus: serializer.fromJson<double>(json['kostenHaus']),
      vorjahrAnteil: serializer.fromJson<double?>(json['vorjahrAnteil']),
      art35a: serializer.fromJson<String>(json['art35a']),
      anteil35a: serializer.fromJson<double>(json['anteil35a']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'kostenart': serializer.toJson<String>(kostenart),
      'betrkv': serializer.toJson<String>(betrkv),
      'umlagefaehig': serializer.toJson<bool>(umlagefaehig),
      'schluessel': serializer.toJson<String>(schluessel),
      'kostenHaus': serializer.toJson<double>(kostenHaus),
      'vorjahrAnteil': serializer.toJson<double?>(vorjahrAnteil),
      'art35a': serializer.toJson<String>(art35a),
      'anteil35a': serializer.toJson<double>(anteil35a),
    };
  }

  NebenkostenpositionZeile copyWith({
    int? id,
    String? kostenart,
    String? betrkv,
    bool? umlagefaehig,
    String? schluessel,
    double? kostenHaus,
    Value<double?> vorjahrAnteil = const Value.absent(),
    String? art35a,
    double? anteil35a,
  }) => NebenkostenpositionZeile(
    id: id ?? this.id,
    kostenart: kostenart ?? this.kostenart,
    betrkv: betrkv ?? this.betrkv,
    umlagefaehig: umlagefaehig ?? this.umlagefaehig,
    schluessel: schluessel ?? this.schluessel,
    kostenHaus: kostenHaus ?? this.kostenHaus,
    vorjahrAnteil: vorjahrAnteil.present
        ? vorjahrAnteil.value
        : this.vorjahrAnteil,
    art35a: art35a ?? this.art35a,
    anteil35a: anteil35a ?? this.anteil35a,
  );
  NebenkostenpositionZeile copyWithCompanion(
    NebenkostenpositionenCompanion data,
  ) {
    return NebenkostenpositionZeile(
      id: data.id.present ? data.id.value : this.id,
      kostenart: data.kostenart.present ? data.kostenart.value : this.kostenart,
      betrkv: data.betrkv.present ? data.betrkv.value : this.betrkv,
      umlagefaehig: data.umlagefaehig.present
          ? data.umlagefaehig.value
          : this.umlagefaehig,
      schluessel: data.schluessel.present
          ? data.schluessel.value
          : this.schluessel,
      kostenHaus: data.kostenHaus.present
          ? data.kostenHaus.value
          : this.kostenHaus,
      vorjahrAnteil: data.vorjahrAnteil.present
          ? data.vorjahrAnteil.value
          : this.vorjahrAnteil,
      art35a: data.art35a.present ? data.art35a.value : this.art35a,
      anteil35a: data.anteil35a.present ? data.anteil35a.value : this.anteil35a,
    );
  }

  @override
  String toString() {
    return (StringBuffer('NebenkostenpositionZeile(')
          ..write('id: $id, ')
          ..write('kostenart: $kostenart, ')
          ..write('betrkv: $betrkv, ')
          ..write('umlagefaehig: $umlagefaehig, ')
          ..write('schluessel: $schluessel, ')
          ..write('kostenHaus: $kostenHaus, ')
          ..write('vorjahrAnteil: $vorjahrAnteil, ')
          ..write('art35a: $art35a, ')
          ..write('anteil35a: $anteil35a')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    kostenart,
    betrkv,
    umlagefaehig,
    schluessel,
    kostenHaus,
    vorjahrAnteil,
    art35a,
    anteil35a,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NebenkostenpositionZeile &&
          other.id == this.id &&
          other.kostenart == this.kostenart &&
          other.betrkv == this.betrkv &&
          other.umlagefaehig == this.umlagefaehig &&
          other.schluessel == this.schluessel &&
          other.kostenHaus == this.kostenHaus &&
          other.vorjahrAnteil == this.vorjahrAnteil &&
          other.art35a == this.art35a &&
          other.anteil35a == this.anteil35a);
}

class NebenkostenpositionenCompanion
    extends UpdateCompanion<NebenkostenpositionZeile> {
  final Value<int> id;
  final Value<String> kostenart;
  final Value<String> betrkv;
  final Value<bool> umlagefaehig;
  final Value<String> schluessel;
  final Value<double> kostenHaus;
  final Value<double?> vorjahrAnteil;
  final Value<String> art35a;
  final Value<double> anteil35a;
  const NebenkostenpositionenCompanion({
    this.id = const Value.absent(),
    this.kostenart = const Value.absent(),
    this.betrkv = const Value.absent(),
    this.umlagefaehig = const Value.absent(),
    this.schluessel = const Value.absent(),
    this.kostenHaus = const Value.absent(),
    this.vorjahrAnteil = const Value.absent(),
    this.art35a = const Value.absent(),
    this.anteil35a = const Value.absent(),
  });
  NebenkostenpositionenCompanion.insert({
    this.id = const Value.absent(),
    required String kostenart,
    this.betrkv = const Value.absent(),
    this.umlagefaehig = const Value.absent(),
    required String schluessel,
    this.kostenHaus = const Value.absent(),
    this.vorjahrAnteil = const Value.absent(),
    this.art35a = const Value.absent(),
    this.anteil35a = const Value.absent(),
  }) : kostenart = Value(kostenart),
       schluessel = Value(schluessel);
  static Insertable<NebenkostenpositionZeile> custom({
    Expression<int>? id,
    Expression<String>? kostenart,
    Expression<String>? betrkv,
    Expression<bool>? umlagefaehig,
    Expression<String>? schluessel,
    Expression<double>? kostenHaus,
    Expression<double>? vorjahrAnteil,
    Expression<String>? art35a,
    Expression<double>? anteil35a,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kostenart != null) 'kostenart': kostenart,
      if (betrkv != null) 'betrkv': betrkv,
      if (umlagefaehig != null) 'umlagefaehig': umlagefaehig,
      if (schluessel != null) 'schluessel': schluessel,
      if (kostenHaus != null) 'kosten_haus': kostenHaus,
      if (vorjahrAnteil != null) 'vorjahr_anteil': vorjahrAnteil,
      if (art35a != null) 'art35a': art35a,
      if (anteil35a != null) 'anteil35a': anteil35a,
    });
  }

  NebenkostenpositionenCompanion copyWith({
    Value<int>? id,
    Value<String>? kostenart,
    Value<String>? betrkv,
    Value<bool>? umlagefaehig,
    Value<String>? schluessel,
    Value<double>? kostenHaus,
    Value<double?>? vorjahrAnteil,
    Value<String>? art35a,
    Value<double>? anteil35a,
  }) {
    return NebenkostenpositionenCompanion(
      id: id ?? this.id,
      kostenart: kostenart ?? this.kostenart,
      betrkv: betrkv ?? this.betrkv,
      umlagefaehig: umlagefaehig ?? this.umlagefaehig,
      schluessel: schluessel ?? this.schluessel,
      kostenHaus: kostenHaus ?? this.kostenHaus,
      vorjahrAnteil: vorjahrAnteil ?? this.vorjahrAnteil,
      art35a: art35a ?? this.art35a,
      anteil35a: anteil35a ?? this.anteil35a,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (kostenart.present) {
      map['kostenart'] = Variable<String>(kostenart.value);
    }
    if (betrkv.present) {
      map['betrkv'] = Variable<String>(betrkv.value);
    }
    if (umlagefaehig.present) {
      map['umlagefaehig'] = Variable<bool>(umlagefaehig.value);
    }
    if (schluessel.present) {
      map['schluessel'] = Variable<String>(schluessel.value);
    }
    if (kostenHaus.present) {
      map['kosten_haus'] = Variable<double>(kostenHaus.value);
    }
    if (vorjahrAnteil.present) {
      map['vorjahr_anteil'] = Variable<double>(vorjahrAnteil.value);
    }
    if (art35a.present) {
      map['art35a'] = Variable<String>(art35a.value);
    }
    if (anteil35a.present) {
      map['anteil35a'] = Variable<double>(anteil35a.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('NebenkostenpositionenCompanion(')
          ..write('id: $id, ')
          ..write('kostenart: $kostenart, ')
          ..write('betrkv: $betrkv, ')
          ..write('umlagefaehig: $umlagefaehig, ')
          ..write('schluessel: $schluessel, ')
          ..write('kostenHaus: $kostenHaus, ')
          ..write('vorjahrAnteil: $vorjahrAnteil, ')
          ..write('art35a: $art35a, ')
          ..write('anteil35a: $anteil35a')
          ..write(')'))
        .toString();
  }
}

class $BaufinanzierungenTable extends Baufinanzierungen
    with TableInfo<$BaufinanzierungenTable, BaufinanzierungZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BaufinanzierungenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _aktivMeta = const VerificationMeta('aktiv');
  @override
  late final GeneratedColumn<bool> aktiv = GeneratedColumn<bool>(
    'aktiv',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("aktiv" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _darlehenMeta = const VerificationMeta(
    'darlehen',
  );
  @override
  late final GeneratedColumn<double> darlehen = GeneratedColumn<double>(
    'darlehen',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sollzinsMeta = const VerificationMeta(
    'sollzins',
  );
  @override
  late final GeneratedColumn<double> sollzins = GeneratedColumn<double>(
    'sollzins',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tilgungMeta = const VerificationMeta(
    'tilgung',
  );
  @override
  late final GeneratedColumn<double> tilgung = GeneratedColumn<double>(
    'tilgung',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> ersteRate =
      GeneratedColumn<String>(
        'erste_rate',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($BaufinanzierungenTable.$converterersteRate);
  static const VerificationMeta _bindungJahreMeta = const VerificationMeta(
    'bindungJahre',
  );
  @override
  late final GeneratedColumn<int> bindungJahre = GeneratedColumn<int>(
    'bindung_jahre',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sondertilgungMeta = const VerificationMeta(
    'sondertilgung',
  );
  @override
  late final GeneratedColumn<double> sondertilgung = GeneratedColumn<double>(
    'sondertilgung',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _restlaufzeitJahreMeta = const VerificationMeta(
    'restlaufzeitJahre',
  );
  @override
  late final GeneratedColumn<int> restlaufzeitJahre = GeneratedColumn<int>(
    'restlaufzeit_jahre',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(15),
  );
  static const VerificationMeta _stressZinsMeta = const VerificationMeta(
    'stressZins',
  );
  @override
  late final GeneratedColumn<double> stressZins = GeneratedColumn<double>(
    'stress_zins',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.05),
  );
  static const VerificationMeta _anschlussZinsMeta = const VerificationMeta(
    'anschlussZins',
  );
  @override
  late final GeneratedColumn<double> anschlussZins = GeneratedColumn<double>(
    'anschluss_zins',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.04),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    aktiv,
    darlehen,
    sollzins,
    tilgung,
    ersteRate,
    bindungJahre,
    sondertilgung,
    restlaufzeitJahre,
    stressZins,
    anschlussZins,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'baufinanzierungen';
  @override
  VerificationContext validateIntegrity(
    Insertable<BaufinanzierungZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('aktiv')) {
      context.handle(
        _aktivMeta,
        aktiv.isAcceptableOrUnknown(data['aktiv']!, _aktivMeta),
      );
    }
    if (data.containsKey('darlehen')) {
      context.handle(
        _darlehenMeta,
        darlehen.isAcceptableOrUnknown(data['darlehen']!, _darlehenMeta),
      );
    } else if (isInserting) {
      context.missing(_darlehenMeta);
    }
    if (data.containsKey('sollzins')) {
      context.handle(
        _sollzinsMeta,
        sollzins.isAcceptableOrUnknown(data['sollzins']!, _sollzinsMeta),
      );
    } else if (isInserting) {
      context.missing(_sollzinsMeta);
    }
    if (data.containsKey('tilgung')) {
      context.handle(
        _tilgungMeta,
        tilgung.isAcceptableOrUnknown(data['tilgung']!, _tilgungMeta),
      );
    } else if (isInserting) {
      context.missing(_tilgungMeta);
    }
    if (data.containsKey('bindung_jahre')) {
      context.handle(
        _bindungJahreMeta,
        bindungJahre.isAcceptableOrUnknown(
          data['bindung_jahre']!,
          _bindungJahreMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bindungJahreMeta);
    }
    if (data.containsKey('sondertilgung')) {
      context.handle(
        _sondertilgungMeta,
        sondertilgung.isAcceptableOrUnknown(
          data['sondertilgung']!,
          _sondertilgungMeta,
        ),
      );
    }
    if (data.containsKey('restlaufzeit_jahre')) {
      context.handle(
        _restlaufzeitJahreMeta,
        restlaufzeitJahre.isAcceptableOrUnknown(
          data['restlaufzeit_jahre']!,
          _restlaufzeitJahreMeta,
        ),
      );
    }
    if (data.containsKey('stress_zins')) {
      context.handle(
        _stressZinsMeta,
        stressZins.isAcceptableOrUnknown(data['stress_zins']!, _stressZinsMeta),
      );
    }
    if (data.containsKey('anschluss_zins')) {
      context.handle(
        _anschlussZinsMeta,
        anschlussZins.isAcceptableOrUnknown(
          data['anschluss_zins']!,
          _anschlussZinsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  BaufinanzierungZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BaufinanzierungZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      aktiv: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}aktiv'],
      )!,
      darlehen: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}darlehen'],
      )!,
      sollzins: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}sollzins'],
      )!,
      tilgung: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}tilgung'],
      )!,
      ersteRate: $BaufinanzierungenTable.$converterersteRate.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}erste_rate'],
        )!,
      ),
      bindungJahre: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bindung_jahre'],
      )!,
      sondertilgung: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}sondertilgung'],
      )!,
      restlaufzeitJahre: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}restlaufzeit_jahre'],
      )!,
      stressZins: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}stress_zins'],
      )!,
      anschlussZins: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}anschluss_zins'],
      )!,
    );
  }

  @override
  $BaufinanzierungenTable createAlias(String alias) {
    return $BaufinanzierungenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterersteRate =
      const DatumConverter();
}

class BaufinanzierungZeile extends DataClass
    implements Insertable<BaufinanzierungZeile> {
  final int id;

  /// Ob das Darlehen in Termine und Dashboard einfließt (`BF_Aktiv`).
  final bool aktiv;
  final double darlehen;

  /// Sollzins und anfängliche Tilgung pro Jahr als Anteil (0,034 = 3,4 %).
  final double sollzins;
  final double tilgung;
  final DateTime ersteRate;
  final int bindungJahre;
  final double sondertilgung;

  /// Gewünschte Restlaufzeit nach der Zinsbindung in Jahren.
  final int restlaufzeitJahre;
  final double stressZins;
  final double anschlussZins;
  const BaufinanzierungZeile({
    required this.id,
    required this.aktiv,
    required this.darlehen,
    required this.sollzins,
    required this.tilgung,
    required this.ersteRate,
    required this.bindungJahre,
    required this.sondertilgung,
    required this.restlaufzeitJahre,
    required this.stressZins,
    required this.anschlussZins,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['aktiv'] = Variable<bool>(aktiv);
    map['darlehen'] = Variable<double>(darlehen);
    map['sollzins'] = Variable<double>(sollzins);
    map['tilgung'] = Variable<double>(tilgung);
    {
      map['erste_rate'] = Variable<String>(
        $BaufinanzierungenTable.$converterersteRate.toSql(ersteRate),
      );
    }
    map['bindung_jahre'] = Variable<int>(bindungJahre);
    map['sondertilgung'] = Variable<double>(sondertilgung);
    map['restlaufzeit_jahre'] = Variable<int>(restlaufzeitJahre);
    map['stress_zins'] = Variable<double>(stressZins);
    map['anschluss_zins'] = Variable<double>(anschlussZins);
    return map;
  }

  BaufinanzierungenCompanion toCompanion(bool nullToAbsent) {
    return BaufinanzierungenCompanion(
      id: Value(id),
      aktiv: Value(aktiv),
      darlehen: Value(darlehen),
      sollzins: Value(sollzins),
      tilgung: Value(tilgung),
      ersteRate: Value(ersteRate),
      bindungJahre: Value(bindungJahre),
      sondertilgung: Value(sondertilgung),
      restlaufzeitJahre: Value(restlaufzeitJahre),
      stressZins: Value(stressZins),
      anschlussZins: Value(anschlussZins),
    );
  }

  factory BaufinanzierungZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BaufinanzierungZeile(
      id: serializer.fromJson<int>(json['id']),
      aktiv: serializer.fromJson<bool>(json['aktiv']),
      darlehen: serializer.fromJson<double>(json['darlehen']),
      sollzins: serializer.fromJson<double>(json['sollzins']),
      tilgung: serializer.fromJson<double>(json['tilgung']),
      ersteRate: serializer.fromJson<DateTime>(json['ersteRate']),
      bindungJahre: serializer.fromJson<int>(json['bindungJahre']),
      sondertilgung: serializer.fromJson<double>(json['sondertilgung']),
      restlaufzeitJahre: serializer.fromJson<int>(json['restlaufzeitJahre']),
      stressZins: serializer.fromJson<double>(json['stressZins']),
      anschlussZins: serializer.fromJson<double>(json['anschlussZins']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'aktiv': serializer.toJson<bool>(aktiv),
      'darlehen': serializer.toJson<double>(darlehen),
      'sollzins': serializer.toJson<double>(sollzins),
      'tilgung': serializer.toJson<double>(tilgung),
      'ersteRate': serializer.toJson<DateTime>(ersteRate),
      'bindungJahre': serializer.toJson<int>(bindungJahre),
      'sondertilgung': serializer.toJson<double>(sondertilgung),
      'restlaufzeitJahre': serializer.toJson<int>(restlaufzeitJahre),
      'stressZins': serializer.toJson<double>(stressZins),
      'anschlussZins': serializer.toJson<double>(anschlussZins),
    };
  }

  BaufinanzierungZeile copyWith({
    int? id,
    bool? aktiv,
    double? darlehen,
    double? sollzins,
    double? tilgung,
    DateTime? ersteRate,
    int? bindungJahre,
    double? sondertilgung,
    int? restlaufzeitJahre,
    double? stressZins,
    double? anschlussZins,
  }) => BaufinanzierungZeile(
    id: id ?? this.id,
    aktiv: aktiv ?? this.aktiv,
    darlehen: darlehen ?? this.darlehen,
    sollzins: sollzins ?? this.sollzins,
    tilgung: tilgung ?? this.tilgung,
    ersteRate: ersteRate ?? this.ersteRate,
    bindungJahre: bindungJahre ?? this.bindungJahre,
    sondertilgung: sondertilgung ?? this.sondertilgung,
    restlaufzeitJahre: restlaufzeitJahre ?? this.restlaufzeitJahre,
    stressZins: stressZins ?? this.stressZins,
    anschlussZins: anschlussZins ?? this.anschlussZins,
  );
  BaufinanzierungZeile copyWithCompanion(BaufinanzierungenCompanion data) {
    return BaufinanzierungZeile(
      id: data.id.present ? data.id.value : this.id,
      aktiv: data.aktiv.present ? data.aktiv.value : this.aktiv,
      darlehen: data.darlehen.present ? data.darlehen.value : this.darlehen,
      sollzins: data.sollzins.present ? data.sollzins.value : this.sollzins,
      tilgung: data.tilgung.present ? data.tilgung.value : this.tilgung,
      ersteRate: data.ersteRate.present ? data.ersteRate.value : this.ersteRate,
      bindungJahre: data.bindungJahre.present
          ? data.bindungJahre.value
          : this.bindungJahre,
      sondertilgung: data.sondertilgung.present
          ? data.sondertilgung.value
          : this.sondertilgung,
      restlaufzeitJahre: data.restlaufzeitJahre.present
          ? data.restlaufzeitJahre.value
          : this.restlaufzeitJahre,
      stressZins: data.stressZins.present
          ? data.stressZins.value
          : this.stressZins,
      anschlussZins: data.anschlussZins.present
          ? data.anschlussZins.value
          : this.anschlussZins,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BaufinanzierungZeile(')
          ..write('id: $id, ')
          ..write('aktiv: $aktiv, ')
          ..write('darlehen: $darlehen, ')
          ..write('sollzins: $sollzins, ')
          ..write('tilgung: $tilgung, ')
          ..write('ersteRate: $ersteRate, ')
          ..write('bindungJahre: $bindungJahre, ')
          ..write('sondertilgung: $sondertilgung, ')
          ..write('restlaufzeitJahre: $restlaufzeitJahre, ')
          ..write('stressZins: $stressZins, ')
          ..write('anschlussZins: $anschlussZins')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    aktiv,
    darlehen,
    sollzins,
    tilgung,
    ersteRate,
    bindungJahre,
    sondertilgung,
    restlaufzeitJahre,
    stressZins,
    anschlussZins,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BaufinanzierungZeile &&
          other.id == this.id &&
          other.aktiv == this.aktiv &&
          other.darlehen == this.darlehen &&
          other.sollzins == this.sollzins &&
          other.tilgung == this.tilgung &&
          other.ersteRate == this.ersteRate &&
          other.bindungJahre == this.bindungJahre &&
          other.sondertilgung == this.sondertilgung &&
          other.restlaufzeitJahre == this.restlaufzeitJahre &&
          other.stressZins == this.stressZins &&
          other.anschlussZins == this.anschlussZins);
}

class BaufinanzierungenCompanion extends UpdateCompanion<BaufinanzierungZeile> {
  final Value<int> id;
  final Value<bool> aktiv;
  final Value<double> darlehen;
  final Value<double> sollzins;
  final Value<double> tilgung;
  final Value<DateTime> ersteRate;
  final Value<int> bindungJahre;
  final Value<double> sondertilgung;
  final Value<int> restlaufzeitJahre;
  final Value<double> stressZins;
  final Value<double> anschlussZins;
  const BaufinanzierungenCompanion({
    this.id = const Value.absent(),
    this.aktiv = const Value.absent(),
    this.darlehen = const Value.absent(),
    this.sollzins = const Value.absent(),
    this.tilgung = const Value.absent(),
    this.ersteRate = const Value.absent(),
    this.bindungJahre = const Value.absent(),
    this.sondertilgung = const Value.absent(),
    this.restlaufzeitJahre = const Value.absent(),
    this.stressZins = const Value.absent(),
    this.anschlussZins = const Value.absent(),
  });
  BaufinanzierungenCompanion.insert({
    this.id = const Value.absent(),
    this.aktiv = const Value.absent(),
    required double darlehen,
    required double sollzins,
    required double tilgung,
    required DateTime ersteRate,
    required int bindungJahre,
    this.sondertilgung = const Value.absent(),
    this.restlaufzeitJahre = const Value.absent(),
    this.stressZins = const Value.absent(),
    this.anschlussZins = const Value.absent(),
  }) : darlehen = Value(darlehen),
       sollzins = Value(sollzins),
       tilgung = Value(tilgung),
       ersteRate = Value(ersteRate),
       bindungJahre = Value(bindungJahre);
  static Insertable<BaufinanzierungZeile> custom({
    Expression<int>? id,
    Expression<bool>? aktiv,
    Expression<double>? darlehen,
    Expression<double>? sollzins,
    Expression<double>? tilgung,
    Expression<String>? ersteRate,
    Expression<int>? bindungJahre,
    Expression<double>? sondertilgung,
    Expression<int>? restlaufzeitJahre,
    Expression<double>? stressZins,
    Expression<double>? anschlussZins,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (aktiv != null) 'aktiv': aktiv,
      if (darlehen != null) 'darlehen': darlehen,
      if (sollzins != null) 'sollzins': sollzins,
      if (tilgung != null) 'tilgung': tilgung,
      if (ersteRate != null) 'erste_rate': ersteRate,
      if (bindungJahre != null) 'bindung_jahre': bindungJahre,
      if (sondertilgung != null) 'sondertilgung': sondertilgung,
      if (restlaufzeitJahre != null) 'restlaufzeit_jahre': restlaufzeitJahre,
      if (stressZins != null) 'stress_zins': stressZins,
      if (anschlussZins != null) 'anschluss_zins': anschlussZins,
    });
  }

  BaufinanzierungenCompanion copyWith({
    Value<int>? id,
    Value<bool>? aktiv,
    Value<double>? darlehen,
    Value<double>? sollzins,
    Value<double>? tilgung,
    Value<DateTime>? ersteRate,
    Value<int>? bindungJahre,
    Value<double>? sondertilgung,
    Value<int>? restlaufzeitJahre,
    Value<double>? stressZins,
    Value<double>? anschlussZins,
  }) {
    return BaufinanzierungenCompanion(
      id: id ?? this.id,
      aktiv: aktiv ?? this.aktiv,
      darlehen: darlehen ?? this.darlehen,
      sollzins: sollzins ?? this.sollzins,
      tilgung: tilgung ?? this.tilgung,
      ersteRate: ersteRate ?? this.ersteRate,
      bindungJahre: bindungJahre ?? this.bindungJahre,
      sondertilgung: sondertilgung ?? this.sondertilgung,
      restlaufzeitJahre: restlaufzeitJahre ?? this.restlaufzeitJahre,
      stressZins: stressZins ?? this.stressZins,
      anschlussZins: anschlussZins ?? this.anschlussZins,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (aktiv.present) {
      map['aktiv'] = Variable<bool>(aktiv.value);
    }
    if (darlehen.present) {
      map['darlehen'] = Variable<double>(darlehen.value);
    }
    if (sollzins.present) {
      map['sollzins'] = Variable<double>(sollzins.value);
    }
    if (tilgung.present) {
      map['tilgung'] = Variable<double>(tilgung.value);
    }
    if (ersteRate.present) {
      map['erste_rate'] = Variable<String>(
        $BaufinanzierungenTable.$converterersteRate.toSql(ersteRate.value),
      );
    }
    if (bindungJahre.present) {
      map['bindung_jahre'] = Variable<int>(bindungJahre.value);
    }
    if (sondertilgung.present) {
      map['sondertilgung'] = Variable<double>(sondertilgung.value);
    }
    if (restlaufzeitJahre.present) {
      map['restlaufzeit_jahre'] = Variable<int>(restlaufzeitJahre.value);
    }
    if (stressZins.present) {
      map['stress_zins'] = Variable<double>(stressZins.value);
    }
    if (anschlussZins.present) {
      map['anschluss_zins'] = Variable<double>(anschlussZins.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BaufinanzierungenCompanion(')
          ..write('id: $id, ')
          ..write('aktiv: $aktiv, ')
          ..write('darlehen: $darlehen, ')
          ..write('sollzins: $sollzins, ')
          ..write('tilgung: $tilgung, ')
          ..write('ersteRate: $ersteRate, ')
          ..write('bindungJahre: $bindungJahre, ')
          ..write('sondertilgung: $sondertilgung, ')
          ..write('restlaufzeitJahre: $restlaufzeitJahre, ')
          ..write('stressZins: $stressZins, ')
          ..write('anschlussZins: $anschlussZins')
          ..write(')'))
        .toString();
  }
}

class $JahreTable extends Jahre with TableInfo<$JahreTable, JahrZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $JahreTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _jahrMeta = const VerificationMeta('jahr');
  @override
  late final GeneratedColumn<int> jahr = GeneratedColumn<int>(
    'jahr',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _einnahmenMeta = const VerificationMeta(
    'einnahmen',
  );
  @override
  late final GeneratedColumn<double> einnahmen = GeneratedColumn<double>(
    'einnahmen',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ausgabenMeta = const VerificationMeta(
    'ausgaben',
  );
  @override
  late final GeneratedColumn<double> ausgaben = GeneratedColumn<double>(
    'ausgaben',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _gesamtvermoegenMeta = const VerificationMeta(
    'gesamtvermoegen',
  );
  @override
  late final GeneratedColumn<double> gesamtvermoegen = GeneratedColumn<double>(
    'gesamtvermoegen',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _schuldenMeta = const VerificationMeta(
    'schulden',
  );
  @override
  late final GeneratedColumn<double> schulden = GeneratedColumn<double>(
    'schulden',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _steuerErgebnisMeta = const VerificationMeta(
    'steuerErgebnis',
  );
  @override
  late final GeneratedColumn<double> steuerErgebnis = GeneratedColumn<double>(
    'steuer_ergebnis',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nebenkostenErgebnisMeta =
      const VerificationMeta('nebenkostenErgebnis');
  @override
  late final GeneratedColumn<double> nebenkostenErgebnis =
      GeneratedColumn<double>(
        'nebenkosten_ergebnis',
        aliasedName,
        true,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _zinskostenMeta = const VerificationMeta(
    'zinskosten',
  );
  @override
  late final GeneratedColumn<double> zinskosten = GeneratedColumn<double>(
    'zinskosten',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _notizMeta = const VerificationMeta('notiz');
  @override
  late final GeneratedColumn<String> notiz = GeneratedColumn<String>(
    'notiz',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    jahr,
    einnahmen,
    ausgaben,
    gesamtvermoegen,
    schulden,
    steuerErgebnis,
    nebenkostenErgebnis,
    zinskosten,
    notiz,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'jahre';
  @override
  VerificationContext validateIntegrity(
    Insertable<JahrZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('jahr')) {
      context.handle(
        _jahrMeta,
        jahr.isAcceptableOrUnknown(data['jahr']!, _jahrMeta),
      );
    }
    if (data.containsKey('einnahmen')) {
      context.handle(
        _einnahmenMeta,
        einnahmen.isAcceptableOrUnknown(data['einnahmen']!, _einnahmenMeta),
      );
    } else if (isInserting) {
      context.missing(_einnahmenMeta);
    }
    if (data.containsKey('ausgaben')) {
      context.handle(
        _ausgabenMeta,
        ausgaben.isAcceptableOrUnknown(data['ausgaben']!, _ausgabenMeta),
      );
    } else if (isInserting) {
      context.missing(_ausgabenMeta);
    }
    if (data.containsKey('gesamtvermoegen')) {
      context.handle(
        _gesamtvermoegenMeta,
        gesamtvermoegen.isAcceptableOrUnknown(
          data['gesamtvermoegen']!,
          _gesamtvermoegenMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_gesamtvermoegenMeta);
    }
    if (data.containsKey('schulden')) {
      context.handle(
        _schuldenMeta,
        schulden.isAcceptableOrUnknown(data['schulden']!, _schuldenMeta),
      );
    } else if (isInserting) {
      context.missing(_schuldenMeta);
    }
    if (data.containsKey('steuer_ergebnis')) {
      context.handle(
        _steuerErgebnisMeta,
        steuerErgebnis.isAcceptableOrUnknown(
          data['steuer_ergebnis']!,
          _steuerErgebnisMeta,
        ),
      );
    }
    if (data.containsKey('nebenkosten_ergebnis')) {
      context.handle(
        _nebenkostenErgebnisMeta,
        nebenkostenErgebnis.isAcceptableOrUnknown(
          data['nebenkosten_ergebnis']!,
          _nebenkostenErgebnisMeta,
        ),
      );
    }
    if (data.containsKey('zinskosten')) {
      context.handle(
        _zinskostenMeta,
        zinskosten.isAcceptableOrUnknown(data['zinskosten']!, _zinskostenMeta),
      );
    }
    if (data.containsKey('notiz')) {
      context.handle(
        _notizMeta,
        notiz.isAcceptableOrUnknown(data['notiz']!, _notizMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {jahr};
  @override
  JahrZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return JahrZeile(
      jahr: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}jahr'],
      )!,
      einnahmen: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}einnahmen'],
      )!,
      ausgaben: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}ausgaben'],
      )!,
      gesamtvermoegen: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}gesamtvermoegen'],
      )!,
      schulden: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}schulden'],
      )!,
      steuerErgebnis: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}steuer_ergebnis'],
      ),
      nebenkostenErgebnis: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}nebenkosten_ergebnis'],
      ),
      zinskosten: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}zinskosten'],
      )!,
      notiz: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notiz'],
      )!,
    );
  }

  @override
  $JahreTable createAlias(String alias) {
    return $JahreTable(attachedDatabase, alias);
  }
}

class JahrZeile extends DataClass implements Insertable<JahrZeile> {
  final int jahr;
  final double einnahmen;
  final double ausgaben;
  final double gesamtvermoegen;
  final double schulden;

  /// Erstattung (+) oder Nachzahlung (–); leer, wenn unbekannt.
  final double? steuerErgebnis;

  /// Guthaben (+) oder Nachzahlung (–); leer, wenn es keine Abrechnung gab.
  final double? nebenkostenErgebnis;
  final double zinskosten;
  final String notiz;
  const JahrZeile({
    required this.jahr,
    required this.einnahmen,
    required this.ausgaben,
    required this.gesamtvermoegen,
    required this.schulden,
    this.steuerErgebnis,
    this.nebenkostenErgebnis,
    required this.zinskosten,
    required this.notiz,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['jahr'] = Variable<int>(jahr);
    map['einnahmen'] = Variable<double>(einnahmen);
    map['ausgaben'] = Variable<double>(ausgaben);
    map['gesamtvermoegen'] = Variable<double>(gesamtvermoegen);
    map['schulden'] = Variable<double>(schulden);
    if (!nullToAbsent || steuerErgebnis != null) {
      map['steuer_ergebnis'] = Variable<double>(steuerErgebnis);
    }
    if (!nullToAbsent || nebenkostenErgebnis != null) {
      map['nebenkosten_ergebnis'] = Variable<double>(nebenkostenErgebnis);
    }
    map['zinskosten'] = Variable<double>(zinskosten);
    map['notiz'] = Variable<String>(notiz);
    return map;
  }

  JahreCompanion toCompanion(bool nullToAbsent) {
    return JahreCompanion(
      jahr: Value(jahr),
      einnahmen: Value(einnahmen),
      ausgaben: Value(ausgaben),
      gesamtvermoegen: Value(gesamtvermoegen),
      schulden: Value(schulden),
      steuerErgebnis: steuerErgebnis == null && nullToAbsent
          ? const Value.absent()
          : Value(steuerErgebnis),
      nebenkostenErgebnis: nebenkostenErgebnis == null && nullToAbsent
          ? const Value.absent()
          : Value(nebenkostenErgebnis),
      zinskosten: Value(zinskosten),
      notiz: Value(notiz),
    );
  }

  factory JahrZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return JahrZeile(
      jahr: serializer.fromJson<int>(json['jahr']),
      einnahmen: serializer.fromJson<double>(json['einnahmen']),
      ausgaben: serializer.fromJson<double>(json['ausgaben']),
      gesamtvermoegen: serializer.fromJson<double>(json['gesamtvermoegen']),
      schulden: serializer.fromJson<double>(json['schulden']),
      steuerErgebnis: serializer.fromJson<double?>(json['steuerErgebnis']),
      nebenkostenErgebnis: serializer.fromJson<double?>(
        json['nebenkostenErgebnis'],
      ),
      zinskosten: serializer.fromJson<double>(json['zinskosten']),
      notiz: serializer.fromJson<String>(json['notiz']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'jahr': serializer.toJson<int>(jahr),
      'einnahmen': serializer.toJson<double>(einnahmen),
      'ausgaben': serializer.toJson<double>(ausgaben),
      'gesamtvermoegen': serializer.toJson<double>(gesamtvermoegen),
      'schulden': serializer.toJson<double>(schulden),
      'steuerErgebnis': serializer.toJson<double?>(steuerErgebnis),
      'nebenkostenErgebnis': serializer.toJson<double?>(nebenkostenErgebnis),
      'zinskosten': serializer.toJson<double>(zinskosten),
      'notiz': serializer.toJson<String>(notiz),
    };
  }

  JahrZeile copyWith({
    int? jahr,
    double? einnahmen,
    double? ausgaben,
    double? gesamtvermoegen,
    double? schulden,
    Value<double?> steuerErgebnis = const Value.absent(),
    Value<double?> nebenkostenErgebnis = const Value.absent(),
    double? zinskosten,
    String? notiz,
  }) => JahrZeile(
    jahr: jahr ?? this.jahr,
    einnahmen: einnahmen ?? this.einnahmen,
    ausgaben: ausgaben ?? this.ausgaben,
    gesamtvermoegen: gesamtvermoegen ?? this.gesamtvermoegen,
    schulden: schulden ?? this.schulden,
    steuerErgebnis: steuerErgebnis.present
        ? steuerErgebnis.value
        : this.steuerErgebnis,
    nebenkostenErgebnis: nebenkostenErgebnis.present
        ? nebenkostenErgebnis.value
        : this.nebenkostenErgebnis,
    zinskosten: zinskosten ?? this.zinskosten,
    notiz: notiz ?? this.notiz,
  );
  JahrZeile copyWithCompanion(JahreCompanion data) {
    return JahrZeile(
      jahr: data.jahr.present ? data.jahr.value : this.jahr,
      einnahmen: data.einnahmen.present ? data.einnahmen.value : this.einnahmen,
      ausgaben: data.ausgaben.present ? data.ausgaben.value : this.ausgaben,
      gesamtvermoegen: data.gesamtvermoegen.present
          ? data.gesamtvermoegen.value
          : this.gesamtvermoegen,
      schulden: data.schulden.present ? data.schulden.value : this.schulden,
      steuerErgebnis: data.steuerErgebnis.present
          ? data.steuerErgebnis.value
          : this.steuerErgebnis,
      nebenkostenErgebnis: data.nebenkostenErgebnis.present
          ? data.nebenkostenErgebnis.value
          : this.nebenkostenErgebnis,
      zinskosten: data.zinskosten.present
          ? data.zinskosten.value
          : this.zinskosten,
      notiz: data.notiz.present ? data.notiz.value : this.notiz,
    );
  }

  @override
  String toString() {
    return (StringBuffer('JahrZeile(')
          ..write('jahr: $jahr, ')
          ..write('einnahmen: $einnahmen, ')
          ..write('ausgaben: $ausgaben, ')
          ..write('gesamtvermoegen: $gesamtvermoegen, ')
          ..write('schulden: $schulden, ')
          ..write('steuerErgebnis: $steuerErgebnis, ')
          ..write('nebenkostenErgebnis: $nebenkostenErgebnis, ')
          ..write('zinskosten: $zinskosten, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    jahr,
    einnahmen,
    ausgaben,
    gesamtvermoegen,
    schulden,
    steuerErgebnis,
    nebenkostenErgebnis,
    zinskosten,
    notiz,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is JahrZeile &&
          other.jahr == this.jahr &&
          other.einnahmen == this.einnahmen &&
          other.ausgaben == this.ausgaben &&
          other.gesamtvermoegen == this.gesamtvermoegen &&
          other.schulden == this.schulden &&
          other.steuerErgebnis == this.steuerErgebnis &&
          other.nebenkostenErgebnis == this.nebenkostenErgebnis &&
          other.zinskosten == this.zinskosten &&
          other.notiz == this.notiz);
}

class JahreCompanion extends UpdateCompanion<JahrZeile> {
  final Value<int> jahr;
  final Value<double> einnahmen;
  final Value<double> ausgaben;
  final Value<double> gesamtvermoegen;
  final Value<double> schulden;
  final Value<double?> steuerErgebnis;
  final Value<double?> nebenkostenErgebnis;
  final Value<double> zinskosten;
  final Value<String> notiz;
  const JahreCompanion({
    this.jahr = const Value.absent(),
    this.einnahmen = const Value.absent(),
    this.ausgaben = const Value.absent(),
    this.gesamtvermoegen = const Value.absent(),
    this.schulden = const Value.absent(),
    this.steuerErgebnis = const Value.absent(),
    this.nebenkostenErgebnis = const Value.absent(),
    this.zinskosten = const Value.absent(),
    this.notiz = const Value.absent(),
  });
  JahreCompanion.insert({
    this.jahr = const Value.absent(),
    required double einnahmen,
    required double ausgaben,
    required double gesamtvermoegen,
    required double schulden,
    this.steuerErgebnis = const Value.absent(),
    this.nebenkostenErgebnis = const Value.absent(),
    this.zinskosten = const Value.absent(),
    this.notiz = const Value.absent(),
  }) : einnahmen = Value(einnahmen),
       ausgaben = Value(ausgaben),
       gesamtvermoegen = Value(gesamtvermoegen),
       schulden = Value(schulden);
  static Insertable<JahrZeile> custom({
    Expression<int>? jahr,
    Expression<double>? einnahmen,
    Expression<double>? ausgaben,
    Expression<double>? gesamtvermoegen,
    Expression<double>? schulden,
    Expression<double>? steuerErgebnis,
    Expression<double>? nebenkostenErgebnis,
    Expression<double>? zinskosten,
    Expression<String>? notiz,
  }) {
    return RawValuesInsertable({
      if (jahr != null) 'jahr': jahr,
      if (einnahmen != null) 'einnahmen': einnahmen,
      if (ausgaben != null) 'ausgaben': ausgaben,
      if (gesamtvermoegen != null) 'gesamtvermoegen': gesamtvermoegen,
      if (schulden != null) 'schulden': schulden,
      if (steuerErgebnis != null) 'steuer_ergebnis': steuerErgebnis,
      if (nebenkostenErgebnis != null)
        'nebenkosten_ergebnis': nebenkostenErgebnis,
      if (zinskosten != null) 'zinskosten': zinskosten,
      if (notiz != null) 'notiz': notiz,
    });
  }

  JahreCompanion copyWith({
    Value<int>? jahr,
    Value<double>? einnahmen,
    Value<double>? ausgaben,
    Value<double>? gesamtvermoegen,
    Value<double>? schulden,
    Value<double?>? steuerErgebnis,
    Value<double?>? nebenkostenErgebnis,
    Value<double>? zinskosten,
    Value<String>? notiz,
  }) {
    return JahreCompanion(
      jahr: jahr ?? this.jahr,
      einnahmen: einnahmen ?? this.einnahmen,
      ausgaben: ausgaben ?? this.ausgaben,
      gesamtvermoegen: gesamtvermoegen ?? this.gesamtvermoegen,
      schulden: schulden ?? this.schulden,
      steuerErgebnis: steuerErgebnis ?? this.steuerErgebnis,
      nebenkostenErgebnis: nebenkostenErgebnis ?? this.nebenkostenErgebnis,
      zinskosten: zinskosten ?? this.zinskosten,
      notiz: notiz ?? this.notiz,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (jahr.present) {
      map['jahr'] = Variable<int>(jahr.value);
    }
    if (einnahmen.present) {
      map['einnahmen'] = Variable<double>(einnahmen.value);
    }
    if (ausgaben.present) {
      map['ausgaben'] = Variable<double>(ausgaben.value);
    }
    if (gesamtvermoegen.present) {
      map['gesamtvermoegen'] = Variable<double>(gesamtvermoegen.value);
    }
    if (schulden.present) {
      map['schulden'] = Variable<double>(schulden.value);
    }
    if (steuerErgebnis.present) {
      map['steuer_ergebnis'] = Variable<double>(steuerErgebnis.value);
    }
    if (nebenkostenErgebnis.present) {
      map['nebenkosten_ergebnis'] = Variable<double>(nebenkostenErgebnis.value);
    }
    if (zinskosten.present) {
      map['zinskosten'] = Variable<double>(zinskosten.value);
    }
    if (notiz.present) {
      map['notiz'] = Variable<String>(notiz.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('JahreCompanion(')
          ..write('jahr: $jahr, ')
          ..write('einnahmen: $einnahmen, ')
          ..write('ausgaben: $ausgaben, ')
          ..write('gesamtvermoegen: $gesamtvermoegen, ')
          ..write('schulden: $schulden, ')
          ..write('steuerErgebnis: $steuerErgebnis, ')
          ..write('nebenkostenErgebnis: $nebenkostenErgebnis, ')
          ..write('zinskosten: $zinskosten, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }
}

class $ErledigteAufgabenTable extends ErledigteAufgaben
    with TableInfo<$ErledigteAufgabenTable, ErledigteAufgabeZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ErledigteAufgabenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _schluesselMeta = const VerificationMeta(
    'schluessel',
  );
  @override
  late final GeneratedColumn<String> schluessel = GeneratedColumn<String>(
    'schluessel',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [schluessel];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'erledigte_aufgaben';
  @override
  VerificationContext validateIntegrity(
    Insertable<ErledigteAufgabeZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('schluessel')) {
      context.handle(
        _schluesselMeta,
        schluessel.isAcceptableOrUnknown(data['schluessel']!, _schluesselMeta),
      );
    } else if (isInserting) {
      context.missing(_schluesselMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {schluessel};
  @override
  ErledigteAufgabeZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ErledigteAufgabeZeile(
      schluessel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}schluessel'],
      )!,
    );
  }

  @override
  $ErledigteAufgabenTable createAlias(String alias) {
    return $ErledigteAufgabenTable(attachedDatabase, alias);
  }
}

class ErledigteAufgabeZeile extends DataClass
    implements Insertable<ErledigteAufgabeZeile> {
  final String schluessel;
  const ErledigteAufgabeZeile({required this.schluessel});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['schluessel'] = Variable<String>(schluessel);
    return map;
  }

  ErledigteAufgabenCompanion toCompanion(bool nullToAbsent) {
    return ErledigteAufgabenCompanion(schluessel: Value(schluessel));
  }

  factory ErledigteAufgabeZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ErledigteAufgabeZeile(
      schluessel: serializer.fromJson<String>(json['schluessel']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'schluessel': serializer.toJson<String>(schluessel),
    };
  }

  ErledigteAufgabeZeile copyWith({String? schluessel}) =>
      ErledigteAufgabeZeile(schluessel: schluessel ?? this.schluessel);
  ErledigteAufgabeZeile copyWithCompanion(ErledigteAufgabenCompanion data) {
    return ErledigteAufgabeZeile(
      schluessel: data.schluessel.present
          ? data.schluessel.value
          : this.schluessel,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ErledigteAufgabeZeile(')
          ..write('schluessel: $schluessel')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => schluessel.hashCode;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ErledigteAufgabeZeile && other.schluessel == this.schluessel);
}

class ErledigteAufgabenCompanion
    extends UpdateCompanion<ErledigteAufgabeZeile> {
  final Value<String> schluessel;
  final Value<int> rowid;
  const ErledigteAufgabenCompanion({
    this.schluessel = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ErledigteAufgabenCompanion.insert({
    required String schluessel,
    this.rowid = const Value.absent(),
  }) : schluessel = Value(schluessel);
  static Insertable<ErledigteAufgabeZeile> custom({
    Expression<String>? schluessel,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (schluessel != null) 'schluessel': schluessel,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ErledigteAufgabenCompanion copyWith({
    Value<String>? schluessel,
    Value<int>? rowid,
  }) {
    return ErledigteAufgabenCompanion(
      schluessel: schluessel ?? this.schluessel,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (schluessel.present) {
      map['schluessel'] = Variable<String>(schluessel.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ErledigteAufgabenCompanion(')
          ..write('schluessel: $schluessel, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SteuerbelegeTable extends Steuerbelege
    with TableInfo<$SteuerbelegeTable, SteuerbelegZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SteuerbelegeTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> datum =
      GeneratedColumn<String>(
        'datum',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($SteuerbelegeTable.$converterdatum);
  static const VerificationMeta _beschreibungMeta = const VerificationMeta(
    'beschreibung',
  );
  @override
  late final GeneratedColumn<String> beschreibung = GeneratedColumn<String>(
    'beschreibung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _steuerkategorieMeta = const VerificationMeta(
    'steuerkategorie',
  );
  @override
  late final GeneratedColumn<String> steuerkategorie = GeneratedColumn<String>(
    'steuerkategorie',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _personMeta = const VerificationMeta('person');
  @override
  late final GeneratedColumn<String> person = GeneratedColumn<String>(
    'person',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Gemeinsam'),
  );
  static const VerificationMeta _betragMeta = const VerificationMeta('betrag');
  @override
  late final GeneratedColumn<double> betrag = GeneratedColumn<double>(
    'betrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _erstattungMeta = const VerificationMeta(
    'erstattung',
  );
  @override
  late final GeneratedColumn<double> erstattung = GeneratedColumn<double>(
    'erstattung',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _belegVorhandenMeta = const VerificationMeta(
    'belegVorhanden',
  );
  @override
  late final GeneratedColumn<bool> belegVorhanden = GeneratedColumn<bool>(
    'beleg_vorhanden',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("beleg_vorhanden" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _notizMeta = const VerificationMeta('notiz');
  @override
  late final GeneratedColumn<String> notiz = GeneratedColumn<String>(
    'notiz',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    datum,
    beschreibung,
    steuerkategorie,
    person,
    betrag,
    erstattung,
    belegVorhanden,
    notiz,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'steuerbelege';
  @override
  VerificationContext validateIntegrity(
    Insertable<SteuerbelegZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('beschreibung')) {
      context.handle(
        _beschreibungMeta,
        beschreibung.isAcceptableOrUnknown(
          data['beschreibung']!,
          _beschreibungMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_beschreibungMeta);
    }
    if (data.containsKey('steuerkategorie')) {
      context.handle(
        _steuerkategorieMeta,
        steuerkategorie.isAcceptableOrUnknown(
          data['steuerkategorie']!,
          _steuerkategorieMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_steuerkategorieMeta);
    }
    if (data.containsKey('person')) {
      context.handle(
        _personMeta,
        person.isAcceptableOrUnknown(data['person']!, _personMeta),
      );
    }
    if (data.containsKey('betrag')) {
      context.handle(
        _betragMeta,
        betrag.isAcceptableOrUnknown(data['betrag']!, _betragMeta),
      );
    } else if (isInserting) {
      context.missing(_betragMeta);
    }
    if (data.containsKey('erstattung')) {
      context.handle(
        _erstattungMeta,
        erstattung.isAcceptableOrUnknown(data['erstattung']!, _erstattungMeta),
      );
    }
    if (data.containsKey('beleg_vorhanden')) {
      context.handle(
        _belegVorhandenMeta,
        belegVorhanden.isAcceptableOrUnknown(
          data['beleg_vorhanden']!,
          _belegVorhandenMeta,
        ),
      );
    }
    if (data.containsKey('notiz')) {
      context.handle(
        _notizMeta,
        notiz.isAcceptableOrUnknown(data['notiz']!, _notizMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SteuerbelegZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SteuerbelegZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      datum: $SteuerbelegeTable.$converterdatum.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}datum'],
        )!,
      ),
      beschreibung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}beschreibung'],
      )!,
      steuerkategorie: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}steuerkategorie'],
      )!,
      person: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}person'],
      )!,
      betrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betrag'],
      )!,
      erstattung: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}erstattung'],
      )!,
      belegVorhanden: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}beleg_vorhanden'],
      )!,
      notiz: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notiz'],
      )!,
    );
  }

  @override
  $SteuerbelegeTable createAlias(String alias) {
    return $SteuerbelegeTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterdatum =
      const DatumConverter();
}

class SteuerbelegZeile extends DataClass
    implements Insertable<SteuerbelegZeile> {
  final int id;
  final DateTime datum;
  final String beschreibung;
  final String steuerkategorie;

  /// „Person 1“, „Person 2“ oder „Gemeinsam“.
  final String person;
  final double betrag;

  /// Was z. B. die Krankenkasse erstattet hat.
  final double erstattung;
  final bool belegVorhanden;
  final String notiz;
  const SteuerbelegZeile({
    required this.id,
    required this.datum,
    required this.beschreibung,
    required this.steuerkategorie,
    required this.person,
    required this.betrag,
    required this.erstattung,
    required this.belegVorhanden,
    required this.notiz,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    {
      map['datum'] = Variable<String>(
        $SteuerbelegeTable.$converterdatum.toSql(datum),
      );
    }
    map['beschreibung'] = Variable<String>(beschreibung);
    map['steuerkategorie'] = Variable<String>(steuerkategorie);
    map['person'] = Variable<String>(person);
    map['betrag'] = Variable<double>(betrag);
    map['erstattung'] = Variable<double>(erstattung);
    map['beleg_vorhanden'] = Variable<bool>(belegVorhanden);
    map['notiz'] = Variable<String>(notiz);
    return map;
  }

  SteuerbelegeCompanion toCompanion(bool nullToAbsent) {
    return SteuerbelegeCompanion(
      id: Value(id),
      datum: Value(datum),
      beschreibung: Value(beschreibung),
      steuerkategorie: Value(steuerkategorie),
      person: Value(person),
      betrag: Value(betrag),
      erstattung: Value(erstattung),
      belegVorhanden: Value(belegVorhanden),
      notiz: Value(notiz),
    );
  }

  factory SteuerbelegZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SteuerbelegZeile(
      id: serializer.fromJson<int>(json['id']),
      datum: serializer.fromJson<DateTime>(json['datum']),
      beschreibung: serializer.fromJson<String>(json['beschreibung']),
      steuerkategorie: serializer.fromJson<String>(json['steuerkategorie']),
      person: serializer.fromJson<String>(json['person']),
      betrag: serializer.fromJson<double>(json['betrag']),
      erstattung: serializer.fromJson<double>(json['erstattung']),
      belegVorhanden: serializer.fromJson<bool>(json['belegVorhanden']),
      notiz: serializer.fromJson<String>(json['notiz']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'datum': serializer.toJson<DateTime>(datum),
      'beschreibung': serializer.toJson<String>(beschreibung),
      'steuerkategorie': serializer.toJson<String>(steuerkategorie),
      'person': serializer.toJson<String>(person),
      'betrag': serializer.toJson<double>(betrag),
      'erstattung': serializer.toJson<double>(erstattung),
      'belegVorhanden': serializer.toJson<bool>(belegVorhanden),
      'notiz': serializer.toJson<String>(notiz),
    };
  }

  SteuerbelegZeile copyWith({
    int? id,
    DateTime? datum,
    String? beschreibung,
    String? steuerkategorie,
    String? person,
    double? betrag,
    double? erstattung,
    bool? belegVorhanden,
    String? notiz,
  }) => SteuerbelegZeile(
    id: id ?? this.id,
    datum: datum ?? this.datum,
    beschreibung: beschreibung ?? this.beschreibung,
    steuerkategorie: steuerkategorie ?? this.steuerkategorie,
    person: person ?? this.person,
    betrag: betrag ?? this.betrag,
    erstattung: erstattung ?? this.erstattung,
    belegVorhanden: belegVorhanden ?? this.belegVorhanden,
    notiz: notiz ?? this.notiz,
  );
  SteuerbelegZeile copyWithCompanion(SteuerbelegeCompanion data) {
    return SteuerbelegZeile(
      id: data.id.present ? data.id.value : this.id,
      datum: data.datum.present ? data.datum.value : this.datum,
      beschreibung: data.beschreibung.present
          ? data.beschreibung.value
          : this.beschreibung,
      steuerkategorie: data.steuerkategorie.present
          ? data.steuerkategorie.value
          : this.steuerkategorie,
      person: data.person.present ? data.person.value : this.person,
      betrag: data.betrag.present ? data.betrag.value : this.betrag,
      erstattung: data.erstattung.present
          ? data.erstattung.value
          : this.erstattung,
      belegVorhanden: data.belegVorhanden.present
          ? data.belegVorhanden.value
          : this.belegVorhanden,
      notiz: data.notiz.present ? data.notiz.value : this.notiz,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SteuerbelegZeile(')
          ..write('id: $id, ')
          ..write('datum: $datum, ')
          ..write('beschreibung: $beschreibung, ')
          ..write('steuerkategorie: $steuerkategorie, ')
          ..write('person: $person, ')
          ..write('betrag: $betrag, ')
          ..write('erstattung: $erstattung, ')
          ..write('belegVorhanden: $belegVorhanden, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    datum,
    beschreibung,
    steuerkategorie,
    person,
    betrag,
    erstattung,
    belegVorhanden,
    notiz,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SteuerbelegZeile &&
          other.id == this.id &&
          other.datum == this.datum &&
          other.beschreibung == this.beschreibung &&
          other.steuerkategorie == this.steuerkategorie &&
          other.person == this.person &&
          other.betrag == this.betrag &&
          other.erstattung == this.erstattung &&
          other.belegVorhanden == this.belegVorhanden &&
          other.notiz == this.notiz);
}

class SteuerbelegeCompanion extends UpdateCompanion<SteuerbelegZeile> {
  final Value<int> id;
  final Value<DateTime> datum;
  final Value<String> beschreibung;
  final Value<String> steuerkategorie;
  final Value<String> person;
  final Value<double> betrag;
  final Value<double> erstattung;
  final Value<bool> belegVorhanden;
  final Value<String> notiz;
  const SteuerbelegeCompanion({
    this.id = const Value.absent(),
    this.datum = const Value.absent(),
    this.beschreibung = const Value.absent(),
    this.steuerkategorie = const Value.absent(),
    this.person = const Value.absent(),
    this.betrag = const Value.absent(),
    this.erstattung = const Value.absent(),
    this.belegVorhanden = const Value.absent(),
    this.notiz = const Value.absent(),
  });
  SteuerbelegeCompanion.insert({
    this.id = const Value.absent(),
    required DateTime datum,
    required String beschreibung,
    required String steuerkategorie,
    this.person = const Value.absent(),
    required double betrag,
    this.erstattung = const Value.absent(),
    this.belegVorhanden = const Value.absent(),
    this.notiz = const Value.absent(),
  }) : datum = Value(datum),
       beschreibung = Value(beschreibung),
       steuerkategorie = Value(steuerkategorie),
       betrag = Value(betrag);
  static Insertable<SteuerbelegZeile> custom({
    Expression<int>? id,
    Expression<String>? datum,
    Expression<String>? beschreibung,
    Expression<String>? steuerkategorie,
    Expression<String>? person,
    Expression<double>? betrag,
    Expression<double>? erstattung,
    Expression<bool>? belegVorhanden,
    Expression<String>? notiz,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (datum != null) 'datum': datum,
      if (beschreibung != null) 'beschreibung': beschreibung,
      if (steuerkategorie != null) 'steuerkategorie': steuerkategorie,
      if (person != null) 'person': person,
      if (betrag != null) 'betrag': betrag,
      if (erstattung != null) 'erstattung': erstattung,
      if (belegVorhanden != null) 'beleg_vorhanden': belegVorhanden,
      if (notiz != null) 'notiz': notiz,
    });
  }

  SteuerbelegeCompanion copyWith({
    Value<int>? id,
    Value<DateTime>? datum,
    Value<String>? beschreibung,
    Value<String>? steuerkategorie,
    Value<String>? person,
    Value<double>? betrag,
    Value<double>? erstattung,
    Value<bool>? belegVorhanden,
    Value<String>? notiz,
  }) {
    return SteuerbelegeCompanion(
      id: id ?? this.id,
      datum: datum ?? this.datum,
      beschreibung: beschreibung ?? this.beschreibung,
      steuerkategorie: steuerkategorie ?? this.steuerkategorie,
      person: person ?? this.person,
      betrag: betrag ?? this.betrag,
      erstattung: erstattung ?? this.erstattung,
      belegVorhanden: belegVorhanden ?? this.belegVorhanden,
      notiz: notiz ?? this.notiz,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (datum.present) {
      map['datum'] = Variable<String>(
        $SteuerbelegeTable.$converterdatum.toSql(datum.value),
      );
    }
    if (beschreibung.present) {
      map['beschreibung'] = Variable<String>(beschreibung.value);
    }
    if (steuerkategorie.present) {
      map['steuerkategorie'] = Variable<String>(steuerkategorie.value);
    }
    if (person.present) {
      map['person'] = Variable<String>(person.value);
    }
    if (betrag.present) {
      map['betrag'] = Variable<double>(betrag.value);
    }
    if (erstattung.present) {
      map['erstattung'] = Variable<double>(erstattung.value);
    }
    if (belegVorhanden.present) {
      map['beleg_vorhanden'] = Variable<bool>(belegVorhanden.value);
    }
    if (notiz.present) {
      map['notiz'] = Variable<String>(notiz.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SteuerbelegeCompanion(')
          ..write('id: $id, ')
          ..write('datum: $datum, ')
          ..write('beschreibung: $beschreibung, ')
          ..write('steuerkategorie: $steuerkategorie, ')
          ..write('person: $person, ')
          ..write('betrag: $betrag, ')
          ..write('erstattung: $erstattung, ')
          ..write('belegVorhanden: $belegVorhanden, ')
          ..write('notiz: $notiz')
          ..write(')'))
        .toString();
  }
}

class $SteuerangabenTable extends Steuerangaben
    with TableInfo<$SteuerangabenTable, SteuerangabenZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SteuerangabenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _steuerjahrMeta = const VerificationMeta(
    'steuerjahr',
  );
  @override
  late final GeneratedColumn<int> steuerjahr = GeneratedColumn<int>(
    'steuerjahr',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _personMeta = const VerificationMeta('person');
  @override
  late final GeneratedColumn<String> person = GeneratedColumn<String>(
    'person',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bruttolohnMeta = const VerificationMeta(
    'bruttolohn',
  );
  @override
  late final GeneratedColumn<double> bruttolohn = GeneratedColumn<double>(
    'bruttolohn',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _lohnsteuerMeta = const VerificationMeta(
    'lohnsteuer',
  );
  @override
  late final GeneratedColumn<double> lohnsteuer = GeneratedColumn<double>(
    'lohnsteuer',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _solidaritaetszuschlagMeta =
      const VerificationMeta('solidaritaetszuschlag');
  @override
  late final GeneratedColumn<double> solidaritaetszuschlag =
      GeneratedColumn<double>(
        'solidaritaetszuschlag',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _kirchensteuerMeta = const VerificationMeta(
    'kirchensteuer',
  );
  @override
  late final GeneratedColumn<double> kirchensteuer = GeneratedColumn<double>(
    'kirchensteuer',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _rvArbeitnehmerMeta = const VerificationMeta(
    'rvArbeitnehmer',
  );
  @override
  late final GeneratedColumn<double> rvArbeitnehmer = GeneratedColumn<double>(
    'rv_arbeitnehmer',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _rvArbeitgeberMeta = const VerificationMeta(
    'rvArbeitgeber',
  );
  @override
  late final GeneratedColumn<double> rvArbeitgeber = GeneratedColumn<double>(
    'rv_arbeitgeber',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _krankenversicherungMeta =
      const VerificationMeta('krankenversicherung');
  @override
  late final GeneratedColumn<double> krankenversicherung =
      GeneratedColumn<double>(
        'krankenversicherung',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _pflegeversicherungMeta =
      const VerificationMeta('pflegeversicherung');
  @override
  late final GeneratedColumn<double> pflegeversicherung =
      GeneratedColumn<double>(
        'pflegeversicherung',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _arbeitslosenversicherungMeta =
      const VerificationMeta('arbeitslosenversicherung');
  @override
  late final GeneratedColumn<double> arbeitslosenversicherung =
      GeneratedColumn<double>(
        'arbeitslosenversicherung',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _entfernungKmMeta = const VerificationMeta(
    'entfernungKm',
  );
  @override
  late final GeneratedColumn<double> entfernungKm = GeneratedColumn<double>(
    'entfernung_km',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _arbeitstageMeta = const VerificationMeta(
    'arbeitstage',
  );
  @override
  late final GeneratedColumn<int> arbeitstage = GeneratedColumn<int>(
    'arbeitstage',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _homeofficeTageMeta = const VerificationMeta(
    'homeofficeTage',
  );
  @override
  late final GeneratedColumn<int> homeofficeTage = GeneratedColumn<int>(
    'homeoffice_tage',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    steuerjahr,
    person,
    bruttolohn,
    lohnsteuer,
    solidaritaetszuschlag,
    kirchensteuer,
    rvArbeitnehmer,
    rvArbeitgeber,
    krankenversicherung,
    pflegeversicherung,
    arbeitslosenversicherung,
    entfernungKm,
    arbeitstage,
    homeofficeTage,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'steuerangaben';
  @override
  VerificationContext validateIntegrity(
    Insertable<SteuerangabenZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('steuerjahr')) {
      context.handle(
        _steuerjahrMeta,
        steuerjahr.isAcceptableOrUnknown(data['steuerjahr']!, _steuerjahrMeta),
      );
    } else if (isInserting) {
      context.missing(_steuerjahrMeta);
    }
    if (data.containsKey('person')) {
      context.handle(
        _personMeta,
        person.isAcceptableOrUnknown(data['person']!, _personMeta),
      );
    } else if (isInserting) {
      context.missing(_personMeta);
    }
    if (data.containsKey('bruttolohn')) {
      context.handle(
        _bruttolohnMeta,
        bruttolohn.isAcceptableOrUnknown(data['bruttolohn']!, _bruttolohnMeta),
      );
    }
    if (data.containsKey('lohnsteuer')) {
      context.handle(
        _lohnsteuerMeta,
        lohnsteuer.isAcceptableOrUnknown(data['lohnsteuer']!, _lohnsteuerMeta),
      );
    }
    if (data.containsKey('solidaritaetszuschlag')) {
      context.handle(
        _solidaritaetszuschlagMeta,
        solidaritaetszuschlag.isAcceptableOrUnknown(
          data['solidaritaetszuschlag']!,
          _solidaritaetszuschlagMeta,
        ),
      );
    }
    if (data.containsKey('kirchensteuer')) {
      context.handle(
        _kirchensteuerMeta,
        kirchensteuer.isAcceptableOrUnknown(
          data['kirchensteuer']!,
          _kirchensteuerMeta,
        ),
      );
    }
    if (data.containsKey('rv_arbeitnehmer')) {
      context.handle(
        _rvArbeitnehmerMeta,
        rvArbeitnehmer.isAcceptableOrUnknown(
          data['rv_arbeitnehmer']!,
          _rvArbeitnehmerMeta,
        ),
      );
    }
    if (data.containsKey('rv_arbeitgeber')) {
      context.handle(
        _rvArbeitgeberMeta,
        rvArbeitgeber.isAcceptableOrUnknown(
          data['rv_arbeitgeber']!,
          _rvArbeitgeberMeta,
        ),
      );
    }
    if (data.containsKey('krankenversicherung')) {
      context.handle(
        _krankenversicherungMeta,
        krankenversicherung.isAcceptableOrUnknown(
          data['krankenversicherung']!,
          _krankenversicherungMeta,
        ),
      );
    }
    if (data.containsKey('pflegeversicherung')) {
      context.handle(
        _pflegeversicherungMeta,
        pflegeversicherung.isAcceptableOrUnknown(
          data['pflegeversicherung']!,
          _pflegeversicherungMeta,
        ),
      );
    }
    if (data.containsKey('arbeitslosenversicherung')) {
      context.handle(
        _arbeitslosenversicherungMeta,
        arbeitslosenversicherung.isAcceptableOrUnknown(
          data['arbeitslosenversicherung']!,
          _arbeitslosenversicherungMeta,
        ),
      );
    }
    if (data.containsKey('entfernung_km')) {
      context.handle(
        _entfernungKmMeta,
        entfernungKm.isAcceptableOrUnknown(
          data['entfernung_km']!,
          _entfernungKmMeta,
        ),
      );
    }
    if (data.containsKey('arbeitstage')) {
      context.handle(
        _arbeitstageMeta,
        arbeitstage.isAcceptableOrUnknown(
          data['arbeitstage']!,
          _arbeitstageMeta,
        ),
      );
    }
    if (data.containsKey('homeoffice_tage')) {
      context.handle(
        _homeofficeTageMeta,
        homeofficeTage.isAcceptableOrUnknown(
          data['homeoffice_tage']!,
          _homeofficeTageMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {steuerjahr, person};
  @override
  SteuerangabenZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SteuerangabenZeile(
      steuerjahr: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}steuerjahr'],
      )!,
      person: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}person'],
      )!,
      bruttolohn: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}bruttolohn'],
      )!,
      lohnsteuer: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}lohnsteuer'],
      )!,
      solidaritaetszuschlag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}solidaritaetszuschlag'],
      )!,
      kirchensteuer: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}kirchensteuer'],
      )!,
      rvArbeitnehmer: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}rv_arbeitnehmer'],
      )!,
      rvArbeitgeber: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}rv_arbeitgeber'],
      )!,
      krankenversicherung: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}krankenversicherung'],
      )!,
      pflegeversicherung: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}pflegeversicherung'],
      )!,
      arbeitslosenversicherung: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}arbeitslosenversicherung'],
      )!,
      entfernungKm: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}entfernung_km'],
      )!,
      arbeitstage: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}arbeitstage'],
      )!,
      homeofficeTage: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}homeoffice_tage'],
      )!,
    );
  }

  @override
  $SteuerangabenTable createAlias(String alias) {
    return $SteuerangabenTable(attachedDatabase, alias);
  }
}

class SteuerangabenZeile extends DataClass
    implements Insertable<SteuerangabenZeile> {
  final int steuerjahr;

  /// „Person 1“ oder „Person 2“.
  final String person;
  final double bruttolohn;
  final double lohnsteuer;
  final double solidaritaetszuschlag;
  final double kirchensteuer;
  final double rvArbeitnehmer;
  final double rvArbeitgeber;
  final double krankenversicherung;
  final double pflegeversicherung;
  final double arbeitslosenversicherung;

  /// Einfache Entfernung zur ersten Tätigkeitsstätte.
  final double entfernungKm;
  final int arbeitstage;
  final int homeofficeTage;
  const SteuerangabenZeile({
    required this.steuerjahr,
    required this.person,
    required this.bruttolohn,
    required this.lohnsteuer,
    required this.solidaritaetszuschlag,
    required this.kirchensteuer,
    required this.rvArbeitnehmer,
    required this.rvArbeitgeber,
    required this.krankenversicherung,
    required this.pflegeversicherung,
    required this.arbeitslosenversicherung,
    required this.entfernungKm,
    required this.arbeitstage,
    required this.homeofficeTage,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['steuerjahr'] = Variable<int>(steuerjahr);
    map['person'] = Variable<String>(person);
    map['bruttolohn'] = Variable<double>(bruttolohn);
    map['lohnsteuer'] = Variable<double>(lohnsteuer);
    map['solidaritaetszuschlag'] = Variable<double>(solidaritaetszuschlag);
    map['kirchensteuer'] = Variable<double>(kirchensteuer);
    map['rv_arbeitnehmer'] = Variable<double>(rvArbeitnehmer);
    map['rv_arbeitgeber'] = Variable<double>(rvArbeitgeber);
    map['krankenversicherung'] = Variable<double>(krankenversicherung);
    map['pflegeversicherung'] = Variable<double>(pflegeversicherung);
    map['arbeitslosenversicherung'] = Variable<double>(
      arbeitslosenversicherung,
    );
    map['entfernung_km'] = Variable<double>(entfernungKm);
    map['arbeitstage'] = Variable<int>(arbeitstage);
    map['homeoffice_tage'] = Variable<int>(homeofficeTage);
    return map;
  }

  SteuerangabenCompanion toCompanion(bool nullToAbsent) {
    return SteuerangabenCompanion(
      steuerjahr: Value(steuerjahr),
      person: Value(person),
      bruttolohn: Value(bruttolohn),
      lohnsteuer: Value(lohnsteuer),
      solidaritaetszuschlag: Value(solidaritaetszuschlag),
      kirchensteuer: Value(kirchensteuer),
      rvArbeitnehmer: Value(rvArbeitnehmer),
      rvArbeitgeber: Value(rvArbeitgeber),
      krankenversicherung: Value(krankenversicherung),
      pflegeversicherung: Value(pflegeversicherung),
      arbeitslosenversicherung: Value(arbeitslosenversicherung),
      entfernungKm: Value(entfernungKm),
      arbeitstage: Value(arbeitstage),
      homeofficeTage: Value(homeofficeTage),
    );
  }

  factory SteuerangabenZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SteuerangabenZeile(
      steuerjahr: serializer.fromJson<int>(json['steuerjahr']),
      person: serializer.fromJson<String>(json['person']),
      bruttolohn: serializer.fromJson<double>(json['bruttolohn']),
      lohnsteuer: serializer.fromJson<double>(json['lohnsteuer']),
      solidaritaetszuschlag: serializer.fromJson<double>(
        json['solidaritaetszuschlag'],
      ),
      kirchensteuer: serializer.fromJson<double>(json['kirchensteuer']),
      rvArbeitnehmer: serializer.fromJson<double>(json['rvArbeitnehmer']),
      rvArbeitgeber: serializer.fromJson<double>(json['rvArbeitgeber']),
      krankenversicherung: serializer.fromJson<double>(
        json['krankenversicherung'],
      ),
      pflegeversicherung: serializer.fromJson<double>(
        json['pflegeversicherung'],
      ),
      arbeitslosenversicherung: serializer.fromJson<double>(
        json['arbeitslosenversicherung'],
      ),
      entfernungKm: serializer.fromJson<double>(json['entfernungKm']),
      arbeitstage: serializer.fromJson<int>(json['arbeitstage']),
      homeofficeTage: serializer.fromJson<int>(json['homeofficeTage']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'steuerjahr': serializer.toJson<int>(steuerjahr),
      'person': serializer.toJson<String>(person),
      'bruttolohn': serializer.toJson<double>(bruttolohn),
      'lohnsteuer': serializer.toJson<double>(lohnsteuer),
      'solidaritaetszuschlag': serializer.toJson<double>(solidaritaetszuschlag),
      'kirchensteuer': serializer.toJson<double>(kirchensteuer),
      'rvArbeitnehmer': serializer.toJson<double>(rvArbeitnehmer),
      'rvArbeitgeber': serializer.toJson<double>(rvArbeitgeber),
      'krankenversicherung': serializer.toJson<double>(krankenversicherung),
      'pflegeversicherung': serializer.toJson<double>(pflegeversicherung),
      'arbeitslosenversicherung': serializer.toJson<double>(
        arbeitslosenversicherung,
      ),
      'entfernungKm': serializer.toJson<double>(entfernungKm),
      'arbeitstage': serializer.toJson<int>(arbeitstage),
      'homeofficeTage': serializer.toJson<int>(homeofficeTage),
    };
  }

  SteuerangabenZeile copyWith({
    int? steuerjahr,
    String? person,
    double? bruttolohn,
    double? lohnsteuer,
    double? solidaritaetszuschlag,
    double? kirchensteuer,
    double? rvArbeitnehmer,
    double? rvArbeitgeber,
    double? krankenversicherung,
    double? pflegeversicherung,
    double? arbeitslosenversicherung,
    double? entfernungKm,
    int? arbeitstage,
    int? homeofficeTage,
  }) => SteuerangabenZeile(
    steuerjahr: steuerjahr ?? this.steuerjahr,
    person: person ?? this.person,
    bruttolohn: bruttolohn ?? this.bruttolohn,
    lohnsteuer: lohnsteuer ?? this.lohnsteuer,
    solidaritaetszuschlag: solidaritaetszuschlag ?? this.solidaritaetszuschlag,
    kirchensteuer: kirchensteuer ?? this.kirchensteuer,
    rvArbeitnehmer: rvArbeitnehmer ?? this.rvArbeitnehmer,
    rvArbeitgeber: rvArbeitgeber ?? this.rvArbeitgeber,
    krankenversicherung: krankenversicherung ?? this.krankenversicherung,
    pflegeversicherung: pflegeversicherung ?? this.pflegeversicherung,
    arbeitslosenversicherung:
        arbeitslosenversicherung ?? this.arbeitslosenversicherung,
    entfernungKm: entfernungKm ?? this.entfernungKm,
    arbeitstage: arbeitstage ?? this.arbeitstage,
    homeofficeTage: homeofficeTage ?? this.homeofficeTage,
  );
  SteuerangabenZeile copyWithCompanion(SteuerangabenCompanion data) {
    return SteuerangabenZeile(
      steuerjahr: data.steuerjahr.present
          ? data.steuerjahr.value
          : this.steuerjahr,
      person: data.person.present ? data.person.value : this.person,
      bruttolohn: data.bruttolohn.present
          ? data.bruttolohn.value
          : this.bruttolohn,
      lohnsteuer: data.lohnsteuer.present
          ? data.lohnsteuer.value
          : this.lohnsteuer,
      solidaritaetszuschlag: data.solidaritaetszuschlag.present
          ? data.solidaritaetszuschlag.value
          : this.solidaritaetszuschlag,
      kirchensteuer: data.kirchensteuer.present
          ? data.kirchensteuer.value
          : this.kirchensteuer,
      rvArbeitnehmer: data.rvArbeitnehmer.present
          ? data.rvArbeitnehmer.value
          : this.rvArbeitnehmer,
      rvArbeitgeber: data.rvArbeitgeber.present
          ? data.rvArbeitgeber.value
          : this.rvArbeitgeber,
      krankenversicherung: data.krankenversicherung.present
          ? data.krankenversicherung.value
          : this.krankenversicherung,
      pflegeversicherung: data.pflegeversicherung.present
          ? data.pflegeversicherung.value
          : this.pflegeversicherung,
      arbeitslosenversicherung: data.arbeitslosenversicherung.present
          ? data.arbeitslosenversicherung.value
          : this.arbeitslosenversicherung,
      entfernungKm: data.entfernungKm.present
          ? data.entfernungKm.value
          : this.entfernungKm,
      arbeitstage: data.arbeitstage.present
          ? data.arbeitstage.value
          : this.arbeitstage,
      homeofficeTage: data.homeofficeTage.present
          ? data.homeofficeTage.value
          : this.homeofficeTage,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SteuerangabenZeile(')
          ..write('steuerjahr: $steuerjahr, ')
          ..write('person: $person, ')
          ..write('bruttolohn: $bruttolohn, ')
          ..write('lohnsteuer: $lohnsteuer, ')
          ..write('solidaritaetszuschlag: $solidaritaetszuschlag, ')
          ..write('kirchensteuer: $kirchensteuer, ')
          ..write('rvArbeitnehmer: $rvArbeitnehmer, ')
          ..write('rvArbeitgeber: $rvArbeitgeber, ')
          ..write('krankenversicherung: $krankenversicherung, ')
          ..write('pflegeversicherung: $pflegeversicherung, ')
          ..write('arbeitslosenversicherung: $arbeitslosenversicherung, ')
          ..write('entfernungKm: $entfernungKm, ')
          ..write('arbeitstage: $arbeitstage, ')
          ..write('homeofficeTage: $homeofficeTage')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    steuerjahr,
    person,
    bruttolohn,
    lohnsteuer,
    solidaritaetszuschlag,
    kirchensteuer,
    rvArbeitnehmer,
    rvArbeitgeber,
    krankenversicherung,
    pflegeversicherung,
    arbeitslosenversicherung,
    entfernungKm,
    arbeitstage,
    homeofficeTage,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SteuerangabenZeile &&
          other.steuerjahr == this.steuerjahr &&
          other.person == this.person &&
          other.bruttolohn == this.bruttolohn &&
          other.lohnsteuer == this.lohnsteuer &&
          other.solidaritaetszuschlag == this.solidaritaetszuschlag &&
          other.kirchensteuer == this.kirchensteuer &&
          other.rvArbeitnehmer == this.rvArbeitnehmer &&
          other.rvArbeitgeber == this.rvArbeitgeber &&
          other.krankenversicherung == this.krankenversicherung &&
          other.pflegeversicherung == this.pflegeversicherung &&
          other.arbeitslosenversicherung == this.arbeitslosenversicherung &&
          other.entfernungKm == this.entfernungKm &&
          other.arbeitstage == this.arbeitstage &&
          other.homeofficeTage == this.homeofficeTage);
}

class SteuerangabenCompanion extends UpdateCompanion<SteuerangabenZeile> {
  final Value<int> steuerjahr;
  final Value<String> person;
  final Value<double> bruttolohn;
  final Value<double> lohnsteuer;
  final Value<double> solidaritaetszuschlag;
  final Value<double> kirchensteuer;
  final Value<double> rvArbeitnehmer;
  final Value<double> rvArbeitgeber;
  final Value<double> krankenversicherung;
  final Value<double> pflegeversicherung;
  final Value<double> arbeitslosenversicherung;
  final Value<double> entfernungKm;
  final Value<int> arbeitstage;
  final Value<int> homeofficeTage;
  final Value<int> rowid;
  const SteuerangabenCompanion({
    this.steuerjahr = const Value.absent(),
    this.person = const Value.absent(),
    this.bruttolohn = const Value.absent(),
    this.lohnsteuer = const Value.absent(),
    this.solidaritaetszuschlag = const Value.absent(),
    this.kirchensteuer = const Value.absent(),
    this.rvArbeitnehmer = const Value.absent(),
    this.rvArbeitgeber = const Value.absent(),
    this.krankenversicherung = const Value.absent(),
    this.pflegeversicherung = const Value.absent(),
    this.arbeitslosenversicherung = const Value.absent(),
    this.entfernungKm = const Value.absent(),
    this.arbeitstage = const Value.absent(),
    this.homeofficeTage = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SteuerangabenCompanion.insert({
    required int steuerjahr,
    required String person,
    this.bruttolohn = const Value.absent(),
    this.lohnsteuer = const Value.absent(),
    this.solidaritaetszuschlag = const Value.absent(),
    this.kirchensteuer = const Value.absent(),
    this.rvArbeitnehmer = const Value.absent(),
    this.rvArbeitgeber = const Value.absent(),
    this.krankenversicherung = const Value.absent(),
    this.pflegeversicherung = const Value.absent(),
    this.arbeitslosenversicherung = const Value.absent(),
    this.entfernungKm = const Value.absent(),
    this.arbeitstage = const Value.absent(),
    this.homeofficeTage = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : steuerjahr = Value(steuerjahr),
       person = Value(person);
  static Insertable<SteuerangabenZeile> custom({
    Expression<int>? steuerjahr,
    Expression<String>? person,
    Expression<double>? bruttolohn,
    Expression<double>? lohnsteuer,
    Expression<double>? solidaritaetszuschlag,
    Expression<double>? kirchensteuer,
    Expression<double>? rvArbeitnehmer,
    Expression<double>? rvArbeitgeber,
    Expression<double>? krankenversicherung,
    Expression<double>? pflegeversicherung,
    Expression<double>? arbeitslosenversicherung,
    Expression<double>? entfernungKm,
    Expression<int>? arbeitstage,
    Expression<int>? homeofficeTage,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (steuerjahr != null) 'steuerjahr': steuerjahr,
      if (person != null) 'person': person,
      if (bruttolohn != null) 'bruttolohn': bruttolohn,
      if (lohnsteuer != null) 'lohnsteuer': lohnsteuer,
      if (solidaritaetszuschlag != null)
        'solidaritaetszuschlag': solidaritaetszuschlag,
      if (kirchensteuer != null) 'kirchensteuer': kirchensteuer,
      if (rvArbeitnehmer != null) 'rv_arbeitnehmer': rvArbeitnehmer,
      if (rvArbeitgeber != null) 'rv_arbeitgeber': rvArbeitgeber,
      if (krankenversicherung != null)
        'krankenversicherung': krankenversicherung,
      if (pflegeversicherung != null) 'pflegeversicherung': pflegeversicherung,
      if (arbeitslosenversicherung != null)
        'arbeitslosenversicherung': arbeitslosenversicherung,
      if (entfernungKm != null) 'entfernung_km': entfernungKm,
      if (arbeitstage != null) 'arbeitstage': arbeitstage,
      if (homeofficeTage != null) 'homeoffice_tage': homeofficeTage,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SteuerangabenCompanion copyWith({
    Value<int>? steuerjahr,
    Value<String>? person,
    Value<double>? bruttolohn,
    Value<double>? lohnsteuer,
    Value<double>? solidaritaetszuschlag,
    Value<double>? kirchensteuer,
    Value<double>? rvArbeitnehmer,
    Value<double>? rvArbeitgeber,
    Value<double>? krankenversicherung,
    Value<double>? pflegeversicherung,
    Value<double>? arbeitslosenversicherung,
    Value<double>? entfernungKm,
    Value<int>? arbeitstage,
    Value<int>? homeofficeTage,
    Value<int>? rowid,
  }) {
    return SteuerangabenCompanion(
      steuerjahr: steuerjahr ?? this.steuerjahr,
      person: person ?? this.person,
      bruttolohn: bruttolohn ?? this.bruttolohn,
      lohnsteuer: lohnsteuer ?? this.lohnsteuer,
      solidaritaetszuschlag:
          solidaritaetszuschlag ?? this.solidaritaetszuschlag,
      kirchensteuer: kirchensteuer ?? this.kirchensteuer,
      rvArbeitnehmer: rvArbeitnehmer ?? this.rvArbeitnehmer,
      rvArbeitgeber: rvArbeitgeber ?? this.rvArbeitgeber,
      krankenversicherung: krankenversicherung ?? this.krankenversicherung,
      pflegeversicherung: pflegeversicherung ?? this.pflegeversicherung,
      arbeitslosenversicherung:
          arbeitslosenversicherung ?? this.arbeitslosenversicherung,
      entfernungKm: entfernungKm ?? this.entfernungKm,
      arbeitstage: arbeitstage ?? this.arbeitstage,
      homeofficeTage: homeofficeTage ?? this.homeofficeTage,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (steuerjahr.present) {
      map['steuerjahr'] = Variable<int>(steuerjahr.value);
    }
    if (person.present) {
      map['person'] = Variable<String>(person.value);
    }
    if (bruttolohn.present) {
      map['bruttolohn'] = Variable<double>(bruttolohn.value);
    }
    if (lohnsteuer.present) {
      map['lohnsteuer'] = Variable<double>(lohnsteuer.value);
    }
    if (solidaritaetszuschlag.present) {
      map['solidaritaetszuschlag'] = Variable<double>(
        solidaritaetszuschlag.value,
      );
    }
    if (kirchensteuer.present) {
      map['kirchensteuer'] = Variable<double>(kirchensteuer.value);
    }
    if (rvArbeitnehmer.present) {
      map['rv_arbeitnehmer'] = Variable<double>(rvArbeitnehmer.value);
    }
    if (rvArbeitgeber.present) {
      map['rv_arbeitgeber'] = Variable<double>(rvArbeitgeber.value);
    }
    if (krankenversicherung.present) {
      map['krankenversicherung'] = Variable<double>(krankenversicherung.value);
    }
    if (pflegeversicherung.present) {
      map['pflegeversicherung'] = Variable<double>(pflegeversicherung.value);
    }
    if (arbeitslosenversicherung.present) {
      map['arbeitslosenversicherung'] = Variable<double>(
        arbeitslosenversicherung.value,
      );
    }
    if (entfernungKm.present) {
      map['entfernung_km'] = Variable<double>(entfernungKm.value);
    }
    if (arbeitstage.present) {
      map['arbeitstage'] = Variable<int>(arbeitstage.value);
    }
    if (homeofficeTage.present) {
      map['homeoffice_tage'] = Variable<int>(homeofficeTage.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SteuerangabenCompanion(')
          ..write('steuerjahr: $steuerjahr, ')
          ..write('person: $person, ')
          ..write('bruttolohn: $bruttolohn, ')
          ..write('lohnsteuer: $lohnsteuer, ')
          ..write('solidaritaetszuschlag: $solidaritaetszuschlag, ')
          ..write('kirchensteuer: $kirchensteuer, ')
          ..write('rvArbeitnehmer: $rvArbeitnehmer, ')
          ..write('rvArbeitgeber: $rvArbeitgeber, ')
          ..write('krankenversicherung: $krankenversicherung, ')
          ..write('pflegeversicherung: $pflegeversicherung, ')
          ..write('arbeitslosenversicherung: $arbeitslosenversicherung, ')
          ..write('entfernungKm: $entfernungKm, ')
          ..write('arbeitstage: $arbeitstage, ')
          ..write('homeofficeTage: $homeofficeTage, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SteuerjahreTable extends Steuerjahre
    with TableInfo<$SteuerjahreTable, SteuerjahrZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SteuerjahreTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _steuerjahrMeta = const VerificationMeta(
    'steuerjahr',
  );
  @override
  late final GeneratedColumn<int> steuerjahr = GeneratedColumn<int>(
    'steuerjahr',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kapitalertraegeMeta = const VerificationMeta(
    'kapitalertraege',
  );
  @override
  late final GeneratedColumn<double> kapitalertraege = GeneratedColumn<double>(
    'kapitalertraege',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kapitalertragsteuerMeta =
      const VerificationMeta('kapitalertragsteuer');
  @override
  late final GeneratedColumn<double> kapitalertragsteuer =
      GeneratedColumn<double>(
        'kapitalertragsteuer',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  @override
  List<GeneratedColumn> get $columns => [
    steuerjahr,
    kapitalertraege,
    kapitalertragsteuer,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'steuerjahre';
  @override
  VerificationContext validateIntegrity(
    Insertable<SteuerjahrZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('steuerjahr')) {
      context.handle(
        _steuerjahrMeta,
        steuerjahr.isAcceptableOrUnknown(data['steuerjahr']!, _steuerjahrMeta),
      );
    }
    if (data.containsKey('kapitalertraege')) {
      context.handle(
        _kapitalertraegeMeta,
        kapitalertraege.isAcceptableOrUnknown(
          data['kapitalertraege']!,
          _kapitalertraegeMeta,
        ),
      );
    }
    if (data.containsKey('kapitalertragsteuer')) {
      context.handle(
        _kapitalertragsteuerMeta,
        kapitalertragsteuer.isAcceptableOrUnknown(
          data['kapitalertragsteuer']!,
          _kapitalertragsteuerMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {steuerjahr};
  @override
  SteuerjahrZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SteuerjahrZeile(
      steuerjahr: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}steuerjahr'],
      )!,
      kapitalertraege: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}kapitalertraege'],
      ),
      kapitalertragsteuer: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}kapitalertragsteuer'],
      )!,
    );
  }

  @override
  $SteuerjahreTable createAlias(String alias) {
    return $SteuerjahreTable(attachedDatabase, alias);
  }
}

class SteuerjahrZeile extends DataClass implements Insertable<SteuerjahrZeile> {
  final int steuerjahr;

  /// Kapitalerträge laut Jahressteuerbescheinigung; leer: aus den Einnahmen
  /// der Kategorie „Kapitalerträge“.
  final double? kapitalertraege;

  /// Schon einbehaltene Kapitalertragsteuer.
  final double kapitalertragsteuer;
  const SteuerjahrZeile({
    required this.steuerjahr,
    this.kapitalertraege,
    required this.kapitalertragsteuer,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['steuerjahr'] = Variable<int>(steuerjahr);
    if (!nullToAbsent || kapitalertraege != null) {
      map['kapitalertraege'] = Variable<double>(kapitalertraege);
    }
    map['kapitalertragsteuer'] = Variable<double>(kapitalertragsteuer);
    return map;
  }

  SteuerjahreCompanion toCompanion(bool nullToAbsent) {
    return SteuerjahreCompanion(
      steuerjahr: Value(steuerjahr),
      kapitalertraege: kapitalertraege == null && nullToAbsent
          ? const Value.absent()
          : Value(kapitalertraege),
      kapitalertragsteuer: Value(kapitalertragsteuer),
    );
  }

  factory SteuerjahrZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SteuerjahrZeile(
      steuerjahr: serializer.fromJson<int>(json['steuerjahr']),
      kapitalertraege: serializer.fromJson<double?>(json['kapitalertraege']),
      kapitalertragsteuer: serializer.fromJson<double>(
        json['kapitalertragsteuer'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'steuerjahr': serializer.toJson<int>(steuerjahr),
      'kapitalertraege': serializer.toJson<double?>(kapitalertraege),
      'kapitalertragsteuer': serializer.toJson<double>(kapitalertragsteuer),
    };
  }

  SteuerjahrZeile copyWith({
    int? steuerjahr,
    Value<double?> kapitalertraege = const Value.absent(),
    double? kapitalertragsteuer,
  }) => SteuerjahrZeile(
    steuerjahr: steuerjahr ?? this.steuerjahr,
    kapitalertraege: kapitalertraege.present
        ? kapitalertraege.value
        : this.kapitalertraege,
    kapitalertragsteuer: kapitalertragsteuer ?? this.kapitalertragsteuer,
  );
  SteuerjahrZeile copyWithCompanion(SteuerjahreCompanion data) {
    return SteuerjahrZeile(
      steuerjahr: data.steuerjahr.present
          ? data.steuerjahr.value
          : this.steuerjahr,
      kapitalertraege: data.kapitalertraege.present
          ? data.kapitalertraege.value
          : this.kapitalertraege,
      kapitalertragsteuer: data.kapitalertragsteuer.present
          ? data.kapitalertragsteuer.value
          : this.kapitalertragsteuer,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SteuerjahrZeile(')
          ..write('steuerjahr: $steuerjahr, ')
          ..write('kapitalertraege: $kapitalertraege, ')
          ..write('kapitalertragsteuer: $kapitalertragsteuer')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(steuerjahr, kapitalertraege, kapitalertragsteuer);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SteuerjahrZeile &&
          other.steuerjahr == this.steuerjahr &&
          other.kapitalertraege == this.kapitalertraege &&
          other.kapitalertragsteuer == this.kapitalertragsteuer);
}

class SteuerjahreCompanion extends UpdateCompanion<SteuerjahrZeile> {
  final Value<int> steuerjahr;
  final Value<double?> kapitalertraege;
  final Value<double> kapitalertragsteuer;
  const SteuerjahreCompanion({
    this.steuerjahr = const Value.absent(),
    this.kapitalertraege = const Value.absent(),
    this.kapitalertragsteuer = const Value.absent(),
  });
  SteuerjahreCompanion.insert({
    this.steuerjahr = const Value.absent(),
    this.kapitalertraege = const Value.absent(),
    this.kapitalertragsteuer = const Value.absent(),
  });
  static Insertable<SteuerjahrZeile> custom({
    Expression<int>? steuerjahr,
    Expression<double>? kapitalertraege,
    Expression<double>? kapitalertragsteuer,
  }) {
    return RawValuesInsertable({
      if (steuerjahr != null) 'steuerjahr': steuerjahr,
      if (kapitalertraege != null) 'kapitalertraege': kapitalertraege,
      if (kapitalertragsteuer != null)
        'kapitalertragsteuer': kapitalertragsteuer,
    });
  }

  SteuerjahreCompanion copyWith({
    Value<int>? steuerjahr,
    Value<double?>? kapitalertraege,
    Value<double>? kapitalertragsteuer,
  }) {
    return SteuerjahreCompanion(
      steuerjahr: steuerjahr ?? this.steuerjahr,
      kapitalertraege: kapitalertraege ?? this.kapitalertraege,
      kapitalertragsteuer: kapitalertragsteuer ?? this.kapitalertragsteuer,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (steuerjahr.present) {
      map['steuerjahr'] = Variable<int>(steuerjahr.value);
    }
    if (kapitalertraege.present) {
      map['kapitalertraege'] = Variable<double>(kapitalertraege.value);
    }
    if (kapitalertragsteuer.present) {
      map['kapitalertragsteuer'] = Variable<double>(kapitalertragsteuer.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SteuerjahreCompanion(')
          ..write('steuerjahr: $steuerjahr, ')
          ..write('kapitalertraege: $kapitalertraege, ')
          ..write('kapitalertragsteuer: $kapitalertragsteuer')
          ..write(')'))
        .toString();
  }
}

class $RentenangabenTable extends Rentenangaben
    with TableInfo<$RentenangabenTable, RentenangabenZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RentenangabenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _personMeta = const VerificationMeta('person');
  @override
  late final GeneratedColumn<String> person = GeneratedColumn<String>(
    'person',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> rentenbeginn =
      GeneratedColumn<String>(
        'rentenbeginn',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($RentenangabenTable.$converterrentenbeginnn);
  static const VerificationMeta _gesetzlicheRenteMeta = const VerificationMeta(
    'gesetzlicheRente',
  );
  @override
  late final GeneratedColumn<double> gesetzlicheRente = GeneratedColumn<double>(
    'gesetzliche_rente',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _betriebsrenteMeta = const VerificationMeta(
    'betriebsrente',
  );
  @override
  late final GeneratedColumn<double> betriebsrente = GeneratedColumn<double>(
    'betriebsrente',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _privateRenteMeta = const VerificationMeta(
    'privateRente',
  );
  @override
  late final GeneratedColumn<double> privateRente = GeneratedColumn<double>(
    'private_rente',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _rentenfreibetragMeta = const VerificationMeta(
    'rentenfreibetrag',
  );
  @override
  late final GeneratedColumn<double> rentenfreibetrag = GeneratedColumn<double>(
    'rentenfreibetrag',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _ertragsanteilMeta = const VerificationMeta(
    'ertragsanteil',
  );
  @override
  late final GeneratedColumn<double> ertragsanteil = GeneratedColumn<double>(
    'ertragsanteil',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _wunscheinkommenMeta = const VerificationMeta(
    'wunscheinkommen',
  );
  @override
  late final GeneratedColumn<double> wunscheinkommen = GeneratedColumn<double>(
    'wunscheinkommen',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _rentendauerJahreMeta = const VerificationMeta(
    'rentendauerJahre',
  );
  @override
  late final GeneratedColumn<int> rentendauerJahre = GeneratedColumn<int>(
    'rentendauer_jahre',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(25),
  );
  static const VerificationMeta _renditeMeta = const VerificationMeta(
    'rendite',
  );
  @override
  late final GeneratedColumn<double> rendite = GeneratedColumn<double>(
    'rendite',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.03),
  );
  static const VerificationMeta _angespartMeta = const VerificationMeta(
    'angespart',
  );
  @override
  late final GeneratedColumn<double> angespart = GeneratedColumn<double>(
    'angespart',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    person,
    rentenbeginn,
    gesetzlicheRente,
    betriebsrente,
    privateRente,
    rentenfreibetrag,
    ertragsanteil,
    wunscheinkommen,
    rentendauerJahre,
    rendite,
    angespart,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'rentenangaben';
  @override
  VerificationContext validateIntegrity(
    Insertable<RentenangabenZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('person')) {
      context.handle(
        _personMeta,
        person.isAcceptableOrUnknown(data['person']!, _personMeta),
      );
    } else if (isInserting) {
      context.missing(_personMeta);
    }
    if (data.containsKey('gesetzliche_rente')) {
      context.handle(
        _gesetzlicheRenteMeta,
        gesetzlicheRente.isAcceptableOrUnknown(
          data['gesetzliche_rente']!,
          _gesetzlicheRenteMeta,
        ),
      );
    }
    if (data.containsKey('betriebsrente')) {
      context.handle(
        _betriebsrenteMeta,
        betriebsrente.isAcceptableOrUnknown(
          data['betriebsrente']!,
          _betriebsrenteMeta,
        ),
      );
    }
    if (data.containsKey('private_rente')) {
      context.handle(
        _privateRenteMeta,
        privateRente.isAcceptableOrUnknown(
          data['private_rente']!,
          _privateRenteMeta,
        ),
      );
    }
    if (data.containsKey('rentenfreibetrag')) {
      context.handle(
        _rentenfreibetragMeta,
        rentenfreibetrag.isAcceptableOrUnknown(
          data['rentenfreibetrag']!,
          _rentenfreibetragMeta,
        ),
      );
    }
    if (data.containsKey('ertragsanteil')) {
      context.handle(
        _ertragsanteilMeta,
        ertragsanteil.isAcceptableOrUnknown(
          data['ertragsanteil']!,
          _ertragsanteilMeta,
        ),
      );
    }
    if (data.containsKey('wunscheinkommen')) {
      context.handle(
        _wunscheinkommenMeta,
        wunscheinkommen.isAcceptableOrUnknown(
          data['wunscheinkommen']!,
          _wunscheinkommenMeta,
        ),
      );
    }
    if (data.containsKey('rentendauer_jahre')) {
      context.handle(
        _rentendauerJahreMeta,
        rentendauerJahre.isAcceptableOrUnknown(
          data['rentendauer_jahre']!,
          _rentendauerJahreMeta,
        ),
      );
    }
    if (data.containsKey('rendite')) {
      context.handle(
        _renditeMeta,
        rendite.isAcceptableOrUnknown(data['rendite']!, _renditeMeta),
      );
    }
    if (data.containsKey('angespart')) {
      context.handle(
        _angespartMeta,
        angespart.isAcceptableOrUnknown(data['angespart']!, _angespartMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {person};
  @override
  RentenangabenZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RentenangabenZeile(
      person: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}person'],
      )!,
      rentenbeginn: $RentenangabenTable.$converterrentenbeginnn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}rentenbeginn'],
        ),
      ),
      gesetzlicheRente: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}gesetzliche_rente'],
      )!,
      betriebsrente: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betriebsrente'],
      )!,
      privateRente: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}private_rente'],
      )!,
      rentenfreibetrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}rentenfreibetrag'],
      ),
      ertragsanteil: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}ertragsanteil'],
      )!,
      wunscheinkommen: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}wunscheinkommen'],
      )!,
      rentendauerJahre: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}rentendauer_jahre'],
      )!,
      rendite: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}rendite'],
      )!,
      angespart: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}angespart'],
      )!,
    );
  }

  @override
  $RentenangabenTable createAlias(String alias) {
    return $RentenangabenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterrentenbeginn =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $converterrentenbeginnn =
      NullAwareTypeConverter.wrap($converterrentenbeginn);
}

class RentenangabenZeile extends DataClass
    implements Insertable<RentenangabenZeile> {
  /// „Person 1“ oder „Person 2“.
  final String person;

  /// Abweichender Rentenbeginn; leer: Beginn der Regelaltersrente.
  final DateTime? rentenbeginn;

  /// Monatsrenten, brutto.
  final double gesetzlicheRente;
  final double betriebsrente;
  final double privateRente;

  /// Rentenfreibetrag laut Steuerbescheid; leer: aus dem Besteuerungsanteil.
  final double? rentenfreibetrag;

  /// Ertragsanteil der privaten Rente (0,18 = 18 %).
  final double ertragsanteil;

  /// Gewünschtes Einkommen im Alter pro Monat.
  final double wunscheinkommen;

  /// Planungshorizont der Rente in Jahren.
  final int rentendauerJahre;

  /// Rendite pro Jahr in der Anspar- und Entnahmephase (0,03 = 3 %).
  final double rendite;

  /// Bereits für die Rente angespart, Wert heute.
  final double angespart;
  const RentenangabenZeile({
    required this.person,
    this.rentenbeginn,
    required this.gesetzlicheRente,
    required this.betriebsrente,
    required this.privateRente,
    this.rentenfreibetrag,
    required this.ertragsanteil,
    required this.wunscheinkommen,
    required this.rentendauerJahre,
    required this.rendite,
    required this.angespart,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['person'] = Variable<String>(person);
    if (!nullToAbsent || rentenbeginn != null) {
      map['rentenbeginn'] = Variable<String>(
        $RentenangabenTable.$converterrentenbeginnn.toSql(rentenbeginn),
      );
    }
    map['gesetzliche_rente'] = Variable<double>(gesetzlicheRente);
    map['betriebsrente'] = Variable<double>(betriebsrente);
    map['private_rente'] = Variable<double>(privateRente);
    if (!nullToAbsent || rentenfreibetrag != null) {
      map['rentenfreibetrag'] = Variable<double>(rentenfreibetrag);
    }
    map['ertragsanteil'] = Variable<double>(ertragsanteil);
    map['wunscheinkommen'] = Variable<double>(wunscheinkommen);
    map['rentendauer_jahre'] = Variable<int>(rentendauerJahre);
    map['rendite'] = Variable<double>(rendite);
    map['angespart'] = Variable<double>(angespart);
    return map;
  }

  RentenangabenCompanion toCompanion(bool nullToAbsent) {
    return RentenangabenCompanion(
      person: Value(person),
      rentenbeginn: rentenbeginn == null && nullToAbsent
          ? const Value.absent()
          : Value(rentenbeginn),
      gesetzlicheRente: Value(gesetzlicheRente),
      betriebsrente: Value(betriebsrente),
      privateRente: Value(privateRente),
      rentenfreibetrag: rentenfreibetrag == null && nullToAbsent
          ? const Value.absent()
          : Value(rentenfreibetrag),
      ertragsanteil: Value(ertragsanteil),
      wunscheinkommen: Value(wunscheinkommen),
      rentendauerJahre: Value(rentendauerJahre),
      rendite: Value(rendite),
      angespart: Value(angespart),
    );
  }

  factory RentenangabenZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RentenangabenZeile(
      person: serializer.fromJson<String>(json['person']),
      rentenbeginn: serializer.fromJson<DateTime?>(json['rentenbeginn']),
      gesetzlicheRente: serializer.fromJson<double>(json['gesetzlicheRente']),
      betriebsrente: serializer.fromJson<double>(json['betriebsrente']),
      privateRente: serializer.fromJson<double>(json['privateRente']),
      rentenfreibetrag: serializer.fromJson<double?>(json['rentenfreibetrag']),
      ertragsanteil: serializer.fromJson<double>(json['ertragsanteil']),
      wunscheinkommen: serializer.fromJson<double>(json['wunscheinkommen']),
      rentendauerJahre: serializer.fromJson<int>(json['rentendauerJahre']),
      rendite: serializer.fromJson<double>(json['rendite']),
      angespart: serializer.fromJson<double>(json['angespart']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'person': serializer.toJson<String>(person),
      'rentenbeginn': serializer.toJson<DateTime?>(rentenbeginn),
      'gesetzlicheRente': serializer.toJson<double>(gesetzlicheRente),
      'betriebsrente': serializer.toJson<double>(betriebsrente),
      'privateRente': serializer.toJson<double>(privateRente),
      'rentenfreibetrag': serializer.toJson<double?>(rentenfreibetrag),
      'ertragsanteil': serializer.toJson<double>(ertragsanteil),
      'wunscheinkommen': serializer.toJson<double>(wunscheinkommen),
      'rentendauerJahre': serializer.toJson<int>(rentendauerJahre),
      'rendite': serializer.toJson<double>(rendite),
      'angespart': serializer.toJson<double>(angespart),
    };
  }

  RentenangabenZeile copyWith({
    String? person,
    Value<DateTime?> rentenbeginn = const Value.absent(),
    double? gesetzlicheRente,
    double? betriebsrente,
    double? privateRente,
    Value<double?> rentenfreibetrag = const Value.absent(),
    double? ertragsanteil,
    double? wunscheinkommen,
    int? rentendauerJahre,
    double? rendite,
    double? angespart,
  }) => RentenangabenZeile(
    person: person ?? this.person,
    rentenbeginn: rentenbeginn.present ? rentenbeginn.value : this.rentenbeginn,
    gesetzlicheRente: gesetzlicheRente ?? this.gesetzlicheRente,
    betriebsrente: betriebsrente ?? this.betriebsrente,
    privateRente: privateRente ?? this.privateRente,
    rentenfreibetrag: rentenfreibetrag.present
        ? rentenfreibetrag.value
        : this.rentenfreibetrag,
    ertragsanteil: ertragsanteil ?? this.ertragsanteil,
    wunscheinkommen: wunscheinkommen ?? this.wunscheinkommen,
    rentendauerJahre: rentendauerJahre ?? this.rentendauerJahre,
    rendite: rendite ?? this.rendite,
    angespart: angespart ?? this.angespart,
  );
  RentenangabenZeile copyWithCompanion(RentenangabenCompanion data) {
    return RentenangabenZeile(
      person: data.person.present ? data.person.value : this.person,
      rentenbeginn: data.rentenbeginn.present
          ? data.rentenbeginn.value
          : this.rentenbeginn,
      gesetzlicheRente: data.gesetzlicheRente.present
          ? data.gesetzlicheRente.value
          : this.gesetzlicheRente,
      betriebsrente: data.betriebsrente.present
          ? data.betriebsrente.value
          : this.betriebsrente,
      privateRente: data.privateRente.present
          ? data.privateRente.value
          : this.privateRente,
      rentenfreibetrag: data.rentenfreibetrag.present
          ? data.rentenfreibetrag.value
          : this.rentenfreibetrag,
      ertragsanteil: data.ertragsanteil.present
          ? data.ertragsanteil.value
          : this.ertragsanteil,
      wunscheinkommen: data.wunscheinkommen.present
          ? data.wunscheinkommen.value
          : this.wunscheinkommen,
      rentendauerJahre: data.rentendauerJahre.present
          ? data.rentendauerJahre.value
          : this.rentendauerJahre,
      rendite: data.rendite.present ? data.rendite.value : this.rendite,
      angespart: data.angespart.present ? data.angespart.value : this.angespart,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RentenangabenZeile(')
          ..write('person: $person, ')
          ..write('rentenbeginn: $rentenbeginn, ')
          ..write('gesetzlicheRente: $gesetzlicheRente, ')
          ..write('betriebsrente: $betriebsrente, ')
          ..write('privateRente: $privateRente, ')
          ..write('rentenfreibetrag: $rentenfreibetrag, ')
          ..write('ertragsanteil: $ertragsanteil, ')
          ..write('wunscheinkommen: $wunscheinkommen, ')
          ..write('rentendauerJahre: $rentendauerJahre, ')
          ..write('rendite: $rendite, ')
          ..write('angespart: $angespart')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    person,
    rentenbeginn,
    gesetzlicheRente,
    betriebsrente,
    privateRente,
    rentenfreibetrag,
    ertragsanteil,
    wunscheinkommen,
    rentendauerJahre,
    rendite,
    angespart,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RentenangabenZeile &&
          other.person == this.person &&
          other.rentenbeginn == this.rentenbeginn &&
          other.gesetzlicheRente == this.gesetzlicheRente &&
          other.betriebsrente == this.betriebsrente &&
          other.privateRente == this.privateRente &&
          other.rentenfreibetrag == this.rentenfreibetrag &&
          other.ertragsanteil == this.ertragsanteil &&
          other.wunscheinkommen == this.wunscheinkommen &&
          other.rentendauerJahre == this.rentendauerJahre &&
          other.rendite == this.rendite &&
          other.angespart == this.angespart);
}

class RentenangabenCompanion extends UpdateCompanion<RentenangabenZeile> {
  final Value<String> person;
  final Value<DateTime?> rentenbeginn;
  final Value<double> gesetzlicheRente;
  final Value<double> betriebsrente;
  final Value<double> privateRente;
  final Value<double?> rentenfreibetrag;
  final Value<double> ertragsanteil;
  final Value<double> wunscheinkommen;
  final Value<int> rentendauerJahre;
  final Value<double> rendite;
  final Value<double> angespart;
  final Value<int> rowid;
  const RentenangabenCompanion({
    this.person = const Value.absent(),
    this.rentenbeginn = const Value.absent(),
    this.gesetzlicheRente = const Value.absent(),
    this.betriebsrente = const Value.absent(),
    this.privateRente = const Value.absent(),
    this.rentenfreibetrag = const Value.absent(),
    this.ertragsanteil = const Value.absent(),
    this.wunscheinkommen = const Value.absent(),
    this.rentendauerJahre = const Value.absent(),
    this.rendite = const Value.absent(),
    this.angespart = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RentenangabenCompanion.insert({
    required String person,
    this.rentenbeginn = const Value.absent(),
    this.gesetzlicheRente = const Value.absent(),
    this.betriebsrente = const Value.absent(),
    this.privateRente = const Value.absent(),
    this.rentenfreibetrag = const Value.absent(),
    this.ertragsanteil = const Value.absent(),
    this.wunscheinkommen = const Value.absent(),
    this.rentendauerJahre = const Value.absent(),
    this.rendite = const Value.absent(),
    this.angespart = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : person = Value(person);
  static Insertable<RentenangabenZeile> custom({
    Expression<String>? person,
    Expression<String>? rentenbeginn,
    Expression<double>? gesetzlicheRente,
    Expression<double>? betriebsrente,
    Expression<double>? privateRente,
    Expression<double>? rentenfreibetrag,
    Expression<double>? ertragsanteil,
    Expression<double>? wunscheinkommen,
    Expression<int>? rentendauerJahre,
    Expression<double>? rendite,
    Expression<double>? angespart,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (person != null) 'person': person,
      if (rentenbeginn != null) 'rentenbeginn': rentenbeginn,
      if (gesetzlicheRente != null) 'gesetzliche_rente': gesetzlicheRente,
      if (betriebsrente != null) 'betriebsrente': betriebsrente,
      if (privateRente != null) 'private_rente': privateRente,
      if (rentenfreibetrag != null) 'rentenfreibetrag': rentenfreibetrag,
      if (ertragsanteil != null) 'ertragsanteil': ertragsanteil,
      if (wunscheinkommen != null) 'wunscheinkommen': wunscheinkommen,
      if (rentendauerJahre != null) 'rentendauer_jahre': rentendauerJahre,
      if (rendite != null) 'rendite': rendite,
      if (angespart != null) 'angespart': angespart,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RentenangabenCompanion copyWith({
    Value<String>? person,
    Value<DateTime?>? rentenbeginn,
    Value<double>? gesetzlicheRente,
    Value<double>? betriebsrente,
    Value<double>? privateRente,
    Value<double?>? rentenfreibetrag,
    Value<double>? ertragsanteil,
    Value<double>? wunscheinkommen,
    Value<int>? rentendauerJahre,
    Value<double>? rendite,
    Value<double>? angespart,
    Value<int>? rowid,
  }) {
    return RentenangabenCompanion(
      person: person ?? this.person,
      rentenbeginn: rentenbeginn ?? this.rentenbeginn,
      gesetzlicheRente: gesetzlicheRente ?? this.gesetzlicheRente,
      betriebsrente: betriebsrente ?? this.betriebsrente,
      privateRente: privateRente ?? this.privateRente,
      rentenfreibetrag: rentenfreibetrag ?? this.rentenfreibetrag,
      ertragsanteil: ertragsanteil ?? this.ertragsanteil,
      wunscheinkommen: wunscheinkommen ?? this.wunscheinkommen,
      rentendauerJahre: rentendauerJahre ?? this.rentendauerJahre,
      rendite: rendite ?? this.rendite,
      angespart: angespart ?? this.angespart,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (person.present) {
      map['person'] = Variable<String>(person.value);
    }
    if (rentenbeginn.present) {
      map['rentenbeginn'] = Variable<String>(
        $RentenangabenTable.$converterrentenbeginnn.toSql(rentenbeginn.value),
      );
    }
    if (gesetzlicheRente.present) {
      map['gesetzliche_rente'] = Variable<double>(gesetzlicheRente.value);
    }
    if (betriebsrente.present) {
      map['betriebsrente'] = Variable<double>(betriebsrente.value);
    }
    if (privateRente.present) {
      map['private_rente'] = Variable<double>(privateRente.value);
    }
    if (rentenfreibetrag.present) {
      map['rentenfreibetrag'] = Variable<double>(rentenfreibetrag.value);
    }
    if (ertragsanteil.present) {
      map['ertragsanteil'] = Variable<double>(ertragsanteil.value);
    }
    if (wunscheinkommen.present) {
      map['wunscheinkommen'] = Variable<double>(wunscheinkommen.value);
    }
    if (rentendauerJahre.present) {
      map['rentendauer_jahre'] = Variable<int>(rentendauerJahre.value);
    }
    if (rendite.present) {
      map['rendite'] = Variable<double>(rendite.value);
    }
    if (angespart.present) {
      map['angespart'] = Variable<double>(angespart.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RentenangabenCompanion(')
          ..write('person: $person, ')
          ..write('rentenbeginn: $rentenbeginn, ')
          ..write('gesetzlicheRente: $gesetzlicheRente, ')
          ..write('betriebsrente: $betriebsrente, ')
          ..write('privateRente: $privateRente, ')
          ..write('rentenfreibetrag: $rentenfreibetrag, ')
          ..write('ertragsanteil: $ertragsanteil, ')
          ..write('wunscheinkommen: $wunscheinkommen, ')
          ..write('rentendauerJahre: $rentendauerJahre, ')
          ..write('rendite: $rendite, ')
          ..write('angespart: $angespart, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RentenanpassungenTable extends Rentenanpassungen
    with TableInfo<$RentenanpassungenTable, RentenanpassungZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RentenanpassungenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _personMeta = const VerificationMeta('person');
  @override
  late final GeneratedColumn<String> person = GeneratedColumn<String>(
    'person',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> gueltigAb =
      GeneratedColumn<String>(
        'gueltig_ab',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($RentenanpassungenTable.$convertergueltigAb);
  static const VerificationMeta _gesetzlicheRenteMeta = const VerificationMeta(
    'gesetzlicheRente',
  );
  @override
  late final GeneratedColumn<double> gesetzlicheRente = GeneratedColumn<double>(
    'gesetzliche_rente',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _betriebsrenteMeta = const VerificationMeta(
    'betriebsrente',
  );
  @override
  late final GeneratedColumn<double> betriebsrente = GeneratedColumn<double>(
    'betriebsrente',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _privateRenteMeta = const VerificationMeta(
    'privateRente',
  );
  @override
  late final GeneratedColumn<double> privateRente = GeneratedColumn<double>(
    'private_rente',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    person,
    gueltigAb,
    gesetzlicheRente,
    betriebsrente,
    privateRente,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'rentenanpassungen';
  @override
  VerificationContext validateIntegrity(
    Insertable<RentenanpassungZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('person')) {
      context.handle(
        _personMeta,
        person.isAcceptableOrUnknown(data['person']!, _personMeta),
      );
    } else if (isInserting) {
      context.missing(_personMeta);
    }
    if (data.containsKey('gesetzliche_rente')) {
      context.handle(
        _gesetzlicheRenteMeta,
        gesetzlicheRente.isAcceptableOrUnknown(
          data['gesetzliche_rente']!,
          _gesetzlicheRenteMeta,
        ),
      );
    }
    if (data.containsKey('betriebsrente')) {
      context.handle(
        _betriebsrenteMeta,
        betriebsrente.isAcceptableOrUnknown(
          data['betriebsrente']!,
          _betriebsrenteMeta,
        ),
      );
    }
    if (data.containsKey('private_rente')) {
      context.handle(
        _privateRenteMeta,
        privateRente.isAcceptableOrUnknown(
          data['private_rente']!,
          _privateRenteMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {person, gueltigAb};
  @override
  RentenanpassungZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RentenanpassungZeile(
      person: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}person'],
      )!,
      gueltigAb: $RentenanpassungenTable.$convertergueltigAb.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}gueltig_ab'],
        )!,
      ),
      gesetzlicheRente: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}gesetzliche_rente'],
      )!,
      betriebsrente: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betriebsrente'],
      )!,
      privateRente: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}private_rente'],
      )!,
    );
  }

  @override
  $RentenanpassungenTable createAlias(String alias) {
    return $RentenanpassungenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $convertergueltigAb =
      const DatumConverter();
}

class RentenanpassungZeile extends DataClass
    implements Insertable<RentenanpassungZeile> {
  /// „Person 1“ oder „Person 2“.
  final String person;

  /// Monatserster, ab dem die Beträge gelten.
  final DateTime gueltigAb;

  /// Monatsrenten ab dann, brutto.
  final double gesetzlicheRente;
  final double betriebsrente;
  final double privateRente;
  const RentenanpassungZeile({
    required this.person,
    required this.gueltigAb,
    required this.gesetzlicheRente,
    required this.betriebsrente,
    required this.privateRente,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['person'] = Variable<String>(person);
    {
      map['gueltig_ab'] = Variable<String>(
        $RentenanpassungenTable.$convertergueltigAb.toSql(gueltigAb),
      );
    }
    map['gesetzliche_rente'] = Variable<double>(gesetzlicheRente);
    map['betriebsrente'] = Variable<double>(betriebsrente);
    map['private_rente'] = Variable<double>(privateRente);
    return map;
  }

  RentenanpassungenCompanion toCompanion(bool nullToAbsent) {
    return RentenanpassungenCompanion(
      person: Value(person),
      gueltigAb: Value(gueltigAb),
      gesetzlicheRente: Value(gesetzlicheRente),
      betriebsrente: Value(betriebsrente),
      privateRente: Value(privateRente),
    );
  }

  factory RentenanpassungZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RentenanpassungZeile(
      person: serializer.fromJson<String>(json['person']),
      gueltigAb: serializer.fromJson<DateTime>(json['gueltigAb']),
      gesetzlicheRente: serializer.fromJson<double>(json['gesetzlicheRente']),
      betriebsrente: serializer.fromJson<double>(json['betriebsrente']),
      privateRente: serializer.fromJson<double>(json['privateRente']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'person': serializer.toJson<String>(person),
      'gueltigAb': serializer.toJson<DateTime>(gueltigAb),
      'gesetzlicheRente': serializer.toJson<double>(gesetzlicheRente),
      'betriebsrente': serializer.toJson<double>(betriebsrente),
      'privateRente': serializer.toJson<double>(privateRente),
    };
  }

  RentenanpassungZeile copyWith({
    String? person,
    DateTime? gueltigAb,
    double? gesetzlicheRente,
    double? betriebsrente,
    double? privateRente,
  }) => RentenanpassungZeile(
    person: person ?? this.person,
    gueltigAb: gueltigAb ?? this.gueltigAb,
    gesetzlicheRente: gesetzlicheRente ?? this.gesetzlicheRente,
    betriebsrente: betriebsrente ?? this.betriebsrente,
    privateRente: privateRente ?? this.privateRente,
  );
  RentenanpassungZeile copyWithCompanion(RentenanpassungenCompanion data) {
    return RentenanpassungZeile(
      person: data.person.present ? data.person.value : this.person,
      gueltigAb: data.gueltigAb.present ? data.gueltigAb.value : this.gueltigAb,
      gesetzlicheRente: data.gesetzlicheRente.present
          ? data.gesetzlicheRente.value
          : this.gesetzlicheRente,
      betriebsrente: data.betriebsrente.present
          ? data.betriebsrente.value
          : this.betriebsrente,
      privateRente: data.privateRente.present
          ? data.privateRente.value
          : this.privateRente,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RentenanpassungZeile(')
          ..write('person: $person, ')
          ..write('gueltigAb: $gueltigAb, ')
          ..write('gesetzlicheRente: $gesetzlicheRente, ')
          ..write('betriebsrente: $betriebsrente, ')
          ..write('privateRente: $privateRente')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    person,
    gueltigAb,
    gesetzlicheRente,
    betriebsrente,
    privateRente,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RentenanpassungZeile &&
          other.person == this.person &&
          other.gueltigAb == this.gueltigAb &&
          other.gesetzlicheRente == this.gesetzlicheRente &&
          other.betriebsrente == this.betriebsrente &&
          other.privateRente == this.privateRente);
}

class RentenanpassungenCompanion extends UpdateCompanion<RentenanpassungZeile> {
  final Value<String> person;
  final Value<DateTime> gueltigAb;
  final Value<double> gesetzlicheRente;
  final Value<double> betriebsrente;
  final Value<double> privateRente;
  final Value<int> rowid;
  const RentenanpassungenCompanion({
    this.person = const Value.absent(),
    this.gueltigAb = const Value.absent(),
    this.gesetzlicheRente = const Value.absent(),
    this.betriebsrente = const Value.absent(),
    this.privateRente = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RentenanpassungenCompanion.insert({
    required String person,
    required DateTime gueltigAb,
    this.gesetzlicheRente = const Value.absent(),
    this.betriebsrente = const Value.absent(),
    this.privateRente = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : person = Value(person),
       gueltigAb = Value(gueltigAb);
  static Insertable<RentenanpassungZeile> custom({
    Expression<String>? person,
    Expression<String>? gueltigAb,
    Expression<double>? gesetzlicheRente,
    Expression<double>? betriebsrente,
    Expression<double>? privateRente,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (person != null) 'person': person,
      if (gueltigAb != null) 'gueltig_ab': gueltigAb,
      if (gesetzlicheRente != null) 'gesetzliche_rente': gesetzlicheRente,
      if (betriebsrente != null) 'betriebsrente': betriebsrente,
      if (privateRente != null) 'private_rente': privateRente,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RentenanpassungenCompanion copyWith({
    Value<String>? person,
    Value<DateTime>? gueltigAb,
    Value<double>? gesetzlicheRente,
    Value<double>? betriebsrente,
    Value<double>? privateRente,
    Value<int>? rowid,
  }) {
    return RentenanpassungenCompanion(
      person: person ?? this.person,
      gueltigAb: gueltigAb ?? this.gueltigAb,
      gesetzlicheRente: gesetzlicheRente ?? this.gesetzlicheRente,
      betriebsrente: betriebsrente ?? this.betriebsrente,
      privateRente: privateRente ?? this.privateRente,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (person.present) {
      map['person'] = Variable<String>(person.value);
    }
    if (gueltigAb.present) {
      map['gueltig_ab'] = Variable<String>(
        $RentenanpassungenTable.$convertergueltigAb.toSql(gueltigAb.value),
      );
    }
    if (gesetzlicheRente.present) {
      map['gesetzliche_rente'] = Variable<double>(gesetzlicheRente.value);
    }
    if (betriebsrente.present) {
      map['betriebsrente'] = Variable<double>(betriebsrente.value);
    }
    if (privateRente.present) {
      map['private_rente'] = Variable<double>(privateRente.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RentenanpassungenCompanion(')
          ..write('person: $person, ')
          ..write('gueltigAb: $gueltigAb, ')
          ..write('gesetzlicheRente: $gesetzlicheRente, ')
          ..write('betriebsrente: $betriebsrente, ')
          ..write('privateRente: $privateRente, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ZuschussangabenTable extends Zuschussangaben
    with TableInfo<$ZuschussangabenTable, ZuschussangabenZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ZuschussangabenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _mietenstufeMeta = const VerificationMeta(
    'mietenstufe',
  );
  @override
  late final GeneratedColumn<String> mietenstufe = GeneratedColumn<String>(
    'mietenstufe',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('I'),
  );
  static const VerificationMeta _erwachseneMeta = const VerificationMeta(
    'erwachsene',
  );
  @override
  late final GeneratedColumn<int> erwachsene = GeneratedColumn<int>(
    'erwachsene',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(2),
  );
  static const VerificationMeta _bruttokaltmieteMeta = const VerificationMeta(
    'bruttokaltmiete',
  );
  @override
  late final GeneratedColumn<double> bruttokaltmiete = GeneratedColumn<double>(
    'bruttokaltmiete',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _heizkostenMeta = const VerificationMeta(
    'heizkosten',
  );
  @override
  late final GeneratedColumn<double> heizkosten = GeneratedColumn<double>(
    'heizkosten',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _alleinerziehendMeta = const VerificationMeta(
    'alleinerziehend',
  );
  @override
  late final GeneratedColumn<bool> alleinerziehend = GeneratedColumn<bool>(
    'alleinerziehend',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("alleinerziehend" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _schwerbehinderteMeta = const VerificationMeta(
    'schwerbehinderte',
  );
  @override
  late final GeneratedColumn<int> schwerbehinderte = GeneratedColumn<int>(
    'schwerbehinderte',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _unterhaltMeta = const VerificationMeta(
    'unterhalt',
  );
  @override
  late final GeneratedColumn<double> unterhalt = GeneratedColumn<double>(
    'unterhalt',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _freibetragGrundrenteMeta =
      const VerificationMeta('freibetragGrundrente');
  @override
  late final GeneratedColumn<double> freibetragGrundrente =
      GeneratedColumn<double>(
        'freibetrag_grundrente',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _wohnformMeta = const VerificationMeta(
    'wohnform',
  );
  @override
  late final GeneratedColumn<String> wohnform = GeneratedColumn<String>(
    'wohnform',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Miete'),
  );
  static const VerificationMeta _wohnflaecheMeta = const VerificationMeta(
    'wohnflaeche',
  );
  @override
  late final GeneratedColumn<double> wohnflaeche = GeneratedColumn<double>(
    'wohnflaeche',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _zinsenMeta = const VerificationMeta('zinsen');
  @override
  late final GeneratedColumn<double> zinsen = GeneratedColumn<double>(
    'zinsen',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _tilgungMeta = const VerificationMeta(
    'tilgung',
  );
  @override
  late final GeneratedColumn<double> tilgung = GeneratedColumn<double>(
    'tilgung',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _grundsteuerMeta = const VerificationMeta(
    'grundsteuer',
  );
  @override
  late final GeneratedColumn<double> grundsteuer = GeneratedColumn<double>(
    'grundsteuer',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _verwaltungskostenMeta = const VerificationMeta(
    'verwaltungskosten',
  );
  @override
  late final GeneratedColumn<double> verwaltungskosten =
      GeneratedColumn<double>(
        'verwaltungskosten',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _kalteNebenkostenMeta = const VerificationMeta(
    'kalteNebenkosten',
  );
  @override
  late final GeneratedColumn<double> kalteNebenkosten = GeneratedColumn<double>(
    'kalte_nebenkosten',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sonstigeEinkuenfte1Meta =
      const VerificationMeta('sonstigeEinkuenfte1');
  @override
  late final GeneratedColumn<double> sonstigeEinkuenfte1 =
      GeneratedColumn<double>(
        'sonstige_einkuenfte1',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _sonstigeEinkuenfte2Meta =
      const VerificationMeta('sonstigeEinkuenfte2');
  @override
  late final GeneratedColumn<double> sonstigeEinkuenfte2 =
      GeneratedColumn<double>(
        'sonstige_einkuenfte2',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _szenarioMitgliederMeta =
      const VerificationMeta('szenarioMitglieder');
  @override
  late final GeneratedColumn<int> szenarioMitglieder = GeneratedColumn<int>(
    'szenario_mitglieder',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(2),
  );
  static const VerificationMeta _szenarioWohnformMeta = const VerificationMeta(
    'szenarioWohnform',
  );
  @override
  late final GeneratedColumn<String> szenarioWohnform = GeneratedColumn<String>(
    'szenario_wohnform',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Miete'),
  );
  static const VerificationMeta _szenarioEinkommenMeta = const VerificationMeta(
    'szenarioEinkommen',
  );
  @override
  late final GeneratedColumn<double> szenarioEinkommen =
      GeneratedColumn<double>(
        'szenario_einkommen',
        aliasedName,
        true,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    mietenstufe,
    erwachsene,
    bruttokaltmiete,
    heizkosten,
    alleinerziehend,
    schwerbehinderte,
    unterhalt,
    freibetragGrundrente,
    wohnform,
    wohnflaeche,
    zinsen,
    tilgung,
    grundsteuer,
    verwaltungskosten,
    kalteNebenkosten,
    sonstigeEinkuenfte1,
    sonstigeEinkuenfte2,
    szenarioMitglieder,
    szenarioWohnform,
    szenarioEinkommen,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'zuschussangaben';
  @override
  VerificationContext validateIntegrity(
    Insertable<ZuschussangabenZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('mietenstufe')) {
      context.handle(
        _mietenstufeMeta,
        mietenstufe.isAcceptableOrUnknown(
          data['mietenstufe']!,
          _mietenstufeMeta,
        ),
      );
    }
    if (data.containsKey('erwachsene')) {
      context.handle(
        _erwachseneMeta,
        erwachsene.isAcceptableOrUnknown(data['erwachsene']!, _erwachseneMeta),
      );
    }
    if (data.containsKey('bruttokaltmiete')) {
      context.handle(
        _bruttokaltmieteMeta,
        bruttokaltmiete.isAcceptableOrUnknown(
          data['bruttokaltmiete']!,
          _bruttokaltmieteMeta,
        ),
      );
    }
    if (data.containsKey('heizkosten')) {
      context.handle(
        _heizkostenMeta,
        heizkosten.isAcceptableOrUnknown(data['heizkosten']!, _heizkostenMeta),
      );
    }
    if (data.containsKey('alleinerziehend')) {
      context.handle(
        _alleinerziehendMeta,
        alleinerziehend.isAcceptableOrUnknown(
          data['alleinerziehend']!,
          _alleinerziehendMeta,
        ),
      );
    }
    if (data.containsKey('schwerbehinderte')) {
      context.handle(
        _schwerbehinderteMeta,
        schwerbehinderte.isAcceptableOrUnknown(
          data['schwerbehinderte']!,
          _schwerbehinderteMeta,
        ),
      );
    }
    if (data.containsKey('unterhalt')) {
      context.handle(
        _unterhaltMeta,
        unterhalt.isAcceptableOrUnknown(data['unterhalt']!, _unterhaltMeta),
      );
    }
    if (data.containsKey('freibetrag_grundrente')) {
      context.handle(
        _freibetragGrundrenteMeta,
        freibetragGrundrente.isAcceptableOrUnknown(
          data['freibetrag_grundrente']!,
          _freibetragGrundrenteMeta,
        ),
      );
    }
    if (data.containsKey('wohnform')) {
      context.handle(
        _wohnformMeta,
        wohnform.isAcceptableOrUnknown(data['wohnform']!, _wohnformMeta),
      );
    }
    if (data.containsKey('wohnflaeche')) {
      context.handle(
        _wohnflaecheMeta,
        wohnflaeche.isAcceptableOrUnknown(
          data['wohnflaeche']!,
          _wohnflaecheMeta,
        ),
      );
    }
    if (data.containsKey('zinsen')) {
      context.handle(
        _zinsenMeta,
        zinsen.isAcceptableOrUnknown(data['zinsen']!, _zinsenMeta),
      );
    }
    if (data.containsKey('tilgung')) {
      context.handle(
        _tilgungMeta,
        tilgung.isAcceptableOrUnknown(data['tilgung']!, _tilgungMeta),
      );
    }
    if (data.containsKey('grundsteuer')) {
      context.handle(
        _grundsteuerMeta,
        grundsteuer.isAcceptableOrUnknown(
          data['grundsteuer']!,
          _grundsteuerMeta,
        ),
      );
    }
    if (data.containsKey('verwaltungskosten')) {
      context.handle(
        _verwaltungskostenMeta,
        verwaltungskosten.isAcceptableOrUnknown(
          data['verwaltungskosten']!,
          _verwaltungskostenMeta,
        ),
      );
    }
    if (data.containsKey('kalte_nebenkosten')) {
      context.handle(
        _kalteNebenkostenMeta,
        kalteNebenkosten.isAcceptableOrUnknown(
          data['kalte_nebenkosten']!,
          _kalteNebenkostenMeta,
        ),
      );
    }
    if (data.containsKey('sonstige_einkuenfte1')) {
      context.handle(
        _sonstigeEinkuenfte1Meta,
        sonstigeEinkuenfte1.isAcceptableOrUnknown(
          data['sonstige_einkuenfte1']!,
          _sonstigeEinkuenfte1Meta,
        ),
      );
    }
    if (data.containsKey('sonstige_einkuenfte2')) {
      context.handle(
        _sonstigeEinkuenfte2Meta,
        sonstigeEinkuenfte2.isAcceptableOrUnknown(
          data['sonstige_einkuenfte2']!,
          _sonstigeEinkuenfte2Meta,
        ),
      );
    }
    if (data.containsKey('szenario_mitglieder')) {
      context.handle(
        _szenarioMitgliederMeta,
        szenarioMitglieder.isAcceptableOrUnknown(
          data['szenario_mitglieder']!,
          _szenarioMitgliederMeta,
        ),
      );
    }
    if (data.containsKey('szenario_wohnform')) {
      context.handle(
        _szenarioWohnformMeta,
        szenarioWohnform.isAcceptableOrUnknown(
          data['szenario_wohnform']!,
          _szenarioWohnformMeta,
        ),
      );
    }
    if (data.containsKey('szenario_einkommen')) {
      context.handle(
        _szenarioEinkommenMeta,
        szenarioEinkommen.isAcceptableOrUnknown(
          data['szenario_einkommen']!,
          _szenarioEinkommenMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ZuschussangabenZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ZuschussangabenZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      mietenstufe: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mietenstufe'],
      )!,
      erwachsene: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}erwachsene'],
      )!,
      bruttokaltmiete: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}bruttokaltmiete'],
      )!,
      heizkosten: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}heizkosten'],
      )!,
      alleinerziehend: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}alleinerziehend'],
      )!,
      schwerbehinderte: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}schwerbehinderte'],
      )!,
      unterhalt: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}unterhalt'],
      )!,
      freibetragGrundrente: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}freibetrag_grundrente'],
      )!,
      wohnform: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}wohnform'],
      )!,
      wohnflaeche: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}wohnflaeche'],
      )!,
      zinsen: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}zinsen'],
      )!,
      tilgung: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}tilgung'],
      )!,
      grundsteuer: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}grundsteuer'],
      )!,
      verwaltungskosten: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}verwaltungskosten'],
      )!,
      kalteNebenkosten: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}kalte_nebenkosten'],
      )!,
      sonstigeEinkuenfte1: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}sonstige_einkuenfte1'],
      )!,
      sonstigeEinkuenfte2: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}sonstige_einkuenfte2'],
      )!,
      szenarioMitglieder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}szenario_mitglieder'],
      )!,
      szenarioWohnform: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}szenario_wohnform'],
      )!,
      szenarioEinkommen: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}szenario_einkommen'],
      ),
    );
  }

  @override
  $ZuschussangabenTable createAlias(String alias) {
    return $ZuschussangabenTable(attachedDatabase, alias);
  }
}

class ZuschussangabenZeile extends DataClass
    implements Insertable<ZuschussangabenZeile> {
  final int id;

  /// Mietenstufe des Wohnorts, „I“ bis „VII“.
  final String mietenstufe;
  final int erwachsene;

  /// Bruttokaltmiete sowie Heiz- und Warmwasserkosten pro Monat.
  final double bruttokaltmiete;
  final double heizkosten;
  final bool alleinerziehend;
  final int schwerbehinderte;

  /// Gezahlter Unterhalt und Freibetrag für Grundrentenzeiten pro Jahr.
  final double unterhalt;
  final double freibetragGrundrente;

  /// „Miete“ oder „Eigenheim“.
  final String wohnform;

  /// Eigenheim: Wohnfläche in m², Zinsen und Tilgung pro Monat von Hand,
  /// Grundsteuer pro Jahr, Verwaltungs- und kalte Nebenkosten pro Monat.
  final double wohnflaeche;
  final double zinsen;
  final double tilgung;
  final double grundsteuer;
  final double verwaltungskosten;
  final double kalteNebenkosten;

  /// Sonstige Einkünfte je Person pro Jahr.
  final double sonstigeEinkuenfte1;
  final double sonstigeEinkuenfte2;

  /// Szenario: Haushaltsgröße, Wohnsituation und – wenn gesetzt – das
  /// monatliche Gesamteinkommen; leer: aus den Renten gerechnet.
  final int szenarioMitglieder;
  final String szenarioWohnform;
  final double? szenarioEinkommen;
  const ZuschussangabenZeile({
    required this.id,
    required this.mietenstufe,
    required this.erwachsene,
    required this.bruttokaltmiete,
    required this.heizkosten,
    required this.alleinerziehend,
    required this.schwerbehinderte,
    required this.unterhalt,
    required this.freibetragGrundrente,
    required this.wohnform,
    required this.wohnflaeche,
    required this.zinsen,
    required this.tilgung,
    required this.grundsteuer,
    required this.verwaltungskosten,
    required this.kalteNebenkosten,
    required this.sonstigeEinkuenfte1,
    required this.sonstigeEinkuenfte2,
    required this.szenarioMitglieder,
    required this.szenarioWohnform,
    this.szenarioEinkommen,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['mietenstufe'] = Variable<String>(mietenstufe);
    map['erwachsene'] = Variable<int>(erwachsene);
    map['bruttokaltmiete'] = Variable<double>(bruttokaltmiete);
    map['heizkosten'] = Variable<double>(heizkosten);
    map['alleinerziehend'] = Variable<bool>(alleinerziehend);
    map['schwerbehinderte'] = Variable<int>(schwerbehinderte);
    map['unterhalt'] = Variable<double>(unterhalt);
    map['freibetrag_grundrente'] = Variable<double>(freibetragGrundrente);
    map['wohnform'] = Variable<String>(wohnform);
    map['wohnflaeche'] = Variable<double>(wohnflaeche);
    map['zinsen'] = Variable<double>(zinsen);
    map['tilgung'] = Variable<double>(tilgung);
    map['grundsteuer'] = Variable<double>(grundsteuer);
    map['verwaltungskosten'] = Variable<double>(verwaltungskosten);
    map['kalte_nebenkosten'] = Variable<double>(kalteNebenkosten);
    map['sonstige_einkuenfte1'] = Variable<double>(sonstigeEinkuenfte1);
    map['sonstige_einkuenfte2'] = Variable<double>(sonstigeEinkuenfte2);
    map['szenario_mitglieder'] = Variable<int>(szenarioMitglieder);
    map['szenario_wohnform'] = Variable<String>(szenarioWohnform);
    if (!nullToAbsent || szenarioEinkommen != null) {
      map['szenario_einkommen'] = Variable<double>(szenarioEinkommen);
    }
    return map;
  }

  ZuschussangabenCompanion toCompanion(bool nullToAbsent) {
    return ZuschussangabenCompanion(
      id: Value(id),
      mietenstufe: Value(mietenstufe),
      erwachsene: Value(erwachsene),
      bruttokaltmiete: Value(bruttokaltmiete),
      heizkosten: Value(heizkosten),
      alleinerziehend: Value(alleinerziehend),
      schwerbehinderte: Value(schwerbehinderte),
      unterhalt: Value(unterhalt),
      freibetragGrundrente: Value(freibetragGrundrente),
      wohnform: Value(wohnform),
      wohnflaeche: Value(wohnflaeche),
      zinsen: Value(zinsen),
      tilgung: Value(tilgung),
      grundsteuer: Value(grundsteuer),
      verwaltungskosten: Value(verwaltungskosten),
      kalteNebenkosten: Value(kalteNebenkosten),
      sonstigeEinkuenfte1: Value(sonstigeEinkuenfte1),
      sonstigeEinkuenfte2: Value(sonstigeEinkuenfte2),
      szenarioMitglieder: Value(szenarioMitglieder),
      szenarioWohnform: Value(szenarioWohnform),
      szenarioEinkommen: szenarioEinkommen == null && nullToAbsent
          ? const Value.absent()
          : Value(szenarioEinkommen),
    );
  }

  factory ZuschussangabenZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ZuschussangabenZeile(
      id: serializer.fromJson<int>(json['id']),
      mietenstufe: serializer.fromJson<String>(json['mietenstufe']),
      erwachsene: serializer.fromJson<int>(json['erwachsene']),
      bruttokaltmiete: serializer.fromJson<double>(json['bruttokaltmiete']),
      heizkosten: serializer.fromJson<double>(json['heizkosten']),
      alleinerziehend: serializer.fromJson<bool>(json['alleinerziehend']),
      schwerbehinderte: serializer.fromJson<int>(json['schwerbehinderte']),
      unterhalt: serializer.fromJson<double>(json['unterhalt']),
      freibetragGrundrente: serializer.fromJson<double>(
        json['freibetragGrundrente'],
      ),
      wohnform: serializer.fromJson<String>(json['wohnform']),
      wohnflaeche: serializer.fromJson<double>(json['wohnflaeche']),
      zinsen: serializer.fromJson<double>(json['zinsen']),
      tilgung: serializer.fromJson<double>(json['tilgung']),
      grundsteuer: serializer.fromJson<double>(json['grundsteuer']),
      verwaltungskosten: serializer.fromJson<double>(json['verwaltungskosten']),
      kalteNebenkosten: serializer.fromJson<double>(json['kalteNebenkosten']),
      sonstigeEinkuenfte1: serializer.fromJson<double>(
        json['sonstigeEinkuenfte1'],
      ),
      sonstigeEinkuenfte2: serializer.fromJson<double>(
        json['sonstigeEinkuenfte2'],
      ),
      szenarioMitglieder: serializer.fromJson<int>(json['szenarioMitglieder']),
      szenarioWohnform: serializer.fromJson<String>(json['szenarioWohnform']),
      szenarioEinkommen: serializer.fromJson<double?>(
        json['szenarioEinkommen'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'mietenstufe': serializer.toJson<String>(mietenstufe),
      'erwachsene': serializer.toJson<int>(erwachsene),
      'bruttokaltmiete': serializer.toJson<double>(bruttokaltmiete),
      'heizkosten': serializer.toJson<double>(heizkosten),
      'alleinerziehend': serializer.toJson<bool>(alleinerziehend),
      'schwerbehinderte': serializer.toJson<int>(schwerbehinderte),
      'unterhalt': serializer.toJson<double>(unterhalt),
      'freibetragGrundrente': serializer.toJson<double>(freibetragGrundrente),
      'wohnform': serializer.toJson<String>(wohnform),
      'wohnflaeche': serializer.toJson<double>(wohnflaeche),
      'zinsen': serializer.toJson<double>(zinsen),
      'tilgung': serializer.toJson<double>(tilgung),
      'grundsteuer': serializer.toJson<double>(grundsteuer),
      'verwaltungskosten': serializer.toJson<double>(verwaltungskosten),
      'kalteNebenkosten': serializer.toJson<double>(kalteNebenkosten),
      'sonstigeEinkuenfte1': serializer.toJson<double>(sonstigeEinkuenfte1),
      'sonstigeEinkuenfte2': serializer.toJson<double>(sonstigeEinkuenfte2),
      'szenarioMitglieder': serializer.toJson<int>(szenarioMitglieder),
      'szenarioWohnform': serializer.toJson<String>(szenarioWohnform),
      'szenarioEinkommen': serializer.toJson<double?>(szenarioEinkommen),
    };
  }

  ZuschussangabenZeile copyWith({
    int? id,
    String? mietenstufe,
    int? erwachsene,
    double? bruttokaltmiete,
    double? heizkosten,
    bool? alleinerziehend,
    int? schwerbehinderte,
    double? unterhalt,
    double? freibetragGrundrente,
    String? wohnform,
    double? wohnflaeche,
    double? zinsen,
    double? tilgung,
    double? grundsteuer,
    double? verwaltungskosten,
    double? kalteNebenkosten,
    double? sonstigeEinkuenfte1,
    double? sonstigeEinkuenfte2,
    int? szenarioMitglieder,
    String? szenarioWohnform,
    Value<double?> szenarioEinkommen = const Value.absent(),
  }) => ZuschussangabenZeile(
    id: id ?? this.id,
    mietenstufe: mietenstufe ?? this.mietenstufe,
    erwachsene: erwachsene ?? this.erwachsene,
    bruttokaltmiete: bruttokaltmiete ?? this.bruttokaltmiete,
    heizkosten: heizkosten ?? this.heizkosten,
    alleinerziehend: alleinerziehend ?? this.alleinerziehend,
    schwerbehinderte: schwerbehinderte ?? this.schwerbehinderte,
    unterhalt: unterhalt ?? this.unterhalt,
    freibetragGrundrente: freibetragGrundrente ?? this.freibetragGrundrente,
    wohnform: wohnform ?? this.wohnform,
    wohnflaeche: wohnflaeche ?? this.wohnflaeche,
    zinsen: zinsen ?? this.zinsen,
    tilgung: tilgung ?? this.tilgung,
    grundsteuer: grundsteuer ?? this.grundsteuer,
    verwaltungskosten: verwaltungskosten ?? this.verwaltungskosten,
    kalteNebenkosten: kalteNebenkosten ?? this.kalteNebenkosten,
    sonstigeEinkuenfte1: sonstigeEinkuenfte1 ?? this.sonstigeEinkuenfte1,
    sonstigeEinkuenfte2: sonstigeEinkuenfte2 ?? this.sonstigeEinkuenfte2,
    szenarioMitglieder: szenarioMitglieder ?? this.szenarioMitglieder,
    szenarioWohnform: szenarioWohnform ?? this.szenarioWohnform,
    szenarioEinkommen: szenarioEinkommen.present
        ? szenarioEinkommen.value
        : this.szenarioEinkommen,
  );
  ZuschussangabenZeile copyWithCompanion(ZuschussangabenCompanion data) {
    return ZuschussangabenZeile(
      id: data.id.present ? data.id.value : this.id,
      mietenstufe: data.mietenstufe.present
          ? data.mietenstufe.value
          : this.mietenstufe,
      erwachsene: data.erwachsene.present
          ? data.erwachsene.value
          : this.erwachsene,
      bruttokaltmiete: data.bruttokaltmiete.present
          ? data.bruttokaltmiete.value
          : this.bruttokaltmiete,
      heizkosten: data.heizkosten.present
          ? data.heizkosten.value
          : this.heizkosten,
      alleinerziehend: data.alleinerziehend.present
          ? data.alleinerziehend.value
          : this.alleinerziehend,
      schwerbehinderte: data.schwerbehinderte.present
          ? data.schwerbehinderte.value
          : this.schwerbehinderte,
      unterhalt: data.unterhalt.present ? data.unterhalt.value : this.unterhalt,
      freibetragGrundrente: data.freibetragGrundrente.present
          ? data.freibetragGrundrente.value
          : this.freibetragGrundrente,
      wohnform: data.wohnform.present ? data.wohnform.value : this.wohnform,
      wohnflaeche: data.wohnflaeche.present
          ? data.wohnflaeche.value
          : this.wohnflaeche,
      zinsen: data.zinsen.present ? data.zinsen.value : this.zinsen,
      tilgung: data.tilgung.present ? data.tilgung.value : this.tilgung,
      grundsteuer: data.grundsteuer.present
          ? data.grundsteuer.value
          : this.grundsteuer,
      verwaltungskosten: data.verwaltungskosten.present
          ? data.verwaltungskosten.value
          : this.verwaltungskosten,
      kalteNebenkosten: data.kalteNebenkosten.present
          ? data.kalteNebenkosten.value
          : this.kalteNebenkosten,
      sonstigeEinkuenfte1: data.sonstigeEinkuenfte1.present
          ? data.sonstigeEinkuenfte1.value
          : this.sonstigeEinkuenfte1,
      sonstigeEinkuenfte2: data.sonstigeEinkuenfte2.present
          ? data.sonstigeEinkuenfte2.value
          : this.sonstigeEinkuenfte2,
      szenarioMitglieder: data.szenarioMitglieder.present
          ? data.szenarioMitglieder.value
          : this.szenarioMitglieder,
      szenarioWohnform: data.szenarioWohnform.present
          ? data.szenarioWohnform.value
          : this.szenarioWohnform,
      szenarioEinkommen: data.szenarioEinkommen.present
          ? data.szenarioEinkommen.value
          : this.szenarioEinkommen,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ZuschussangabenZeile(')
          ..write('id: $id, ')
          ..write('mietenstufe: $mietenstufe, ')
          ..write('erwachsene: $erwachsene, ')
          ..write('bruttokaltmiete: $bruttokaltmiete, ')
          ..write('heizkosten: $heizkosten, ')
          ..write('alleinerziehend: $alleinerziehend, ')
          ..write('schwerbehinderte: $schwerbehinderte, ')
          ..write('unterhalt: $unterhalt, ')
          ..write('freibetragGrundrente: $freibetragGrundrente, ')
          ..write('wohnform: $wohnform, ')
          ..write('wohnflaeche: $wohnflaeche, ')
          ..write('zinsen: $zinsen, ')
          ..write('tilgung: $tilgung, ')
          ..write('grundsteuer: $grundsteuer, ')
          ..write('verwaltungskosten: $verwaltungskosten, ')
          ..write('kalteNebenkosten: $kalteNebenkosten, ')
          ..write('sonstigeEinkuenfte1: $sonstigeEinkuenfte1, ')
          ..write('sonstigeEinkuenfte2: $sonstigeEinkuenfte2, ')
          ..write('szenarioMitglieder: $szenarioMitglieder, ')
          ..write('szenarioWohnform: $szenarioWohnform, ')
          ..write('szenarioEinkommen: $szenarioEinkommen')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    mietenstufe,
    erwachsene,
    bruttokaltmiete,
    heizkosten,
    alleinerziehend,
    schwerbehinderte,
    unterhalt,
    freibetragGrundrente,
    wohnform,
    wohnflaeche,
    zinsen,
    tilgung,
    grundsteuer,
    verwaltungskosten,
    kalteNebenkosten,
    sonstigeEinkuenfte1,
    sonstigeEinkuenfte2,
    szenarioMitglieder,
    szenarioWohnform,
    szenarioEinkommen,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ZuschussangabenZeile &&
          other.id == this.id &&
          other.mietenstufe == this.mietenstufe &&
          other.erwachsene == this.erwachsene &&
          other.bruttokaltmiete == this.bruttokaltmiete &&
          other.heizkosten == this.heizkosten &&
          other.alleinerziehend == this.alleinerziehend &&
          other.schwerbehinderte == this.schwerbehinderte &&
          other.unterhalt == this.unterhalt &&
          other.freibetragGrundrente == this.freibetragGrundrente &&
          other.wohnform == this.wohnform &&
          other.wohnflaeche == this.wohnflaeche &&
          other.zinsen == this.zinsen &&
          other.tilgung == this.tilgung &&
          other.grundsteuer == this.grundsteuer &&
          other.verwaltungskosten == this.verwaltungskosten &&
          other.kalteNebenkosten == this.kalteNebenkosten &&
          other.sonstigeEinkuenfte1 == this.sonstigeEinkuenfte1 &&
          other.sonstigeEinkuenfte2 == this.sonstigeEinkuenfte2 &&
          other.szenarioMitglieder == this.szenarioMitglieder &&
          other.szenarioWohnform == this.szenarioWohnform &&
          other.szenarioEinkommen == this.szenarioEinkommen);
}

class ZuschussangabenCompanion extends UpdateCompanion<ZuschussangabenZeile> {
  final Value<int> id;
  final Value<String> mietenstufe;
  final Value<int> erwachsene;
  final Value<double> bruttokaltmiete;
  final Value<double> heizkosten;
  final Value<bool> alleinerziehend;
  final Value<int> schwerbehinderte;
  final Value<double> unterhalt;
  final Value<double> freibetragGrundrente;
  final Value<String> wohnform;
  final Value<double> wohnflaeche;
  final Value<double> zinsen;
  final Value<double> tilgung;
  final Value<double> grundsteuer;
  final Value<double> verwaltungskosten;
  final Value<double> kalteNebenkosten;
  final Value<double> sonstigeEinkuenfte1;
  final Value<double> sonstigeEinkuenfte2;
  final Value<int> szenarioMitglieder;
  final Value<String> szenarioWohnform;
  final Value<double?> szenarioEinkommen;
  const ZuschussangabenCompanion({
    this.id = const Value.absent(),
    this.mietenstufe = const Value.absent(),
    this.erwachsene = const Value.absent(),
    this.bruttokaltmiete = const Value.absent(),
    this.heizkosten = const Value.absent(),
    this.alleinerziehend = const Value.absent(),
    this.schwerbehinderte = const Value.absent(),
    this.unterhalt = const Value.absent(),
    this.freibetragGrundrente = const Value.absent(),
    this.wohnform = const Value.absent(),
    this.wohnflaeche = const Value.absent(),
    this.zinsen = const Value.absent(),
    this.tilgung = const Value.absent(),
    this.grundsteuer = const Value.absent(),
    this.verwaltungskosten = const Value.absent(),
    this.kalteNebenkosten = const Value.absent(),
    this.sonstigeEinkuenfte1 = const Value.absent(),
    this.sonstigeEinkuenfte2 = const Value.absent(),
    this.szenarioMitglieder = const Value.absent(),
    this.szenarioWohnform = const Value.absent(),
    this.szenarioEinkommen = const Value.absent(),
  });
  ZuschussangabenCompanion.insert({
    this.id = const Value.absent(),
    this.mietenstufe = const Value.absent(),
    this.erwachsene = const Value.absent(),
    this.bruttokaltmiete = const Value.absent(),
    this.heizkosten = const Value.absent(),
    this.alleinerziehend = const Value.absent(),
    this.schwerbehinderte = const Value.absent(),
    this.unterhalt = const Value.absent(),
    this.freibetragGrundrente = const Value.absent(),
    this.wohnform = const Value.absent(),
    this.wohnflaeche = const Value.absent(),
    this.zinsen = const Value.absent(),
    this.tilgung = const Value.absent(),
    this.grundsteuer = const Value.absent(),
    this.verwaltungskosten = const Value.absent(),
    this.kalteNebenkosten = const Value.absent(),
    this.sonstigeEinkuenfte1 = const Value.absent(),
    this.sonstigeEinkuenfte2 = const Value.absent(),
    this.szenarioMitglieder = const Value.absent(),
    this.szenarioWohnform = const Value.absent(),
    this.szenarioEinkommen = const Value.absent(),
  });
  static Insertable<ZuschussangabenZeile> custom({
    Expression<int>? id,
    Expression<String>? mietenstufe,
    Expression<int>? erwachsene,
    Expression<double>? bruttokaltmiete,
    Expression<double>? heizkosten,
    Expression<bool>? alleinerziehend,
    Expression<int>? schwerbehinderte,
    Expression<double>? unterhalt,
    Expression<double>? freibetragGrundrente,
    Expression<String>? wohnform,
    Expression<double>? wohnflaeche,
    Expression<double>? zinsen,
    Expression<double>? tilgung,
    Expression<double>? grundsteuer,
    Expression<double>? verwaltungskosten,
    Expression<double>? kalteNebenkosten,
    Expression<double>? sonstigeEinkuenfte1,
    Expression<double>? sonstigeEinkuenfte2,
    Expression<int>? szenarioMitglieder,
    Expression<String>? szenarioWohnform,
    Expression<double>? szenarioEinkommen,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (mietenstufe != null) 'mietenstufe': mietenstufe,
      if (erwachsene != null) 'erwachsene': erwachsene,
      if (bruttokaltmiete != null) 'bruttokaltmiete': bruttokaltmiete,
      if (heizkosten != null) 'heizkosten': heizkosten,
      if (alleinerziehend != null) 'alleinerziehend': alleinerziehend,
      if (schwerbehinderte != null) 'schwerbehinderte': schwerbehinderte,
      if (unterhalt != null) 'unterhalt': unterhalt,
      if (freibetragGrundrente != null)
        'freibetrag_grundrente': freibetragGrundrente,
      if (wohnform != null) 'wohnform': wohnform,
      if (wohnflaeche != null) 'wohnflaeche': wohnflaeche,
      if (zinsen != null) 'zinsen': zinsen,
      if (tilgung != null) 'tilgung': tilgung,
      if (grundsteuer != null) 'grundsteuer': grundsteuer,
      if (verwaltungskosten != null) 'verwaltungskosten': verwaltungskosten,
      if (kalteNebenkosten != null) 'kalte_nebenkosten': kalteNebenkosten,
      if (sonstigeEinkuenfte1 != null)
        'sonstige_einkuenfte1': sonstigeEinkuenfte1,
      if (sonstigeEinkuenfte2 != null)
        'sonstige_einkuenfte2': sonstigeEinkuenfte2,
      if (szenarioMitglieder != null) 'szenario_mitglieder': szenarioMitglieder,
      if (szenarioWohnform != null) 'szenario_wohnform': szenarioWohnform,
      if (szenarioEinkommen != null) 'szenario_einkommen': szenarioEinkommen,
    });
  }

  ZuschussangabenCompanion copyWith({
    Value<int>? id,
    Value<String>? mietenstufe,
    Value<int>? erwachsene,
    Value<double>? bruttokaltmiete,
    Value<double>? heizkosten,
    Value<bool>? alleinerziehend,
    Value<int>? schwerbehinderte,
    Value<double>? unterhalt,
    Value<double>? freibetragGrundrente,
    Value<String>? wohnform,
    Value<double>? wohnflaeche,
    Value<double>? zinsen,
    Value<double>? tilgung,
    Value<double>? grundsteuer,
    Value<double>? verwaltungskosten,
    Value<double>? kalteNebenkosten,
    Value<double>? sonstigeEinkuenfte1,
    Value<double>? sonstigeEinkuenfte2,
    Value<int>? szenarioMitglieder,
    Value<String>? szenarioWohnform,
    Value<double?>? szenarioEinkommen,
  }) {
    return ZuschussangabenCompanion(
      id: id ?? this.id,
      mietenstufe: mietenstufe ?? this.mietenstufe,
      erwachsene: erwachsene ?? this.erwachsene,
      bruttokaltmiete: bruttokaltmiete ?? this.bruttokaltmiete,
      heizkosten: heizkosten ?? this.heizkosten,
      alleinerziehend: alleinerziehend ?? this.alleinerziehend,
      schwerbehinderte: schwerbehinderte ?? this.schwerbehinderte,
      unterhalt: unterhalt ?? this.unterhalt,
      freibetragGrundrente: freibetragGrundrente ?? this.freibetragGrundrente,
      wohnform: wohnform ?? this.wohnform,
      wohnflaeche: wohnflaeche ?? this.wohnflaeche,
      zinsen: zinsen ?? this.zinsen,
      tilgung: tilgung ?? this.tilgung,
      grundsteuer: grundsteuer ?? this.grundsteuer,
      verwaltungskosten: verwaltungskosten ?? this.verwaltungskosten,
      kalteNebenkosten: kalteNebenkosten ?? this.kalteNebenkosten,
      sonstigeEinkuenfte1: sonstigeEinkuenfte1 ?? this.sonstigeEinkuenfte1,
      sonstigeEinkuenfte2: sonstigeEinkuenfte2 ?? this.sonstigeEinkuenfte2,
      szenarioMitglieder: szenarioMitglieder ?? this.szenarioMitglieder,
      szenarioWohnform: szenarioWohnform ?? this.szenarioWohnform,
      szenarioEinkommen: szenarioEinkommen ?? this.szenarioEinkommen,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (mietenstufe.present) {
      map['mietenstufe'] = Variable<String>(mietenstufe.value);
    }
    if (erwachsene.present) {
      map['erwachsene'] = Variable<int>(erwachsene.value);
    }
    if (bruttokaltmiete.present) {
      map['bruttokaltmiete'] = Variable<double>(bruttokaltmiete.value);
    }
    if (heizkosten.present) {
      map['heizkosten'] = Variable<double>(heizkosten.value);
    }
    if (alleinerziehend.present) {
      map['alleinerziehend'] = Variable<bool>(alleinerziehend.value);
    }
    if (schwerbehinderte.present) {
      map['schwerbehinderte'] = Variable<int>(schwerbehinderte.value);
    }
    if (unterhalt.present) {
      map['unterhalt'] = Variable<double>(unterhalt.value);
    }
    if (freibetragGrundrente.present) {
      map['freibetrag_grundrente'] = Variable<double>(
        freibetragGrundrente.value,
      );
    }
    if (wohnform.present) {
      map['wohnform'] = Variable<String>(wohnform.value);
    }
    if (wohnflaeche.present) {
      map['wohnflaeche'] = Variable<double>(wohnflaeche.value);
    }
    if (zinsen.present) {
      map['zinsen'] = Variable<double>(zinsen.value);
    }
    if (tilgung.present) {
      map['tilgung'] = Variable<double>(tilgung.value);
    }
    if (grundsteuer.present) {
      map['grundsteuer'] = Variable<double>(grundsteuer.value);
    }
    if (verwaltungskosten.present) {
      map['verwaltungskosten'] = Variable<double>(verwaltungskosten.value);
    }
    if (kalteNebenkosten.present) {
      map['kalte_nebenkosten'] = Variable<double>(kalteNebenkosten.value);
    }
    if (sonstigeEinkuenfte1.present) {
      map['sonstige_einkuenfte1'] = Variable<double>(sonstigeEinkuenfte1.value);
    }
    if (sonstigeEinkuenfte2.present) {
      map['sonstige_einkuenfte2'] = Variable<double>(sonstigeEinkuenfte2.value);
    }
    if (szenarioMitglieder.present) {
      map['szenario_mitglieder'] = Variable<int>(szenarioMitglieder.value);
    }
    if (szenarioWohnform.present) {
      map['szenario_wohnform'] = Variable<String>(szenarioWohnform.value);
    }
    if (szenarioEinkommen.present) {
      map['szenario_einkommen'] = Variable<double>(szenarioEinkommen.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ZuschussangabenCompanion(')
          ..write('id: $id, ')
          ..write('mietenstufe: $mietenstufe, ')
          ..write('erwachsene: $erwachsene, ')
          ..write('bruttokaltmiete: $bruttokaltmiete, ')
          ..write('heizkosten: $heizkosten, ')
          ..write('alleinerziehend: $alleinerziehend, ')
          ..write('schwerbehinderte: $schwerbehinderte, ')
          ..write('unterhalt: $unterhalt, ')
          ..write('freibetragGrundrente: $freibetragGrundrente, ')
          ..write('wohnform: $wohnform, ')
          ..write('wohnflaeche: $wohnflaeche, ')
          ..write('zinsen: $zinsen, ')
          ..write('tilgung: $tilgung, ')
          ..write('grundsteuer: $grundsteuer, ')
          ..write('verwaltungskosten: $verwaltungskosten, ')
          ..write('kalteNebenkosten: $kalteNebenkosten, ')
          ..write('sonstigeEinkuenfte1: $sonstigeEinkuenfte1, ')
          ..write('sonstigeEinkuenfte2: $sonstigeEinkuenfte2, ')
          ..write('szenarioMitglieder: $szenarioMitglieder, ')
          ..write('szenarioWohnform: $szenarioWohnform, ')
          ..write('szenarioEinkommen: $szenarioEinkommen')
          ..write(')'))
        .toString();
  }
}

class $SzenarioangabenTable extends Szenarioangaben
    with TableInfo<$SzenarioangabenTable, SzenarioangabenZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SzenarioangabenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _algOhneKindMeta = const VerificationMeta(
    'algOhneKind',
  );
  @override
  late final GeneratedColumn<double> algOhneKind = GeneratedColumn<double>(
    'alg_ohne_kind',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.6),
  );
  static const VerificationMeta _algMitKindMeta = const VerificationMeta(
    'algMitKind',
  );
  @override
  late final GeneratedColumn<double> algMitKind = GeneratedColumn<double>(
    'alg_mit_kind',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.67),
  );
  static const VerificationMeta _abschlagJeMonatMeta = const VerificationMeta(
    'abschlagJeMonat',
  );
  @override
  late final GeneratedColumn<double> abschlagJeMonat = GeneratedColumn<double>(
    'abschlag_je_monat',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.003),
  );
  static const VerificationMeta _fruehesterRentenbeginnMeta =
      const VerificationMeta('fruehesterRentenbeginn');
  @override
  late final GeneratedColumn<int> fruehesterRentenbeginn = GeneratedColumn<int>(
    'fruehester_rentenbeginn',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(63),
  );
  static const VerificationMeta _mehrausgabenJobverlust1Meta =
      const VerificationMeta('mehrausgabenJobverlust1');
  @override
  late final GeneratedColumn<double> mehrausgabenJobverlust1 =
      GeneratedColumn<double>(
        'mehrausgaben_jobverlust1',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _mehrausgabenJobverlust2Meta =
      const VerificationMeta('mehrausgabenJobverlust2');
  @override
  late final GeneratedColumn<double> mehrausgabenJobverlust2 =
      GeneratedColumn<double>(
        'mehrausgaben_jobverlust2',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _mehrausgabenRente63Meta =
      const VerificationMeta('mehrausgabenRente63');
  @override
  late final GeneratedColumn<double> mehrausgabenRente63 =
      GeneratedColumn<double>(
        'mehrausgaben_rente63',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  static const VerificationMeta _eigenesWegfallMeta = const VerificationMeta(
    'eigenesWegfall',
  );
  @override
  late final GeneratedColumn<double> eigenesWegfall = GeneratedColumn<double>(
    'eigenes_wegfall',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _eigenesErsatzMeta = const VerificationMeta(
    'eigenesErsatz',
  );
  @override
  late final GeneratedColumn<double> eigenesErsatz = GeneratedColumn<double>(
    'eigenes_ersatz',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _eigenesMehrausgabenMeta =
      const VerificationMeta('eigenesMehrausgaben');
  @override
  late final GeneratedColumn<double> eigenesMehrausgaben =
      GeneratedColumn<double>(
        'eigenes_mehrausgaben',
        aliasedName,
        false,
        type: DriftSqlType.double,
        requiredDuringInsert: false,
        defaultValue: const Constant(0),
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    algOhneKind,
    algMitKind,
    abschlagJeMonat,
    fruehesterRentenbeginn,
    mehrausgabenJobverlust1,
    mehrausgabenJobverlust2,
    mehrausgabenRente63,
    eigenesWegfall,
    eigenesErsatz,
    eigenesMehrausgaben,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'szenarioangaben';
  @override
  VerificationContext validateIntegrity(
    Insertable<SzenarioangabenZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('alg_ohne_kind')) {
      context.handle(
        _algOhneKindMeta,
        algOhneKind.isAcceptableOrUnknown(
          data['alg_ohne_kind']!,
          _algOhneKindMeta,
        ),
      );
    }
    if (data.containsKey('alg_mit_kind')) {
      context.handle(
        _algMitKindMeta,
        algMitKind.isAcceptableOrUnknown(
          data['alg_mit_kind']!,
          _algMitKindMeta,
        ),
      );
    }
    if (data.containsKey('abschlag_je_monat')) {
      context.handle(
        _abschlagJeMonatMeta,
        abschlagJeMonat.isAcceptableOrUnknown(
          data['abschlag_je_monat']!,
          _abschlagJeMonatMeta,
        ),
      );
    }
    if (data.containsKey('fruehester_rentenbeginn')) {
      context.handle(
        _fruehesterRentenbeginnMeta,
        fruehesterRentenbeginn.isAcceptableOrUnknown(
          data['fruehester_rentenbeginn']!,
          _fruehesterRentenbeginnMeta,
        ),
      );
    }
    if (data.containsKey('mehrausgaben_jobverlust1')) {
      context.handle(
        _mehrausgabenJobverlust1Meta,
        mehrausgabenJobverlust1.isAcceptableOrUnknown(
          data['mehrausgaben_jobverlust1']!,
          _mehrausgabenJobverlust1Meta,
        ),
      );
    }
    if (data.containsKey('mehrausgaben_jobverlust2')) {
      context.handle(
        _mehrausgabenJobverlust2Meta,
        mehrausgabenJobverlust2.isAcceptableOrUnknown(
          data['mehrausgaben_jobverlust2']!,
          _mehrausgabenJobverlust2Meta,
        ),
      );
    }
    if (data.containsKey('mehrausgaben_rente63')) {
      context.handle(
        _mehrausgabenRente63Meta,
        mehrausgabenRente63.isAcceptableOrUnknown(
          data['mehrausgaben_rente63']!,
          _mehrausgabenRente63Meta,
        ),
      );
    }
    if (data.containsKey('eigenes_wegfall')) {
      context.handle(
        _eigenesWegfallMeta,
        eigenesWegfall.isAcceptableOrUnknown(
          data['eigenes_wegfall']!,
          _eigenesWegfallMeta,
        ),
      );
    }
    if (data.containsKey('eigenes_ersatz')) {
      context.handle(
        _eigenesErsatzMeta,
        eigenesErsatz.isAcceptableOrUnknown(
          data['eigenes_ersatz']!,
          _eigenesErsatzMeta,
        ),
      );
    }
    if (data.containsKey('eigenes_mehrausgaben')) {
      context.handle(
        _eigenesMehrausgabenMeta,
        eigenesMehrausgaben.isAcceptableOrUnknown(
          data['eigenes_mehrausgaben']!,
          _eigenesMehrausgabenMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SzenarioangabenZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SzenarioangabenZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      algOhneKind: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}alg_ohne_kind'],
      )!,
      algMitKind: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}alg_mit_kind'],
      )!,
      abschlagJeMonat: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}abschlag_je_monat'],
      )!,
      fruehesterRentenbeginn: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}fruehester_rentenbeginn'],
      )!,
      mehrausgabenJobverlust1: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}mehrausgaben_jobverlust1'],
      )!,
      mehrausgabenJobverlust2: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}mehrausgaben_jobverlust2'],
      )!,
      mehrausgabenRente63: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}mehrausgaben_rente63'],
      )!,
      eigenesWegfall: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}eigenes_wegfall'],
      )!,
      eigenesErsatz: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}eigenes_ersatz'],
      )!,
      eigenesMehrausgaben: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}eigenes_mehrausgaben'],
      )!,
    );
  }

  @override
  $SzenarioangabenTable createAlias(String alias) {
    return $SzenarioangabenTable(attachedDatabase, alias);
  }
}

class SzenarioangabenZeile extends DataClass
    implements Insertable<SzenarioangabenZeile> {
  final int id;

  /// Arbeitslosengeld I als Anteil am Netto, ohne und mit Kind.
  final double algOhneKind;
  final double algMitKind;

  /// Rentenabschlag je Monat vor der Regelaltersgrenze als Anteil und der
  /// früheste Rentenbeginn als Alter in Jahren.
  final double abschlagJeMonat;
  final int fruehesterRentenbeginn;

  /// Mehr- (positiv) oder Minderausgaben (negativ) pro Monat je Szenario.
  final double mehrausgabenJobverlust1;
  final double mehrausgabenJobverlust2;
  final double mehrausgabenRente63;

  /// Das eigene Szenario: Beträge pro Monat.
  final double eigenesWegfall;
  final double eigenesErsatz;
  final double eigenesMehrausgaben;
  const SzenarioangabenZeile({
    required this.id,
    required this.algOhneKind,
    required this.algMitKind,
    required this.abschlagJeMonat,
    required this.fruehesterRentenbeginn,
    required this.mehrausgabenJobverlust1,
    required this.mehrausgabenJobverlust2,
    required this.mehrausgabenRente63,
    required this.eigenesWegfall,
    required this.eigenesErsatz,
    required this.eigenesMehrausgaben,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['alg_ohne_kind'] = Variable<double>(algOhneKind);
    map['alg_mit_kind'] = Variable<double>(algMitKind);
    map['abschlag_je_monat'] = Variable<double>(abschlagJeMonat);
    map['fruehester_rentenbeginn'] = Variable<int>(fruehesterRentenbeginn);
    map['mehrausgaben_jobverlust1'] = Variable<double>(mehrausgabenJobverlust1);
    map['mehrausgaben_jobverlust2'] = Variable<double>(mehrausgabenJobverlust2);
    map['mehrausgaben_rente63'] = Variable<double>(mehrausgabenRente63);
    map['eigenes_wegfall'] = Variable<double>(eigenesWegfall);
    map['eigenes_ersatz'] = Variable<double>(eigenesErsatz);
    map['eigenes_mehrausgaben'] = Variable<double>(eigenesMehrausgaben);
    return map;
  }

  SzenarioangabenCompanion toCompanion(bool nullToAbsent) {
    return SzenarioangabenCompanion(
      id: Value(id),
      algOhneKind: Value(algOhneKind),
      algMitKind: Value(algMitKind),
      abschlagJeMonat: Value(abschlagJeMonat),
      fruehesterRentenbeginn: Value(fruehesterRentenbeginn),
      mehrausgabenJobverlust1: Value(mehrausgabenJobverlust1),
      mehrausgabenJobverlust2: Value(mehrausgabenJobverlust2),
      mehrausgabenRente63: Value(mehrausgabenRente63),
      eigenesWegfall: Value(eigenesWegfall),
      eigenesErsatz: Value(eigenesErsatz),
      eigenesMehrausgaben: Value(eigenesMehrausgaben),
    );
  }

  factory SzenarioangabenZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SzenarioangabenZeile(
      id: serializer.fromJson<int>(json['id']),
      algOhneKind: serializer.fromJson<double>(json['algOhneKind']),
      algMitKind: serializer.fromJson<double>(json['algMitKind']),
      abschlagJeMonat: serializer.fromJson<double>(json['abschlagJeMonat']),
      fruehesterRentenbeginn: serializer.fromJson<int>(
        json['fruehesterRentenbeginn'],
      ),
      mehrausgabenJobverlust1: serializer.fromJson<double>(
        json['mehrausgabenJobverlust1'],
      ),
      mehrausgabenJobverlust2: serializer.fromJson<double>(
        json['mehrausgabenJobverlust2'],
      ),
      mehrausgabenRente63: serializer.fromJson<double>(
        json['mehrausgabenRente63'],
      ),
      eigenesWegfall: serializer.fromJson<double>(json['eigenesWegfall']),
      eigenesErsatz: serializer.fromJson<double>(json['eigenesErsatz']),
      eigenesMehrausgaben: serializer.fromJson<double>(
        json['eigenesMehrausgaben'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'algOhneKind': serializer.toJson<double>(algOhneKind),
      'algMitKind': serializer.toJson<double>(algMitKind),
      'abschlagJeMonat': serializer.toJson<double>(abschlagJeMonat),
      'fruehesterRentenbeginn': serializer.toJson<int>(fruehesterRentenbeginn),
      'mehrausgabenJobverlust1': serializer.toJson<double>(
        mehrausgabenJobverlust1,
      ),
      'mehrausgabenJobverlust2': serializer.toJson<double>(
        mehrausgabenJobverlust2,
      ),
      'mehrausgabenRente63': serializer.toJson<double>(mehrausgabenRente63),
      'eigenesWegfall': serializer.toJson<double>(eigenesWegfall),
      'eigenesErsatz': serializer.toJson<double>(eigenesErsatz),
      'eigenesMehrausgaben': serializer.toJson<double>(eigenesMehrausgaben),
    };
  }

  SzenarioangabenZeile copyWith({
    int? id,
    double? algOhneKind,
    double? algMitKind,
    double? abschlagJeMonat,
    int? fruehesterRentenbeginn,
    double? mehrausgabenJobverlust1,
    double? mehrausgabenJobverlust2,
    double? mehrausgabenRente63,
    double? eigenesWegfall,
    double? eigenesErsatz,
    double? eigenesMehrausgaben,
  }) => SzenarioangabenZeile(
    id: id ?? this.id,
    algOhneKind: algOhneKind ?? this.algOhneKind,
    algMitKind: algMitKind ?? this.algMitKind,
    abschlagJeMonat: abschlagJeMonat ?? this.abschlagJeMonat,
    fruehesterRentenbeginn:
        fruehesterRentenbeginn ?? this.fruehesterRentenbeginn,
    mehrausgabenJobverlust1:
        mehrausgabenJobverlust1 ?? this.mehrausgabenJobverlust1,
    mehrausgabenJobverlust2:
        mehrausgabenJobverlust2 ?? this.mehrausgabenJobverlust2,
    mehrausgabenRente63: mehrausgabenRente63 ?? this.mehrausgabenRente63,
    eigenesWegfall: eigenesWegfall ?? this.eigenesWegfall,
    eigenesErsatz: eigenesErsatz ?? this.eigenesErsatz,
    eigenesMehrausgaben: eigenesMehrausgaben ?? this.eigenesMehrausgaben,
  );
  SzenarioangabenZeile copyWithCompanion(SzenarioangabenCompanion data) {
    return SzenarioangabenZeile(
      id: data.id.present ? data.id.value : this.id,
      algOhneKind: data.algOhneKind.present
          ? data.algOhneKind.value
          : this.algOhneKind,
      algMitKind: data.algMitKind.present
          ? data.algMitKind.value
          : this.algMitKind,
      abschlagJeMonat: data.abschlagJeMonat.present
          ? data.abschlagJeMonat.value
          : this.abschlagJeMonat,
      fruehesterRentenbeginn: data.fruehesterRentenbeginn.present
          ? data.fruehesterRentenbeginn.value
          : this.fruehesterRentenbeginn,
      mehrausgabenJobverlust1: data.mehrausgabenJobverlust1.present
          ? data.mehrausgabenJobverlust1.value
          : this.mehrausgabenJobverlust1,
      mehrausgabenJobverlust2: data.mehrausgabenJobverlust2.present
          ? data.mehrausgabenJobverlust2.value
          : this.mehrausgabenJobverlust2,
      mehrausgabenRente63: data.mehrausgabenRente63.present
          ? data.mehrausgabenRente63.value
          : this.mehrausgabenRente63,
      eigenesWegfall: data.eigenesWegfall.present
          ? data.eigenesWegfall.value
          : this.eigenesWegfall,
      eigenesErsatz: data.eigenesErsatz.present
          ? data.eigenesErsatz.value
          : this.eigenesErsatz,
      eigenesMehrausgaben: data.eigenesMehrausgaben.present
          ? data.eigenesMehrausgaben.value
          : this.eigenesMehrausgaben,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SzenarioangabenZeile(')
          ..write('id: $id, ')
          ..write('algOhneKind: $algOhneKind, ')
          ..write('algMitKind: $algMitKind, ')
          ..write('abschlagJeMonat: $abschlagJeMonat, ')
          ..write('fruehesterRentenbeginn: $fruehesterRentenbeginn, ')
          ..write('mehrausgabenJobverlust1: $mehrausgabenJobverlust1, ')
          ..write('mehrausgabenJobverlust2: $mehrausgabenJobverlust2, ')
          ..write('mehrausgabenRente63: $mehrausgabenRente63, ')
          ..write('eigenesWegfall: $eigenesWegfall, ')
          ..write('eigenesErsatz: $eigenesErsatz, ')
          ..write('eigenesMehrausgaben: $eigenesMehrausgaben')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    algOhneKind,
    algMitKind,
    abschlagJeMonat,
    fruehesterRentenbeginn,
    mehrausgabenJobverlust1,
    mehrausgabenJobverlust2,
    mehrausgabenRente63,
    eigenesWegfall,
    eigenesErsatz,
    eigenesMehrausgaben,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SzenarioangabenZeile &&
          other.id == this.id &&
          other.algOhneKind == this.algOhneKind &&
          other.algMitKind == this.algMitKind &&
          other.abschlagJeMonat == this.abschlagJeMonat &&
          other.fruehesterRentenbeginn == this.fruehesterRentenbeginn &&
          other.mehrausgabenJobverlust1 == this.mehrausgabenJobverlust1 &&
          other.mehrausgabenJobverlust2 == this.mehrausgabenJobverlust2 &&
          other.mehrausgabenRente63 == this.mehrausgabenRente63 &&
          other.eigenesWegfall == this.eigenesWegfall &&
          other.eigenesErsatz == this.eigenesErsatz &&
          other.eigenesMehrausgaben == this.eigenesMehrausgaben);
}

class SzenarioangabenCompanion extends UpdateCompanion<SzenarioangabenZeile> {
  final Value<int> id;
  final Value<double> algOhneKind;
  final Value<double> algMitKind;
  final Value<double> abschlagJeMonat;
  final Value<int> fruehesterRentenbeginn;
  final Value<double> mehrausgabenJobverlust1;
  final Value<double> mehrausgabenJobverlust2;
  final Value<double> mehrausgabenRente63;
  final Value<double> eigenesWegfall;
  final Value<double> eigenesErsatz;
  final Value<double> eigenesMehrausgaben;
  const SzenarioangabenCompanion({
    this.id = const Value.absent(),
    this.algOhneKind = const Value.absent(),
    this.algMitKind = const Value.absent(),
    this.abschlagJeMonat = const Value.absent(),
    this.fruehesterRentenbeginn = const Value.absent(),
    this.mehrausgabenJobverlust1 = const Value.absent(),
    this.mehrausgabenJobverlust2 = const Value.absent(),
    this.mehrausgabenRente63 = const Value.absent(),
    this.eigenesWegfall = const Value.absent(),
    this.eigenesErsatz = const Value.absent(),
    this.eigenesMehrausgaben = const Value.absent(),
  });
  SzenarioangabenCompanion.insert({
    this.id = const Value.absent(),
    this.algOhneKind = const Value.absent(),
    this.algMitKind = const Value.absent(),
    this.abschlagJeMonat = const Value.absent(),
    this.fruehesterRentenbeginn = const Value.absent(),
    this.mehrausgabenJobverlust1 = const Value.absent(),
    this.mehrausgabenJobverlust2 = const Value.absent(),
    this.mehrausgabenRente63 = const Value.absent(),
    this.eigenesWegfall = const Value.absent(),
    this.eigenesErsatz = const Value.absent(),
    this.eigenesMehrausgaben = const Value.absent(),
  });
  static Insertable<SzenarioangabenZeile> custom({
    Expression<int>? id,
    Expression<double>? algOhneKind,
    Expression<double>? algMitKind,
    Expression<double>? abschlagJeMonat,
    Expression<int>? fruehesterRentenbeginn,
    Expression<double>? mehrausgabenJobverlust1,
    Expression<double>? mehrausgabenJobverlust2,
    Expression<double>? mehrausgabenRente63,
    Expression<double>? eigenesWegfall,
    Expression<double>? eigenesErsatz,
    Expression<double>? eigenesMehrausgaben,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (algOhneKind != null) 'alg_ohne_kind': algOhneKind,
      if (algMitKind != null) 'alg_mit_kind': algMitKind,
      if (abschlagJeMonat != null) 'abschlag_je_monat': abschlagJeMonat,
      if (fruehesterRentenbeginn != null)
        'fruehester_rentenbeginn': fruehesterRentenbeginn,
      if (mehrausgabenJobverlust1 != null)
        'mehrausgaben_jobverlust1': mehrausgabenJobverlust1,
      if (mehrausgabenJobverlust2 != null)
        'mehrausgaben_jobverlust2': mehrausgabenJobverlust2,
      if (mehrausgabenRente63 != null)
        'mehrausgaben_rente63': mehrausgabenRente63,
      if (eigenesWegfall != null) 'eigenes_wegfall': eigenesWegfall,
      if (eigenesErsatz != null) 'eigenes_ersatz': eigenesErsatz,
      if (eigenesMehrausgaben != null)
        'eigenes_mehrausgaben': eigenesMehrausgaben,
    });
  }

  SzenarioangabenCompanion copyWith({
    Value<int>? id,
    Value<double>? algOhneKind,
    Value<double>? algMitKind,
    Value<double>? abschlagJeMonat,
    Value<int>? fruehesterRentenbeginn,
    Value<double>? mehrausgabenJobverlust1,
    Value<double>? mehrausgabenJobverlust2,
    Value<double>? mehrausgabenRente63,
    Value<double>? eigenesWegfall,
    Value<double>? eigenesErsatz,
    Value<double>? eigenesMehrausgaben,
  }) {
    return SzenarioangabenCompanion(
      id: id ?? this.id,
      algOhneKind: algOhneKind ?? this.algOhneKind,
      algMitKind: algMitKind ?? this.algMitKind,
      abschlagJeMonat: abschlagJeMonat ?? this.abschlagJeMonat,
      fruehesterRentenbeginn:
          fruehesterRentenbeginn ?? this.fruehesterRentenbeginn,
      mehrausgabenJobverlust1:
          mehrausgabenJobverlust1 ?? this.mehrausgabenJobverlust1,
      mehrausgabenJobverlust2:
          mehrausgabenJobverlust2 ?? this.mehrausgabenJobverlust2,
      mehrausgabenRente63: mehrausgabenRente63 ?? this.mehrausgabenRente63,
      eigenesWegfall: eigenesWegfall ?? this.eigenesWegfall,
      eigenesErsatz: eigenesErsatz ?? this.eigenesErsatz,
      eigenesMehrausgaben: eigenesMehrausgaben ?? this.eigenesMehrausgaben,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (algOhneKind.present) {
      map['alg_ohne_kind'] = Variable<double>(algOhneKind.value);
    }
    if (algMitKind.present) {
      map['alg_mit_kind'] = Variable<double>(algMitKind.value);
    }
    if (abschlagJeMonat.present) {
      map['abschlag_je_monat'] = Variable<double>(abschlagJeMonat.value);
    }
    if (fruehesterRentenbeginn.present) {
      map['fruehester_rentenbeginn'] = Variable<int>(
        fruehesterRentenbeginn.value,
      );
    }
    if (mehrausgabenJobverlust1.present) {
      map['mehrausgaben_jobverlust1'] = Variable<double>(
        mehrausgabenJobverlust1.value,
      );
    }
    if (mehrausgabenJobverlust2.present) {
      map['mehrausgaben_jobverlust2'] = Variable<double>(
        mehrausgabenJobverlust2.value,
      );
    }
    if (mehrausgabenRente63.present) {
      map['mehrausgaben_rente63'] = Variable<double>(mehrausgabenRente63.value);
    }
    if (eigenesWegfall.present) {
      map['eigenes_wegfall'] = Variable<double>(eigenesWegfall.value);
    }
    if (eigenesErsatz.present) {
      map['eigenes_ersatz'] = Variable<double>(eigenesErsatz.value);
    }
    if (eigenesMehrausgaben.present) {
      map['eigenes_mehrausgaben'] = Variable<double>(eigenesMehrausgaben.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SzenarioangabenCompanion(')
          ..write('id: $id, ')
          ..write('algOhneKind: $algOhneKind, ')
          ..write('algMitKind: $algMitKind, ')
          ..write('abschlagJeMonat: $abschlagJeMonat, ')
          ..write('fruehesterRentenbeginn: $fruehesterRentenbeginn, ')
          ..write('mehrausgabenJobverlust1: $mehrausgabenJobverlust1, ')
          ..write('mehrausgabenJobverlust2: $mehrausgabenJobverlust2, ')
          ..write('mehrausgabenRente63: $mehrausgabenRente63, ')
          ..write('eigenesWegfall: $eigenesWegfall, ')
          ..write('eigenesErsatz: $eigenesErsatz, ')
          ..write('eigenesMehrausgaben: $eigenesMehrausgaben')
          ..write(')'))
        .toString();
  }
}

class $VersicherungenTable extends Versicherungen
    with TableInfo<$VersicherungenTable, VersicherungZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $VersicherungenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _bezeichnungMeta = const VerificationMeta(
    'bezeichnung',
  );
  @override
  late final GeneratedColumn<String> bezeichnung = GeneratedColumn<String>(
    'bezeichnung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _prioritaetMeta = const VerificationMeta(
    'prioritaet',
  );
  @override
  late final GeneratedColumn<String> prioritaet = GeneratedColumn<String>(
    'prioritaet',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Sinnvoll'),
  );
  static const VerificationMeta _suchbegriffMeta = const VerificationMeta(
    'suchbegriff',
  );
  @override
  late final GeneratedColumn<String> suchbegriff = GeneratedColumn<String>(
    'suchbegriff',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _relevanzMeta = const VerificationMeta(
    'relevanz',
  );
  @override
  late final GeneratedColumn<String> relevanz = GeneratedColumn<String>(
    'relevanz',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('ja'),
  );
  static const VerificationMeta _manuellVorhandenMeta = const VerificationMeta(
    'manuellVorhanden',
  );
  @override
  late final GeneratedColumn<bool> manuellVorhanden = GeneratedColumn<bool>(
    'manuell_vorhanden',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("manuell_vorhanden" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _empfehlungMeta = const VerificationMeta(
    'empfehlung',
  );
  @override
  late final GeneratedColumn<String> empfehlung = GeneratedColumn<String>(
    'empfehlung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bezeichnung,
    prioritaet,
    suchbegriff,
    relevanz,
    manuellVorhanden,
    empfehlung,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'versicherungen';
  @override
  VerificationContext validateIntegrity(
    Insertable<VersicherungZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('bezeichnung')) {
      context.handle(
        _bezeichnungMeta,
        bezeichnung.isAcceptableOrUnknown(
          data['bezeichnung']!,
          _bezeichnungMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bezeichnungMeta);
    }
    if (data.containsKey('prioritaet')) {
      context.handle(
        _prioritaetMeta,
        prioritaet.isAcceptableOrUnknown(data['prioritaet']!, _prioritaetMeta),
      );
    }
    if (data.containsKey('suchbegriff')) {
      context.handle(
        _suchbegriffMeta,
        suchbegriff.isAcceptableOrUnknown(
          data['suchbegriff']!,
          _suchbegriffMeta,
        ),
      );
    }
    if (data.containsKey('relevanz')) {
      context.handle(
        _relevanzMeta,
        relevanz.isAcceptableOrUnknown(data['relevanz']!, _relevanzMeta),
      );
    }
    if (data.containsKey('manuell_vorhanden')) {
      context.handle(
        _manuellVorhandenMeta,
        manuellVorhanden.isAcceptableOrUnknown(
          data['manuell_vorhanden']!,
          _manuellVorhandenMeta,
        ),
      );
    }
    if (data.containsKey('empfehlung')) {
      context.handle(
        _empfehlungMeta,
        empfehlung.isAcceptableOrUnknown(data['empfehlung']!, _empfehlungMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  VersicherungZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VersicherungZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      bezeichnung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bezeichnung'],
      )!,
      prioritaet: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}prioritaet'],
      )!,
      suchbegriff: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}suchbegriff'],
      )!,
      relevanz: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}relevanz'],
      )!,
      manuellVorhanden: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}manuell_vorhanden'],
      )!,
      empfehlung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}empfehlung'],
      )!,
    );
  }

  @override
  $VersicherungenTable createAlias(String alias) {
    return $VersicherungenTable(attachedDatabase, alias);
  }
}

class VersicherungZeile extends DataClass
    implements Insertable<VersicherungZeile> {
  final int id;
  final String bezeichnung;

  /// Eine der Prioritäten aus tblVersPrio, z. B. „Muss“.
  final String prioritaet;

  /// Text, der im Namen eines Vertrags vorkommen muss.
  final String suchbegriff;

  /// Name der Regel für „Relevant“: `ja`, `nein` oder eine abgeleitete Regel.
  final String relevanz;

  /// Vorhanden, ohne dass es einen Vertrag in der App gibt.
  final bool manuellVorhanden;
  final String empfehlung;
  const VersicherungZeile({
    required this.id,
    required this.bezeichnung,
    required this.prioritaet,
    required this.suchbegriff,
    required this.relevanz,
    required this.manuellVorhanden,
    required this.empfehlung,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['bezeichnung'] = Variable<String>(bezeichnung);
    map['prioritaet'] = Variable<String>(prioritaet);
    map['suchbegriff'] = Variable<String>(suchbegriff);
    map['relevanz'] = Variable<String>(relevanz);
    map['manuell_vorhanden'] = Variable<bool>(manuellVorhanden);
    map['empfehlung'] = Variable<String>(empfehlung);
    return map;
  }

  VersicherungenCompanion toCompanion(bool nullToAbsent) {
    return VersicherungenCompanion(
      id: Value(id),
      bezeichnung: Value(bezeichnung),
      prioritaet: Value(prioritaet),
      suchbegriff: Value(suchbegriff),
      relevanz: Value(relevanz),
      manuellVorhanden: Value(manuellVorhanden),
      empfehlung: Value(empfehlung),
    );
  }

  factory VersicherungZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VersicherungZeile(
      id: serializer.fromJson<int>(json['id']),
      bezeichnung: serializer.fromJson<String>(json['bezeichnung']),
      prioritaet: serializer.fromJson<String>(json['prioritaet']),
      suchbegriff: serializer.fromJson<String>(json['suchbegriff']),
      relevanz: serializer.fromJson<String>(json['relevanz']),
      manuellVorhanden: serializer.fromJson<bool>(json['manuellVorhanden']),
      empfehlung: serializer.fromJson<String>(json['empfehlung']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'bezeichnung': serializer.toJson<String>(bezeichnung),
      'prioritaet': serializer.toJson<String>(prioritaet),
      'suchbegriff': serializer.toJson<String>(suchbegriff),
      'relevanz': serializer.toJson<String>(relevanz),
      'manuellVorhanden': serializer.toJson<bool>(manuellVorhanden),
      'empfehlung': serializer.toJson<String>(empfehlung),
    };
  }

  VersicherungZeile copyWith({
    int? id,
    String? bezeichnung,
    String? prioritaet,
    String? suchbegriff,
    String? relevanz,
    bool? manuellVorhanden,
    String? empfehlung,
  }) => VersicherungZeile(
    id: id ?? this.id,
    bezeichnung: bezeichnung ?? this.bezeichnung,
    prioritaet: prioritaet ?? this.prioritaet,
    suchbegriff: suchbegriff ?? this.suchbegriff,
    relevanz: relevanz ?? this.relevanz,
    manuellVorhanden: manuellVorhanden ?? this.manuellVorhanden,
    empfehlung: empfehlung ?? this.empfehlung,
  );
  VersicherungZeile copyWithCompanion(VersicherungenCompanion data) {
    return VersicherungZeile(
      id: data.id.present ? data.id.value : this.id,
      bezeichnung: data.bezeichnung.present
          ? data.bezeichnung.value
          : this.bezeichnung,
      prioritaet: data.prioritaet.present
          ? data.prioritaet.value
          : this.prioritaet,
      suchbegriff: data.suchbegriff.present
          ? data.suchbegriff.value
          : this.suchbegriff,
      relevanz: data.relevanz.present ? data.relevanz.value : this.relevanz,
      manuellVorhanden: data.manuellVorhanden.present
          ? data.manuellVorhanden.value
          : this.manuellVorhanden,
      empfehlung: data.empfehlung.present
          ? data.empfehlung.value
          : this.empfehlung,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VersicherungZeile(')
          ..write('id: $id, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('prioritaet: $prioritaet, ')
          ..write('suchbegriff: $suchbegriff, ')
          ..write('relevanz: $relevanz, ')
          ..write('manuellVorhanden: $manuellVorhanden, ')
          ..write('empfehlung: $empfehlung')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    bezeichnung,
    prioritaet,
    suchbegriff,
    relevanz,
    manuellVorhanden,
    empfehlung,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VersicherungZeile &&
          other.id == this.id &&
          other.bezeichnung == this.bezeichnung &&
          other.prioritaet == this.prioritaet &&
          other.suchbegriff == this.suchbegriff &&
          other.relevanz == this.relevanz &&
          other.manuellVorhanden == this.manuellVorhanden &&
          other.empfehlung == this.empfehlung);
}

class VersicherungenCompanion extends UpdateCompanion<VersicherungZeile> {
  final Value<int> id;
  final Value<String> bezeichnung;
  final Value<String> prioritaet;
  final Value<String> suchbegriff;
  final Value<String> relevanz;
  final Value<bool> manuellVorhanden;
  final Value<String> empfehlung;
  const VersicherungenCompanion({
    this.id = const Value.absent(),
    this.bezeichnung = const Value.absent(),
    this.prioritaet = const Value.absent(),
    this.suchbegriff = const Value.absent(),
    this.relevanz = const Value.absent(),
    this.manuellVorhanden = const Value.absent(),
    this.empfehlung = const Value.absent(),
  });
  VersicherungenCompanion.insert({
    this.id = const Value.absent(),
    required String bezeichnung,
    this.prioritaet = const Value.absent(),
    this.suchbegriff = const Value.absent(),
    this.relevanz = const Value.absent(),
    this.manuellVorhanden = const Value.absent(),
    this.empfehlung = const Value.absent(),
  }) : bezeichnung = Value(bezeichnung);
  static Insertable<VersicherungZeile> custom({
    Expression<int>? id,
    Expression<String>? bezeichnung,
    Expression<String>? prioritaet,
    Expression<String>? suchbegriff,
    Expression<String>? relevanz,
    Expression<bool>? manuellVorhanden,
    Expression<String>? empfehlung,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bezeichnung != null) 'bezeichnung': bezeichnung,
      if (prioritaet != null) 'prioritaet': prioritaet,
      if (suchbegriff != null) 'suchbegriff': suchbegriff,
      if (relevanz != null) 'relevanz': relevanz,
      if (manuellVorhanden != null) 'manuell_vorhanden': manuellVorhanden,
      if (empfehlung != null) 'empfehlung': empfehlung,
    });
  }

  VersicherungenCompanion copyWith({
    Value<int>? id,
    Value<String>? bezeichnung,
    Value<String>? prioritaet,
    Value<String>? suchbegriff,
    Value<String>? relevanz,
    Value<bool>? manuellVorhanden,
    Value<String>? empfehlung,
  }) {
    return VersicherungenCompanion(
      id: id ?? this.id,
      bezeichnung: bezeichnung ?? this.bezeichnung,
      prioritaet: prioritaet ?? this.prioritaet,
      suchbegriff: suchbegriff ?? this.suchbegriff,
      relevanz: relevanz ?? this.relevanz,
      manuellVorhanden: manuellVorhanden ?? this.manuellVorhanden,
      empfehlung: empfehlung ?? this.empfehlung,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (bezeichnung.present) {
      map['bezeichnung'] = Variable<String>(bezeichnung.value);
    }
    if (prioritaet.present) {
      map['prioritaet'] = Variable<String>(prioritaet.value);
    }
    if (suchbegriff.present) {
      map['suchbegriff'] = Variable<String>(suchbegriff.value);
    }
    if (relevanz.present) {
      map['relevanz'] = Variable<String>(relevanz.value);
    }
    if (manuellVorhanden.present) {
      map['manuell_vorhanden'] = Variable<bool>(manuellVorhanden.value);
    }
    if (empfehlung.present) {
      map['empfehlung'] = Variable<String>(empfehlung.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('VersicherungenCompanion(')
          ..write('id: $id, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('prioritaet: $prioritaet, ')
          ..write('suchbegriff: $suchbegriff, ')
          ..write('relevanz: $relevanz, ')
          ..write('manuellVorhanden: $manuellVorhanden, ')
          ..write('empfehlung: $empfehlung')
          ..write(')'))
        .toString();
  }
}

class $StichworteTable extends Stichworte
    with TableInfo<$StichworteTable, StichwortZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StichworteTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stichwortMeta = const VerificationMeta(
    'stichwort',
  );
  @override
  late final GeneratedColumn<String> stichwort = GeneratedColumn<String>(
    'stichwort',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kategorieMeta = const VerificationMeta(
    'kategorie',
  );
  @override
  late final GeneratedColumn<String> kategorie = GeneratedColumn<String>(
    'kategorie',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _zielMeta = const VerificationMeta('ziel');
  @override
  late final GeneratedColumn<String> ziel = GeneratedColumn<String>(
    'ziel',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Haushaltsbuch'),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    position,
    stichwort,
    kategorie,
    ziel,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stichworte';
  @override
  VerificationContext validateIntegrity(
    Insertable<StichwortZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('stichwort')) {
      context.handle(
        _stichwortMeta,
        stichwort.isAcceptableOrUnknown(data['stichwort']!, _stichwortMeta),
      );
    } else if (isInserting) {
      context.missing(_stichwortMeta);
    }
    if (data.containsKey('kategorie')) {
      context.handle(
        _kategorieMeta,
        kategorie.isAcceptableOrUnknown(data['kategorie']!, _kategorieMeta),
      );
    } else if (isInserting) {
      context.missing(_kategorieMeta);
    }
    if (data.containsKey('ziel')) {
      context.handle(
        _zielMeta,
        ziel.isAcceptableOrUnknown(data['ziel']!, _zielMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StichwortZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StichwortZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      stichwort: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}stichwort'],
      )!,
      kategorie: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kategorie'],
      )!,
      ziel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ziel'],
      )!,
    );
  }

  @override
  $StichworteTable createAlias(String alias) {
    return $StichworteTable(attachedDatabase, alias);
  }
}

class StichwortZeile extends DataClass implements Insertable<StichwortZeile> {
  final int id;

  /// Reihenfolge der Prüfung ab 1: Das erste passende Stichwort zählt.
  final int position;

  /// Text, der im Verwendungszweck einer Buchung vorkommen muss.
  final String stichwort;
  final String kategorie;

  /// „Haushaltsbuch“ oder „Zahlungen“.
  final String ziel;
  const StichwortZeile({
    required this.id,
    required this.position,
    required this.stichwort,
    required this.kategorie,
    required this.ziel,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['position'] = Variable<int>(position);
    map['stichwort'] = Variable<String>(stichwort);
    map['kategorie'] = Variable<String>(kategorie);
    map['ziel'] = Variable<String>(ziel);
    return map;
  }

  StichworteCompanion toCompanion(bool nullToAbsent) {
    return StichworteCompanion(
      id: Value(id),
      position: Value(position),
      stichwort: Value(stichwort),
      kategorie: Value(kategorie),
      ziel: Value(ziel),
    );
  }

  factory StichwortZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StichwortZeile(
      id: serializer.fromJson<int>(json['id']),
      position: serializer.fromJson<int>(json['position']),
      stichwort: serializer.fromJson<String>(json['stichwort']),
      kategorie: serializer.fromJson<String>(json['kategorie']),
      ziel: serializer.fromJson<String>(json['ziel']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'position': serializer.toJson<int>(position),
      'stichwort': serializer.toJson<String>(stichwort),
      'kategorie': serializer.toJson<String>(kategorie),
      'ziel': serializer.toJson<String>(ziel),
    };
  }

  StichwortZeile copyWith({
    int? id,
    int? position,
    String? stichwort,
    String? kategorie,
    String? ziel,
  }) => StichwortZeile(
    id: id ?? this.id,
    position: position ?? this.position,
    stichwort: stichwort ?? this.stichwort,
    kategorie: kategorie ?? this.kategorie,
    ziel: ziel ?? this.ziel,
  );
  StichwortZeile copyWithCompanion(StichworteCompanion data) {
    return StichwortZeile(
      id: data.id.present ? data.id.value : this.id,
      position: data.position.present ? data.position.value : this.position,
      stichwort: data.stichwort.present ? data.stichwort.value : this.stichwort,
      kategorie: data.kategorie.present ? data.kategorie.value : this.kategorie,
      ziel: data.ziel.present ? data.ziel.value : this.ziel,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StichwortZeile(')
          ..write('id: $id, ')
          ..write('position: $position, ')
          ..write('stichwort: $stichwort, ')
          ..write('kategorie: $kategorie, ')
          ..write('ziel: $ziel')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, position, stichwort, kategorie, ziel);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StichwortZeile &&
          other.id == this.id &&
          other.position == this.position &&
          other.stichwort == this.stichwort &&
          other.kategorie == this.kategorie &&
          other.ziel == this.ziel);
}

class StichworteCompanion extends UpdateCompanion<StichwortZeile> {
  final Value<int> id;
  final Value<int> position;
  final Value<String> stichwort;
  final Value<String> kategorie;
  final Value<String> ziel;
  const StichworteCompanion({
    this.id = const Value.absent(),
    this.position = const Value.absent(),
    this.stichwort = const Value.absent(),
    this.kategorie = const Value.absent(),
    this.ziel = const Value.absent(),
  });
  StichworteCompanion.insert({
    this.id = const Value.absent(),
    required int position,
    required String stichwort,
    required String kategorie,
    this.ziel = const Value.absent(),
  }) : position = Value(position),
       stichwort = Value(stichwort),
       kategorie = Value(kategorie);
  static Insertable<StichwortZeile> custom({
    Expression<int>? id,
    Expression<int>? position,
    Expression<String>? stichwort,
    Expression<String>? kategorie,
    Expression<String>? ziel,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (position != null) 'position': position,
      if (stichwort != null) 'stichwort': stichwort,
      if (kategorie != null) 'kategorie': kategorie,
      if (ziel != null) 'ziel': ziel,
    });
  }

  StichworteCompanion copyWith({
    Value<int>? id,
    Value<int>? position,
    Value<String>? stichwort,
    Value<String>? kategorie,
    Value<String>? ziel,
  }) {
    return StichworteCompanion(
      id: id ?? this.id,
      position: position ?? this.position,
      stichwort: stichwort ?? this.stichwort,
      kategorie: kategorie ?? this.kategorie,
      ziel: ziel ?? this.ziel,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (stichwort.present) {
      map['stichwort'] = Variable<String>(stichwort.value);
    }
    if (kategorie.present) {
      map['kategorie'] = Variable<String>(kategorie.value);
    }
    if (ziel.present) {
      map['ziel'] = Variable<String>(ziel.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StichworteCompanion(')
          ..write('id: $id, ')
          ..write('position: $position, ')
          ..write('stichwort: $stichwort, ')
          ..write('kategorie: $kategorie, ')
          ..write('ziel: $ziel')
          ..write(')'))
        .toString();
  }
}

class $ImportzeilenTable extends Importzeilen
    with TableInfo<$ImportzeilenTable, ImportZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ImportzeilenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<DateTime, String> buchungstag =
      GeneratedColumn<String>(
        'buchungstag',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DateTime>($ImportzeilenTable.$converterbuchungstag);
  static const VerificationMeta _verwendungszweckMeta = const VerificationMeta(
    'verwendungszweck',
  );
  @override
  late final GeneratedColumn<String> verwendungszweck = GeneratedColumn<String>(
    'verwendungszweck',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _betragMeta = const VerificationMeta('betrag');
  @override
  late final GeneratedColumn<double> betrag = GeneratedColumn<double>(
    'betrag',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kategorieManuellMeta = const VerificationMeta(
    'kategorieManuell',
  );
  @override
  late final GeneratedColumn<String> kategorieManuell = GeneratedColumn<String>(
    'kategorie_manuell',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _zielManuellMeta = const VerificationMeta(
    'zielManuell',
  );
  @override
  late final GeneratedColumn<String> zielManuell = GeneratedColumn<String>(
    'ziel_manuell',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _zahlungsartMeta = const VerificationMeta(
    'zahlungsart',
  );
  @override
  late final GeneratedColumn<String> zahlungsart = GeneratedColumn<String>(
    'zahlungsart',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _zuordnungMeta = const VerificationMeta(
    'zuordnung',
  );
  @override
  late final GeneratedColumn<String> zuordnung = GeneratedColumn<String>(
    'zuordnung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    buchungstag,
    verwendungszweck,
    betrag,
    kategorieManuell,
    zielManuell,
    zahlungsart,
    zuordnung,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'importzeilen';
  @override
  VerificationContext validateIntegrity(
    Insertable<ImportZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('verwendungszweck')) {
      context.handle(
        _verwendungszweckMeta,
        verwendungszweck.isAcceptableOrUnknown(
          data['verwendungszweck']!,
          _verwendungszweckMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_verwendungszweckMeta);
    }
    if (data.containsKey('betrag')) {
      context.handle(
        _betragMeta,
        betrag.isAcceptableOrUnknown(data['betrag']!, _betragMeta),
      );
    } else if (isInserting) {
      context.missing(_betragMeta);
    }
    if (data.containsKey('kategorie_manuell')) {
      context.handle(
        _kategorieManuellMeta,
        kategorieManuell.isAcceptableOrUnknown(
          data['kategorie_manuell']!,
          _kategorieManuellMeta,
        ),
      );
    }
    if (data.containsKey('ziel_manuell')) {
      context.handle(
        _zielManuellMeta,
        zielManuell.isAcceptableOrUnknown(
          data['ziel_manuell']!,
          _zielManuellMeta,
        ),
      );
    }
    if (data.containsKey('zahlungsart')) {
      context.handle(
        _zahlungsartMeta,
        zahlungsart.isAcceptableOrUnknown(
          data['zahlungsart']!,
          _zahlungsartMeta,
        ),
      );
    }
    if (data.containsKey('zuordnung')) {
      context.handle(
        _zuordnungMeta,
        zuordnung.isAcceptableOrUnknown(data['zuordnung']!, _zuordnungMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ImportZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ImportZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      buchungstag: $ImportzeilenTable.$converterbuchungstag.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}buchungstag'],
        )!,
      ),
      verwendungszweck: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}verwendungszweck'],
      )!,
      betrag: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}betrag'],
      )!,
      kategorieManuell: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kategorie_manuell'],
      )!,
      zielManuell: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ziel_manuell'],
      )!,
      zahlungsart: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}zahlungsart'],
      )!,
      zuordnung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}zuordnung'],
      )!,
    );
  }

  @override
  $ImportzeilenTable createAlias(String alias) {
    return $ImportzeilenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $converterbuchungstag =
      const DatumConverter();
}

class ImportZeile extends DataClass implements Insertable<ImportZeile> {
  final int id;
  final DateTime buchungstag;

  /// Verwendungszweck / Empfänger.
  final String verwendungszweck;

  /// Betrag mit Vorzeichen: positiv ist eine Einnahme, negativ eine Ausgabe.
  final double betrag;

  /// Von Hand gewählte Kategorie; leer heißt „über die Stichwörter“.
  final String kategorieManuell;

  /// Von Hand gewähltes Ziel („Haushaltsbuch“ oder „Zahlungen“); leer heißt
  /// „wie in der Mappe aus Stichwort und Kategorie“.
  final String zielManuell;

  /// Für das Ziel „Zahlungen“ von Hand gewählt: die Zahlungsart und der Name
  /// des Vertrags oder Kredits. Leer heißt „nach Vorschlag“.
  final String zahlungsart;
  final String zuordnung;
  const ImportZeile({
    required this.id,
    required this.buchungstag,
    required this.verwendungszweck,
    required this.betrag,
    required this.kategorieManuell,
    required this.zielManuell,
    required this.zahlungsart,
    required this.zuordnung,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    {
      map['buchungstag'] = Variable<String>(
        $ImportzeilenTable.$converterbuchungstag.toSql(buchungstag),
      );
    }
    map['verwendungszweck'] = Variable<String>(verwendungszweck);
    map['betrag'] = Variable<double>(betrag);
    map['kategorie_manuell'] = Variable<String>(kategorieManuell);
    map['ziel_manuell'] = Variable<String>(zielManuell);
    map['zahlungsart'] = Variable<String>(zahlungsart);
    map['zuordnung'] = Variable<String>(zuordnung);
    return map;
  }

  ImportzeilenCompanion toCompanion(bool nullToAbsent) {
    return ImportzeilenCompanion(
      id: Value(id),
      buchungstag: Value(buchungstag),
      verwendungszweck: Value(verwendungszweck),
      betrag: Value(betrag),
      kategorieManuell: Value(kategorieManuell),
      zielManuell: Value(zielManuell),
      zahlungsart: Value(zahlungsart),
      zuordnung: Value(zuordnung),
    );
  }

  factory ImportZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ImportZeile(
      id: serializer.fromJson<int>(json['id']),
      buchungstag: serializer.fromJson<DateTime>(json['buchungstag']),
      verwendungszweck: serializer.fromJson<String>(json['verwendungszweck']),
      betrag: serializer.fromJson<double>(json['betrag']),
      kategorieManuell: serializer.fromJson<String>(json['kategorieManuell']),
      zielManuell: serializer.fromJson<String>(json['zielManuell']),
      zahlungsart: serializer.fromJson<String>(json['zahlungsart']),
      zuordnung: serializer.fromJson<String>(json['zuordnung']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'buchungstag': serializer.toJson<DateTime>(buchungstag),
      'verwendungszweck': serializer.toJson<String>(verwendungszweck),
      'betrag': serializer.toJson<double>(betrag),
      'kategorieManuell': serializer.toJson<String>(kategorieManuell),
      'zielManuell': serializer.toJson<String>(zielManuell),
      'zahlungsart': serializer.toJson<String>(zahlungsart),
      'zuordnung': serializer.toJson<String>(zuordnung),
    };
  }

  ImportZeile copyWith({
    int? id,
    DateTime? buchungstag,
    String? verwendungszweck,
    double? betrag,
    String? kategorieManuell,
    String? zielManuell,
    String? zahlungsart,
    String? zuordnung,
  }) => ImportZeile(
    id: id ?? this.id,
    buchungstag: buchungstag ?? this.buchungstag,
    verwendungszweck: verwendungszweck ?? this.verwendungszweck,
    betrag: betrag ?? this.betrag,
    kategorieManuell: kategorieManuell ?? this.kategorieManuell,
    zielManuell: zielManuell ?? this.zielManuell,
    zahlungsart: zahlungsart ?? this.zahlungsart,
    zuordnung: zuordnung ?? this.zuordnung,
  );
  ImportZeile copyWithCompanion(ImportzeilenCompanion data) {
    return ImportZeile(
      id: data.id.present ? data.id.value : this.id,
      buchungstag: data.buchungstag.present
          ? data.buchungstag.value
          : this.buchungstag,
      verwendungszweck: data.verwendungszweck.present
          ? data.verwendungszweck.value
          : this.verwendungszweck,
      betrag: data.betrag.present ? data.betrag.value : this.betrag,
      kategorieManuell: data.kategorieManuell.present
          ? data.kategorieManuell.value
          : this.kategorieManuell,
      zielManuell: data.zielManuell.present
          ? data.zielManuell.value
          : this.zielManuell,
      zahlungsart: data.zahlungsart.present
          ? data.zahlungsart.value
          : this.zahlungsart,
      zuordnung: data.zuordnung.present ? data.zuordnung.value : this.zuordnung,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ImportZeile(')
          ..write('id: $id, ')
          ..write('buchungstag: $buchungstag, ')
          ..write('verwendungszweck: $verwendungszweck, ')
          ..write('betrag: $betrag, ')
          ..write('kategorieManuell: $kategorieManuell, ')
          ..write('zielManuell: $zielManuell, ')
          ..write('zahlungsart: $zahlungsart, ')
          ..write('zuordnung: $zuordnung')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    buchungstag,
    verwendungszweck,
    betrag,
    kategorieManuell,
    zielManuell,
    zahlungsart,
    zuordnung,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ImportZeile &&
          other.id == this.id &&
          other.buchungstag == this.buchungstag &&
          other.verwendungszweck == this.verwendungszweck &&
          other.betrag == this.betrag &&
          other.kategorieManuell == this.kategorieManuell &&
          other.zielManuell == this.zielManuell &&
          other.zahlungsart == this.zahlungsart &&
          other.zuordnung == this.zuordnung);
}

class ImportzeilenCompanion extends UpdateCompanion<ImportZeile> {
  final Value<int> id;
  final Value<DateTime> buchungstag;
  final Value<String> verwendungszweck;
  final Value<double> betrag;
  final Value<String> kategorieManuell;
  final Value<String> zielManuell;
  final Value<String> zahlungsart;
  final Value<String> zuordnung;
  const ImportzeilenCompanion({
    this.id = const Value.absent(),
    this.buchungstag = const Value.absent(),
    this.verwendungszweck = const Value.absent(),
    this.betrag = const Value.absent(),
    this.kategorieManuell = const Value.absent(),
    this.zielManuell = const Value.absent(),
    this.zahlungsart = const Value.absent(),
    this.zuordnung = const Value.absent(),
  });
  ImportzeilenCompanion.insert({
    this.id = const Value.absent(),
    required DateTime buchungstag,
    required String verwendungszweck,
    required double betrag,
    this.kategorieManuell = const Value.absent(),
    this.zielManuell = const Value.absent(),
    this.zahlungsart = const Value.absent(),
    this.zuordnung = const Value.absent(),
  }) : buchungstag = Value(buchungstag),
       verwendungszweck = Value(verwendungszweck),
       betrag = Value(betrag);
  static Insertable<ImportZeile> custom({
    Expression<int>? id,
    Expression<String>? buchungstag,
    Expression<String>? verwendungszweck,
    Expression<double>? betrag,
    Expression<String>? kategorieManuell,
    Expression<String>? zielManuell,
    Expression<String>? zahlungsart,
    Expression<String>? zuordnung,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (buchungstag != null) 'buchungstag': buchungstag,
      if (verwendungszweck != null) 'verwendungszweck': verwendungszweck,
      if (betrag != null) 'betrag': betrag,
      if (kategorieManuell != null) 'kategorie_manuell': kategorieManuell,
      if (zielManuell != null) 'ziel_manuell': zielManuell,
      if (zahlungsart != null) 'zahlungsart': zahlungsart,
      if (zuordnung != null) 'zuordnung': zuordnung,
    });
  }

  ImportzeilenCompanion copyWith({
    Value<int>? id,
    Value<DateTime>? buchungstag,
    Value<String>? verwendungszweck,
    Value<double>? betrag,
    Value<String>? kategorieManuell,
    Value<String>? zielManuell,
    Value<String>? zahlungsart,
    Value<String>? zuordnung,
  }) {
    return ImportzeilenCompanion(
      id: id ?? this.id,
      buchungstag: buchungstag ?? this.buchungstag,
      verwendungszweck: verwendungszweck ?? this.verwendungszweck,
      betrag: betrag ?? this.betrag,
      kategorieManuell: kategorieManuell ?? this.kategorieManuell,
      zielManuell: zielManuell ?? this.zielManuell,
      zahlungsart: zahlungsart ?? this.zahlungsart,
      zuordnung: zuordnung ?? this.zuordnung,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (buchungstag.present) {
      map['buchungstag'] = Variable<String>(
        $ImportzeilenTable.$converterbuchungstag.toSql(buchungstag.value),
      );
    }
    if (verwendungszweck.present) {
      map['verwendungszweck'] = Variable<String>(verwendungszweck.value);
    }
    if (betrag.present) {
      map['betrag'] = Variable<double>(betrag.value);
    }
    if (kategorieManuell.present) {
      map['kategorie_manuell'] = Variable<String>(kategorieManuell.value);
    }
    if (zielManuell.present) {
      map['ziel_manuell'] = Variable<String>(zielManuell.value);
    }
    if (zahlungsart.present) {
      map['zahlungsart'] = Variable<String>(zahlungsart.value);
    }
    if (zuordnung.present) {
      map['zuordnung'] = Variable<String>(zuordnung.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ImportzeilenCompanion(')
          ..write('id: $id, ')
          ..write('buchungstag: $buchungstag, ')
          ..write('verwendungszweck: $verwendungszweck, ')
          ..write('betrag: $betrag, ')
          ..write('kategorieManuell: $kategorieManuell, ')
          ..write('zielManuell: $zielManuell, ')
          ..write('zahlungsart: $zahlungsart, ')
          ..write('zuordnung: $zuordnung')
          ..write(')'))
        .toString();
  }
}

class $PersonenTable extends Personen
    with TableInfo<$PersonenTable, PersonZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PersonenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _personMeta = const VerificationMeta('person');
  @override
  late final GeneratedColumn<String> person = GeneratedColumn<String>(
    'person',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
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
  @override
  late final GeneratedColumnWithTypeConverter<DateTime?, String> geburtsdatum =
      GeneratedColumn<String>(
        'geburtsdatum',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      ).withConverter<DateTime?>($PersonenTable.$convertergeburtsdatumn);
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('Arbeitnehmer'),
  );
  static const VerificationMeta _kirchensteuerMeta = const VerificationMeta(
    'kirchensteuer',
  );
  @override
  late final GeneratedColumn<bool> kirchensteuer = GeneratedColumn<bool>(
    'kirchensteuer',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("kirchensteuer" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    person,
    name,
    geburtsdatum,
    status,
    kirchensteuer,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'personen';
  @override
  VerificationContext validateIntegrity(
    Insertable<PersonZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('person')) {
      context.handle(
        _personMeta,
        person.isAcceptableOrUnknown(data['person']!, _personMeta),
      );
    } else if (isInserting) {
      context.missing(_personMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('kirchensteuer')) {
      context.handle(
        _kirchensteuerMeta,
        kirchensteuer.isAcceptableOrUnknown(
          data['kirchensteuer']!,
          _kirchensteuerMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PersonZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PersonZeile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      person: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}person'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      geburtsdatum: $PersonenTable.$convertergeburtsdatumn.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}geburtsdatum'],
        ),
      ),
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      kirchensteuer: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}kirchensteuer'],
      )!,
    );
  }

  @override
  $PersonenTable createAlias(String alias) {
    return $PersonenTable(attachedDatabase, alias);
  }

  static TypeConverter<DateTime, String> $convertergeburtsdatum =
      const DatumConverter();
  static TypeConverter<DateTime?, String?> $convertergeburtsdatumn =
      NullAwareTypeConverter.wrap($convertergeburtsdatum);
}

class PersonZeile extends DataClass implements Insertable<PersonZeile> {
  final int id;

  /// Feste Rolle „Person 1“ oder „Person 2“.
  final String person;
  final String name;
  final DateTime? geburtsdatum;
  final String status;
  final bool kirchensteuer;
  const PersonZeile({
    required this.id,
    required this.person,
    required this.name,
    this.geburtsdatum,
    required this.status,
    required this.kirchensteuer,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['person'] = Variable<String>(person);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || geburtsdatum != null) {
      map['geburtsdatum'] = Variable<String>(
        $PersonenTable.$convertergeburtsdatumn.toSql(geburtsdatum),
      );
    }
    map['status'] = Variable<String>(status);
    map['kirchensteuer'] = Variable<bool>(kirchensteuer);
    return map;
  }

  PersonenCompanion toCompanion(bool nullToAbsent) {
    return PersonenCompanion(
      id: Value(id),
      person: Value(person),
      name: Value(name),
      geburtsdatum: geburtsdatum == null && nullToAbsent
          ? const Value.absent()
          : Value(geburtsdatum),
      status: Value(status),
      kirchensteuer: Value(kirchensteuer),
    );
  }

  factory PersonZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PersonZeile(
      id: serializer.fromJson<int>(json['id']),
      person: serializer.fromJson<String>(json['person']),
      name: serializer.fromJson<String>(json['name']),
      geburtsdatum: serializer.fromJson<DateTime?>(json['geburtsdatum']),
      status: serializer.fromJson<String>(json['status']),
      kirchensteuer: serializer.fromJson<bool>(json['kirchensteuer']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'person': serializer.toJson<String>(person),
      'name': serializer.toJson<String>(name),
      'geburtsdatum': serializer.toJson<DateTime?>(geburtsdatum),
      'status': serializer.toJson<String>(status),
      'kirchensteuer': serializer.toJson<bool>(kirchensteuer),
    };
  }

  PersonZeile copyWith({
    int? id,
    String? person,
    String? name,
    Value<DateTime?> geburtsdatum = const Value.absent(),
    String? status,
    bool? kirchensteuer,
  }) => PersonZeile(
    id: id ?? this.id,
    person: person ?? this.person,
    name: name ?? this.name,
    geburtsdatum: geburtsdatum.present ? geburtsdatum.value : this.geburtsdatum,
    status: status ?? this.status,
    kirchensteuer: kirchensteuer ?? this.kirchensteuer,
  );
  PersonZeile copyWithCompanion(PersonenCompanion data) {
    return PersonZeile(
      id: data.id.present ? data.id.value : this.id,
      person: data.person.present ? data.person.value : this.person,
      name: data.name.present ? data.name.value : this.name,
      geburtsdatum: data.geburtsdatum.present
          ? data.geburtsdatum.value
          : this.geburtsdatum,
      status: data.status.present ? data.status.value : this.status,
      kirchensteuer: data.kirchensteuer.present
          ? data.kirchensteuer.value
          : this.kirchensteuer,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PersonZeile(')
          ..write('id: $id, ')
          ..write('person: $person, ')
          ..write('name: $name, ')
          ..write('geburtsdatum: $geburtsdatum, ')
          ..write('status: $status, ')
          ..write('kirchensteuer: $kirchensteuer')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, person, name, geburtsdatum, status, kirchensteuer);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PersonZeile &&
          other.id == this.id &&
          other.person == this.person &&
          other.name == this.name &&
          other.geburtsdatum == this.geburtsdatum &&
          other.status == this.status &&
          other.kirchensteuer == this.kirchensteuer);
}

class PersonenCompanion extends UpdateCompanion<PersonZeile> {
  final Value<int> id;
  final Value<String> person;
  final Value<String> name;
  final Value<DateTime?> geburtsdatum;
  final Value<String> status;
  final Value<bool> kirchensteuer;
  const PersonenCompanion({
    this.id = const Value.absent(),
    this.person = const Value.absent(),
    this.name = const Value.absent(),
    this.geburtsdatum = const Value.absent(),
    this.status = const Value.absent(),
    this.kirchensteuer = const Value.absent(),
  });
  PersonenCompanion.insert({
    this.id = const Value.absent(),
    required String person,
    required String name,
    this.geburtsdatum = const Value.absent(),
    this.status = const Value.absent(),
    this.kirchensteuer = const Value.absent(),
  }) : person = Value(person),
       name = Value(name);
  static Insertable<PersonZeile> custom({
    Expression<int>? id,
    Expression<String>? person,
    Expression<String>? name,
    Expression<String>? geburtsdatum,
    Expression<String>? status,
    Expression<bool>? kirchensteuer,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (person != null) 'person': person,
      if (name != null) 'name': name,
      if (geburtsdatum != null) 'geburtsdatum': geburtsdatum,
      if (status != null) 'status': status,
      if (kirchensteuer != null) 'kirchensteuer': kirchensteuer,
    });
  }

  PersonenCompanion copyWith({
    Value<int>? id,
    Value<String>? person,
    Value<String>? name,
    Value<DateTime?>? geburtsdatum,
    Value<String>? status,
    Value<bool>? kirchensteuer,
  }) {
    return PersonenCompanion(
      id: id ?? this.id,
      person: person ?? this.person,
      name: name ?? this.name,
      geburtsdatum: geburtsdatum ?? this.geburtsdatum,
      status: status ?? this.status,
      kirchensteuer: kirchensteuer ?? this.kirchensteuer,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (person.present) {
      map['person'] = Variable<String>(person.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (geburtsdatum.present) {
      map['geburtsdatum'] = Variable<String>(
        $PersonenTable.$convertergeburtsdatumn.toSql(geburtsdatum.value),
      );
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (kirchensteuer.present) {
      map['kirchensteuer'] = Variable<bool>(kirchensteuer.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PersonenCompanion(')
          ..write('id: $id, ')
          ..write('person: $person, ')
          ..write('name: $name, ')
          ..write('geburtsdatum: $geburtsdatum, ')
          ..write('status: $status, ')
          ..write('kirchensteuer: $kirchensteuer')
          ..write(')'))
        .toString();
  }
}

class $IntervalleTable extends Intervalle
    with TableInfo<$IntervalleTable, IntervallZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $IntervalleTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _intervallMeta = const VerificationMeta(
    'intervall',
  );
  @override
  late final GeneratedColumn<String> intervall = GeneratedColumn<String>(
    'intervall',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _zahlungenProJahrMeta = const VerificationMeta(
    'zahlungenProJahr',
  );
  @override
  late final GeneratedColumn<int> zahlungenProJahr = GeneratedColumn<int>(
    'zahlungen_pro_jahr',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [intervall, zahlungenProJahr];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'intervalle';
  @override
  VerificationContext validateIntegrity(
    Insertable<IntervallZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('intervall')) {
      context.handle(
        _intervallMeta,
        intervall.isAcceptableOrUnknown(data['intervall']!, _intervallMeta),
      );
    } else if (isInserting) {
      context.missing(_intervallMeta);
    }
    if (data.containsKey('zahlungen_pro_jahr')) {
      context.handle(
        _zahlungenProJahrMeta,
        zahlungenProJahr.isAcceptableOrUnknown(
          data['zahlungen_pro_jahr']!,
          _zahlungenProJahrMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_zahlungenProJahrMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {intervall};
  @override
  IntervallZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return IntervallZeile(
      intervall: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}intervall'],
      )!,
      zahlungenProJahr: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}zahlungen_pro_jahr'],
      )!,
    );
  }

  @override
  $IntervalleTable createAlias(String alias) {
    return $IntervalleTable(attachedDatabase, alias);
  }
}

class IntervallZeile extends DataClass implements Insertable<IntervallZeile> {
  final String intervall;
  final int zahlungenProJahr;
  const IntervallZeile({
    required this.intervall,
    required this.zahlungenProJahr,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['intervall'] = Variable<String>(intervall);
    map['zahlungen_pro_jahr'] = Variable<int>(zahlungenProJahr);
    return map;
  }

  IntervalleCompanion toCompanion(bool nullToAbsent) {
    return IntervalleCompanion(
      intervall: Value(intervall),
      zahlungenProJahr: Value(zahlungenProJahr),
    );
  }

  factory IntervallZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return IntervallZeile(
      intervall: serializer.fromJson<String>(json['intervall']),
      zahlungenProJahr: serializer.fromJson<int>(json['zahlungenProJahr']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'intervall': serializer.toJson<String>(intervall),
      'zahlungenProJahr': serializer.toJson<int>(zahlungenProJahr),
    };
  }

  IntervallZeile copyWith({String? intervall, int? zahlungenProJahr}) =>
      IntervallZeile(
        intervall: intervall ?? this.intervall,
        zahlungenProJahr: zahlungenProJahr ?? this.zahlungenProJahr,
      );
  IntervallZeile copyWithCompanion(IntervalleCompanion data) {
    return IntervallZeile(
      intervall: data.intervall.present ? data.intervall.value : this.intervall,
      zahlungenProJahr: data.zahlungenProJahr.present
          ? data.zahlungenProJahr.value
          : this.zahlungenProJahr,
    );
  }

  @override
  String toString() {
    return (StringBuffer('IntervallZeile(')
          ..write('intervall: $intervall, ')
          ..write('zahlungenProJahr: $zahlungenProJahr')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(intervall, zahlungenProJahr);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is IntervallZeile &&
          other.intervall == this.intervall &&
          other.zahlungenProJahr == this.zahlungenProJahr);
}

class IntervalleCompanion extends UpdateCompanion<IntervallZeile> {
  final Value<String> intervall;
  final Value<int> zahlungenProJahr;
  final Value<int> rowid;
  const IntervalleCompanion({
    this.intervall = const Value.absent(),
    this.zahlungenProJahr = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  IntervalleCompanion.insert({
    required String intervall,
    required int zahlungenProJahr,
    this.rowid = const Value.absent(),
  }) : intervall = Value(intervall),
       zahlungenProJahr = Value(zahlungenProJahr);
  static Insertable<IntervallZeile> custom({
    Expression<String>? intervall,
    Expression<int>? zahlungenProJahr,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (intervall != null) 'intervall': intervall,
      if (zahlungenProJahr != null) 'zahlungen_pro_jahr': zahlungenProJahr,
      if (rowid != null) 'rowid': rowid,
    });
  }

  IntervalleCompanion copyWith({
    Value<String>? intervall,
    Value<int>? zahlungenProJahr,
    Value<int>? rowid,
  }) {
    return IntervalleCompanion(
      intervall: intervall ?? this.intervall,
      zahlungenProJahr: zahlungenProJahr ?? this.zahlungenProJahr,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (intervall.present) {
      map['intervall'] = Variable<String>(intervall.value);
    }
    if (zahlungenProJahr.present) {
      map['zahlungen_pro_jahr'] = Variable<int>(zahlungenProJahr.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('IntervalleCompanion(')
          ..write('intervall: $intervall, ')
          ..write('zahlungenProJahr: $zahlungenProJahr, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ListenwerteTable extends Listenwerte
    with TableInfo<$ListenwerteTable, ListenwertZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ListenwerteTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _listeMeta = const VerificationMeta('liste');
  @override
  late final GeneratedColumn<String> liste = GeneratedColumn<String>(
    'liste',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _wertMeta = const VerificationMeta('wert');
  @override
  late final GeneratedColumn<String> wert = GeneratedColumn<String>(
    'wert',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [liste, wert, position];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'listenwerte';
  @override
  VerificationContext validateIntegrity(
    Insertable<ListenwertZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('liste')) {
      context.handle(
        _listeMeta,
        liste.isAcceptableOrUnknown(data['liste']!, _listeMeta),
      );
    } else if (isInserting) {
      context.missing(_listeMeta);
    }
    if (data.containsKey('wert')) {
      context.handle(
        _wertMeta,
        wert.isAcceptableOrUnknown(data['wert']!, _wertMeta),
      );
    } else if (isInserting) {
      context.missing(_wertMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {liste, wert};
  @override
  ListenwertZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ListenwertZeile(
      liste: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}liste'],
      )!,
      wert: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}wert'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
    );
  }

  @override
  $ListenwerteTable createAlias(String alias) {
    return $ListenwerteTable(attachedDatabase, alias);
  }
}

class ListenwertZeile extends DataClass implements Insertable<ListenwertZeile> {
  /// Name der Liste, siehe [Listen].
  final String liste;
  final String wert;
  final int position;
  const ListenwertZeile({
    required this.liste,
    required this.wert,
    required this.position,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['liste'] = Variable<String>(liste);
    map['wert'] = Variable<String>(wert);
    map['position'] = Variable<int>(position);
    return map;
  }

  ListenwerteCompanion toCompanion(bool nullToAbsent) {
    return ListenwerteCompanion(
      liste: Value(liste),
      wert: Value(wert),
      position: Value(position),
    );
  }

  factory ListenwertZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ListenwertZeile(
      liste: serializer.fromJson<String>(json['liste']),
      wert: serializer.fromJson<String>(json['wert']),
      position: serializer.fromJson<int>(json['position']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'liste': serializer.toJson<String>(liste),
      'wert': serializer.toJson<String>(wert),
      'position': serializer.toJson<int>(position),
    };
  }

  ListenwertZeile copyWith({String? liste, String? wert, int? position}) =>
      ListenwertZeile(
        liste: liste ?? this.liste,
        wert: wert ?? this.wert,
        position: position ?? this.position,
      );
  ListenwertZeile copyWithCompanion(ListenwerteCompanion data) {
    return ListenwertZeile(
      liste: data.liste.present ? data.liste.value : this.liste,
      wert: data.wert.present ? data.wert.value : this.wert,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ListenwertZeile(')
          ..write('liste: $liste, ')
          ..write('wert: $wert, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(liste, wert, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ListenwertZeile &&
          other.liste == this.liste &&
          other.wert == this.wert &&
          other.position == this.position);
}

class ListenwerteCompanion extends UpdateCompanion<ListenwertZeile> {
  final Value<String> liste;
  final Value<String> wert;
  final Value<int> position;
  final Value<int> rowid;
  const ListenwerteCompanion({
    this.liste = const Value.absent(),
    this.wert = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ListenwerteCompanion.insert({
    required String liste,
    required String wert,
    required int position,
    this.rowid = const Value.absent(),
  }) : liste = Value(liste),
       wert = Value(wert),
       position = Value(position);
  static Insertable<ListenwertZeile> custom({
    Expression<String>? liste,
    Expression<String>? wert,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (liste != null) 'liste': liste,
      if (wert != null) 'wert': wert,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ListenwerteCompanion copyWith({
    Value<String>? liste,
    Value<String>? wert,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return ListenwerteCompanion(
      liste: liste ?? this.liste,
      wert: wert ?? this.wert,
      position: position ?? this.position,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (liste.present) {
      map['liste'] = Variable<String>(liste.value);
    }
    if (wert.present) {
      map['wert'] = Variable<String>(wert.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ListenwerteCompanion(')
          ..write('liste: $liste, ')
          ..write('wert: $wert, ')
          ..write('position: $position, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $EinstellungenTable extends Einstellungen
    with TableInfo<$EinstellungenTable, EinstellungZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $EinstellungenTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _schluesselMeta = const VerificationMeta(
    'schluessel',
  );
  @override
  late final GeneratedColumn<String> schluessel = GeneratedColumn<String>(
    'schluessel',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _wertMeta = const VerificationMeta('wert');
  @override
  late final GeneratedColumn<String> wert = GeneratedColumn<String>(
    'wert',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [schluessel, wert];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'einstellungen';
  @override
  VerificationContext validateIntegrity(
    Insertable<EinstellungZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('schluessel')) {
      context.handle(
        _schluesselMeta,
        schluessel.isAcceptableOrUnknown(data['schluessel']!, _schluesselMeta),
      );
    } else if (isInserting) {
      context.missing(_schluesselMeta);
    }
    if (data.containsKey('wert')) {
      context.handle(
        _wertMeta,
        wert.isAcceptableOrUnknown(data['wert']!, _wertMeta),
      );
    } else if (isInserting) {
      context.missing(_wertMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {schluessel};
  @override
  EinstellungZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return EinstellungZeile(
      schluessel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}schluessel'],
      )!,
      wert: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}wert'],
      )!,
    );
  }

  @override
  $EinstellungenTable createAlias(String alias) {
    return $EinstellungenTable(attachedDatabase, alias);
  }
}

class EinstellungZeile extends DataClass
    implements Insertable<EinstellungZeile> {
  final String schluessel;
  final String wert;
  const EinstellungZeile({required this.schluessel, required this.wert});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['schluessel'] = Variable<String>(schluessel);
    map['wert'] = Variable<String>(wert);
    return map;
  }

  EinstellungenCompanion toCompanion(bool nullToAbsent) {
    return EinstellungenCompanion(
      schluessel: Value(schluessel),
      wert: Value(wert),
    );
  }

  factory EinstellungZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return EinstellungZeile(
      schluessel: serializer.fromJson<String>(json['schluessel']),
      wert: serializer.fromJson<String>(json['wert']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'schluessel': serializer.toJson<String>(schluessel),
      'wert': serializer.toJson<String>(wert),
    };
  }

  EinstellungZeile copyWith({String? schluessel, String? wert}) =>
      EinstellungZeile(
        schluessel: schluessel ?? this.schluessel,
        wert: wert ?? this.wert,
      );
  EinstellungZeile copyWithCompanion(EinstellungenCompanion data) {
    return EinstellungZeile(
      schluessel: data.schluessel.present
          ? data.schluessel.value
          : this.schluessel,
      wert: data.wert.present ? data.wert.value : this.wert,
    );
  }

  @override
  String toString() {
    return (StringBuffer('EinstellungZeile(')
          ..write('schluessel: $schluessel, ')
          ..write('wert: $wert')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(schluessel, wert);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is EinstellungZeile &&
          other.schluessel == this.schluessel &&
          other.wert == this.wert);
}

class EinstellungenCompanion extends UpdateCompanion<EinstellungZeile> {
  final Value<String> schluessel;
  final Value<String> wert;
  final Value<int> rowid;
  const EinstellungenCompanion({
    this.schluessel = const Value.absent(),
    this.wert = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  EinstellungenCompanion.insert({
    required String schluessel,
    required String wert,
    this.rowid = const Value.absent(),
  }) : schluessel = Value(schluessel),
       wert = Value(wert);
  static Insertable<EinstellungZeile> custom({
    Expression<String>? schluessel,
    Expression<String>? wert,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (schluessel != null) 'schluessel': schluessel,
      if (wert != null) 'wert': wert,
      if (rowid != null) 'rowid': rowid,
    });
  }

  EinstellungenCompanion copyWith({
    Value<String>? schluessel,
    Value<String>? wert,
    Value<int>? rowid,
  }) {
    return EinstellungenCompanion(
      schluessel: schluessel ?? this.schluessel,
      wert: wert ?? this.wert,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (schluessel.present) {
      map['schluessel'] = Variable<String>(schluessel.value);
    }
    if (wert.present) {
      map['wert'] = Variable<String>(wert.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('EinstellungenCompanion(')
          ..write('schluessel: $schluessel, ')
          ..write('wert: $wert, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ParameterwerteTable extends Parameterwerte
    with TableInfo<$ParameterwerteTable, ParameterwertZeile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ParameterwerteTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _schluesselMeta = const VerificationMeta(
    'schluessel',
  );
  @override
  late final GeneratedColumn<String> schluessel = GeneratedColumn<String>(
    'schluessel',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _gueltigAbJahrMeta = const VerificationMeta(
    'gueltigAbJahr',
  );
  @override
  late final GeneratedColumn<int> gueltigAbJahr = GeneratedColumn<int>(
    'gueltig_ab_jahr',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _wertMeta = const VerificationMeta('wert');
  @override
  late final GeneratedColumn<double> wert = GeneratedColumn<double>(
    'wert',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bezeichnungMeta = const VerificationMeta(
    'bezeichnung',
  );
  @override
  late final GeneratedColumn<String> bezeichnung = GeneratedColumn<String>(
    'bezeichnung',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hinweisMeta = const VerificationMeta(
    'hinweis',
  );
  @override
  late final GeneratedColumn<String> hinweis = GeneratedColumn<String>(
    'hinweis',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    schluessel,
    gueltigAbJahr,
    wert,
    bezeichnung,
    hinweis,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'parameterwerte';
  @override
  VerificationContext validateIntegrity(
    Insertable<ParameterwertZeile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('schluessel')) {
      context.handle(
        _schluesselMeta,
        schluessel.isAcceptableOrUnknown(data['schluessel']!, _schluesselMeta),
      );
    } else if (isInserting) {
      context.missing(_schluesselMeta);
    }
    if (data.containsKey('gueltig_ab_jahr')) {
      context.handle(
        _gueltigAbJahrMeta,
        gueltigAbJahr.isAcceptableOrUnknown(
          data['gueltig_ab_jahr']!,
          _gueltigAbJahrMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_gueltigAbJahrMeta);
    }
    if (data.containsKey('wert')) {
      context.handle(
        _wertMeta,
        wert.isAcceptableOrUnknown(data['wert']!, _wertMeta),
      );
    } else if (isInserting) {
      context.missing(_wertMeta);
    }
    if (data.containsKey('bezeichnung')) {
      context.handle(
        _bezeichnungMeta,
        bezeichnung.isAcceptableOrUnknown(
          data['bezeichnung']!,
          _bezeichnungMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_bezeichnungMeta);
    }
    if (data.containsKey('hinweis')) {
      context.handle(
        _hinweisMeta,
        hinweis.isAcceptableOrUnknown(data['hinweis']!, _hinweisMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {schluessel, gueltigAbJahr};
  @override
  ParameterwertZeile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ParameterwertZeile(
      schluessel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}schluessel'],
      )!,
      gueltigAbJahr: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}gueltig_ab_jahr'],
      )!,
      wert: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}wert'],
      )!,
      bezeichnung: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bezeichnung'],
      )!,
      hinweis: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hinweis'],
      )!,
    );
  }

  @override
  $ParameterwerteTable createAlias(String alias) {
    return $ParameterwerteTable(attachedDatabase, alias);
  }
}

class ParameterwertZeile extends DataClass
    implements Insertable<ParameterwertZeile> {
  final String schluessel;
  final int gueltigAbJahr;
  final double wert;
  final String bezeichnung;
  final String hinweis;
  const ParameterwertZeile({
    required this.schluessel,
    required this.gueltigAbJahr,
    required this.wert,
    required this.bezeichnung,
    required this.hinweis,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['schluessel'] = Variable<String>(schluessel);
    map['gueltig_ab_jahr'] = Variable<int>(gueltigAbJahr);
    map['wert'] = Variable<double>(wert);
    map['bezeichnung'] = Variable<String>(bezeichnung);
    map['hinweis'] = Variable<String>(hinweis);
    return map;
  }

  ParameterwerteCompanion toCompanion(bool nullToAbsent) {
    return ParameterwerteCompanion(
      schluessel: Value(schluessel),
      gueltigAbJahr: Value(gueltigAbJahr),
      wert: Value(wert),
      bezeichnung: Value(bezeichnung),
      hinweis: Value(hinweis),
    );
  }

  factory ParameterwertZeile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ParameterwertZeile(
      schluessel: serializer.fromJson<String>(json['schluessel']),
      gueltigAbJahr: serializer.fromJson<int>(json['gueltigAbJahr']),
      wert: serializer.fromJson<double>(json['wert']),
      bezeichnung: serializer.fromJson<String>(json['bezeichnung']),
      hinweis: serializer.fromJson<String>(json['hinweis']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'schluessel': serializer.toJson<String>(schluessel),
      'gueltigAbJahr': serializer.toJson<int>(gueltigAbJahr),
      'wert': serializer.toJson<double>(wert),
      'bezeichnung': serializer.toJson<String>(bezeichnung),
      'hinweis': serializer.toJson<String>(hinweis),
    };
  }

  ParameterwertZeile copyWith({
    String? schluessel,
    int? gueltigAbJahr,
    double? wert,
    String? bezeichnung,
    String? hinweis,
  }) => ParameterwertZeile(
    schluessel: schluessel ?? this.schluessel,
    gueltigAbJahr: gueltigAbJahr ?? this.gueltigAbJahr,
    wert: wert ?? this.wert,
    bezeichnung: bezeichnung ?? this.bezeichnung,
    hinweis: hinweis ?? this.hinweis,
  );
  ParameterwertZeile copyWithCompanion(ParameterwerteCompanion data) {
    return ParameterwertZeile(
      schluessel: data.schluessel.present
          ? data.schluessel.value
          : this.schluessel,
      gueltigAbJahr: data.gueltigAbJahr.present
          ? data.gueltigAbJahr.value
          : this.gueltigAbJahr,
      wert: data.wert.present ? data.wert.value : this.wert,
      bezeichnung: data.bezeichnung.present
          ? data.bezeichnung.value
          : this.bezeichnung,
      hinweis: data.hinweis.present ? data.hinweis.value : this.hinweis,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ParameterwertZeile(')
          ..write('schluessel: $schluessel, ')
          ..write('gueltigAbJahr: $gueltigAbJahr, ')
          ..write('wert: $wert, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('hinweis: $hinweis')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(schluessel, gueltigAbJahr, wert, bezeichnung, hinweis);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ParameterwertZeile &&
          other.schluessel == this.schluessel &&
          other.gueltigAbJahr == this.gueltigAbJahr &&
          other.wert == this.wert &&
          other.bezeichnung == this.bezeichnung &&
          other.hinweis == this.hinweis);
}

class ParameterwerteCompanion extends UpdateCompanion<ParameterwertZeile> {
  final Value<String> schluessel;
  final Value<int> gueltigAbJahr;
  final Value<double> wert;
  final Value<String> bezeichnung;
  final Value<String> hinweis;
  final Value<int> rowid;
  const ParameterwerteCompanion({
    this.schluessel = const Value.absent(),
    this.gueltigAbJahr = const Value.absent(),
    this.wert = const Value.absent(),
    this.bezeichnung = const Value.absent(),
    this.hinweis = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ParameterwerteCompanion.insert({
    required String schluessel,
    required int gueltigAbJahr,
    required double wert,
    required String bezeichnung,
    this.hinweis = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : schluessel = Value(schluessel),
       gueltigAbJahr = Value(gueltigAbJahr),
       wert = Value(wert),
       bezeichnung = Value(bezeichnung);
  static Insertable<ParameterwertZeile> custom({
    Expression<String>? schluessel,
    Expression<int>? gueltigAbJahr,
    Expression<double>? wert,
    Expression<String>? bezeichnung,
    Expression<String>? hinweis,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (schluessel != null) 'schluessel': schluessel,
      if (gueltigAbJahr != null) 'gueltig_ab_jahr': gueltigAbJahr,
      if (wert != null) 'wert': wert,
      if (bezeichnung != null) 'bezeichnung': bezeichnung,
      if (hinweis != null) 'hinweis': hinweis,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ParameterwerteCompanion copyWith({
    Value<String>? schluessel,
    Value<int>? gueltigAbJahr,
    Value<double>? wert,
    Value<String>? bezeichnung,
    Value<String>? hinweis,
    Value<int>? rowid,
  }) {
    return ParameterwerteCompanion(
      schluessel: schluessel ?? this.schluessel,
      gueltigAbJahr: gueltigAbJahr ?? this.gueltigAbJahr,
      wert: wert ?? this.wert,
      bezeichnung: bezeichnung ?? this.bezeichnung,
      hinweis: hinweis ?? this.hinweis,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (schluessel.present) {
      map['schluessel'] = Variable<String>(schluessel.value);
    }
    if (gueltigAbJahr.present) {
      map['gueltig_ab_jahr'] = Variable<int>(gueltigAbJahr.value);
    }
    if (wert.present) {
      map['wert'] = Variable<double>(wert.value);
    }
    if (bezeichnung.present) {
      map['bezeichnung'] = Variable<String>(bezeichnung.value);
    }
    if (hinweis.present) {
      map['hinweis'] = Variable<String>(hinweis.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ParameterwerteCompanion(')
          ..write('schluessel: $schluessel, ')
          ..write('gueltigAbJahr: $gueltigAbJahr, ')
          ..write('wert: $wert, ')
          ..write('bezeichnung: $bezeichnung, ')
          ..write('hinweis: $hinweis, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatenbank extends GeneratedDatabase {
  _$AppDatenbank(QueryExecutor e) : super(e);
  $AppDatenbankManager get managers => $AppDatenbankManager(this);
  late final $EinnahmenTable einnahmen = $EinnahmenTable(this);
  late final $AusgabenTable ausgaben = $AusgabenTable(this);
  late final $VertraegeTable vertraege = $VertraegeTable(this);
  late final $KrediteTable kredite = $KrediteTable(this);
  late final $ZahlungenTable zahlungen = $ZahlungenTable(this);
  late final $BuchungenTable buchungen = $BuchungenTable(this);
  late final $TermineTable termine = $TermineTable(this);
  late final $AbrechnungenTable abrechnungen = $AbrechnungenTable(this);
  late final $BudgetsTable budgets = $BudgetsTable(this);
  late final $VermoegenspositionenTable vermoegenspositionen =
      $VermoegenspositionenTable(this);
  late final $SparzieleTable sparziele = $SparzieleTable(this);
  late final $VermoegensstaendeTable vermoegensstaende =
      $VermoegensstaendeTable(this);
  late final $ZaehlerTable zaehler = $ZaehlerTable(this);
  late final $ZaehlerstaendeTable zaehlerstaende = $ZaehlerstaendeTable(this);
  late final $NebenkosteneckdatenTable nebenkosteneckdaten =
      $NebenkosteneckdatenTable(this);
  late final $NebenkostenpositionenTable nebenkostenpositionen =
      $NebenkostenpositionenTable(this);
  late final $BaufinanzierungenTable baufinanzierungen =
      $BaufinanzierungenTable(this);
  late final $JahreTable jahre = $JahreTable(this);
  late final $ErledigteAufgabenTable erledigteAufgaben =
      $ErledigteAufgabenTable(this);
  late final $SteuerbelegeTable steuerbelege = $SteuerbelegeTable(this);
  late final $SteuerangabenTable steuerangaben = $SteuerangabenTable(this);
  late final $SteuerjahreTable steuerjahre = $SteuerjahreTable(this);
  late final $RentenangabenTable rentenangaben = $RentenangabenTable(this);
  late final $RentenanpassungenTable rentenanpassungen =
      $RentenanpassungenTable(this);
  late final $ZuschussangabenTable zuschussangaben = $ZuschussangabenTable(
    this,
  );
  late final $SzenarioangabenTable szenarioangaben = $SzenarioangabenTable(
    this,
  );
  late final $VersicherungenTable versicherungen = $VersicherungenTable(this);
  late final $StichworteTable stichworte = $StichworteTable(this);
  late final $ImportzeilenTable importzeilen = $ImportzeilenTable(this);
  late final $PersonenTable personen = $PersonenTable(this);
  late final $IntervalleTable intervalle = $IntervalleTable(this);
  late final $ListenwerteTable listenwerte = $ListenwerteTable(this);
  late final $EinstellungenTable einstellungen = $EinstellungenTable(this);
  late final $ParameterwerteTable parameterwerte = $ParameterwerteTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    einnahmen,
    ausgaben,
    vertraege,
    kredite,
    zahlungen,
    buchungen,
    termine,
    abrechnungen,
    budgets,
    vermoegenspositionen,
    sparziele,
    vermoegensstaende,
    zaehler,
    zaehlerstaende,
    nebenkosteneckdaten,
    nebenkostenpositionen,
    baufinanzierungen,
    jahre,
    erledigteAufgaben,
    steuerbelege,
    steuerangaben,
    steuerjahre,
    rentenangaben,
    rentenanpassungen,
    zuschussangaben,
    szenarioangaben,
    versicherungen,
    stichworte,
    importzeilen,
    personen,
    intervalle,
    listenwerte,
    einstellungen,
    parameterwerte,
  ];
}

typedef $$EinnahmenTableCreateCompanionBuilder = EinnahmenCompanion Function({
  Value<int> id,
  required String bezeichnung,
  required String kategorie,
  required double betrag,
  required String intervall,
  Value<DateTime?> beginn,
  Value<DateTime?> ende,
  Value<String> notiz,
});
typedef $$EinnahmenTableUpdateCompanionBuilder = EinnahmenCompanion Function({
  Value<int> id,
  Value<String> bezeichnung,
  Value<String> kategorie,
  Value<double> betrag,
  Value<String> intervall,
  Value<DateTime?> beginn,
  Value<DateTime?> ende,
  Value<String> notiz,
});

class $$EinnahmenTableFilterComposer
    extends Composer<_$AppDatenbank, $EinnahmenTable> {
  $$EinnahmenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get intervall => $composableBuilder(
    column: $table.intervall,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get beginn =>
      $composableBuilder(
        column: $table.beginn,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get ende =>
      $composableBuilder(
        column: $table.ende,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnFilters(column),
  );
}

class $$EinnahmenTableOrderingComposer
    extends Composer<_$AppDatenbank, $EinnahmenTable> {
  $$EinnahmenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get intervall => $composableBuilder(
    column: $table.intervall,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get beginn => $composableBuilder(
    column: $table.beginn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ende => $composableBuilder(
    column: $table.ende,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$EinnahmenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $EinnahmenTable> {
  $$EinnahmenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => column,
  );

  GeneratedColumn<String> get kategorie =>
      $composableBuilder(column: $table.kategorie, builder: (column) => column);

  GeneratedColumn<double> get betrag =>
      $composableBuilder(column: $table.betrag, builder: (column) => column);

  GeneratedColumn<String> get intervall =>
      $composableBuilder(column: $table.intervall, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get beginn =>
      $composableBuilder(column: $table.beginn, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get ende =>
      $composableBuilder(column: $table.ende, builder: (column) => column);

  GeneratedColumn<String> get notiz =>
      $composableBuilder(column: $table.notiz, builder: (column) => column);
}

class $$EinnahmenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $EinnahmenTable,
          EinnahmeZeile,
          $$EinnahmenTableFilterComposer,
          $$EinnahmenTableOrderingComposer,
          $$EinnahmenTableAnnotationComposer,
          $$EinnahmenTableCreateCompanionBuilder,
          $$EinnahmenTableUpdateCompanionBuilder,
          (
            EinnahmeZeile,
            BaseReferences<_$AppDatenbank, $EinnahmenTable, EinnahmeZeile>,
          ),
          EinnahmeZeile,
          PrefetchHooks Function()
        > {
  $$EinnahmenTableTableManager(_$AppDatenbank db, $EinnahmenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$EinnahmenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$EinnahmenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$EinnahmenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> bezeichnung = const Value.absent(),
                Value<String> kategorie = const Value.absent(),
                Value<double> betrag = const Value.absent(),
                Value<String> intervall = const Value.absent(),
                Value<DateTime?> beginn = const Value.absent(),
                Value<DateTime?> ende = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => EinnahmenCompanion(
                id: id,
                bezeichnung: bezeichnung,
                kategorie: kategorie,
                betrag: betrag,
                intervall: intervall,
                beginn: beginn,
                ende: ende,
                notiz: notiz,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String bezeichnung,
                required String kategorie,
                required double betrag,
                required String intervall,
                Value<DateTime?> beginn = const Value.absent(),
                Value<DateTime?> ende = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => EinnahmenCompanion.insert(
                id: id,
                bezeichnung: bezeichnung,
                kategorie: kategorie,
                betrag: betrag,
                intervall: intervall,
                beginn: beginn,
                ende: ende,
                notiz: notiz,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$EinnahmenTable, EinnahmeZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $EinnahmenTable,
                    EinnahmeZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$EinnahmenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $EinnahmenTable,
      EinnahmeZeile,
      $$EinnahmenTableFilterComposer,
      $$EinnahmenTableOrderingComposer,
      $$EinnahmenTableAnnotationComposer,
      $$EinnahmenTableCreateCompanionBuilder,
      $$EinnahmenTableUpdateCompanionBuilder,
      (
        EinnahmeZeile,
        BaseReferences<_$AppDatenbank, $EinnahmenTable, EinnahmeZeile>,
      ),
      EinnahmeZeile,
      PrefetchHooks Function()
    >;
typedef $$AusgabenTableCreateCompanionBuilder = AusgabenCompanion Function({
  Value<int> id,
  required String bezeichnung,
  required String kategorie,
  required String art,
  required double betrag,
  required String intervall,
  Value<DateTime?> beginn,
  Value<DateTime?> ende,
  Value<String> notiz,
});
typedef $$AusgabenTableUpdateCompanionBuilder = AusgabenCompanion Function({
  Value<int> id,
  Value<String> bezeichnung,
  Value<String> kategorie,
  Value<String> art,
  Value<double> betrag,
  Value<String> intervall,
  Value<DateTime?> beginn,
  Value<DateTime?> ende,
  Value<String> notiz,
});

class $$AusgabenTableFilterComposer
    extends Composer<_$AppDatenbank, $AusgabenTable> {
  $$AusgabenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get art => $composableBuilder(
    column: $table.art,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get intervall => $composableBuilder(
    column: $table.intervall,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get beginn =>
      $composableBuilder(
        column: $table.beginn,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get ende =>
      $composableBuilder(
        column: $table.ende,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AusgabenTableOrderingComposer
    extends Composer<_$AppDatenbank, $AusgabenTable> {
  $$AusgabenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get art => $composableBuilder(
    column: $table.art,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get intervall => $composableBuilder(
    column: $table.intervall,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get beginn => $composableBuilder(
    column: $table.beginn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ende => $composableBuilder(
    column: $table.ende,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AusgabenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $AusgabenTable> {
  $$AusgabenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => column,
  );

  GeneratedColumn<String> get kategorie =>
      $composableBuilder(column: $table.kategorie, builder: (column) => column);

  GeneratedColumn<String> get art =>
      $composableBuilder(column: $table.art, builder: (column) => column);

  GeneratedColumn<double> get betrag =>
      $composableBuilder(column: $table.betrag, builder: (column) => column);

  GeneratedColumn<String> get intervall =>
      $composableBuilder(column: $table.intervall, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get beginn =>
      $composableBuilder(column: $table.beginn, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get ende =>
      $composableBuilder(column: $table.ende, builder: (column) => column);

  GeneratedColumn<String> get notiz =>
      $composableBuilder(column: $table.notiz, builder: (column) => column);
}

class $$AusgabenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $AusgabenTable,
          AusgabeZeile,
          $$AusgabenTableFilterComposer,
          $$AusgabenTableOrderingComposer,
          $$AusgabenTableAnnotationComposer,
          $$AusgabenTableCreateCompanionBuilder,
          $$AusgabenTableUpdateCompanionBuilder,
          (
            AusgabeZeile,
            BaseReferences<_$AppDatenbank, $AusgabenTable, AusgabeZeile>,
          ),
          AusgabeZeile,
          PrefetchHooks Function()
        > {
  $$AusgabenTableTableManager(_$AppDatenbank db, $AusgabenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AusgabenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AusgabenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AusgabenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> bezeichnung = const Value.absent(),
                Value<String> kategorie = const Value.absent(),
                Value<String> art = const Value.absent(),
                Value<double> betrag = const Value.absent(),
                Value<String> intervall = const Value.absent(),
                Value<DateTime?> beginn = const Value.absent(),
                Value<DateTime?> ende = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => AusgabenCompanion(
                id: id,
                bezeichnung: bezeichnung,
                kategorie: kategorie,
                art: art,
                betrag: betrag,
                intervall: intervall,
                beginn: beginn,
                ende: ende,
                notiz: notiz,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String bezeichnung,
                required String kategorie,
                required String art,
                required double betrag,
                required String intervall,
                Value<DateTime?> beginn = const Value.absent(),
                Value<DateTime?> ende = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => AusgabenCompanion.insert(
                id: id,
                bezeichnung: bezeichnung,
                kategorie: kategorie,
                art: art,
                betrag: betrag,
                intervall: intervall,
                beginn: beginn,
                ende: ende,
                notiz: notiz,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AusgabenTable, AusgabeZeile>(table),
                  BaseReferences<_$AppDatenbank, $AusgabenTable, AusgabeZeile>(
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

typedef $$AusgabenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $AusgabenTable,
      AusgabeZeile,
      $$AusgabenTableFilterComposer,
      $$AusgabenTableOrderingComposer,
      $$AusgabenTableAnnotationComposer,
      $$AusgabenTableCreateCompanionBuilder,
      $$AusgabenTableUpdateCompanionBuilder,
      (
        AusgabeZeile,
        BaseReferences<_$AppDatenbank, $AusgabenTable, AusgabeZeile>,
      ),
      AusgabeZeile,
      PrefetchHooks Function()
    >;
typedef $$VertraegeTableCreateCompanionBuilder = VertraegeCompanion Function({
  Value<int> id,
  required String name,
  Value<String> anbieter,
  required String kategorie,
  Value<String> vertragsnummer,
  required double betrag,
  required String intervall,
  Value<String> status,
  Value<DateTime?> beginn,
  Value<int> mindestlaufzeitMonate,
  Value<int> verlaengerungMonate,
  Value<int> kuendigungsfristMonate,
});
typedef $$VertraegeTableUpdateCompanionBuilder = VertraegeCompanion Function({
  Value<int> id,
  Value<String> name,
  Value<String> anbieter,
  Value<String> kategorie,
  Value<String> vertragsnummer,
  Value<double> betrag,
  Value<String> intervall,
  Value<String> status,
  Value<DateTime?> beginn,
  Value<int> mindestlaufzeitMonate,
  Value<int> verlaengerungMonate,
  Value<int> kuendigungsfristMonate,
});

class $$VertraegeTableFilterComposer
    extends Composer<_$AppDatenbank, $VertraegeTable> {
  $$VertraegeTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get anbieter => $composableBuilder(
    column: $table.anbieter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get vertragsnummer => $composableBuilder(
    column: $table.vertragsnummer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get intervall => $composableBuilder(
    column: $table.intervall,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get beginn =>
      $composableBuilder(
        column: $table.beginn,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<int> get mindestlaufzeitMonate => $composableBuilder(
    column: $table.mindestlaufzeitMonate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get verlaengerungMonate => $composableBuilder(
    column: $table.verlaengerungMonate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get kuendigungsfristMonate => $composableBuilder(
    column: $table.kuendigungsfristMonate,
    builder: (column) => ColumnFilters(column),
  );
}

class $$VertraegeTableOrderingComposer
    extends Composer<_$AppDatenbank, $VertraegeTable> {
  $$VertraegeTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get anbieter => $composableBuilder(
    column: $table.anbieter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get vertragsnummer => $composableBuilder(
    column: $table.vertragsnummer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get intervall => $composableBuilder(
    column: $table.intervall,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get beginn => $composableBuilder(
    column: $table.beginn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get mindestlaufzeitMonate => $composableBuilder(
    column: $table.mindestlaufzeitMonate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get verlaengerungMonate => $composableBuilder(
    column: $table.verlaengerungMonate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get kuendigungsfristMonate => $composableBuilder(
    column: $table.kuendigungsfristMonate,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$VertraegeTableAnnotationComposer
    extends Composer<_$AppDatenbank, $VertraegeTable> {
  $$VertraegeTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get anbieter =>
      $composableBuilder(column: $table.anbieter, builder: (column) => column);

  GeneratedColumn<String> get kategorie =>
      $composableBuilder(column: $table.kategorie, builder: (column) => column);

  GeneratedColumn<String> get vertragsnummer => $composableBuilder(
    column: $table.vertragsnummer,
    builder: (column) => column,
  );

  GeneratedColumn<double> get betrag =>
      $composableBuilder(column: $table.betrag, builder: (column) => column);

  GeneratedColumn<String> get intervall =>
      $composableBuilder(column: $table.intervall, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get beginn =>
      $composableBuilder(column: $table.beginn, builder: (column) => column);

  GeneratedColumn<int> get mindestlaufzeitMonate => $composableBuilder(
    column: $table.mindestlaufzeitMonate,
    builder: (column) => column,
  );

  GeneratedColumn<int> get verlaengerungMonate => $composableBuilder(
    column: $table.verlaengerungMonate,
    builder: (column) => column,
  );

  GeneratedColumn<int> get kuendigungsfristMonate => $composableBuilder(
    column: $table.kuendigungsfristMonate,
    builder: (column) => column,
  );
}

class $$VertraegeTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $VertraegeTable,
          VertragZeile,
          $$VertraegeTableFilterComposer,
          $$VertraegeTableOrderingComposer,
          $$VertraegeTableAnnotationComposer,
          $$VertraegeTableCreateCompanionBuilder,
          $$VertraegeTableUpdateCompanionBuilder,
          (
            VertragZeile,
            BaseReferences<_$AppDatenbank, $VertraegeTable, VertragZeile>,
          ),
          VertragZeile,
          PrefetchHooks Function()
        > {
  $$VertraegeTableTableManager(_$AppDatenbank db, $VertraegeTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VertraegeTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VertraegeTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$VertraegeTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> anbieter = const Value.absent(),
                Value<String> kategorie = const Value.absent(),
                Value<String> vertragsnummer = const Value.absent(),
                Value<double> betrag = const Value.absent(),
                Value<String> intervall = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<DateTime?> beginn = const Value.absent(),
                Value<int> mindestlaufzeitMonate = const Value.absent(),
                Value<int> verlaengerungMonate = const Value.absent(),
                Value<int> kuendigungsfristMonate = const Value.absent(),
              }) => VertraegeCompanion(
                id: id,
                name: name,
                anbieter: anbieter,
                kategorie: kategorie,
                vertragsnummer: vertragsnummer,
                betrag: betrag,
                intervall: intervall,
                status: status,
                beginn: beginn,
                mindestlaufzeitMonate: mindestlaufzeitMonate,
                verlaengerungMonate: verlaengerungMonate,
                kuendigungsfristMonate: kuendigungsfristMonate,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<String> anbieter = const Value.absent(),
                required String kategorie,
                Value<String> vertragsnummer = const Value.absent(),
                required double betrag,
                required String intervall,
                Value<String> status = const Value.absent(),
                Value<DateTime?> beginn = const Value.absent(),
                Value<int> mindestlaufzeitMonate = const Value.absent(),
                Value<int> verlaengerungMonate = const Value.absent(),
                Value<int> kuendigungsfristMonate = const Value.absent(),
              }) => VertraegeCompanion.insert(
                id: id,
                name: name,
                anbieter: anbieter,
                kategorie: kategorie,
                vertragsnummer: vertragsnummer,
                betrag: betrag,
                intervall: intervall,
                status: status,
                beginn: beginn,
                mindestlaufzeitMonate: mindestlaufzeitMonate,
                verlaengerungMonate: verlaengerungMonate,
                kuendigungsfristMonate: kuendigungsfristMonate,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$VertraegeTable, VertragZeile>(table),
                  BaseReferences<_$AppDatenbank, $VertraegeTable, VertragZeile>(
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

typedef $$VertraegeTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $VertraegeTable,
      VertragZeile,
      $$VertraegeTableFilterComposer,
      $$VertraegeTableOrderingComposer,
      $$VertraegeTableAnnotationComposer,
      $$VertraegeTableCreateCompanionBuilder,
      $$VertraegeTableUpdateCompanionBuilder,
      (
        VertragZeile,
        BaseReferences<_$AppDatenbank, $VertraegeTable, VertragZeile>,
      ),
      VertragZeile,
      PrefetchHooks Function()
    >;
typedef $$KrediteTableCreateCompanionBuilder = KrediteCompanion Function({
  Value<int> id,
  required String name,
  Value<String> bank,
  required double kreditsumme,
  required double zinssatz,
  required int laufzeitMonate,
  required DateTime ersteRate,
  Value<DateTime?> erfasstAb,
  Value<double> anteilPerson1,
  Value<String> verwendung,
});
typedef $$KrediteTableUpdateCompanionBuilder = KrediteCompanion Function({
  Value<int> id,
  Value<String> name,
  Value<String> bank,
  Value<double> kreditsumme,
  Value<double> zinssatz,
  Value<int> laufzeitMonate,
  Value<DateTime> ersteRate,
  Value<DateTime?> erfasstAb,
  Value<double> anteilPerson1,
  Value<String> verwendung,
});

class $$KrediteTableFilterComposer
    extends Composer<_$AppDatenbank, $KrediteTable> {
  $$KrediteTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bank => $composableBuilder(
    column: $table.bank,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get kreditsumme => $composableBuilder(
    column: $table.kreditsumme,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get zinssatz => $composableBuilder(
    column: $table.zinssatz,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get laufzeitMonate => $composableBuilder(
    column: $table.laufzeitMonate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get ersteRate =>
      $composableBuilder(
        column: $table.ersteRate,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get erfasstAb =>
      $composableBuilder(
        column: $table.erfasstAb,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<double> get anteilPerson1 => $composableBuilder(
    column: $table.anteilPerson1,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get verwendung => $composableBuilder(
    column: $table.verwendung,
    builder: (column) => ColumnFilters(column),
  );
}

class $$KrediteTableOrderingComposer
    extends Composer<_$AppDatenbank, $KrediteTable> {
  $$KrediteTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bank => $composableBuilder(
    column: $table.bank,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get kreditsumme => $composableBuilder(
    column: $table.kreditsumme,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get zinssatz => $composableBuilder(
    column: $table.zinssatz,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get laufzeitMonate => $composableBuilder(
    column: $table.laufzeitMonate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ersteRate => $composableBuilder(
    column: $table.ersteRate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get erfasstAb => $composableBuilder(
    column: $table.erfasstAb,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get anteilPerson1 => $composableBuilder(
    column: $table.anteilPerson1,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get verwendung => $composableBuilder(
    column: $table.verwendung,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$KrediteTableAnnotationComposer
    extends Composer<_$AppDatenbank, $KrediteTable> {
  $$KrediteTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get bank =>
      $composableBuilder(column: $table.bank, builder: (column) => column);

  GeneratedColumn<double> get kreditsumme => $composableBuilder(
    column: $table.kreditsumme,
    builder: (column) => column,
  );

  GeneratedColumn<double> get zinssatz =>
      $composableBuilder(column: $table.zinssatz, builder: (column) => column);

  GeneratedColumn<int> get laufzeitMonate => $composableBuilder(
    column: $table.laufzeitMonate,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<DateTime, String> get ersteRate =>
      $composableBuilder(column: $table.ersteRate, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get erfasstAb =>
      $composableBuilder(column: $table.erfasstAb, builder: (column) => column);

  GeneratedColumn<double> get anteilPerson1 => $composableBuilder(
    column: $table.anteilPerson1,
    builder: (column) => column,
  );

  GeneratedColumn<String> get verwendung => $composableBuilder(
    column: $table.verwendung,
    builder: (column) => column,
  );
}

class $$KrediteTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $KrediteTable,
          KreditZeile,
          $$KrediteTableFilterComposer,
          $$KrediteTableOrderingComposer,
          $$KrediteTableAnnotationComposer,
          $$KrediteTableCreateCompanionBuilder,
          $$KrediteTableUpdateCompanionBuilder,
          (
            KreditZeile,
            BaseReferences<_$AppDatenbank, $KrediteTable, KreditZeile>,
          ),
          KreditZeile,
          PrefetchHooks Function()
        > {
  $$KrediteTableTableManager(_$AppDatenbank db, $KrediteTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$KrediteTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$KrediteTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$KrediteTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> bank = const Value.absent(),
                Value<double> kreditsumme = const Value.absent(),
                Value<double> zinssatz = const Value.absent(),
                Value<int> laufzeitMonate = const Value.absent(),
                Value<DateTime> ersteRate = const Value.absent(),
                Value<DateTime?> erfasstAb = const Value.absent(),
                Value<double> anteilPerson1 = const Value.absent(),
                Value<String> verwendung = const Value.absent(),
              }) => KrediteCompanion(
                id: id,
                name: name,
                bank: bank,
                kreditsumme: kreditsumme,
                zinssatz: zinssatz,
                laufzeitMonate: laufzeitMonate,
                ersteRate: ersteRate,
                erfasstAb: erfasstAb,
                anteilPerson1: anteilPerson1,
                verwendung: verwendung,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<String> bank = const Value.absent(),
                required double kreditsumme,
                required double zinssatz,
                required int laufzeitMonate,
                required DateTime ersteRate,
                Value<DateTime?> erfasstAb = const Value.absent(),
                Value<double> anteilPerson1 = const Value.absent(),
                Value<String> verwendung = const Value.absent(),
              }) => KrediteCompanion.insert(
                id: id,
                name: name,
                bank: bank,
                kreditsumme: kreditsumme,
                zinssatz: zinssatz,
                laufzeitMonate: laufzeitMonate,
                ersteRate: ersteRate,
                erfasstAb: erfasstAb,
                anteilPerson1: anteilPerson1,
                verwendung: verwendung,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$KrediteTable, KreditZeile>(table),
                  BaseReferences<_$AppDatenbank, $KrediteTable, KreditZeile>(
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

typedef $$KrediteTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $KrediteTable,
      KreditZeile,
      $$KrediteTableFilterComposer,
      $$KrediteTableOrderingComposer,
      $$KrediteTableAnnotationComposer,
      $$KrediteTableCreateCompanionBuilder,
      $$KrediteTableUpdateCompanionBuilder,
      (KreditZeile, BaseReferences<_$AppDatenbank, $KrediteTable, KreditZeile>),
      KreditZeile,
      PrefetchHooks Function()
    >;
typedef $$ZahlungenTableCreateCompanionBuilder = ZahlungenCompanion Function({
  Value<int> id,
  required DateTime datum,
  required String zahlungsart,
  required String zuordnung,
  required double betrag,
  Value<String> notiz,
  Value<String> gezahltVon,
});
typedef $$ZahlungenTableUpdateCompanionBuilder = ZahlungenCompanion Function({
  Value<int> id,
  Value<DateTime> datum,
  Value<String> zahlungsart,
  Value<String> zuordnung,
  Value<double> betrag,
  Value<String> notiz,
  Value<String> gezahltVon,
});

class $$ZahlungenTableFilterComposer
    extends Composer<_$AppDatenbank, $ZahlungenTable> {
  $$ZahlungenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get datum =>
      $composableBuilder(
        column: $table.datum,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get zahlungsart => $composableBuilder(
    column: $table.zahlungsart,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get zuordnung => $composableBuilder(
    column: $table.zuordnung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get gezahltVon => $composableBuilder(
    column: $table.gezahltVon,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ZahlungenTableOrderingComposer
    extends Composer<_$AppDatenbank, $ZahlungenTable> {
  $$ZahlungenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get datum => $composableBuilder(
    column: $table.datum,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get zahlungsart => $composableBuilder(
    column: $table.zahlungsart,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get zuordnung => $composableBuilder(
    column: $table.zuordnung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get gezahltVon => $composableBuilder(
    column: $table.gezahltVon,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ZahlungenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $ZahlungenTable> {
  $$ZahlungenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, String> get datum =>
      $composableBuilder(column: $table.datum, builder: (column) => column);

  GeneratedColumn<String> get zahlungsart => $composableBuilder(
    column: $table.zahlungsart,
    builder: (column) => column,
  );

  GeneratedColumn<String> get zuordnung =>
      $composableBuilder(column: $table.zuordnung, builder: (column) => column);

  GeneratedColumn<double> get betrag =>
      $composableBuilder(column: $table.betrag, builder: (column) => column);

  GeneratedColumn<String> get notiz =>
      $composableBuilder(column: $table.notiz, builder: (column) => column);

  GeneratedColumn<String> get gezahltVon => $composableBuilder(
    column: $table.gezahltVon,
    builder: (column) => column,
  );
}

class $$ZahlungenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $ZahlungenTable,
          ZahlungZeile,
          $$ZahlungenTableFilterComposer,
          $$ZahlungenTableOrderingComposer,
          $$ZahlungenTableAnnotationComposer,
          $$ZahlungenTableCreateCompanionBuilder,
          $$ZahlungenTableUpdateCompanionBuilder,
          (
            ZahlungZeile,
            BaseReferences<_$AppDatenbank, $ZahlungenTable, ZahlungZeile>,
          ),
          ZahlungZeile,
          PrefetchHooks Function()
        > {
  $$ZahlungenTableTableManager(_$AppDatenbank db, $ZahlungenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ZahlungenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ZahlungenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ZahlungenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<DateTime> datum = const Value.absent(),
                Value<String> zahlungsart = const Value.absent(),
                Value<String> zuordnung = const Value.absent(),
                Value<double> betrag = const Value.absent(),
                Value<String> notiz = const Value.absent(),
                Value<String> gezahltVon = const Value.absent(),
              }) => ZahlungenCompanion(
                id: id,
                datum: datum,
                zahlungsart: zahlungsart,
                zuordnung: zuordnung,
                betrag: betrag,
                notiz: notiz,
                gezahltVon: gezahltVon,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required DateTime datum,
                required String zahlungsart,
                required String zuordnung,
                required double betrag,
                Value<String> notiz = const Value.absent(),
                Value<String> gezahltVon = const Value.absent(),
              }) => ZahlungenCompanion.insert(
                id: id,
                datum: datum,
                zahlungsart: zahlungsart,
                zuordnung: zuordnung,
                betrag: betrag,
                notiz: notiz,
                gezahltVon: gezahltVon,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ZahlungenTable, ZahlungZeile>(table),
                  BaseReferences<_$AppDatenbank, $ZahlungenTable, ZahlungZeile>(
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

typedef $$ZahlungenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $ZahlungenTable,
      ZahlungZeile,
      $$ZahlungenTableFilterComposer,
      $$ZahlungenTableOrderingComposer,
      $$ZahlungenTableAnnotationComposer,
      $$ZahlungenTableCreateCompanionBuilder,
      $$ZahlungenTableUpdateCompanionBuilder,
      (
        ZahlungZeile,
        BaseReferences<_$AppDatenbank, $ZahlungenTable, ZahlungZeile>,
      ),
      ZahlungZeile,
      PrefetchHooks Function()
    >;
typedef $$BuchungenTableCreateCompanionBuilder = BuchungenCompanion Function({
  Value<int> id,
  required DateTime datum,
  required String beschreibung,
  required String kategorie,
  required String typ,
  required double betrag,
});
typedef $$BuchungenTableUpdateCompanionBuilder = BuchungenCompanion Function({
  Value<int> id,
  Value<DateTime> datum,
  Value<String> beschreibung,
  Value<String> kategorie,
  Value<String> typ,
  Value<double> betrag,
});

class $$BuchungenTableFilterComposer
    extends Composer<_$AppDatenbank, $BuchungenTable> {
  $$BuchungenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get datum =>
      $composableBuilder(
        column: $table.datum,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get beschreibung => $composableBuilder(
    column: $table.beschreibung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get typ => $composableBuilder(
    column: $table.typ,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnFilters(column),
  );
}

class $$BuchungenTableOrderingComposer
    extends Composer<_$AppDatenbank, $BuchungenTable> {
  $$BuchungenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get datum => $composableBuilder(
    column: $table.datum,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get beschreibung => $composableBuilder(
    column: $table.beschreibung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get typ => $composableBuilder(
    column: $table.typ,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$BuchungenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $BuchungenTable> {
  $$BuchungenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, String> get datum =>
      $composableBuilder(column: $table.datum, builder: (column) => column);

  GeneratedColumn<String> get beschreibung => $composableBuilder(
    column: $table.beschreibung,
    builder: (column) => column,
  );

  GeneratedColumn<String> get kategorie =>
      $composableBuilder(column: $table.kategorie, builder: (column) => column);

  GeneratedColumn<String> get typ =>
      $composableBuilder(column: $table.typ, builder: (column) => column);

  GeneratedColumn<double> get betrag =>
      $composableBuilder(column: $table.betrag, builder: (column) => column);
}

class $$BuchungenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $BuchungenTable,
          BuchungZeile,
          $$BuchungenTableFilterComposer,
          $$BuchungenTableOrderingComposer,
          $$BuchungenTableAnnotationComposer,
          $$BuchungenTableCreateCompanionBuilder,
          $$BuchungenTableUpdateCompanionBuilder,
          (
            BuchungZeile,
            BaseReferences<_$AppDatenbank, $BuchungenTable, BuchungZeile>,
          ),
          BuchungZeile,
          PrefetchHooks Function()
        > {
  $$BuchungenTableTableManager(_$AppDatenbank db, $BuchungenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BuchungenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BuchungenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BuchungenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<DateTime> datum = const Value.absent(),
                Value<String> beschreibung = const Value.absent(),
                Value<String> kategorie = const Value.absent(),
                Value<String> typ = const Value.absent(),
                Value<double> betrag = const Value.absent(),
              }) => BuchungenCompanion(
                id: id,
                datum: datum,
                beschreibung: beschreibung,
                kategorie: kategorie,
                typ: typ,
                betrag: betrag,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required DateTime datum,
                required String beschreibung,
                required String kategorie,
                required String typ,
                required double betrag,
              }) => BuchungenCompanion.insert(
                id: id,
                datum: datum,
                beschreibung: beschreibung,
                kategorie: kategorie,
                typ: typ,
                betrag: betrag,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BuchungenTable, BuchungZeile>(table),
                  BaseReferences<_$AppDatenbank, $BuchungenTable, BuchungZeile>(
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

typedef $$BuchungenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $BuchungenTable,
      BuchungZeile,
      $$BuchungenTableFilterComposer,
      $$BuchungenTableOrderingComposer,
      $$BuchungenTableAnnotationComposer,
      $$BuchungenTableCreateCompanionBuilder,
      $$BuchungenTableUpdateCompanionBuilder,
      (
        BuchungZeile,
        BaseReferences<_$AppDatenbank, $BuchungenTable, BuchungZeile>,
      ),
      BuchungZeile,
      PrefetchHooks Function()
    >;
typedef $$TermineTableCreateCompanionBuilder = TermineCompanion Function({
  Value<int> id,
  required DateTime datum,
  required String termin,
  Value<String> bereich,
});
typedef $$TermineTableUpdateCompanionBuilder = TermineCompanion Function({
  Value<int> id,
  Value<DateTime> datum,
  Value<String> termin,
  Value<String> bereich,
});

class $$TermineTableFilterComposer
    extends Composer<_$AppDatenbank, $TermineTable> {
  $$TermineTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get datum =>
      $composableBuilder(
        column: $table.datum,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get termin => $composableBuilder(
    column: $table.termin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bereich => $composableBuilder(
    column: $table.bereich,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TermineTableOrderingComposer
    extends Composer<_$AppDatenbank, $TermineTable> {
  $$TermineTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get datum => $composableBuilder(
    column: $table.datum,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get termin => $composableBuilder(
    column: $table.termin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bereich => $composableBuilder(
    column: $table.bereich,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TermineTableAnnotationComposer
    extends Composer<_$AppDatenbank, $TermineTable> {
  $$TermineTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, String> get datum =>
      $composableBuilder(column: $table.datum, builder: (column) => column);

  GeneratedColumn<String> get termin =>
      $composableBuilder(column: $table.termin, builder: (column) => column);

  GeneratedColumn<String> get bereich =>
      $composableBuilder(column: $table.bereich, builder: (column) => column);
}

class $$TermineTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $TermineTable,
          TerminZeile,
          $$TermineTableFilterComposer,
          $$TermineTableOrderingComposer,
          $$TermineTableAnnotationComposer,
          $$TermineTableCreateCompanionBuilder,
          $$TermineTableUpdateCompanionBuilder,
          (
            TerminZeile,
            BaseReferences<_$AppDatenbank, $TermineTable, TerminZeile>,
          ),
          TerminZeile,
          PrefetchHooks Function()
        > {
  $$TermineTableTableManager(_$AppDatenbank db, $TermineTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TermineTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TermineTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TermineTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<DateTime> datum = const Value.absent(),
                Value<String> termin = const Value.absent(),
                Value<String> bereich = const Value.absent(),
              }) => TermineCompanion(
                id: id,
                datum: datum,
                termin: termin,
                bereich: bereich,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required DateTime datum,
                required String termin,
                Value<String> bereich = const Value.absent(),
              }) => TermineCompanion.insert(
                id: id,
                datum: datum,
                termin: termin,
                bereich: bereich,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TermineTable, TerminZeile>(table),
                  BaseReferences<_$AppDatenbank, $TermineTable, TerminZeile>(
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

typedef $$TermineTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $TermineTable,
      TerminZeile,
      $$TermineTableFilterComposer,
      $$TermineTableOrderingComposer,
      $$TermineTableAnnotationComposer,
      $$TermineTableCreateCompanionBuilder,
      $$TermineTableUpdateCompanionBuilder,
      (TerminZeile, BaseReferences<_$AppDatenbank, $TermineTable, TerminZeile>),
      TerminZeile,
      PrefetchHooks Function()
    >;
typedef $$AbrechnungenTableCreateCompanionBuilder =
    AbrechnungenCompanion Function({
      Value<int> id,
      required String name,
      Value<DateTime?> faelligAm,
      required double betrag,
      Value<String> quelle,
      Value<bool> beruecksichtigen,
    });
typedef $$AbrechnungenTableUpdateCompanionBuilder =
    AbrechnungenCompanion Function({
      Value<int> id,
      Value<String> name,
      Value<DateTime?> faelligAm,
      Value<double> betrag,
      Value<String> quelle,
      Value<bool> beruecksichtigen,
    });

class $$AbrechnungenTableFilterComposer
    extends Composer<_$AppDatenbank, $AbrechnungenTable> {
  $$AbrechnungenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get faelligAm =>
      $composableBuilder(
        column: $table.faelligAm,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get quelle => $composableBuilder(
    column: $table.quelle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get beruecksichtigen => $composableBuilder(
    column: $table.beruecksichtigen,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AbrechnungenTableOrderingComposer
    extends Composer<_$AppDatenbank, $AbrechnungenTable> {
  $$AbrechnungenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get faelligAm => $composableBuilder(
    column: $table.faelligAm,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get quelle => $composableBuilder(
    column: $table.quelle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get beruecksichtigen => $composableBuilder(
    column: $table.beruecksichtigen,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AbrechnungenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $AbrechnungenTable> {
  $$AbrechnungenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get faelligAm =>
      $composableBuilder(column: $table.faelligAm, builder: (column) => column);

  GeneratedColumn<double> get betrag =>
      $composableBuilder(column: $table.betrag, builder: (column) => column);

  GeneratedColumn<String> get quelle =>
      $composableBuilder(column: $table.quelle, builder: (column) => column);

  GeneratedColumn<bool> get beruecksichtigen => $composableBuilder(
    column: $table.beruecksichtigen,
    builder: (column) => column,
  );
}

class $$AbrechnungenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $AbrechnungenTable,
          AbrechnungZeile,
          $$AbrechnungenTableFilterComposer,
          $$AbrechnungenTableOrderingComposer,
          $$AbrechnungenTableAnnotationComposer,
          $$AbrechnungenTableCreateCompanionBuilder,
          $$AbrechnungenTableUpdateCompanionBuilder,
          (
            AbrechnungZeile,
            BaseReferences<_$AppDatenbank, $AbrechnungenTable, AbrechnungZeile>,
          ),
          AbrechnungZeile,
          PrefetchHooks Function()
        > {
  $$AbrechnungenTableTableManager(_$AppDatenbank db, $AbrechnungenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AbrechnungenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AbrechnungenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AbrechnungenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<DateTime?> faelligAm = const Value.absent(),
                Value<double> betrag = const Value.absent(),
                Value<String> quelle = const Value.absent(),
                Value<bool> beruecksichtigen = const Value.absent(),
              }) => AbrechnungenCompanion(
                id: id,
                name: name,
                faelligAm: faelligAm,
                betrag: betrag,
                quelle: quelle,
                beruecksichtigen: beruecksichtigen,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<DateTime?> faelligAm = const Value.absent(),
                required double betrag,
                Value<String> quelle = const Value.absent(),
                Value<bool> beruecksichtigen = const Value.absent(),
              }) => AbrechnungenCompanion.insert(
                id: id,
                name: name,
                faelligAm: faelligAm,
                betrag: betrag,
                quelle: quelle,
                beruecksichtigen: beruecksichtigen,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AbrechnungenTable, AbrechnungZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $AbrechnungenTable,
                    AbrechnungZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AbrechnungenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $AbrechnungenTable,
      AbrechnungZeile,
      $$AbrechnungenTableFilterComposer,
      $$AbrechnungenTableOrderingComposer,
      $$AbrechnungenTableAnnotationComposer,
      $$AbrechnungenTableCreateCompanionBuilder,
      $$AbrechnungenTableUpdateCompanionBuilder,
      (
        AbrechnungZeile,
        BaseReferences<_$AppDatenbank, $AbrechnungenTable, AbrechnungZeile>,
      ),
      AbrechnungZeile,
      PrefetchHooks Function()
    >;
typedef $$BudgetsTableCreateCompanionBuilder = BudgetsCompanion Function({
  required String kategorie,
  required double betrag,
  Value<int> rowid,
});
typedef $$BudgetsTableUpdateCompanionBuilder = BudgetsCompanion Function({
  Value<String> kategorie,
  Value<double> betrag,
  Value<int> rowid,
});

class $$BudgetsTableFilterComposer
    extends Composer<_$AppDatenbank, $BudgetsTable> {
  $$BudgetsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnFilters(column),
  );
}

class $$BudgetsTableOrderingComposer
    extends Composer<_$AppDatenbank, $BudgetsTable> {
  $$BudgetsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$BudgetsTableAnnotationComposer
    extends Composer<_$AppDatenbank, $BudgetsTable> {
  $$BudgetsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get kategorie =>
      $composableBuilder(column: $table.kategorie, builder: (column) => column);

  GeneratedColumn<double> get betrag =>
      $composableBuilder(column: $table.betrag, builder: (column) => column);
}

class $$BudgetsTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $BudgetsTable,
          BudgetZeile,
          $$BudgetsTableFilterComposer,
          $$BudgetsTableOrderingComposer,
          $$BudgetsTableAnnotationComposer,
          $$BudgetsTableCreateCompanionBuilder,
          $$BudgetsTableUpdateCompanionBuilder,
          (
            BudgetZeile,
            BaseReferences<_$AppDatenbank, $BudgetsTable, BudgetZeile>,
          ),
          BudgetZeile,
          PrefetchHooks Function()
        > {
  $$BudgetsTableTableManager(_$AppDatenbank db, $BudgetsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BudgetsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BudgetsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BudgetsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> kategorie = const Value.absent(),
                Value<double> betrag = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BudgetsCompanion(
                kategorie: kategorie,
                betrag: betrag,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String kategorie,
                required double betrag,
                Value<int> rowid = const Value.absent(),
              }) => BudgetsCompanion.insert(
                kategorie: kategorie,
                betrag: betrag,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BudgetsTable, BudgetZeile>(table),
                  BaseReferences<_$AppDatenbank, $BudgetsTable, BudgetZeile>(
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

typedef $$BudgetsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $BudgetsTable,
      BudgetZeile,
      $$BudgetsTableFilterComposer,
      $$BudgetsTableOrderingComposer,
      $$BudgetsTableAnnotationComposer,
      $$BudgetsTableCreateCompanionBuilder,
      $$BudgetsTableUpdateCompanionBuilder,
      (BudgetZeile, BaseReferences<_$AppDatenbank, $BudgetsTable, BudgetZeile>),
      BudgetZeile,
      PrefetchHooks Function()
    >;
typedef $$VermoegenspositionenTableCreateCompanionBuilder =
    VermoegenspositionenCompanion Function({
      Value<int> id,
      required String bezeichnung,
      required String art,
      Value<String> institut,
      required double stand,
      Value<DateTime?> standPer,
      Value<bool> liquide,
      Value<String> notiz,
    });
typedef $$VermoegenspositionenTableUpdateCompanionBuilder =
    VermoegenspositionenCompanion Function({
      Value<int> id,
      Value<String> bezeichnung,
      Value<String> art,
      Value<String> institut,
      Value<double> stand,
      Value<DateTime?> standPer,
      Value<bool> liquide,
      Value<String> notiz,
    });

class $$VermoegenspositionenTableFilterComposer
    extends Composer<_$AppDatenbank, $VermoegenspositionenTable> {
  $$VermoegenspositionenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get art => $composableBuilder(
    column: $table.art,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get institut => $composableBuilder(
    column: $table.institut,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get stand => $composableBuilder(
    column: $table.stand,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get standPer =>
      $composableBuilder(
        column: $table.standPer,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<bool> get liquide => $composableBuilder(
    column: $table.liquide,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnFilters(column),
  );
}

class $$VermoegenspositionenTableOrderingComposer
    extends Composer<_$AppDatenbank, $VermoegenspositionenTable> {
  $$VermoegenspositionenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get art => $composableBuilder(
    column: $table.art,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get institut => $composableBuilder(
    column: $table.institut,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get stand => $composableBuilder(
    column: $table.stand,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get standPer => $composableBuilder(
    column: $table.standPer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get liquide => $composableBuilder(
    column: $table.liquide,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$VermoegenspositionenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $VermoegenspositionenTable> {
  $$VermoegenspositionenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => column,
  );

  GeneratedColumn<String> get art =>
      $composableBuilder(column: $table.art, builder: (column) => column);

  GeneratedColumn<String> get institut =>
      $composableBuilder(column: $table.institut, builder: (column) => column);

  GeneratedColumn<double> get stand =>
      $composableBuilder(column: $table.stand, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get standPer =>
      $composableBuilder(column: $table.standPer, builder: (column) => column);

  GeneratedColumn<bool> get liquide =>
      $composableBuilder(column: $table.liquide, builder: (column) => column);

  GeneratedColumn<String> get notiz =>
      $composableBuilder(column: $table.notiz, builder: (column) => column);
}

class $$VermoegenspositionenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $VermoegenspositionenTable,
          VermoegenZeile,
          $$VermoegenspositionenTableFilterComposer,
          $$VermoegenspositionenTableOrderingComposer,
          $$VermoegenspositionenTableAnnotationComposer,
          $$VermoegenspositionenTableCreateCompanionBuilder,
          $$VermoegenspositionenTableUpdateCompanionBuilder,
          (
            VermoegenZeile,
            BaseReferences<
              _$AppDatenbank,
              $VermoegenspositionenTable,
              VermoegenZeile
            >,
          ),
          VermoegenZeile,
          PrefetchHooks Function()
        > {
  $$VermoegenspositionenTableTableManager(
    _$AppDatenbank db,
    $VermoegenspositionenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VermoegenspositionenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VermoegenspositionenTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$VermoegenspositionenTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> bezeichnung = const Value.absent(),
                Value<String> art = const Value.absent(),
                Value<String> institut = const Value.absent(),
                Value<double> stand = const Value.absent(),
                Value<DateTime?> standPer = const Value.absent(),
                Value<bool> liquide = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => VermoegenspositionenCompanion(
                id: id,
                bezeichnung: bezeichnung,
                art: art,
                institut: institut,
                stand: stand,
                standPer: standPer,
                liquide: liquide,
                notiz: notiz,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String bezeichnung,
                required String art,
                Value<String> institut = const Value.absent(),
                required double stand,
                Value<DateTime?> standPer = const Value.absent(),
                Value<bool> liquide = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => VermoegenspositionenCompanion.insert(
                id: id,
                bezeichnung: bezeichnung,
                art: art,
                institut: institut,
                stand: stand,
                standPer: standPer,
                liquide: liquide,
                notiz: notiz,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$VermoegenspositionenTable, VermoegenZeile>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatenbank,
                    $VermoegenspositionenTable,
                    VermoegenZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$VermoegenspositionenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $VermoegenspositionenTable,
      VermoegenZeile,
      $$VermoegenspositionenTableFilterComposer,
      $$VermoegenspositionenTableOrderingComposer,
      $$VermoegenspositionenTableAnnotationComposer,
      $$VermoegenspositionenTableCreateCompanionBuilder,
      $$VermoegenspositionenTableUpdateCompanionBuilder,
      (
        VermoegenZeile,
        BaseReferences<
          _$AppDatenbank,
          $VermoegenspositionenTable,
          VermoegenZeile
        >,
      ),
      VermoegenZeile,
      PrefetchHooks Function()
    >;
typedef $$SparzieleTableCreateCompanionBuilder = SparzieleCompanion Function({
  Value<int> id,
  required String name,
  Value<String> prioritaet,
  required double zielbetrag,
  Value<DateTime?> zieldatum,
  Value<double> bereitsGespart,
  Value<double> geplanteRate,
});
typedef $$SparzieleTableUpdateCompanionBuilder = SparzieleCompanion Function({
  Value<int> id,
  Value<String> name,
  Value<String> prioritaet,
  Value<double> zielbetrag,
  Value<DateTime?> zieldatum,
  Value<double> bereitsGespart,
  Value<double> geplanteRate,
});

class $$SparzieleTableFilterComposer
    extends Composer<_$AppDatenbank, $SparzieleTable> {
  $$SparzieleTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get prioritaet => $composableBuilder(
    column: $table.prioritaet,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get zielbetrag => $composableBuilder(
    column: $table.zielbetrag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get zieldatum =>
      $composableBuilder(
        column: $table.zieldatum,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<double> get bereitsGespart => $composableBuilder(
    column: $table.bereitsGespart,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get geplanteRate => $composableBuilder(
    column: $table.geplanteRate,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SparzieleTableOrderingComposer
    extends Composer<_$AppDatenbank, $SparzieleTable> {
  $$SparzieleTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get prioritaet => $composableBuilder(
    column: $table.prioritaet,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get zielbetrag => $composableBuilder(
    column: $table.zielbetrag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get zieldatum => $composableBuilder(
    column: $table.zieldatum,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get bereitsGespart => $composableBuilder(
    column: $table.bereitsGespart,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get geplanteRate => $composableBuilder(
    column: $table.geplanteRate,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SparzieleTableAnnotationComposer
    extends Composer<_$AppDatenbank, $SparzieleTable> {
  $$SparzieleTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get prioritaet => $composableBuilder(
    column: $table.prioritaet,
    builder: (column) => column,
  );

  GeneratedColumn<double> get zielbetrag => $composableBuilder(
    column: $table.zielbetrag,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<DateTime?, String> get zieldatum =>
      $composableBuilder(column: $table.zieldatum, builder: (column) => column);

  GeneratedColumn<double> get bereitsGespart => $composableBuilder(
    column: $table.bereitsGespart,
    builder: (column) => column,
  );

  GeneratedColumn<double> get geplanteRate => $composableBuilder(
    column: $table.geplanteRate,
    builder: (column) => column,
  );
}

class $$SparzieleTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $SparzieleTable,
          SparzielZeile,
          $$SparzieleTableFilterComposer,
          $$SparzieleTableOrderingComposer,
          $$SparzieleTableAnnotationComposer,
          $$SparzieleTableCreateCompanionBuilder,
          $$SparzieleTableUpdateCompanionBuilder,
          (
            SparzielZeile,
            BaseReferences<_$AppDatenbank, $SparzieleTable, SparzielZeile>,
          ),
          SparzielZeile,
          PrefetchHooks Function()
        > {
  $$SparzieleTableTableManager(_$AppDatenbank db, $SparzieleTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SparzieleTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SparzieleTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SparzieleTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> prioritaet = const Value.absent(),
                Value<double> zielbetrag = const Value.absent(),
                Value<DateTime?> zieldatum = const Value.absent(),
                Value<double> bereitsGespart = const Value.absent(),
                Value<double> geplanteRate = const Value.absent(),
              }) => SparzieleCompanion(
                id: id,
                name: name,
                prioritaet: prioritaet,
                zielbetrag: zielbetrag,
                zieldatum: zieldatum,
                bereitsGespart: bereitsGespart,
                geplanteRate: geplanteRate,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<String> prioritaet = const Value.absent(),
                required double zielbetrag,
                Value<DateTime?> zieldatum = const Value.absent(),
                Value<double> bereitsGespart = const Value.absent(),
                Value<double> geplanteRate = const Value.absent(),
              }) => SparzieleCompanion.insert(
                id: id,
                name: name,
                prioritaet: prioritaet,
                zielbetrag: zielbetrag,
                zieldatum: zieldatum,
                bereitsGespart: bereitsGespart,
                geplanteRate: geplanteRate,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SparzieleTable, SparzielZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $SparzieleTable,
                    SparzielZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SparzieleTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $SparzieleTable,
      SparzielZeile,
      $$SparzieleTableFilterComposer,
      $$SparzieleTableOrderingComposer,
      $$SparzieleTableAnnotationComposer,
      $$SparzieleTableCreateCompanionBuilder,
      $$SparzieleTableUpdateCompanionBuilder,
      (
        SparzielZeile,
        BaseReferences<_$AppDatenbank, $SparzieleTable, SparzielZeile>,
      ),
      SparzielZeile,
      PrefetchHooks Function()
    >;
typedef $$VermoegensstaendeTableCreateCompanionBuilder =
    VermoegensstaendeCompanion Function({
      required DateTime monat,
      required double vermoegen,
      required double schulden,
      Value<int> rowid,
    });
typedef $$VermoegensstaendeTableUpdateCompanionBuilder =
    VermoegensstaendeCompanion Function({
      Value<DateTime> monat,
      Value<double> vermoegen,
      Value<double> schulden,
      Value<int> rowid,
    });

class $$VermoegensstaendeTableFilterComposer
    extends Composer<_$AppDatenbank, $VermoegensstaendeTable> {
  $$VermoegensstaendeTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get monat =>
      $composableBuilder(
        column: $table.monat,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<double> get vermoegen => $composableBuilder(
    column: $table.vermoegen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get schulden => $composableBuilder(
    column: $table.schulden,
    builder: (column) => ColumnFilters(column),
  );
}

class $$VermoegensstaendeTableOrderingComposer
    extends Composer<_$AppDatenbank, $VermoegensstaendeTable> {
  $$VermoegensstaendeTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get monat => $composableBuilder(
    column: $table.monat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get vermoegen => $composableBuilder(
    column: $table.vermoegen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get schulden => $composableBuilder(
    column: $table.schulden,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$VermoegensstaendeTableAnnotationComposer
    extends Composer<_$AppDatenbank, $VermoegensstaendeTable> {
  $$VermoegensstaendeTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumnWithTypeConverter<DateTime, String> get monat =>
      $composableBuilder(column: $table.monat, builder: (column) => column);

  GeneratedColumn<double> get vermoegen =>
      $composableBuilder(column: $table.vermoegen, builder: (column) => column);

  GeneratedColumn<double> get schulden =>
      $composableBuilder(column: $table.schulden, builder: (column) => column);
}

class $$VermoegensstaendeTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $VermoegensstaendeTable,
          VermoegensstandZeile,
          $$VermoegensstaendeTableFilterComposer,
          $$VermoegensstaendeTableOrderingComposer,
          $$VermoegensstaendeTableAnnotationComposer,
          $$VermoegensstaendeTableCreateCompanionBuilder,
          $$VermoegensstaendeTableUpdateCompanionBuilder,
          (
            VermoegensstandZeile,
            BaseReferences<
              _$AppDatenbank,
              $VermoegensstaendeTable,
              VermoegensstandZeile
            >,
          ),
          VermoegensstandZeile,
          PrefetchHooks Function()
        > {
  $$VermoegensstaendeTableTableManager(
    _$AppDatenbank db,
    $VermoegensstaendeTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VermoegensstaendeTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VermoegensstaendeTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$VermoegensstaendeTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<DateTime> monat = const Value.absent(),
                Value<double> vermoegen = const Value.absent(),
                Value<double> schulden = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => VermoegensstaendeCompanion(
                monat: monat,
                vermoegen: vermoegen,
                schulden: schulden,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required DateTime monat,
                required double vermoegen,
                required double schulden,
                Value<int> rowid = const Value.absent(),
              }) => VermoegensstaendeCompanion.insert(
                monat: monat,
                vermoegen: vermoegen,
                schulden: schulden,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$VermoegensstaendeTable, VermoegensstandZeile>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatenbank,
                    $VermoegensstaendeTable,
                    VermoegensstandZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$VermoegensstaendeTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $VermoegensstaendeTable,
      VermoegensstandZeile,
      $$VermoegensstaendeTableFilterComposer,
      $$VermoegensstaendeTableOrderingComposer,
      $$VermoegensstaendeTableAnnotationComposer,
      $$VermoegensstaendeTableCreateCompanionBuilder,
      $$VermoegensstaendeTableUpdateCompanionBuilder,
      (
        VermoegensstandZeile,
        BaseReferences<
          _$AppDatenbank,
          $VermoegensstaendeTable,
          VermoegensstandZeile
        >,
      ),
      VermoegensstandZeile,
      PrefetchHooks Function()
    >;
typedef $$ZaehlerTableCreateCompanionBuilder = ZaehlerCompanion Function({
  Value<int> id,
  required String name,
  required String medium,
  Value<String> zaehlernummer,
  Value<String> anbieter,
  Value<String> einheit,
  Value<double> arbeitspreis,
  Value<double> grundpreisMonat,
  Value<double> abschlagMonat,
  Value<DateTime?> abrechnungsbeginn,
  Value<double?> standBeiBeginn,
});
typedef $$ZaehlerTableUpdateCompanionBuilder = ZaehlerCompanion Function({
  Value<int> id,
  Value<String> name,
  Value<String> medium,
  Value<String> zaehlernummer,
  Value<String> anbieter,
  Value<String> einheit,
  Value<double> arbeitspreis,
  Value<double> grundpreisMonat,
  Value<double> abschlagMonat,
  Value<DateTime?> abrechnungsbeginn,
  Value<double?> standBeiBeginn,
});

final class $$ZaehlerTableReferences
    extends BaseReferences<_$AppDatenbank, $ZaehlerTable, ZaehlerZeile> {
  $$ZaehlerTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ZaehlerstaendeTable, List<ZaehlerstandZeile>>
  _zaehlerstaendeRefsTable(_$AppDatenbank db) => MultiTypedResultKey.fromTable(
    db.zaehlerstaende,
    aliasName: 'zaehler__id__zaehlerstaende__zaehler_id',
  );

  $$ZaehlerstaendeTableProcessedTableManager get zaehlerstaendeRefs {
    final manager = $$ZaehlerstaendeTableTableManager(
      $_db,
      $_db.zaehlerstaende,
    ).filter((f) => f.zaehlerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_zaehlerstaendeRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ZaehlerTableFilterComposer
    extends Composer<_$AppDatenbank, $ZaehlerTable> {
  $$ZaehlerTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get medium => $composableBuilder(
    column: $table.medium,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get zaehlernummer => $composableBuilder(
    column: $table.zaehlernummer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get anbieter => $composableBuilder(
    column: $table.anbieter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get einheit => $composableBuilder(
    column: $table.einheit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get arbeitspreis => $composableBuilder(
    column: $table.arbeitspreis,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get grundpreisMonat => $composableBuilder(
    column: $table.grundpreisMonat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get abschlagMonat => $composableBuilder(
    column: $table.abschlagMonat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String>
  get abrechnungsbeginn => $composableBuilder(
    column: $table.abrechnungsbeginn,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<double> get standBeiBeginn => $composableBuilder(
    column: $table.standBeiBeginn,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> zaehlerstaendeRefs(
    Expression<bool> Function($$ZaehlerstaendeTableFilterComposer f) f,
  ) {
    final $$ZaehlerstaendeTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.zaehlerstaende,
      getReferencedColumn: (t) => t.zaehlerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ZaehlerstaendeTableFilterComposer(
            $db: $db,
            $table: $db.zaehlerstaende,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ZaehlerTableOrderingComposer
    extends Composer<_$AppDatenbank, $ZaehlerTable> {
  $$ZaehlerTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get medium => $composableBuilder(
    column: $table.medium,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get zaehlernummer => $composableBuilder(
    column: $table.zaehlernummer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get anbieter => $composableBuilder(
    column: $table.anbieter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get einheit => $composableBuilder(
    column: $table.einheit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get arbeitspreis => $composableBuilder(
    column: $table.arbeitspreis,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get grundpreisMonat => $composableBuilder(
    column: $table.grundpreisMonat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get abschlagMonat => $composableBuilder(
    column: $table.abschlagMonat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get abrechnungsbeginn => $composableBuilder(
    column: $table.abrechnungsbeginn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get standBeiBeginn => $composableBuilder(
    column: $table.standBeiBeginn,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ZaehlerTableAnnotationComposer
    extends Composer<_$AppDatenbank, $ZaehlerTable> {
  $$ZaehlerTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get medium =>
      $composableBuilder(column: $table.medium, builder: (column) => column);

  GeneratedColumn<String> get zaehlernummer => $composableBuilder(
    column: $table.zaehlernummer,
    builder: (column) => column,
  );

  GeneratedColumn<String> get anbieter =>
      $composableBuilder(column: $table.anbieter, builder: (column) => column);

  GeneratedColumn<String> get einheit =>
      $composableBuilder(column: $table.einheit, builder: (column) => column);

  GeneratedColumn<double> get arbeitspreis => $composableBuilder(
    column: $table.arbeitspreis,
    builder: (column) => column,
  );

  GeneratedColumn<double> get grundpreisMonat => $composableBuilder(
    column: $table.grundpreisMonat,
    builder: (column) => column,
  );

  GeneratedColumn<double> get abschlagMonat => $composableBuilder(
    column: $table.abschlagMonat,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<DateTime?, String> get abrechnungsbeginn =>
      $composableBuilder(
        column: $table.abrechnungsbeginn,
        builder: (column) => column,
      );

  GeneratedColumn<double> get standBeiBeginn => $composableBuilder(
    column: $table.standBeiBeginn,
    builder: (column) => column,
  );

  Expression<T> zaehlerstaendeRefs<T extends Object>(
    Expression<T> Function($$ZaehlerstaendeTableAnnotationComposer a) f,
  ) {
    final $$ZaehlerstaendeTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.zaehlerstaende,
      getReferencedColumn: (t) => t.zaehlerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ZaehlerstaendeTableAnnotationComposer(
            $db: $db,
            $table: $db.zaehlerstaende,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ZaehlerTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $ZaehlerTable,
          ZaehlerZeile,
          $$ZaehlerTableFilterComposer,
          $$ZaehlerTableOrderingComposer,
          $$ZaehlerTableAnnotationComposer,
          $$ZaehlerTableCreateCompanionBuilder,
          $$ZaehlerTableUpdateCompanionBuilder,
          (ZaehlerZeile, $$ZaehlerTableReferences),
          ZaehlerZeile,
          PrefetchHooks Function({bool zaehlerstaendeRefs})
        > {
  $$ZaehlerTableTableManager(_$AppDatenbank db, $ZaehlerTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ZaehlerTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ZaehlerTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ZaehlerTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> medium = const Value.absent(),
                Value<String> zaehlernummer = const Value.absent(),
                Value<String> anbieter = const Value.absent(),
                Value<String> einheit = const Value.absent(),
                Value<double> arbeitspreis = const Value.absent(),
                Value<double> grundpreisMonat = const Value.absent(),
                Value<double> abschlagMonat = const Value.absent(),
                Value<DateTime?> abrechnungsbeginn = const Value.absent(),
                Value<double?> standBeiBeginn = const Value.absent(),
              }) => ZaehlerCompanion(
                id: id,
                name: name,
                medium: medium,
                zaehlernummer: zaehlernummer,
                anbieter: anbieter,
                einheit: einheit,
                arbeitspreis: arbeitspreis,
                grundpreisMonat: grundpreisMonat,
                abschlagMonat: abschlagMonat,
                abrechnungsbeginn: abrechnungsbeginn,
                standBeiBeginn: standBeiBeginn,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                required String medium,
                Value<String> zaehlernummer = const Value.absent(),
                Value<String> anbieter = const Value.absent(),
                Value<String> einheit = const Value.absent(),
                Value<double> arbeitspreis = const Value.absent(),
                Value<double> grundpreisMonat = const Value.absent(),
                Value<double> abschlagMonat = const Value.absent(),
                Value<DateTime?> abrechnungsbeginn = const Value.absent(),
                Value<double?> standBeiBeginn = const Value.absent(),
              }) => ZaehlerCompanion.insert(
                id: id,
                name: name,
                medium: medium,
                zaehlernummer: zaehlernummer,
                anbieter: anbieter,
                einheit: einheit,
                arbeitspreis: arbeitspreis,
                grundpreisMonat: grundpreisMonat,
                abschlagMonat: abschlagMonat,
                abrechnungsbeginn: abrechnungsbeginn,
                standBeiBeginn: standBeiBeginn,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ZaehlerTable, ZaehlerZeile>(table),
                  $$ZaehlerTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({zaehlerstaendeRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (zaehlerstaendeRefs) db.zaehlerstaende,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (zaehlerstaendeRefs)
                    await $_getPrefetchedDataByColumns<
                      ZaehlerZeile,
                      $ZaehlerTable,
                      ZaehlerstandZeile,
                      $ZaehlerstaendeTable
                    >(
                      currentTable: table,
                      referencedTable: $$ZaehlerTableReferences
                          ._zaehlerstaendeRefsTable(db),
                      managerFromTypedResult: (p0) => $$ZaehlerTableReferences(
                        db,
                        table,
                        p0,
                      ).zaehlerstaendeRefs,
                      currentColumn: 'id',
                      referencedColumn: 'zaehler_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$ZaehlerTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $ZaehlerTable,
      ZaehlerZeile,
      $$ZaehlerTableFilterComposer,
      $$ZaehlerTableOrderingComposer,
      $$ZaehlerTableAnnotationComposer,
      $$ZaehlerTableCreateCompanionBuilder,
      $$ZaehlerTableUpdateCompanionBuilder,
      (ZaehlerZeile, $$ZaehlerTableReferences),
      ZaehlerZeile,
      PrefetchHooks Function({bool zaehlerstaendeRefs})
    >;
typedef $$ZaehlerstaendeTableCreateCompanionBuilder =
    ZaehlerstaendeCompanion Function({
      Value<int> id,
      required int zaehlerId,
      required DateTime datum,
      required double stand,
      Value<String> notiz,
    });
typedef $$ZaehlerstaendeTableUpdateCompanionBuilder =
    ZaehlerstaendeCompanion Function({
      Value<int> id,
      Value<int> zaehlerId,
      Value<DateTime> datum,
      Value<double> stand,
      Value<String> notiz,
    });

final class $$ZaehlerstaendeTableReferences
    extends
        BaseReferences<
          _$AppDatenbank,
          $ZaehlerstaendeTable,
          ZaehlerstandZeile
        > {
  $$ZaehlerstaendeTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ZaehlerTable _zaehlerIdTable(_$AppDatenbank db) =>
      db.zaehler.createAlias('zaehlerstaende__zaehler_id__zaehler__id');

  $$ZaehlerTableProcessedTableManager get zaehlerId {
    final $_column = $_itemColumn<int>('zaehler_id')!;

    final manager = $$ZaehlerTableTableManager(
      $_db,
      $_db.zaehler,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_zaehlerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ZaehlerstaendeTableFilterComposer
    extends Composer<_$AppDatenbank, $ZaehlerstaendeTable> {
  $$ZaehlerstaendeTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get datum =>
      $composableBuilder(
        column: $table.datum,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<double> get stand => $composableBuilder(
    column: $table.stand,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnFilters(column),
  );

  $$ZaehlerTableFilterComposer get zaehlerId {
    final $$ZaehlerTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.zaehlerId,
      referencedTable: $db.zaehler,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ZaehlerTableFilterComposer(
            $db: $db,
            $table: $db.zaehler,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ZaehlerstaendeTableOrderingComposer
    extends Composer<_$AppDatenbank, $ZaehlerstaendeTable> {
  $$ZaehlerstaendeTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get datum => $composableBuilder(
    column: $table.datum,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get stand => $composableBuilder(
    column: $table.stand,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnOrderings(column),
  );

  $$ZaehlerTableOrderingComposer get zaehlerId {
    final $$ZaehlerTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.zaehlerId,
      referencedTable: $db.zaehler,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ZaehlerTableOrderingComposer(
            $db: $db,
            $table: $db.zaehler,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ZaehlerstaendeTableAnnotationComposer
    extends Composer<_$AppDatenbank, $ZaehlerstaendeTable> {
  $$ZaehlerstaendeTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, String> get datum =>
      $composableBuilder(column: $table.datum, builder: (column) => column);

  GeneratedColumn<double> get stand =>
      $composableBuilder(column: $table.stand, builder: (column) => column);

  GeneratedColumn<String> get notiz =>
      $composableBuilder(column: $table.notiz, builder: (column) => column);

  $$ZaehlerTableAnnotationComposer get zaehlerId {
    final $$ZaehlerTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.zaehlerId,
      referencedTable: $db.zaehler,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ZaehlerTableAnnotationComposer(
            $db: $db,
            $table: $db.zaehler,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ZaehlerstaendeTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $ZaehlerstaendeTable,
          ZaehlerstandZeile,
          $$ZaehlerstaendeTableFilterComposer,
          $$ZaehlerstaendeTableOrderingComposer,
          $$ZaehlerstaendeTableAnnotationComposer,
          $$ZaehlerstaendeTableCreateCompanionBuilder,
          $$ZaehlerstaendeTableUpdateCompanionBuilder,
          (ZaehlerstandZeile, $$ZaehlerstaendeTableReferences),
          ZaehlerstandZeile,
          PrefetchHooks Function({bool zaehlerId})
        > {
  $$ZaehlerstaendeTableTableManager(
    _$AppDatenbank db,
    $ZaehlerstaendeTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ZaehlerstaendeTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ZaehlerstaendeTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ZaehlerstaendeTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> zaehlerId = const Value.absent(),
                Value<DateTime> datum = const Value.absent(),
                Value<double> stand = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => ZaehlerstaendeCompanion(
                id: id,
                zaehlerId: zaehlerId,
                datum: datum,
                stand: stand,
                notiz: notiz,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int zaehlerId,
                required DateTime datum,
                required double stand,
                Value<String> notiz = const Value.absent(),
              }) => ZaehlerstaendeCompanion.insert(
                id: id,
                zaehlerId: zaehlerId,
                datum: datum,
                stand: stand,
                notiz: notiz,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ZaehlerstaendeTable, ZaehlerstandZeile>(table),
                  $$ZaehlerstaendeTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({zaehlerId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (zaehlerId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.zaehlerId,
                        referencedTable: $$ZaehlerstaendeTableReferences
                            ._zaehlerIdTable(db),
                        referencedColumn: $$ZaehlerstaendeTableReferences
                            ._zaehlerIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ZaehlerstaendeTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $ZaehlerstaendeTable,
      ZaehlerstandZeile,
      $$ZaehlerstaendeTableFilterComposer,
      $$ZaehlerstaendeTableOrderingComposer,
      $$ZaehlerstaendeTableAnnotationComposer,
      $$ZaehlerstaendeTableCreateCompanionBuilder,
      $$ZaehlerstaendeTableUpdateCompanionBuilder,
      (ZaehlerstandZeile, $$ZaehlerstaendeTableReferences),
      ZaehlerstandZeile,
      PrefetchHooks Function({bool zaehlerId})
    >;
typedef $$NebenkosteneckdatenTableCreateCompanionBuilder =
    NebenkosteneckdatenCompanion Function({
      Value<int> id,
      Value<String> wohnform,
      Value<DateTime?> von,
      Value<DateTime?> bis,
      Value<DateTime?> erhaltenAm,
      Value<double> wohnflaeche,
      Value<double> wohnflaecheHaus,
      Value<int> personen,
      Value<int> personenHaus,
      Value<int> einheiten,
      Value<double> vorauszahlungMonat,
      Value<double> vergleichswert,
    });
typedef $$NebenkosteneckdatenTableUpdateCompanionBuilder =
    NebenkosteneckdatenCompanion Function({
      Value<int> id,
      Value<String> wohnform,
      Value<DateTime?> von,
      Value<DateTime?> bis,
      Value<DateTime?> erhaltenAm,
      Value<double> wohnflaeche,
      Value<double> wohnflaecheHaus,
      Value<int> personen,
      Value<int> personenHaus,
      Value<int> einheiten,
      Value<double> vorauszahlungMonat,
      Value<double> vergleichswert,
    });

class $$NebenkosteneckdatenTableFilterComposer
    extends Composer<_$AppDatenbank, $NebenkosteneckdatenTable> {
  $$NebenkosteneckdatenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get wohnform => $composableBuilder(
    column: $table.wohnform,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get von =>
      $composableBuilder(
        column: $table.von,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get bis =>
      $composableBuilder(
        column: $table.bis,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String> get erhaltenAm =>
      $composableBuilder(
        column: $table.erhaltenAm,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<double> get wohnflaeche => $composableBuilder(
    column: $table.wohnflaeche,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get wohnflaecheHaus => $composableBuilder(
    column: $table.wohnflaecheHaus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get personen => $composableBuilder(
    column: $table.personen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get personenHaus => $composableBuilder(
    column: $table.personenHaus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get einheiten => $composableBuilder(
    column: $table.einheiten,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get vorauszahlungMonat => $composableBuilder(
    column: $table.vorauszahlungMonat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get vergleichswert => $composableBuilder(
    column: $table.vergleichswert,
    builder: (column) => ColumnFilters(column),
  );
}

class $$NebenkosteneckdatenTableOrderingComposer
    extends Composer<_$AppDatenbank, $NebenkosteneckdatenTable> {
  $$NebenkosteneckdatenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get wohnform => $composableBuilder(
    column: $table.wohnform,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get von => $composableBuilder(
    column: $table.von,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bis => $composableBuilder(
    column: $table.bis,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get erhaltenAm => $composableBuilder(
    column: $table.erhaltenAm,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get wohnflaeche => $composableBuilder(
    column: $table.wohnflaeche,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get wohnflaecheHaus => $composableBuilder(
    column: $table.wohnflaecheHaus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get personen => $composableBuilder(
    column: $table.personen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get personenHaus => $composableBuilder(
    column: $table.personenHaus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get einheiten => $composableBuilder(
    column: $table.einheiten,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get vorauszahlungMonat => $composableBuilder(
    column: $table.vorauszahlungMonat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get vergleichswert => $composableBuilder(
    column: $table.vergleichswert,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$NebenkosteneckdatenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $NebenkosteneckdatenTable> {
  $$NebenkosteneckdatenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get wohnform =>
      $composableBuilder(column: $table.wohnform, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get von =>
      $composableBuilder(column: $table.von, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get bis =>
      $composableBuilder(column: $table.bis, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get erhaltenAm =>
      $composableBuilder(
        column: $table.erhaltenAm,
        builder: (column) => column,
      );

  GeneratedColumn<double> get wohnflaeche => $composableBuilder(
    column: $table.wohnflaeche,
    builder: (column) => column,
  );

  GeneratedColumn<double> get wohnflaecheHaus => $composableBuilder(
    column: $table.wohnflaecheHaus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get personen =>
      $composableBuilder(column: $table.personen, builder: (column) => column);

  GeneratedColumn<int> get personenHaus => $composableBuilder(
    column: $table.personenHaus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get einheiten =>
      $composableBuilder(column: $table.einheiten, builder: (column) => column);

  GeneratedColumn<double> get vorauszahlungMonat => $composableBuilder(
    column: $table.vorauszahlungMonat,
    builder: (column) => column,
  );

  GeneratedColumn<double> get vergleichswert => $composableBuilder(
    column: $table.vergleichswert,
    builder: (column) => column,
  );
}

class $$NebenkosteneckdatenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $NebenkosteneckdatenTable,
          NebenkosteneckdatenZeile,
          $$NebenkosteneckdatenTableFilterComposer,
          $$NebenkosteneckdatenTableOrderingComposer,
          $$NebenkosteneckdatenTableAnnotationComposer,
          $$NebenkosteneckdatenTableCreateCompanionBuilder,
          $$NebenkosteneckdatenTableUpdateCompanionBuilder,
          (
            NebenkosteneckdatenZeile,
            BaseReferences<
              _$AppDatenbank,
              $NebenkosteneckdatenTable,
              NebenkosteneckdatenZeile
            >,
          ),
          NebenkosteneckdatenZeile,
          PrefetchHooks Function()
        > {
  $$NebenkosteneckdatenTableTableManager(
    _$AppDatenbank db,
    $NebenkosteneckdatenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$NebenkosteneckdatenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$NebenkosteneckdatenTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$NebenkosteneckdatenTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> wohnform = const Value.absent(),
                Value<DateTime?> von = const Value.absent(),
                Value<DateTime?> bis = const Value.absent(),
                Value<DateTime?> erhaltenAm = const Value.absent(),
                Value<double> wohnflaeche = const Value.absent(),
                Value<double> wohnflaecheHaus = const Value.absent(),
                Value<int> personen = const Value.absent(),
                Value<int> personenHaus = const Value.absent(),
                Value<int> einheiten = const Value.absent(),
                Value<double> vorauszahlungMonat = const Value.absent(),
                Value<double> vergleichswert = const Value.absent(),
              }) => NebenkosteneckdatenCompanion(
                id: id,
                wohnform: wohnform,
                von: von,
                bis: bis,
                erhaltenAm: erhaltenAm,
                wohnflaeche: wohnflaeche,
                wohnflaecheHaus: wohnflaecheHaus,
                personen: personen,
                personenHaus: personenHaus,
                einheiten: einheiten,
                vorauszahlungMonat: vorauszahlungMonat,
                vergleichswert: vergleichswert,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> wohnform = const Value.absent(),
                Value<DateTime?> von = const Value.absent(),
                Value<DateTime?> bis = const Value.absent(),
                Value<DateTime?> erhaltenAm = const Value.absent(),
                Value<double> wohnflaeche = const Value.absent(),
                Value<double> wohnflaecheHaus = const Value.absent(),
                Value<int> personen = const Value.absent(),
                Value<int> personenHaus = const Value.absent(),
                Value<int> einheiten = const Value.absent(),
                Value<double> vorauszahlungMonat = const Value.absent(),
                Value<double> vergleichswert = const Value.absent(),
              }) => NebenkosteneckdatenCompanion.insert(
                id: id,
                wohnform: wohnform,
                von: von,
                bis: bis,
                erhaltenAm: erhaltenAm,
                wohnflaeche: wohnflaeche,
                wohnflaecheHaus: wohnflaecheHaus,
                personen: personen,
                personenHaus: personenHaus,
                einheiten: einheiten,
                vorauszahlungMonat: vorauszahlungMonat,
                vergleichswert: vergleichswert,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $NebenkosteneckdatenTable,
                    NebenkosteneckdatenZeile
                  >(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $NebenkosteneckdatenTable,
                    NebenkosteneckdatenZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$NebenkosteneckdatenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $NebenkosteneckdatenTable,
      NebenkosteneckdatenZeile,
      $$NebenkosteneckdatenTableFilterComposer,
      $$NebenkosteneckdatenTableOrderingComposer,
      $$NebenkosteneckdatenTableAnnotationComposer,
      $$NebenkosteneckdatenTableCreateCompanionBuilder,
      $$NebenkosteneckdatenTableUpdateCompanionBuilder,
      (
        NebenkosteneckdatenZeile,
        BaseReferences<
          _$AppDatenbank,
          $NebenkosteneckdatenTable,
          NebenkosteneckdatenZeile
        >,
      ),
      NebenkosteneckdatenZeile,
      PrefetchHooks Function()
    >;
typedef $$NebenkostenpositionenTableCreateCompanionBuilder =
    NebenkostenpositionenCompanion Function({
      Value<int> id,
      required String kostenart,
      Value<String> betrkv,
      Value<bool> umlagefaehig,
      required String schluessel,
      Value<double> kostenHaus,
      Value<double?> vorjahrAnteil,
      Value<String> art35a,
      Value<double> anteil35a,
    });
typedef $$NebenkostenpositionenTableUpdateCompanionBuilder =
    NebenkostenpositionenCompanion Function({
      Value<int> id,
      Value<String> kostenart,
      Value<String> betrkv,
      Value<bool> umlagefaehig,
      Value<String> schluessel,
      Value<double> kostenHaus,
      Value<double?> vorjahrAnteil,
      Value<String> art35a,
      Value<double> anteil35a,
    });

class $$NebenkostenpositionenTableFilterComposer
    extends Composer<_$AppDatenbank, $NebenkostenpositionenTable> {
  $$NebenkostenpositionenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kostenart => $composableBuilder(
    column: $table.kostenart,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get betrkv => $composableBuilder(
    column: $table.betrkv,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get umlagefaehig => $composableBuilder(
    column: $table.umlagefaehig,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get kostenHaus => $composableBuilder(
    column: $table.kostenHaus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get vorjahrAnteil => $composableBuilder(
    column: $table.vorjahrAnteil,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get art35a => $composableBuilder(
    column: $table.art35a,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get anteil35a => $composableBuilder(
    column: $table.anteil35a,
    builder: (column) => ColumnFilters(column),
  );
}

class $$NebenkostenpositionenTableOrderingComposer
    extends Composer<_$AppDatenbank, $NebenkostenpositionenTable> {
  $$NebenkostenpositionenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kostenart => $composableBuilder(
    column: $table.kostenart,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get betrkv => $composableBuilder(
    column: $table.betrkv,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get umlagefaehig => $composableBuilder(
    column: $table.umlagefaehig,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get kostenHaus => $composableBuilder(
    column: $table.kostenHaus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get vorjahrAnteil => $composableBuilder(
    column: $table.vorjahrAnteil,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get art35a => $composableBuilder(
    column: $table.art35a,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get anteil35a => $composableBuilder(
    column: $table.anteil35a,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$NebenkostenpositionenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $NebenkostenpositionenTable> {
  $$NebenkostenpositionenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get kostenart =>
      $composableBuilder(column: $table.kostenart, builder: (column) => column);

  GeneratedColumn<String> get betrkv =>
      $composableBuilder(column: $table.betrkv, builder: (column) => column);

  GeneratedColumn<bool> get umlagefaehig => $composableBuilder(
    column: $table.umlagefaehig,
    builder: (column) => column,
  );

  GeneratedColumn<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => column,
  );

  GeneratedColumn<double> get kostenHaus => $composableBuilder(
    column: $table.kostenHaus,
    builder: (column) => column,
  );

  GeneratedColumn<double> get vorjahrAnteil => $composableBuilder(
    column: $table.vorjahrAnteil,
    builder: (column) => column,
  );

  GeneratedColumn<String> get art35a =>
      $composableBuilder(column: $table.art35a, builder: (column) => column);

  GeneratedColumn<double> get anteil35a =>
      $composableBuilder(column: $table.anteil35a, builder: (column) => column);
}

class $$NebenkostenpositionenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $NebenkostenpositionenTable,
          NebenkostenpositionZeile,
          $$NebenkostenpositionenTableFilterComposer,
          $$NebenkostenpositionenTableOrderingComposer,
          $$NebenkostenpositionenTableAnnotationComposer,
          $$NebenkostenpositionenTableCreateCompanionBuilder,
          $$NebenkostenpositionenTableUpdateCompanionBuilder,
          (
            NebenkostenpositionZeile,
            BaseReferences<
              _$AppDatenbank,
              $NebenkostenpositionenTable,
              NebenkostenpositionZeile
            >,
          ),
          NebenkostenpositionZeile,
          PrefetchHooks Function()
        > {
  $$NebenkostenpositionenTableTableManager(
    _$AppDatenbank db,
    $NebenkostenpositionenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$NebenkostenpositionenTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$NebenkostenpositionenTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$NebenkostenpositionenTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> kostenart = const Value.absent(),
                Value<String> betrkv = const Value.absent(),
                Value<bool> umlagefaehig = const Value.absent(),
                Value<String> schluessel = const Value.absent(),
                Value<double> kostenHaus = const Value.absent(),
                Value<double?> vorjahrAnteil = const Value.absent(),
                Value<String> art35a = const Value.absent(),
                Value<double> anteil35a = const Value.absent(),
              }) => NebenkostenpositionenCompanion(
                id: id,
                kostenart: kostenart,
                betrkv: betrkv,
                umlagefaehig: umlagefaehig,
                schluessel: schluessel,
                kostenHaus: kostenHaus,
                vorjahrAnteil: vorjahrAnteil,
                art35a: art35a,
                anteil35a: anteil35a,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String kostenart,
                Value<String> betrkv = const Value.absent(),
                Value<bool> umlagefaehig = const Value.absent(),
                required String schluessel,
                Value<double> kostenHaus = const Value.absent(),
                Value<double?> vorjahrAnteil = const Value.absent(),
                Value<String> art35a = const Value.absent(),
                Value<double> anteil35a = const Value.absent(),
              }) => NebenkostenpositionenCompanion.insert(
                id: id,
                kostenart: kostenart,
                betrkv: betrkv,
                umlagefaehig: umlagefaehig,
                schluessel: schluessel,
                kostenHaus: kostenHaus,
                vorjahrAnteil: vorjahrAnteil,
                art35a: art35a,
                anteil35a: anteil35a,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $NebenkostenpositionenTable,
                    NebenkostenpositionZeile
                  >(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $NebenkostenpositionenTable,
                    NebenkostenpositionZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$NebenkostenpositionenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $NebenkostenpositionenTable,
      NebenkostenpositionZeile,
      $$NebenkostenpositionenTableFilterComposer,
      $$NebenkostenpositionenTableOrderingComposer,
      $$NebenkostenpositionenTableAnnotationComposer,
      $$NebenkostenpositionenTableCreateCompanionBuilder,
      $$NebenkostenpositionenTableUpdateCompanionBuilder,
      (
        NebenkostenpositionZeile,
        BaseReferences<
          _$AppDatenbank,
          $NebenkostenpositionenTable,
          NebenkostenpositionZeile
        >,
      ),
      NebenkostenpositionZeile,
      PrefetchHooks Function()
    >;
typedef $$BaufinanzierungenTableCreateCompanionBuilder =
    BaufinanzierungenCompanion Function({
      Value<int> id,
      Value<bool> aktiv,
      required double darlehen,
      required double sollzins,
      required double tilgung,
      required DateTime ersteRate,
      required int bindungJahre,
      Value<double> sondertilgung,
      Value<int> restlaufzeitJahre,
      Value<double> stressZins,
      Value<double> anschlussZins,
    });
typedef $$BaufinanzierungenTableUpdateCompanionBuilder =
    BaufinanzierungenCompanion Function({
      Value<int> id,
      Value<bool> aktiv,
      Value<double> darlehen,
      Value<double> sollzins,
      Value<double> tilgung,
      Value<DateTime> ersteRate,
      Value<int> bindungJahre,
      Value<double> sondertilgung,
      Value<int> restlaufzeitJahre,
      Value<double> stressZins,
      Value<double> anschlussZins,
    });

class $$BaufinanzierungenTableFilterComposer
    extends Composer<_$AppDatenbank, $BaufinanzierungenTable> {
  $$BaufinanzierungenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get aktiv => $composableBuilder(
    column: $table.aktiv,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get darlehen => $composableBuilder(
    column: $table.darlehen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get sollzins => $composableBuilder(
    column: $table.sollzins,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get tilgung => $composableBuilder(
    column: $table.tilgung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get ersteRate =>
      $composableBuilder(
        column: $table.ersteRate,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<int> get bindungJahre => $composableBuilder(
    column: $table.bindungJahre,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get sondertilgung => $composableBuilder(
    column: $table.sondertilgung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get restlaufzeitJahre => $composableBuilder(
    column: $table.restlaufzeitJahre,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get stressZins => $composableBuilder(
    column: $table.stressZins,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get anschlussZins => $composableBuilder(
    column: $table.anschlussZins,
    builder: (column) => ColumnFilters(column),
  );
}

class $$BaufinanzierungenTableOrderingComposer
    extends Composer<_$AppDatenbank, $BaufinanzierungenTable> {
  $$BaufinanzierungenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get aktiv => $composableBuilder(
    column: $table.aktiv,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get darlehen => $composableBuilder(
    column: $table.darlehen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get sollzins => $composableBuilder(
    column: $table.sollzins,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get tilgung => $composableBuilder(
    column: $table.tilgung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ersteRate => $composableBuilder(
    column: $table.ersteRate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bindungJahre => $composableBuilder(
    column: $table.bindungJahre,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get sondertilgung => $composableBuilder(
    column: $table.sondertilgung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get restlaufzeitJahre => $composableBuilder(
    column: $table.restlaufzeitJahre,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get stressZins => $composableBuilder(
    column: $table.stressZins,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get anschlussZins => $composableBuilder(
    column: $table.anschlussZins,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$BaufinanzierungenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $BaufinanzierungenTable> {
  $$BaufinanzierungenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<bool> get aktiv =>
      $composableBuilder(column: $table.aktiv, builder: (column) => column);

  GeneratedColumn<double> get darlehen =>
      $composableBuilder(column: $table.darlehen, builder: (column) => column);

  GeneratedColumn<double> get sollzins =>
      $composableBuilder(column: $table.sollzins, builder: (column) => column);

  GeneratedColumn<double> get tilgung =>
      $composableBuilder(column: $table.tilgung, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, String> get ersteRate =>
      $composableBuilder(column: $table.ersteRate, builder: (column) => column);

  GeneratedColumn<int> get bindungJahre => $composableBuilder(
    column: $table.bindungJahre,
    builder: (column) => column,
  );

  GeneratedColumn<double> get sondertilgung => $composableBuilder(
    column: $table.sondertilgung,
    builder: (column) => column,
  );

  GeneratedColumn<int> get restlaufzeitJahre => $composableBuilder(
    column: $table.restlaufzeitJahre,
    builder: (column) => column,
  );

  GeneratedColumn<double> get stressZins => $composableBuilder(
    column: $table.stressZins,
    builder: (column) => column,
  );

  GeneratedColumn<double> get anschlussZins => $composableBuilder(
    column: $table.anschlussZins,
    builder: (column) => column,
  );
}

class $$BaufinanzierungenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $BaufinanzierungenTable,
          BaufinanzierungZeile,
          $$BaufinanzierungenTableFilterComposer,
          $$BaufinanzierungenTableOrderingComposer,
          $$BaufinanzierungenTableAnnotationComposer,
          $$BaufinanzierungenTableCreateCompanionBuilder,
          $$BaufinanzierungenTableUpdateCompanionBuilder,
          (
            BaufinanzierungZeile,
            BaseReferences<
              _$AppDatenbank,
              $BaufinanzierungenTable,
              BaufinanzierungZeile
            >,
          ),
          BaufinanzierungZeile,
          PrefetchHooks Function()
        > {
  $$BaufinanzierungenTableTableManager(
    _$AppDatenbank db,
    $BaufinanzierungenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BaufinanzierungenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BaufinanzierungenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BaufinanzierungenTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<bool> aktiv = const Value.absent(),
                Value<double> darlehen = const Value.absent(),
                Value<double> sollzins = const Value.absent(),
                Value<double> tilgung = const Value.absent(),
                Value<DateTime> ersteRate = const Value.absent(),
                Value<int> bindungJahre = const Value.absent(),
                Value<double> sondertilgung = const Value.absent(),
                Value<int> restlaufzeitJahre = const Value.absent(),
                Value<double> stressZins = const Value.absent(),
                Value<double> anschlussZins = const Value.absent(),
              }) => BaufinanzierungenCompanion(
                id: id,
                aktiv: aktiv,
                darlehen: darlehen,
                sollzins: sollzins,
                tilgung: tilgung,
                ersteRate: ersteRate,
                bindungJahre: bindungJahre,
                sondertilgung: sondertilgung,
                restlaufzeitJahre: restlaufzeitJahre,
                stressZins: stressZins,
                anschlussZins: anschlussZins,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<bool> aktiv = const Value.absent(),
                required double darlehen,
                required double sollzins,
                required double tilgung,
                required DateTime ersteRate,
                required int bindungJahre,
                Value<double> sondertilgung = const Value.absent(),
                Value<int> restlaufzeitJahre = const Value.absent(),
                Value<double> stressZins = const Value.absent(),
                Value<double> anschlussZins = const Value.absent(),
              }) => BaufinanzierungenCompanion.insert(
                id: id,
                aktiv: aktiv,
                darlehen: darlehen,
                sollzins: sollzins,
                tilgung: tilgung,
                ersteRate: ersteRate,
                bindungJahre: bindungJahre,
                sondertilgung: sondertilgung,
                restlaufzeitJahre: restlaufzeitJahre,
                stressZins: stressZins,
                anschlussZins: anschlussZins,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BaufinanzierungenTable, BaufinanzierungZeile>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatenbank,
                    $BaufinanzierungenTable,
                    BaufinanzierungZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$BaufinanzierungenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $BaufinanzierungenTable,
      BaufinanzierungZeile,
      $$BaufinanzierungenTableFilterComposer,
      $$BaufinanzierungenTableOrderingComposer,
      $$BaufinanzierungenTableAnnotationComposer,
      $$BaufinanzierungenTableCreateCompanionBuilder,
      $$BaufinanzierungenTableUpdateCompanionBuilder,
      (
        BaufinanzierungZeile,
        BaseReferences<
          _$AppDatenbank,
          $BaufinanzierungenTable,
          BaufinanzierungZeile
        >,
      ),
      BaufinanzierungZeile,
      PrefetchHooks Function()
    >;
typedef $$JahreTableCreateCompanionBuilder = JahreCompanion Function({
  Value<int> jahr,
  required double einnahmen,
  required double ausgaben,
  required double gesamtvermoegen,
  required double schulden,
  Value<double?> steuerErgebnis,
  Value<double?> nebenkostenErgebnis,
  Value<double> zinskosten,
  Value<String> notiz,
});
typedef $$JahreTableUpdateCompanionBuilder = JahreCompanion Function({
  Value<int> jahr,
  Value<double> einnahmen,
  Value<double> ausgaben,
  Value<double> gesamtvermoegen,
  Value<double> schulden,
  Value<double?> steuerErgebnis,
  Value<double?> nebenkostenErgebnis,
  Value<double> zinskosten,
  Value<String> notiz,
});

class $$JahreTableFilterComposer extends Composer<_$AppDatenbank, $JahreTable> {
  $$JahreTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get jahr => $composableBuilder(
    column: $table.jahr,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get einnahmen => $composableBuilder(
    column: $table.einnahmen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get ausgaben => $composableBuilder(
    column: $table.ausgaben,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get gesamtvermoegen => $composableBuilder(
    column: $table.gesamtvermoegen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get schulden => $composableBuilder(
    column: $table.schulden,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get steuerErgebnis => $composableBuilder(
    column: $table.steuerErgebnis,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get nebenkostenErgebnis => $composableBuilder(
    column: $table.nebenkostenErgebnis,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get zinskosten => $composableBuilder(
    column: $table.zinskosten,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnFilters(column),
  );
}

class $$JahreTableOrderingComposer
    extends Composer<_$AppDatenbank, $JahreTable> {
  $$JahreTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get jahr => $composableBuilder(
    column: $table.jahr,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get einnahmen => $composableBuilder(
    column: $table.einnahmen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get ausgaben => $composableBuilder(
    column: $table.ausgaben,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get gesamtvermoegen => $composableBuilder(
    column: $table.gesamtvermoegen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get schulden => $composableBuilder(
    column: $table.schulden,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get steuerErgebnis => $composableBuilder(
    column: $table.steuerErgebnis,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get nebenkostenErgebnis => $composableBuilder(
    column: $table.nebenkostenErgebnis,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get zinskosten => $composableBuilder(
    column: $table.zinskosten,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$JahreTableAnnotationComposer
    extends Composer<_$AppDatenbank, $JahreTable> {
  $$JahreTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get jahr =>
      $composableBuilder(column: $table.jahr, builder: (column) => column);

  GeneratedColumn<double> get einnahmen =>
      $composableBuilder(column: $table.einnahmen, builder: (column) => column);

  GeneratedColumn<double> get ausgaben =>
      $composableBuilder(column: $table.ausgaben, builder: (column) => column);

  GeneratedColumn<double> get gesamtvermoegen => $composableBuilder(
    column: $table.gesamtvermoegen,
    builder: (column) => column,
  );

  GeneratedColumn<double> get schulden =>
      $composableBuilder(column: $table.schulden, builder: (column) => column);

  GeneratedColumn<double> get steuerErgebnis => $composableBuilder(
    column: $table.steuerErgebnis,
    builder: (column) => column,
  );

  GeneratedColumn<double> get nebenkostenErgebnis => $composableBuilder(
    column: $table.nebenkostenErgebnis,
    builder: (column) => column,
  );

  GeneratedColumn<double> get zinskosten => $composableBuilder(
    column: $table.zinskosten,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notiz =>
      $composableBuilder(column: $table.notiz, builder: (column) => column);
}

class $$JahreTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $JahreTable,
          JahrZeile,
          $$JahreTableFilterComposer,
          $$JahreTableOrderingComposer,
          $$JahreTableAnnotationComposer,
          $$JahreTableCreateCompanionBuilder,
          $$JahreTableUpdateCompanionBuilder,
          (JahrZeile, BaseReferences<_$AppDatenbank, $JahreTable, JahrZeile>),
          JahrZeile,
          PrefetchHooks Function()
        > {
  $$JahreTableTableManager(_$AppDatenbank db, $JahreTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$JahreTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$JahreTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$JahreTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> jahr = const Value.absent(),
                Value<double> einnahmen = const Value.absent(),
                Value<double> ausgaben = const Value.absent(),
                Value<double> gesamtvermoegen = const Value.absent(),
                Value<double> schulden = const Value.absent(),
                Value<double?> steuerErgebnis = const Value.absent(),
                Value<double?> nebenkostenErgebnis = const Value.absent(),
                Value<double> zinskosten = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => JahreCompanion(
                jahr: jahr,
                einnahmen: einnahmen,
                ausgaben: ausgaben,
                gesamtvermoegen: gesamtvermoegen,
                schulden: schulden,
                steuerErgebnis: steuerErgebnis,
                nebenkostenErgebnis: nebenkostenErgebnis,
                zinskosten: zinskosten,
                notiz: notiz,
              ),
          createCompanionCallback:
              ({
                Value<int> jahr = const Value.absent(),
                required double einnahmen,
                required double ausgaben,
                required double gesamtvermoegen,
                required double schulden,
                Value<double?> steuerErgebnis = const Value.absent(),
                Value<double?> nebenkostenErgebnis = const Value.absent(),
                Value<double> zinskosten = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => JahreCompanion.insert(
                jahr: jahr,
                einnahmen: einnahmen,
                ausgaben: ausgaben,
                gesamtvermoegen: gesamtvermoegen,
                schulden: schulden,
                steuerErgebnis: steuerErgebnis,
                nebenkostenErgebnis: nebenkostenErgebnis,
                zinskosten: zinskosten,
                notiz: notiz,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$JahreTable, JahrZeile>(table),
                  BaseReferences<_$AppDatenbank, $JahreTable, JahrZeile>(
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

typedef $$JahreTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $JahreTable,
      JahrZeile,
      $$JahreTableFilterComposer,
      $$JahreTableOrderingComposer,
      $$JahreTableAnnotationComposer,
      $$JahreTableCreateCompanionBuilder,
      $$JahreTableUpdateCompanionBuilder,
      (JahrZeile, BaseReferences<_$AppDatenbank, $JahreTable, JahrZeile>),
      JahrZeile,
      PrefetchHooks Function()
    >;
typedef $$ErledigteAufgabenTableCreateCompanionBuilder =
    ErledigteAufgabenCompanion Function({
      required String schluessel,
      Value<int> rowid,
    });
typedef $$ErledigteAufgabenTableUpdateCompanionBuilder =
    ErledigteAufgabenCompanion Function({
      Value<String> schluessel,
      Value<int> rowid,
    });

class $$ErledigteAufgabenTableFilterComposer
    extends Composer<_$AppDatenbank, $ErledigteAufgabenTable> {
  $$ErledigteAufgabenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ErledigteAufgabenTableOrderingComposer
    extends Composer<_$AppDatenbank, $ErledigteAufgabenTable> {
  $$ErledigteAufgabenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ErledigteAufgabenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $ErledigteAufgabenTable> {
  $$ErledigteAufgabenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => column,
  );
}

class $$ErledigteAufgabenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $ErledigteAufgabenTable,
          ErledigteAufgabeZeile,
          $$ErledigteAufgabenTableFilterComposer,
          $$ErledigteAufgabenTableOrderingComposer,
          $$ErledigteAufgabenTableAnnotationComposer,
          $$ErledigteAufgabenTableCreateCompanionBuilder,
          $$ErledigteAufgabenTableUpdateCompanionBuilder,
          (
            ErledigteAufgabeZeile,
            BaseReferences<
              _$AppDatenbank,
              $ErledigteAufgabenTable,
              ErledigteAufgabeZeile
            >,
          ),
          ErledigteAufgabeZeile,
          PrefetchHooks Function()
        > {
  $$ErledigteAufgabenTableTableManager(
    _$AppDatenbank db,
    $ErledigteAufgabenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ErledigteAufgabenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ErledigteAufgabenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ErledigteAufgabenTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> schluessel = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ErledigteAufgabenCompanion(
                schluessel: schluessel,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String schluessel,
                Value<int> rowid = const Value.absent(),
              }) => ErledigteAufgabenCompanion.insert(
                schluessel: schluessel,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ErledigteAufgabenTable, ErledigteAufgabeZeile>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatenbank,
                    $ErledigteAufgabenTable,
                    ErledigteAufgabeZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ErledigteAufgabenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $ErledigteAufgabenTable,
      ErledigteAufgabeZeile,
      $$ErledigteAufgabenTableFilterComposer,
      $$ErledigteAufgabenTableOrderingComposer,
      $$ErledigteAufgabenTableAnnotationComposer,
      $$ErledigteAufgabenTableCreateCompanionBuilder,
      $$ErledigteAufgabenTableUpdateCompanionBuilder,
      (
        ErledigteAufgabeZeile,
        BaseReferences<
          _$AppDatenbank,
          $ErledigteAufgabenTable,
          ErledigteAufgabeZeile
        >,
      ),
      ErledigteAufgabeZeile,
      PrefetchHooks Function()
    >;
typedef $$SteuerbelegeTableCreateCompanionBuilder =
    SteuerbelegeCompanion Function({
      Value<int> id,
      required DateTime datum,
      required String beschreibung,
      required String steuerkategorie,
      Value<String> person,
      required double betrag,
      Value<double> erstattung,
      Value<bool> belegVorhanden,
      Value<String> notiz,
    });
typedef $$SteuerbelegeTableUpdateCompanionBuilder =
    SteuerbelegeCompanion Function({
      Value<int> id,
      Value<DateTime> datum,
      Value<String> beschreibung,
      Value<String> steuerkategorie,
      Value<String> person,
      Value<double> betrag,
      Value<double> erstattung,
      Value<bool> belegVorhanden,
      Value<String> notiz,
    });

class $$SteuerbelegeTableFilterComposer
    extends Composer<_$AppDatenbank, $SteuerbelegeTable> {
  $$SteuerbelegeTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get datum =>
      $composableBuilder(
        column: $table.datum,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get beschreibung => $composableBuilder(
    column: $table.beschreibung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get steuerkategorie => $composableBuilder(
    column: $table.steuerkategorie,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get erstattung => $composableBuilder(
    column: $table.erstattung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get belegVorhanden => $composableBuilder(
    column: $table.belegVorhanden,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SteuerbelegeTableOrderingComposer
    extends Composer<_$AppDatenbank, $SteuerbelegeTable> {
  $$SteuerbelegeTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get datum => $composableBuilder(
    column: $table.datum,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get beschreibung => $composableBuilder(
    column: $table.beschreibung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get steuerkategorie => $composableBuilder(
    column: $table.steuerkategorie,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get erstattung => $composableBuilder(
    column: $table.erstattung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get belegVorhanden => $composableBuilder(
    column: $table.belegVorhanden,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notiz => $composableBuilder(
    column: $table.notiz,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SteuerbelegeTableAnnotationComposer
    extends Composer<_$AppDatenbank, $SteuerbelegeTable> {
  $$SteuerbelegeTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, String> get datum =>
      $composableBuilder(column: $table.datum, builder: (column) => column);

  GeneratedColumn<String> get beschreibung => $composableBuilder(
    column: $table.beschreibung,
    builder: (column) => column,
  );

  GeneratedColumn<String> get steuerkategorie => $composableBuilder(
    column: $table.steuerkategorie,
    builder: (column) => column,
  );

  GeneratedColumn<String> get person =>
      $composableBuilder(column: $table.person, builder: (column) => column);

  GeneratedColumn<double> get betrag =>
      $composableBuilder(column: $table.betrag, builder: (column) => column);

  GeneratedColumn<double> get erstattung => $composableBuilder(
    column: $table.erstattung,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get belegVorhanden => $composableBuilder(
    column: $table.belegVorhanden,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notiz =>
      $composableBuilder(column: $table.notiz, builder: (column) => column);
}

class $$SteuerbelegeTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $SteuerbelegeTable,
          SteuerbelegZeile,
          $$SteuerbelegeTableFilterComposer,
          $$SteuerbelegeTableOrderingComposer,
          $$SteuerbelegeTableAnnotationComposer,
          $$SteuerbelegeTableCreateCompanionBuilder,
          $$SteuerbelegeTableUpdateCompanionBuilder,
          (
            SteuerbelegZeile,
            BaseReferences<
              _$AppDatenbank,
              $SteuerbelegeTable,
              SteuerbelegZeile
            >,
          ),
          SteuerbelegZeile,
          PrefetchHooks Function()
        > {
  $$SteuerbelegeTableTableManager(_$AppDatenbank db, $SteuerbelegeTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SteuerbelegeTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SteuerbelegeTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SteuerbelegeTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<DateTime> datum = const Value.absent(),
                Value<String> beschreibung = const Value.absent(),
                Value<String> steuerkategorie = const Value.absent(),
                Value<String> person = const Value.absent(),
                Value<double> betrag = const Value.absent(),
                Value<double> erstattung = const Value.absent(),
                Value<bool> belegVorhanden = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => SteuerbelegeCompanion(
                id: id,
                datum: datum,
                beschreibung: beschreibung,
                steuerkategorie: steuerkategorie,
                person: person,
                betrag: betrag,
                erstattung: erstattung,
                belegVorhanden: belegVorhanden,
                notiz: notiz,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required DateTime datum,
                required String beschreibung,
                required String steuerkategorie,
                Value<String> person = const Value.absent(),
                required double betrag,
                Value<double> erstattung = const Value.absent(),
                Value<bool> belegVorhanden = const Value.absent(),
                Value<String> notiz = const Value.absent(),
              }) => SteuerbelegeCompanion.insert(
                id: id,
                datum: datum,
                beschreibung: beschreibung,
                steuerkategorie: steuerkategorie,
                person: person,
                betrag: betrag,
                erstattung: erstattung,
                belegVorhanden: belegVorhanden,
                notiz: notiz,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SteuerbelegeTable, SteuerbelegZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $SteuerbelegeTable,
                    SteuerbelegZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SteuerbelegeTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $SteuerbelegeTable,
      SteuerbelegZeile,
      $$SteuerbelegeTableFilterComposer,
      $$SteuerbelegeTableOrderingComposer,
      $$SteuerbelegeTableAnnotationComposer,
      $$SteuerbelegeTableCreateCompanionBuilder,
      $$SteuerbelegeTableUpdateCompanionBuilder,
      (
        SteuerbelegZeile,
        BaseReferences<_$AppDatenbank, $SteuerbelegeTable, SteuerbelegZeile>,
      ),
      SteuerbelegZeile,
      PrefetchHooks Function()
    >;
typedef $$SteuerangabenTableCreateCompanionBuilder =
    SteuerangabenCompanion Function({
      required int steuerjahr,
      required String person,
      Value<double> bruttolohn,
      Value<double> lohnsteuer,
      Value<double> solidaritaetszuschlag,
      Value<double> kirchensteuer,
      Value<double> rvArbeitnehmer,
      Value<double> rvArbeitgeber,
      Value<double> krankenversicherung,
      Value<double> pflegeversicherung,
      Value<double> arbeitslosenversicherung,
      Value<double> entfernungKm,
      Value<int> arbeitstage,
      Value<int> homeofficeTage,
      Value<int> rowid,
    });
typedef $$SteuerangabenTableUpdateCompanionBuilder =
    SteuerangabenCompanion Function({
      Value<int> steuerjahr,
      Value<String> person,
      Value<double> bruttolohn,
      Value<double> lohnsteuer,
      Value<double> solidaritaetszuschlag,
      Value<double> kirchensteuer,
      Value<double> rvArbeitnehmer,
      Value<double> rvArbeitgeber,
      Value<double> krankenversicherung,
      Value<double> pflegeversicherung,
      Value<double> arbeitslosenversicherung,
      Value<double> entfernungKm,
      Value<int> arbeitstage,
      Value<int> homeofficeTage,
      Value<int> rowid,
    });

class $$SteuerangabenTableFilterComposer
    extends Composer<_$AppDatenbank, $SteuerangabenTable> {
  $$SteuerangabenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get steuerjahr => $composableBuilder(
    column: $table.steuerjahr,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get bruttolohn => $composableBuilder(
    column: $table.bruttolohn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get lohnsteuer => $composableBuilder(
    column: $table.lohnsteuer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get solidaritaetszuschlag => $composableBuilder(
    column: $table.solidaritaetszuschlag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get kirchensteuer => $composableBuilder(
    column: $table.kirchensteuer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get rvArbeitnehmer => $composableBuilder(
    column: $table.rvArbeitnehmer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get rvArbeitgeber => $composableBuilder(
    column: $table.rvArbeitgeber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get krankenversicherung => $composableBuilder(
    column: $table.krankenversicherung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get pflegeversicherung => $composableBuilder(
    column: $table.pflegeversicherung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get arbeitslosenversicherung => $composableBuilder(
    column: $table.arbeitslosenversicherung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get entfernungKm => $composableBuilder(
    column: $table.entfernungKm,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get arbeitstage => $composableBuilder(
    column: $table.arbeitstage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get homeofficeTage => $composableBuilder(
    column: $table.homeofficeTage,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SteuerangabenTableOrderingComposer
    extends Composer<_$AppDatenbank, $SteuerangabenTable> {
  $$SteuerangabenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get steuerjahr => $composableBuilder(
    column: $table.steuerjahr,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get bruttolohn => $composableBuilder(
    column: $table.bruttolohn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get lohnsteuer => $composableBuilder(
    column: $table.lohnsteuer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get solidaritaetszuschlag => $composableBuilder(
    column: $table.solidaritaetszuschlag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get kirchensteuer => $composableBuilder(
    column: $table.kirchensteuer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get rvArbeitnehmer => $composableBuilder(
    column: $table.rvArbeitnehmer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get rvArbeitgeber => $composableBuilder(
    column: $table.rvArbeitgeber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get krankenversicherung => $composableBuilder(
    column: $table.krankenversicherung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get pflegeversicherung => $composableBuilder(
    column: $table.pflegeversicherung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get arbeitslosenversicherung => $composableBuilder(
    column: $table.arbeitslosenversicherung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get entfernungKm => $composableBuilder(
    column: $table.entfernungKm,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get arbeitstage => $composableBuilder(
    column: $table.arbeitstage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get homeofficeTage => $composableBuilder(
    column: $table.homeofficeTage,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SteuerangabenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $SteuerangabenTable> {
  $$SteuerangabenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get steuerjahr => $composableBuilder(
    column: $table.steuerjahr,
    builder: (column) => column,
  );

  GeneratedColumn<String> get person =>
      $composableBuilder(column: $table.person, builder: (column) => column);

  GeneratedColumn<double> get bruttolohn => $composableBuilder(
    column: $table.bruttolohn,
    builder: (column) => column,
  );

  GeneratedColumn<double> get lohnsteuer => $composableBuilder(
    column: $table.lohnsteuer,
    builder: (column) => column,
  );

  GeneratedColumn<double> get solidaritaetszuschlag => $composableBuilder(
    column: $table.solidaritaetszuschlag,
    builder: (column) => column,
  );

  GeneratedColumn<double> get kirchensteuer => $composableBuilder(
    column: $table.kirchensteuer,
    builder: (column) => column,
  );

  GeneratedColumn<double> get rvArbeitnehmer => $composableBuilder(
    column: $table.rvArbeitnehmer,
    builder: (column) => column,
  );

  GeneratedColumn<double> get rvArbeitgeber => $composableBuilder(
    column: $table.rvArbeitgeber,
    builder: (column) => column,
  );

  GeneratedColumn<double> get krankenversicherung => $composableBuilder(
    column: $table.krankenversicherung,
    builder: (column) => column,
  );

  GeneratedColumn<double> get pflegeversicherung => $composableBuilder(
    column: $table.pflegeversicherung,
    builder: (column) => column,
  );

  GeneratedColumn<double> get arbeitslosenversicherung => $composableBuilder(
    column: $table.arbeitslosenversicherung,
    builder: (column) => column,
  );

  GeneratedColumn<double> get entfernungKm => $composableBuilder(
    column: $table.entfernungKm,
    builder: (column) => column,
  );

  GeneratedColumn<int> get arbeitstage => $composableBuilder(
    column: $table.arbeitstage,
    builder: (column) => column,
  );

  GeneratedColumn<int> get homeofficeTage => $composableBuilder(
    column: $table.homeofficeTage,
    builder: (column) => column,
  );
}

class $$SteuerangabenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $SteuerangabenTable,
          SteuerangabenZeile,
          $$SteuerangabenTableFilterComposer,
          $$SteuerangabenTableOrderingComposer,
          $$SteuerangabenTableAnnotationComposer,
          $$SteuerangabenTableCreateCompanionBuilder,
          $$SteuerangabenTableUpdateCompanionBuilder,
          (
            SteuerangabenZeile,
            BaseReferences<
              _$AppDatenbank,
              $SteuerangabenTable,
              SteuerangabenZeile
            >,
          ),
          SteuerangabenZeile,
          PrefetchHooks Function()
        > {
  $$SteuerangabenTableTableManager(_$AppDatenbank db, $SteuerangabenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SteuerangabenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SteuerangabenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SteuerangabenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> steuerjahr = const Value.absent(),
                Value<String> person = const Value.absent(),
                Value<double> bruttolohn = const Value.absent(),
                Value<double> lohnsteuer = const Value.absent(),
                Value<double> solidaritaetszuschlag = const Value.absent(),
                Value<double> kirchensteuer = const Value.absent(),
                Value<double> rvArbeitnehmer = const Value.absent(),
                Value<double> rvArbeitgeber = const Value.absent(),
                Value<double> krankenversicherung = const Value.absent(),
                Value<double> pflegeversicherung = const Value.absent(),
                Value<double> arbeitslosenversicherung = const Value.absent(),
                Value<double> entfernungKm = const Value.absent(),
                Value<int> arbeitstage = const Value.absent(),
                Value<int> homeofficeTage = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SteuerangabenCompanion(
                steuerjahr: steuerjahr,
                person: person,
                bruttolohn: bruttolohn,
                lohnsteuer: lohnsteuer,
                solidaritaetszuschlag: solidaritaetszuschlag,
                kirchensteuer: kirchensteuer,
                rvArbeitnehmer: rvArbeitnehmer,
                rvArbeitgeber: rvArbeitgeber,
                krankenversicherung: krankenversicherung,
                pflegeversicherung: pflegeversicherung,
                arbeitslosenversicherung: arbeitslosenversicherung,
                entfernungKm: entfernungKm,
                arbeitstage: arbeitstage,
                homeofficeTage: homeofficeTage,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int steuerjahr,
                required String person,
                Value<double> bruttolohn = const Value.absent(),
                Value<double> lohnsteuer = const Value.absent(),
                Value<double> solidaritaetszuschlag = const Value.absent(),
                Value<double> kirchensteuer = const Value.absent(),
                Value<double> rvArbeitnehmer = const Value.absent(),
                Value<double> rvArbeitgeber = const Value.absent(),
                Value<double> krankenversicherung = const Value.absent(),
                Value<double> pflegeversicherung = const Value.absent(),
                Value<double> arbeitslosenversicherung = const Value.absent(),
                Value<double> entfernungKm = const Value.absent(),
                Value<int> arbeitstage = const Value.absent(),
                Value<int> homeofficeTage = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SteuerangabenCompanion.insert(
                steuerjahr: steuerjahr,
                person: person,
                bruttolohn: bruttolohn,
                lohnsteuer: lohnsteuer,
                solidaritaetszuschlag: solidaritaetszuschlag,
                kirchensteuer: kirchensteuer,
                rvArbeitnehmer: rvArbeitnehmer,
                rvArbeitgeber: rvArbeitgeber,
                krankenversicherung: krankenversicherung,
                pflegeversicherung: pflegeversicherung,
                arbeitslosenversicherung: arbeitslosenversicherung,
                entfernungKm: entfernungKm,
                arbeitstage: arbeitstage,
                homeofficeTage: homeofficeTage,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SteuerangabenTable, SteuerangabenZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $SteuerangabenTable,
                    SteuerangabenZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SteuerangabenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $SteuerangabenTable,
      SteuerangabenZeile,
      $$SteuerangabenTableFilterComposer,
      $$SteuerangabenTableOrderingComposer,
      $$SteuerangabenTableAnnotationComposer,
      $$SteuerangabenTableCreateCompanionBuilder,
      $$SteuerangabenTableUpdateCompanionBuilder,
      (
        SteuerangabenZeile,
        BaseReferences<_$AppDatenbank, $SteuerangabenTable, SteuerangabenZeile>,
      ),
      SteuerangabenZeile,
      PrefetchHooks Function()
    >;
typedef $$SteuerjahreTableCreateCompanionBuilder =
    SteuerjahreCompanion Function({
      Value<int> steuerjahr,
      Value<double?> kapitalertraege,
      Value<double> kapitalertragsteuer,
    });
typedef $$SteuerjahreTableUpdateCompanionBuilder =
    SteuerjahreCompanion Function({
      Value<int> steuerjahr,
      Value<double?> kapitalertraege,
      Value<double> kapitalertragsteuer,
    });

class $$SteuerjahreTableFilterComposer
    extends Composer<_$AppDatenbank, $SteuerjahreTable> {
  $$SteuerjahreTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get steuerjahr => $composableBuilder(
    column: $table.steuerjahr,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get kapitalertraege => $composableBuilder(
    column: $table.kapitalertraege,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get kapitalertragsteuer => $composableBuilder(
    column: $table.kapitalertragsteuer,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SteuerjahreTableOrderingComposer
    extends Composer<_$AppDatenbank, $SteuerjahreTable> {
  $$SteuerjahreTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get steuerjahr => $composableBuilder(
    column: $table.steuerjahr,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get kapitalertraege => $composableBuilder(
    column: $table.kapitalertraege,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get kapitalertragsteuer => $composableBuilder(
    column: $table.kapitalertragsteuer,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SteuerjahreTableAnnotationComposer
    extends Composer<_$AppDatenbank, $SteuerjahreTable> {
  $$SteuerjahreTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get steuerjahr => $composableBuilder(
    column: $table.steuerjahr,
    builder: (column) => column,
  );

  GeneratedColumn<double> get kapitalertraege => $composableBuilder(
    column: $table.kapitalertraege,
    builder: (column) => column,
  );

  GeneratedColumn<double> get kapitalertragsteuer => $composableBuilder(
    column: $table.kapitalertragsteuer,
    builder: (column) => column,
  );
}

class $$SteuerjahreTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $SteuerjahreTable,
          SteuerjahrZeile,
          $$SteuerjahreTableFilterComposer,
          $$SteuerjahreTableOrderingComposer,
          $$SteuerjahreTableAnnotationComposer,
          $$SteuerjahreTableCreateCompanionBuilder,
          $$SteuerjahreTableUpdateCompanionBuilder,
          (
            SteuerjahrZeile,
            BaseReferences<_$AppDatenbank, $SteuerjahreTable, SteuerjahrZeile>,
          ),
          SteuerjahrZeile,
          PrefetchHooks Function()
        > {
  $$SteuerjahreTableTableManager(_$AppDatenbank db, $SteuerjahreTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SteuerjahreTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SteuerjahreTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SteuerjahreTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> steuerjahr = const Value.absent(),
                Value<double?> kapitalertraege = const Value.absent(),
                Value<double> kapitalertragsteuer = const Value.absent(),
              }) => SteuerjahreCompanion(
                steuerjahr: steuerjahr,
                kapitalertraege: kapitalertraege,
                kapitalertragsteuer: kapitalertragsteuer,
              ),
          createCompanionCallback:
              ({
                Value<int> steuerjahr = const Value.absent(),
                Value<double?> kapitalertraege = const Value.absent(),
                Value<double> kapitalertragsteuer = const Value.absent(),
              }) => SteuerjahreCompanion.insert(
                steuerjahr: steuerjahr,
                kapitalertraege: kapitalertraege,
                kapitalertragsteuer: kapitalertragsteuer,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SteuerjahreTable, SteuerjahrZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $SteuerjahreTable,
                    SteuerjahrZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SteuerjahreTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $SteuerjahreTable,
      SteuerjahrZeile,
      $$SteuerjahreTableFilterComposer,
      $$SteuerjahreTableOrderingComposer,
      $$SteuerjahreTableAnnotationComposer,
      $$SteuerjahreTableCreateCompanionBuilder,
      $$SteuerjahreTableUpdateCompanionBuilder,
      (
        SteuerjahrZeile,
        BaseReferences<_$AppDatenbank, $SteuerjahreTable, SteuerjahrZeile>,
      ),
      SteuerjahrZeile,
      PrefetchHooks Function()
    >;
typedef $$RentenangabenTableCreateCompanionBuilder =
    RentenangabenCompanion Function({
      required String person,
      Value<DateTime?> rentenbeginn,
      Value<double> gesetzlicheRente,
      Value<double> betriebsrente,
      Value<double> privateRente,
      Value<double?> rentenfreibetrag,
      Value<double> ertragsanteil,
      Value<double> wunscheinkommen,
      Value<int> rentendauerJahre,
      Value<double> rendite,
      Value<double> angespart,
      Value<int> rowid,
    });
typedef $$RentenangabenTableUpdateCompanionBuilder =
    RentenangabenCompanion Function({
      Value<String> person,
      Value<DateTime?> rentenbeginn,
      Value<double> gesetzlicheRente,
      Value<double> betriebsrente,
      Value<double> privateRente,
      Value<double?> rentenfreibetrag,
      Value<double> ertragsanteil,
      Value<double> wunscheinkommen,
      Value<int> rentendauerJahre,
      Value<double> rendite,
      Value<double> angespart,
      Value<int> rowid,
    });

class $$RentenangabenTableFilterComposer
    extends Composer<_$AppDatenbank, $RentenangabenTable> {
  $$RentenangabenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String>
  get rentenbeginn => $composableBuilder(
    column: $table.rentenbeginn,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<double> get gesetzlicheRente => $composableBuilder(
    column: $table.gesetzlicheRente,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betriebsrente => $composableBuilder(
    column: $table.betriebsrente,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get privateRente => $composableBuilder(
    column: $table.privateRente,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get rentenfreibetrag => $composableBuilder(
    column: $table.rentenfreibetrag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get ertragsanteil => $composableBuilder(
    column: $table.ertragsanteil,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get wunscheinkommen => $composableBuilder(
    column: $table.wunscheinkommen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get rentendauerJahre => $composableBuilder(
    column: $table.rentendauerJahre,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get rendite => $composableBuilder(
    column: $table.rendite,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get angespart => $composableBuilder(
    column: $table.angespart,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RentenangabenTableOrderingComposer
    extends Composer<_$AppDatenbank, $RentenangabenTable> {
  $$RentenangabenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rentenbeginn => $composableBuilder(
    column: $table.rentenbeginn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get gesetzlicheRente => $composableBuilder(
    column: $table.gesetzlicheRente,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betriebsrente => $composableBuilder(
    column: $table.betriebsrente,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get privateRente => $composableBuilder(
    column: $table.privateRente,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get rentenfreibetrag => $composableBuilder(
    column: $table.rentenfreibetrag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get ertragsanteil => $composableBuilder(
    column: $table.ertragsanteil,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get wunscheinkommen => $composableBuilder(
    column: $table.wunscheinkommen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get rentendauerJahre => $composableBuilder(
    column: $table.rentendauerJahre,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get rendite => $composableBuilder(
    column: $table.rendite,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get angespart => $composableBuilder(
    column: $table.angespart,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RentenangabenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $RentenangabenTable> {
  $$RentenangabenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get person =>
      $composableBuilder(column: $table.person, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get rentenbeginn =>
      $composableBuilder(
        column: $table.rentenbeginn,
        builder: (column) => column,
      );

  GeneratedColumn<double> get gesetzlicheRente => $composableBuilder(
    column: $table.gesetzlicheRente,
    builder: (column) => column,
  );

  GeneratedColumn<double> get betriebsrente => $composableBuilder(
    column: $table.betriebsrente,
    builder: (column) => column,
  );

  GeneratedColumn<double> get privateRente => $composableBuilder(
    column: $table.privateRente,
    builder: (column) => column,
  );

  GeneratedColumn<double> get rentenfreibetrag => $composableBuilder(
    column: $table.rentenfreibetrag,
    builder: (column) => column,
  );

  GeneratedColumn<double> get ertragsanteil => $composableBuilder(
    column: $table.ertragsanteil,
    builder: (column) => column,
  );

  GeneratedColumn<double> get wunscheinkommen => $composableBuilder(
    column: $table.wunscheinkommen,
    builder: (column) => column,
  );

  GeneratedColumn<int> get rentendauerJahre => $composableBuilder(
    column: $table.rentendauerJahre,
    builder: (column) => column,
  );

  GeneratedColumn<double> get rendite =>
      $composableBuilder(column: $table.rendite, builder: (column) => column);

  GeneratedColumn<double> get angespart =>
      $composableBuilder(column: $table.angespart, builder: (column) => column);
}

class $$RentenangabenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $RentenangabenTable,
          RentenangabenZeile,
          $$RentenangabenTableFilterComposer,
          $$RentenangabenTableOrderingComposer,
          $$RentenangabenTableAnnotationComposer,
          $$RentenangabenTableCreateCompanionBuilder,
          $$RentenangabenTableUpdateCompanionBuilder,
          (
            RentenangabenZeile,
            BaseReferences<
              _$AppDatenbank,
              $RentenangabenTable,
              RentenangabenZeile
            >,
          ),
          RentenangabenZeile,
          PrefetchHooks Function()
        > {
  $$RentenangabenTableTableManager(_$AppDatenbank db, $RentenangabenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RentenangabenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RentenangabenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RentenangabenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> person = const Value.absent(),
                Value<DateTime?> rentenbeginn = const Value.absent(),
                Value<double> gesetzlicheRente = const Value.absent(),
                Value<double> betriebsrente = const Value.absent(),
                Value<double> privateRente = const Value.absent(),
                Value<double?> rentenfreibetrag = const Value.absent(),
                Value<double> ertragsanteil = const Value.absent(),
                Value<double> wunscheinkommen = const Value.absent(),
                Value<int> rentendauerJahre = const Value.absent(),
                Value<double> rendite = const Value.absent(),
                Value<double> angespart = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RentenangabenCompanion(
                person: person,
                rentenbeginn: rentenbeginn,
                gesetzlicheRente: gesetzlicheRente,
                betriebsrente: betriebsrente,
                privateRente: privateRente,
                rentenfreibetrag: rentenfreibetrag,
                ertragsanteil: ertragsanteil,
                wunscheinkommen: wunscheinkommen,
                rentendauerJahre: rentendauerJahre,
                rendite: rendite,
                angespart: angespart,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String person,
                Value<DateTime?> rentenbeginn = const Value.absent(),
                Value<double> gesetzlicheRente = const Value.absent(),
                Value<double> betriebsrente = const Value.absent(),
                Value<double> privateRente = const Value.absent(),
                Value<double?> rentenfreibetrag = const Value.absent(),
                Value<double> ertragsanteil = const Value.absent(),
                Value<double> wunscheinkommen = const Value.absent(),
                Value<int> rentendauerJahre = const Value.absent(),
                Value<double> rendite = const Value.absent(),
                Value<double> angespart = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RentenangabenCompanion.insert(
                person: person,
                rentenbeginn: rentenbeginn,
                gesetzlicheRente: gesetzlicheRente,
                betriebsrente: betriebsrente,
                privateRente: privateRente,
                rentenfreibetrag: rentenfreibetrag,
                ertragsanteil: ertragsanteil,
                wunscheinkommen: wunscheinkommen,
                rentendauerJahre: rentendauerJahre,
                rendite: rendite,
                angespart: angespart,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RentenangabenTable, RentenangabenZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $RentenangabenTable,
                    RentenangabenZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RentenangabenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $RentenangabenTable,
      RentenangabenZeile,
      $$RentenangabenTableFilterComposer,
      $$RentenangabenTableOrderingComposer,
      $$RentenangabenTableAnnotationComposer,
      $$RentenangabenTableCreateCompanionBuilder,
      $$RentenangabenTableUpdateCompanionBuilder,
      (
        RentenangabenZeile,
        BaseReferences<_$AppDatenbank, $RentenangabenTable, RentenangabenZeile>,
      ),
      RentenangabenZeile,
      PrefetchHooks Function()
    >;
typedef $$RentenanpassungenTableCreateCompanionBuilder =
    RentenanpassungenCompanion Function({
      required String person,
      required DateTime gueltigAb,
      Value<double> gesetzlicheRente,
      Value<double> betriebsrente,
      Value<double> privateRente,
      Value<int> rowid,
    });
typedef $$RentenanpassungenTableUpdateCompanionBuilder =
    RentenanpassungenCompanion Function({
      Value<String> person,
      Value<DateTime> gueltigAb,
      Value<double> gesetzlicheRente,
      Value<double> betriebsrente,
      Value<double> privateRente,
      Value<int> rowid,
    });

class $$RentenanpassungenTableFilterComposer
    extends Composer<_$AppDatenbank, $RentenanpassungenTable> {
  $$RentenanpassungenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get gueltigAb =>
      $composableBuilder(
        column: $table.gueltigAb,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<double> get gesetzlicheRente => $composableBuilder(
    column: $table.gesetzlicheRente,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betriebsrente => $composableBuilder(
    column: $table.betriebsrente,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get privateRente => $composableBuilder(
    column: $table.privateRente,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RentenanpassungenTableOrderingComposer
    extends Composer<_$AppDatenbank, $RentenanpassungenTable> {
  $$RentenanpassungenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get gueltigAb => $composableBuilder(
    column: $table.gueltigAb,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get gesetzlicheRente => $composableBuilder(
    column: $table.gesetzlicheRente,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betriebsrente => $composableBuilder(
    column: $table.betriebsrente,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get privateRente => $composableBuilder(
    column: $table.privateRente,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RentenanpassungenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $RentenanpassungenTable> {
  $$RentenanpassungenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get person =>
      $composableBuilder(column: $table.person, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, String> get gueltigAb =>
      $composableBuilder(column: $table.gueltigAb, builder: (column) => column);

  GeneratedColumn<double> get gesetzlicheRente => $composableBuilder(
    column: $table.gesetzlicheRente,
    builder: (column) => column,
  );

  GeneratedColumn<double> get betriebsrente => $composableBuilder(
    column: $table.betriebsrente,
    builder: (column) => column,
  );

  GeneratedColumn<double> get privateRente => $composableBuilder(
    column: $table.privateRente,
    builder: (column) => column,
  );
}

class $$RentenanpassungenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $RentenanpassungenTable,
          RentenanpassungZeile,
          $$RentenanpassungenTableFilterComposer,
          $$RentenanpassungenTableOrderingComposer,
          $$RentenanpassungenTableAnnotationComposer,
          $$RentenanpassungenTableCreateCompanionBuilder,
          $$RentenanpassungenTableUpdateCompanionBuilder,
          (
            RentenanpassungZeile,
            BaseReferences<
              _$AppDatenbank,
              $RentenanpassungenTable,
              RentenanpassungZeile
            >,
          ),
          RentenanpassungZeile,
          PrefetchHooks Function()
        > {
  $$RentenanpassungenTableTableManager(
    _$AppDatenbank db,
    $RentenanpassungenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RentenanpassungenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RentenanpassungenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RentenanpassungenTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> person = const Value.absent(),
                Value<DateTime> gueltigAb = const Value.absent(),
                Value<double> gesetzlicheRente = const Value.absent(),
                Value<double> betriebsrente = const Value.absent(),
                Value<double> privateRente = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RentenanpassungenCompanion(
                person: person,
                gueltigAb: gueltigAb,
                gesetzlicheRente: gesetzlicheRente,
                betriebsrente: betriebsrente,
                privateRente: privateRente,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String person,
                required DateTime gueltigAb,
                Value<double> gesetzlicheRente = const Value.absent(),
                Value<double> betriebsrente = const Value.absent(),
                Value<double> privateRente = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RentenanpassungenCompanion.insert(
                person: person,
                gueltigAb: gueltigAb,
                gesetzlicheRente: gesetzlicheRente,
                betriebsrente: betriebsrente,
                privateRente: privateRente,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RentenanpassungenTable, RentenanpassungZeile>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatenbank,
                    $RentenanpassungenTable,
                    RentenanpassungZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RentenanpassungenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $RentenanpassungenTable,
      RentenanpassungZeile,
      $$RentenanpassungenTableFilterComposer,
      $$RentenanpassungenTableOrderingComposer,
      $$RentenanpassungenTableAnnotationComposer,
      $$RentenanpassungenTableCreateCompanionBuilder,
      $$RentenanpassungenTableUpdateCompanionBuilder,
      (
        RentenanpassungZeile,
        BaseReferences<
          _$AppDatenbank,
          $RentenanpassungenTable,
          RentenanpassungZeile
        >,
      ),
      RentenanpassungZeile,
      PrefetchHooks Function()
    >;
typedef $$ZuschussangabenTableCreateCompanionBuilder =
    ZuschussangabenCompanion Function({
      Value<int> id,
      Value<String> mietenstufe,
      Value<int> erwachsene,
      Value<double> bruttokaltmiete,
      Value<double> heizkosten,
      Value<bool> alleinerziehend,
      Value<int> schwerbehinderte,
      Value<double> unterhalt,
      Value<double> freibetragGrundrente,
      Value<String> wohnform,
      Value<double> wohnflaeche,
      Value<double> zinsen,
      Value<double> tilgung,
      Value<double> grundsteuer,
      Value<double> verwaltungskosten,
      Value<double> kalteNebenkosten,
      Value<double> sonstigeEinkuenfte1,
      Value<double> sonstigeEinkuenfte2,
      Value<int> szenarioMitglieder,
      Value<String> szenarioWohnform,
      Value<double?> szenarioEinkommen,
    });
typedef $$ZuschussangabenTableUpdateCompanionBuilder =
    ZuschussangabenCompanion Function({
      Value<int> id,
      Value<String> mietenstufe,
      Value<int> erwachsene,
      Value<double> bruttokaltmiete,
      Value<double> heizkosten,
      Value<bool> alleinerziehend,
      Value<int> schwerbehinderte,
      Value<double> unterhalt,
      Value<double> freibetragGrundrente,
      Value<String> wohnform,
      Value<double> wohnflaeche,
      Value<double> zinsen,
      Value<double> tilgung,
      Value<double> grundsteuer,
      Value<double> verwaltungskosten,
      Value<double> kalteNebenkosten,
      Value<double> sonstigeEinkuenfte1,
      Value<double> sonstigeEinkuenfte2,
      Value<int> szenarioMitglieder,
      Value<String> szenarioWohnform,
      Value<double?> szenarioEinkommen,
    });

class $$ZuschussangabenTableFilterComposer
    extends Composer<_$AppDatenbank, $ZuschussangabenTable> {
  $$ZuschussangabenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mietenstufe => $composableBuilder(
    column: $table.mietenstufe,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get erwachsene => $composableBuilder(
    column: $table.erwachsene,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get bruttokaltmiete => $composableBuilder(
    column: $table.bruttokaltmiete,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get heizkosten => $composableBuilder(
    column: $table.heizkosten,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get alleinerziehend => $composableBuilder(
    column: $table.alleinerziehend,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get schwerbehinderte => $composableBuilder(
    column: $table.schwerbehinderte,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get unterhalt => $composableBuilder(
    column: $table.unterhalt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get freibetragGrundrente => $composableBuilder(
    column: $table.freibetragGrundrente,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get wohnform => $composableBuilder(
    column: $table.wohnform,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get wohnflaeche => $composableBuilder(
    column: $table.wohnflaeche,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get zinsen => $composableBuilder(
    column: $table.zinsen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get tilgung => $composableBuilder(
    column: $table.tilgung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get grundsteuer => $composableBuilder(
    column: $table.grundsteuer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get verwaltungskosten => $composableBuilder(
    column: $table.verwaltungskosten,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get kalteNebenkosten => $composableBuilder(
    column: $table.kalteNebenkosten,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get sonstigeEinkuenfte1 => $composableBuilder(
    column: $table.sonstigeEinkuenfte1,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get sonstigeEinkuenfte2 => $composableBuilder(
    column: $table.sonstigeEinkuenfte2,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get szenarioMitglieder => $composableBuilder(
    column: $table.szenarioMitglieder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get szenarioWohnform => $composableBuilder(
    column: $table.szenarioWohnform,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get szenarioEinkommen => $composableBuilder(
    column: $table.szenarioEinkommen,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ZuschussangabenTableOrderingComposer
    extends Composer<_$AppDatenbank, $ZuschussangabenTable> {
  $$ZuschussangabenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mietenstufe => $composableBuilder(
    column: $table.mietenstufe,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get erwachsene => $composableBuilder(
    column: $table.erwachsene,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get bruttokaltmiete => $composableBuilder(
    column: $table.bruttokaltmiete,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get heizkosten => $composableBuilder(
    column: $table.heizkosten,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get alleinerziehend => $composableBuilder(
    column: $table.alleinerziehend,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get schwerbehinderte => $composableBuilder(
    column: $table.schwerbehinderte,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get unterhalt => $composableBuilder(
    column: $table.unterhalt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get freibetragGrundrente => $composableBuilder(
    column: $table.freibetragGrundrente,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get wohnform => $composableBuilder(
    column: $table.wohnform,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get wohnflaeche => $composableBuilder(
    column: $table.wohnflaeche,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get zinsen => $composableBuilder(
    column: $table.zinsen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get tilgung => $composableBuilder(
    column: $table.tilgung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get grundsteuer => $composableBuilder(
    column: $table.grundsteuer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get verwaltungskosten => $composableBuilder(
    column: $table.verwaltungskosten,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get kalteNebenkosten => $composableBuilder(
    column: $table.kalteNebenkosten,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get sonstigeEinkuenfte1 => $composableBuilder(
    column: $table.sonstigeEinkuenfte1,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get sonstigeEinkuenfte2 => $composableBuilder(
    column: $table.sonstigeEinkuenfte2,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get szenarioMitglieder => $composableBuilder(
    column: $table.szenarioMitglieder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get szenarioWohnform => $composableBuilder(
    column: $table.szenarioWohnform,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get szenarioEinkommen => $composableBuilder(
    column: $table.szenarioEinkommen,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ZuschussangabenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $ZuschussangabenTable> {
  $$ZuschussangabenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get mietenstufe => $composableBuilder(
    column: $table.mietenstufe,
    builder: (column) => column,
  );

  GeneratedColumn<int> get erwachsene => $composableBuilder(
    column: $table.erwachsene,
    builder: (column) => column,
  );

  GeneratedColumn<double> get bruttokaltmiete => $composableBuilder(
    column: $table.bruttokaltmiete,
    builder: (column) => column,
  );

  GeneratedColumn<double> get heizkosten => $composableBuilder(
    column: $table.heizkosten,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get alleinerziehend => $composableBuilder(
    column: $table.alleinerziehend,
    builder: (column) => column,
  );

  GeneratedColumn<int> get schwerbehinderte => $composableBuilder(
    column: $table.schwerbehinderte,
    builder: (column) => column,
  );

  GeneratedColumn<double> get unterhalt =>
      $composableBuilder(column: $table.unterhalt, builder: (column) => column);

  GeneratedColumn<double> get freibetragGrundrente => $composableBuilder(
    column: $table.freibetragGrundrente,
    builder: (column) => column,
  );

  GeneratedColumn<String> get wohnform =>
      $composableBuilder(column: $table.wohnform, builder: (column) => column);

  GeneratedColumn<double> get wohnflaeche => $composableBuilder(
    column: $table.wohnflaeche,
    builder: (column) => column,
  );

  GeneratedColumn<double> get zinsen =>
      $composableBuilder(column: $table.zinsen, builder: (column) => column);

  GeneratedColumn<double> get tilgung =>
      $composableBuilder(column: $table.tilgung, builder: (column) => column);

  GeneratedColumn<double> get grundsteuer => $composableBuilder(
    column: $table.grundsteuer,
    builder: (column) => column,
  );

  GeneratedColumn<double> get verwaltungskosten => $composableBuilder(
    column: $table.verwaltungskosten,
    builder: (column) => column,
  );

  GeneratedColumn<double> get kalteNebenkosten => $composableBuilder(
    column: $table.kalteNebenkosten,
    builder: (column) => column,
  );

  GeneratedColumn<double> get sonstigeEinkuenfte1 => $composableBuilder(
    column: $table.sonstigeEinkuenfte1,
    builder: (column) => column,
  );

  GeneratedColumn<double> get sonstigeEinkuenfte2 => $composableBuilder(
    column: $table.sonstigeEinkuenfte2,
    builder: (column) => column,
  );

  GeneratedColumn<int> get szenarioMitglieder => $composableBuilder(
    column: $table.szenarioMitglieder,
    builder: (column) => column,
  );

  GeneratedColumn<String> get szenarioWohnform => $composableBuilder(
    column: $table.szenarioWohnform,
    builder: (column) => column,
  );

  GeneratedColumn<double> get szenarioEinkommen => $composableBuilder(
    column: $table.szenarioEinkommen,
    builder: (column) => column,
  );
}

class $$ZuschussangabenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $ZuschussangabenTable,
          ZuschussangabenZeile,
          $$ZuschussangabenTableFilterComposer,
          $$ZuschussangabenTableOrderingComposer,
          $$ZuschussangabenTableAnnotationComposer,
          $$ZuschussangabenTableCreateCompanionBuilder,
          $$ZuschussangabenTableUpdateCompanionBuilder,
          (
            ZuschussangabenZeile,
            BaseReferences<
              _$AppDatenbank,
              $ZuschussangabenTable,
              ZuschussangabenZeile
            >,
          ),
          ZuschussangabenZeile,
          PrefetchHooks Function()
        > {
  $$ZuschussangabenTableTableManager(
    _$AppDatenbank db,
    $ZuschussangabenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ZuschussangabenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ZuschussangabenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ZuschussangabenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> mietenstufe = const Value.absent(),
                Value<int> erwachsene = const Value.absent(),
                Value<double> bruttokaltmiete = const Value.absent(),
                Value<double> heizkosten = const Value.absent(),
                Value<bool> alleinerziehend = const Value.absent(),
                Value<int> schwerbehinderte = const Value.absent(),
                Value<double> unterhalt = const Value.absent(),
                Value<double> freibetragGrundrente = const Value.absent(),
                Value<String> wohnform = const Value.absent(),
                Value<double> wohnflaeche = const Value.absent(),
                Value<double> zinsen = const Value.absent(),
                Value<double> tilgung = const Value.absent(),
                Value<double> grundsteuer = const Value.absent(),
                Value<double> verwaltungskosten = const Value.absent(),
                Value<double> kalteNebenkosten = const Value.absent(),
                Value<double> sonstigeEinkuenfte1 = const Value.absent(),
                Value<double> sonstigeEinkuenfte2 = const Value.absent(),
                Value<int> szenarioMitglieder = const Value.absent(),
                Value<String> szenarioWohnform = const Value.absent(),
                Value<double?> szenarioEinkommen = const Value.absent(),
              }) => ZuschussangabenCompanion(
                id: id,
                mietenstufe: mietenstufe,
                erwachsene: erwachsene,
                bruttokaltmiete: bruttokaltmiete,
                heizkosten: heizkosten,
                alleinerziehend: alleinerziehend,
                schwerbehinderte: schwerbehinderte,
                unterhalt: unterhalt,
                freibetragGrundrente: freibetragGrundrente,
                wohnform: wohnform,
                wohnflaeche: wohnflaeche,
                zinsen: zinsen,
                tilgung: tilgung,
                grundsteuer: grundsteuer,
                verwaltungskosten: verwaltungskosten,
                kalteNebenkosten: kalteNebenkosten,
                sonstigeEinkuenfte1: sonstigeEinkuenfte1,
                sonstigeEinkuenfte2: sonstigeEinkuenfte2,
                szenarioMitglieder: szenarioMitglieder,
                szenarioWohnform: szenarioWohnform,
                szenarioEinkommen: szenarioEinkommen,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> mietenstufe = const Value.absent(),
                Value<int> erwachsene = const Value.absent(),
                Value<double> bruttokaltmiete = const Value.absent(),
                Value<double> heizkosten = const Value.absent(),
                Value<bool> alleinerziehend = const Value.absent(),
                Value<int> schwerbehinderte = const Value.absent(),
                Value<double> unterhalt = const Value.absent(),
                Value<double> freibetragGrundrente = const Value.absent(),
                Value<String> wohnform = const Value.absent(),
                Value<double> wohnflaeche = const Value.absent(),
                Value<double> zinsen = const Value.absent(),
                Value<double> tilgung = const Value.absent(),
                Value<double> grundsteuer = const Value.absent(),
                Value<double> verwaltungskosten = const Value.absent(),
                Value<double> kalteNebenkosten = const Value.absent(),
                Value<double> sonstigeEinkuenfte1 = const Value.absent(),
                Value<double> sonstigeEinkuenfte2 = const Value.absent(),
                Value<int> szenarioMitglieder = const Value.absent(),
                Value<String> szenarioWohnform = const Value.absent(),
                Value<double?> szenarioEinkommen = const Value.absent(),
              }) => ZuschussangabenCompanion.insert(
                id: id,
                mietenstufe: mietenstufe,
                erwachsene: erwachsene,
                bruttokaltmiete: bruttokaltmiete,
                heizkosten: heizkosten,
                alleinerziehend: alleinerziehend,
                schwerbehinderte: schwerbehinderte,
                unterhalt: unterhalt,
                freibetragGrundrente: freibetragGrundrente,
                wohnform: wohnform,
                wohnflaeche: wohnflaeche,
                zinsen: zinsen,
                tilgung: tilgung,
                grundsteuer: grundsteuer,
                verwaltungskosten: verwaltungskosten,
                kalteNebenkosten: kalteNebenkosten,
                sonstigeEinkuenfte1: sonstigeEinkuenfte1,
                sonstigeEinkuenfte2: sonstigeEinkuenfte2,
                szenarioMitglieder: szenarioMitglieder,
                szenarioWohnform: szenarioWohnform,
                szenarioEinkommen: szenarioEinkommen,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ZuschussangabenTable, ZuschussangabenZeile>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatenbank,
                    $ZuschussangabenTable,
                    ZuschussangabenZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ZuschussangabenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $ZuschussangabenTable,
      ZuschussangabenZeile,
      $$ZuschussangabenTableFilterComposer,
      $$ZuschussangabenTableOrderingComposer,
      $$ZuschussangabenTableAnnotationComposer,
      $$ZuschussangabenTableCreateCompanionBuilder,
      $$ZuschussangabenTableUpdateCompanionBuilder,
      (
        ZuschussangabenZeile,
        BaseReferences<
          _$AppDatenbank,
          $ZuschussangabenTable,
          ZuschussangabenZeile
        >,
      ),
      ZuschussangabenZeile,
      PrefetchHooks Function()
    >;
typedef $$SzenarioangabenTableCreateCompanionBuilder =
    SzenarioangabenCompanion Function({
      Value<int> id,
      Value<double> algOhneKind,
      Value<double> algMitKind,
      Value<double> abschlagJeMonat,
      Value<int> fruehesterRentenbeginn,
      Value<double> mehrausgabenJobverlust1,
      Value<double> mehrausgabenJobverlust2,
      Value<double> mehrausgabenRente63,
      Value<double> eigenesWegfall,
      Value<double> eigenesErsatz,
      Value<double> eigenesMehrausgaben,
    });
typedef $$SzenarioangabenTableUpdateCompanionBuilder =
    SzenarioangabenCompanion Function({
      Value<int> id,
      Value<double> algOhneKind,
      Value<double> algMitKind,
      Value<double> abschlagJeMonat,
      Value<int> fruehesterRentenbeginn,
      Value<double> mehrausgabenJobverlust1,
      Value<double> mehrausgabenJobverlust2,
      Value<double> mehrausgabenRente63,
      Value<double> eigenesWegfall,
      Value<double> eigenesErsatz,
      Value<double> eigenesMehrausgaben,
    });

class $$SzenarioangabenTableFilterComposer
    extends Composer<_$AppDatenbank, $SzenarioangabenTable> {
  $$SzenarioangabenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get algOhneKind => $composableBuilder(
    column: $table.algOhneKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get algMitKind => $composableBuilder(
    column: $table.algMitKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get abschlagJeMonat => $composableBuilder(
    column: $table.abschlagJeMonat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fruehesterRentenbeginn => $composableBuilder(
    column: $table.fruehesterRentenbeginn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get mehrausgabenJobverlust1 => $composableBuilder(
    column: $table.mehrausgabenJobverlust1,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get mehrausgabenJobverlust2 => $composableBuilder(
    column: $table.mehrausgabenJobverlust2,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get mehrausgabenRente63 => $composableBuilder(
    column: $table.mehrausgabenRente63,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get eigenesWegfall => $composableBuilder(
    column: $table.eigenesWegfall,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get eigenesErsatz => $composableBuilder(
    column: $table.eigenesErsatz,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get eigenesMehrausgaben => $composableBuilder(
    column: $table.eigenesMehrausgaben,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SzenarioangabenTableOrderingComposer
    extends Composer<_$AppDatenbank, $SzenarioangabenTable> {
  $$SzenarioangabenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get algOhneKind => $composableBuilder(
    column: $table.algOhneKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get algMitKind => $composableBuilder(
    column: $table.algMitKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get abschlagJeMonat => $composableBuilder(
    column: $table.abschlagJeMonat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fruehesterRentenbeginn => $composableBuilder(
    column: $table.fruehesterRentenbeginn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get mehrausgabenJobverlust1 => $composableBuilder(
    column: $table.mehrausgabenJobverlust1,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get mehrausgabenJobverlust2 => $composableBuilder(
    column: $table.mehrausgabenJobverlust2,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get mehrausgabenRente63 => $composableBuilder(
    column: $table.mehrausgabenRente63,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get eigenesWegfall => $composableBuilder(
    column: $table.eigenesWegfall,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get eigenesErsatz => $composableBuilder(
    column: $table.eigenesErsatz,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get eigenesMehrausgaben => $composableBuilder(
    column: $table.eigenesMehrausgaben,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SzenarioangabenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $SzenarioangabenTable> {
  $$SzenarioangabenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<double> get algOhneKind => $composableBuilder(
    column: $table.algOhneKind,
    builder: (column) => column,
  );

  GeneratedColumn<double> get algMitKind => $composableBuilder(
    column: $table.algMitKind,
    builder: (column) => column,
  );

  GeneratedColumn<double> get abschlagJeMonat => $composableBuilder(
    column: $table.abschlagJeMonat,
    builder: (column) => column,
  );

  GeneratedColumn<int> get fruehesterRentenbeginn => $composableBuilder(
    column: $table.fruehesterRentenbeginn,
    builder: (column) => column,
  );

  GeneratedColumn<double> get mehrausgabenJobverlust1 => $composableBuilder(
    column: $table.mehrausgabenJobverlust1,
    builder: (column) => column,
  );

  GeneratedColumn<double> get mehrausgabenJobverlust2 => $composableBuilder(
    column: $table.mehrausgabenJobverlust2,
    builder: (column) => column,
  );

  GeneratedColumn<double> get mehrausgabenRente63 => $composableBuilder(
    column: $table.mehrausgabenRente63,
    builder: (column) => column,
  );

  GeneratedColumn<double> get eigenesWegfall => $composableBuilder(
    column: $table.eigenesWegfall,
    builder: (column) => column,
  );

  GeneratedColumn<double> get eigenesErsatz => $composableBuilder(
    column: $table.eigenesErsatz,
    builder: (column) => column,
  );

  GeneratedColumn<double> get eigenesMehrausgaben => $composableBuilder(
    column: $table.eigenesMehrausgaben,
    builder: (column) => column,
  );
}

class $$SzenarioangabenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $SzenarioangabenTable,
          SzenarioangabenZeile,
          $$SzenarioangabenTableFilterComposer,
          $$SzenarioangabenTableOrderingComposer,
          $$SzenarioangabenTableAnnotationComposer,
          $$SzenarioangabenTableCreateCompanionBuilder,
          $$SzenarioangabenTableUpdateCompanionBuilder,
          (
            SzenarioangabenZeile,
            BaseReferences<
              _$AppDatenbank,
              $SzenarioangabenTable,
              SzenarioangabenZeile
            >,
          ),
          SzenarioangabenZeile,
          PrefetchHooks Function()
        > {
  $$SzenarioangabenTableTableManager(
    _$AppDatenbank db,
    $SzenarioangabenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SzenarioangabenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SzenarioangabenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SzenarioangabenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<double> algOhneKind = const Value.absent(),
                Value<double> algMitKind = const Value.absent(),
                Value<double> abschlagJeMonat = const Value.absent(),
                Value<int> fruehesterRentenbeginn = const Value.absent(),
                Value<double> mehrausgabenJobverlust1 = const Value.absent(),
                Value<double> mehrausgabenJobverlust2 = const Value.absent(),
                Value<double> mehrausgabenRente63 = const Value.absent(),
                Value<double> eigenesWegfall = const Value.absent(),
                Value<double> eigenesErsatz = const Value.absent(),
                Value<double> eigenesMehrausgaben = const Value.absent(),
              }) => SzenarioangabenCompanion(
                id: id,
                algOhneKind: algOhneKind,
                algMitKind: algMitKind,
                abschlagJeMonat: abschlagJeMonat,
                fruehesterRentenbeginn: fruehesterRentenbeginn,
                mehrausgabenJobverlust1: mehrausgabenJobverlust1,
                mehrausgabenJobverlust2: mehrausgabenJobverlust2,
                mehrausgabenRente63: mehrausgabenRente63,
                eigenesWegfall: eigenesWegfall,
                eigenesErsatz: eigenesErsatz,
                eigenesMehrausgaben: eigenesMehrausgaben,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<double> algOhneKind = const Value.absent(),
                Value<double> algMitKind = const Value.absent(),
                Value<double> abschlagJeMonat = const Value.absent(),
                Value<int> fruehesterRentenbeginn = const Value.absent(),
                Value<double> mehrausgabenJobverlust1 = const Value.absent(),
                Value<double> mehrausgabenJobverlust2 = const Value.absent(),
                Value<double> mehrausgabenRente63 = const Value.absent(),
                Value<double> eigenesWegfall = const Value.absent(),
                Value<double> eigenesErsatz = const Value.absent(),
                Value<double> eigenesMehrausgaben = const Value.absent(),
              }) => SzenarioangabenCompanion.insert(
                id: id,
                algOhneKind: algOhneKind,
                algMitKind: algMitKind,
                abschlagJeMonat: abschlagJeMonat,
                fruehesterRentenbeginn: fruehesterRentenbeginn,
                mehrausgabenJobverlust1: mehrausgabenJobverlust1,
                mehrausgabenJobverlust2: mehrausgabenJobverlust2,
                mehrausgabenRente63: mehrausgabenRente63,
                eigenesWegfall: eigenesWegfall,
                eigenesErsatz: eigenesErsatz,
                eigenesMehrausgaben: eigenesMehrausgaben,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SzenarioangabenTable, SzenarioangabenZeile>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatenbank,
                    $SzenarioangabenTable,
                    SzenarioangabenZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SzenarioangabenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $SzenarioangabenTable,
      SzenarioangabenZeile,
      $$SzenarioangabenTableFilterComposer,
      $$SzenarioangabenTableOrderingComposer,
      $$SzenarioangabenTableAnnotationComposer,
      $$SzenarioangabenTableCreateCompanionBuilder,
      $$SzenarioangabenTableUpdateCompanionBuilder,
      (
        SzenarioangabenZeile,
        BaseReferences<
          _$AppDatenbank,
          $SzenarioangabenTable,
          SzenarioangabenZeile
        >,
      ),
      SzenarioangabenZeile,
      PrefetchHooks Function()
    >;
typedef $$VersicherungenTableCreateCompanionBuilder =
    VersicherungenCompanion Function({
      Value<int> id,
      required String bezeichnung,
      Value<String> prioritaet,
      Value<String> suchbegriff,
      Value<String> relevanz,
      Value<bool> manuellVorhanden,
      Value<String> empfehlung,
    });
typedef $$VersicherungenTableUpdateCompanionBuilder =
    VersicherungenCompanion Function({
      Value<int> id,
      Value<String> bezeichnung,
      Value<String> prioritaet,
      Value<String> suchbegriff,
      Value<String> relevanz,
      Value<bool> manuellVorhanden,
      Value<String> empfehlung,
    });

class $$VersicherungenTableFilterComposer
    extends Composer<_$AppDatenbank, $VersicherungenTable> {
  $$VersicherungenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get prioritaet => $composableBuilder(
    column: $table.prioritaet,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get suchbegriff => $composableBuilder(
    column: $table.suchbegriff,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get relevanz => $composableBuilder(
    column: $table.relevanz,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get manuellVorhanden => $composableBuilder(
    column: $table.manuellVorhanden,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get empfehlung => $composableBuilder(
    column: $table.empfehlung,
    builder: (column) => ColumnFilters(column),
  );
}

class $$VersicherungenTableOrderingComposer
    extends Composer<_$AppDatenbank, $VersicherungenTable> {
  $$VersicherungenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get prioritaet => $composableBuilder(
    column: $table.prioritaet,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get suchbegriff => $composableBuilder(
    column: $table.suchbegriff,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get relevanz => $composableBuilder(
    column: $table.relevanz,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get manuellVorhanden => $composableBuilder(
    column: $table.manuellVorhanden,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get empfehlung => $composableBuilder(
    column: $table.empfehlung,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$VersicherungenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $VersicherungenTable> {
  $$VersicherungenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => column,
  );

  GeneratedColumn<String> get prioritaet => $composableBuilder(
    column: $table.prioritaet,
    builder: (column) => column,
  );

  GeneratedColumn<String> get suchbegriff => $composableBuilder(
    column: $table.suchbegriff,
    builder: (column) => column,
  );

  GeneratedColumn<String> get relevanz =>
      $composableBuilder(column: $table.relevanz, builder: (column) => column);

  GeneratedColumn<bool> get manuellVorhanden => $composableBuilder(
    column: $table.manuellVorhanden,
    builder: (column) => column,
  );

  GeneratedColumn<String> get empfehlung => $composableBuilder(
    column: $table.empfehlung,
    builder: (column) => column,
  );
}

class $$VersicherungenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $VersicherungenTable,
          VersicherungZeile,
          $$VersicherungenTableFilterComposer,
          $$VersicherungenTableOrderingComposer,
          $$VersicherungenTableAnnotationComposer,
          $$VersicherungenTableCreateCompanionBuilder,
          $$VersicherungenTableUpdateCompanionBuilder,
          (
            VersicherungZeile,
            BaseReferences<
              _$AppDatenbank,
              $VersicherungenTable,
              VersicherungZeile
            >,
          ),
          VersicherungZeile,
          PrefetchHooks Function()
        > {
  $$VersicherungenTableTableManager(
    _$AppDatenbank db,
    $VersicherungenTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$VersicherungenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$VersicherungenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$VersicherungenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> bezeichnung = const Value.absent(),
                Value<String> prioritaet = const Value.absent(),
                Value<String> suchbegriff = const Value.absent(),
                Value<String> relevanz = const Value.absent(),
                Value<bool> manuellVorhanden = const Value.absent(),
                Value<String> empfehlung = const Value.absent(),
              }) => VersicherungenCompanion(
                id: id,
                bezeichnung: bezeichnung,
                prioritaet: prioritaet,
                suchbegriff: suchbegriff,
                relevanz: relevanz,
                manuellVorhanden: manuellVorhanden,
                empfehlung: empfehlung,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String bezeichnung,
                Value<String> prioritaet = const Value.absent(),
                Value<String> suchbegriff = const Value.absent(),
                Value<String> relevanz = const Value.absent(),
                Value<bool> manuellVorhanden = const Value.absent(),
                Value<String> empfehlung = const Value.absent(),
              }) => VersicherungenCompanion.insert(
                id: id,
                bezeichnung: bezeichnung,
                prioritaet: prioritaet,
                suchbegriff: suchbegriff,
                relevanz: relevanz,
                manuellVorhanden: manuellVorhanden,
                empfehlung: empfehlung,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$VersicherungenTable, VersicherungZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $VersicherungenTable,
                    VersicherungZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$VersicherungenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $VersicherungenTable,
      VersicherungZeile,
      $$VersicherungenTableFilterComposer,
      $$VersicherungenTableOrderingComposer,
      $$VersicherungenTableAnnotationComposer,
      $$VersicherungenTableCreateCompanionBuilder,
      $$VersicherungenTableUpdateCompanionBuilder,
      (
        VersicherungZeile,
        BaseReferences<_$AppDatenbank, $VersicherungenTable, VersicherungZeile>,
      ),
      VersicherungZeile,
      PrefetchHooks Function()
    >;
typedef $$StichworteTableCreateCompanionBuilder = StichworteCompanion Function({
  Value<int> id,
  required int position,
  required String stichwort,
  required String kategorie,
  Value<String> ziel,
});
typedef $$StichworteTableUpdateCompanionBuilder = StichworteCompanion Function({
  Value<int> id,
  Value<int> position,
  Value<String> stichwort,
  Value<String> kategorie,
  Value<String> ziel,
});

class $$StichworteTableFilterComposer
    extends Composer<_$AppDatenbank, $StichworteTable> {
  $$StichworteTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get stichwort => $composableBuilder(
    column: $table.stichwort,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ziel => $composableBuilder(
    column: $table.ziel,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StichworteTableOrderingComposer
    extends Composer<_$AppDatenbank, $StichworteTable> {
  $$StichworteTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stichwort => $composableBuilder(
    column: $table.stichwort,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kategorie => $composableBuilder(
    column: $table.kategorie,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ziel => $composableBuilder(
    column: $table.ziel,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StichworteTableAnnotationComposer
    extends Composer<_$AppDatenbank, $StichworteTable> {
  $$StichworteTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<String> get stichwort =>
      $composableBuilder(column: $table.stichwort, builder: (column) => column);

  GeneratedColumn<String> get kategorie =>
      $composableBuilder(column: $table.kategorie, builder: (column) => column);

  GeneratedColumn<String> get ziel =>
      $composableBuilder(column: $table.ziel, builder: (column) => column);
}

class $$StichworteTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $StichworteTable,
          StichwortZeile,
          $$StichworteTableFilterComposer,
          $$StichworteTableOrderingComposer,
          $$StichworteTableAnnotationComposer,
          $$StichworteTableCreateCompanionBuilder,
          $$StichworteTableUpdateCompanionBuilder,
          (
            StichwortZeile,
            BaseReferences<_$AppDatenbank, $StichworteTable, StichwortZeile>,
          ),
          StichwortZeile,
          PrefetchHooks Function()
        > {
  $$StichworteTableTableManager(_$AppDatenbank db, $StichworteTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StichworteTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StichworteTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StichworteTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String> stichwort = const Value.absent(),
                Value<String> kategorie = const Value.absent(),
                Value<String> ziel = const Value.absent(),
              }) => StichworteCompanion(
                id: id,
                position: position,
                stichwort: stichwort,
                kategorie: kategorie,
                ziel: ziel,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int position,
                required String stichwort,
                required String kategorie,
                Value<String> ziel = const Value.absent(),
              }) => StichworteCompanion.insert(
                id: id,
                position: position,
                stichwort: stichwort,
                kategorie: kategorie,
                ziel: ziel,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StichworteTable, StichwortZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $StichworteTable,
                    StichwortZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StichworteTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $StichworteTable,
      StichwortZeile,
      $$StichworteTableFilterComposer,
      $$StichworteTableOrderingComposer,
      $$StichworteTableAnnotationComposer,
      $$StichworteTableCreateCompanionBuilder,
      $$StichworteTableUpdateCompanionBuilder,
      (
        StichwortZeile,
        BaseReferences<_$AppDatenbank, $StichworteTable, StichwortZeile>,
      ),
      StichwortZeile,
      PrefetchHooks Function()
    >;
typedef $$ImportzeilenTableCreateCompanionBuilder =
    ImportzeilenCompanion Function({
      Value<int> id,
      required DateTime buchungstag,
      required String verwendungszweck,
      required double betrag,
      Value<String> kategorieManuell,
      Value<String> zielManuell,
      Value<String> zahlungsart,
      Value<String> zuordnung,
    });
typedef $$ImportzeilenTableUpdateCompanionBuilder =
    ImportzeilenCompanion Function({
      Value<int> id,
      Value<DateTime> buchungstag,
      Value<String> verwendungszweck,
      Value<double> betrag,
      Value<String> kategorieManuell,
      Value<String> zielManuell,
      Value<String> zahlungsart,
      Value<String> zuordnung,
    });

class $$ImportzeilenTableFilterComposer
    extends Composer<_$AppDatenbank, $ImportzeilenTable> {
  $$ImportzeilenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime, DateTime, String> get buchungstag =>
      $composableBuilder(
        column: $table.buchungstag,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get verwendungszweck => $composableBuilder(
    column: $table.verwendungszweck,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kategorieManuell => $composableBuilder(
    column: $table.kategorieManuell,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get zielManuell => $composableBuilder(
    column: $table.zielManuell,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get zahlungsart => $composableBuilder(
    column: $table.zahlungsart,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get zuordnung => $composableBuilder(
    column: $table.zuordnung,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ImportzeilenTableOrderingComposer
    extends Composer<_$AppDatenbank, $ImportzeilenTable> {
  $$ImportzeilenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get buchungstag => $composableBuilder(
    column: $table.buchungstag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get verwendungszweck => $composableBuilder(
    column: $table.verwendungszweck,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get betrag => $composableBuilder(
    column: $table.betrag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kategorieManuell => $composableBuilder(
    column: $table.kategorieManuell,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get zielManuell => $composableBuilder(
    column: $table.zielManuell,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get zahlungsart => $composableBuilder(
    column: $table.zahlungsart,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get zuordnung => $composableBuilder(
    column: $table.zuordnung,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ImportzeilenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $ImportzeilenTable> {
  $$ImportzeilenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime, String> get buchungstag =>
      $composableBuilder(
        column: $table.buchungstag,
        builder: (column) => column,
      );

  GeneratedColumn<String> get verwendungszweck => $composableBuilder(
    column: $table.verwendungszweck,
    builder: (column) => column,
  );

  GeneratedColumn<double> get betrag =>
      $composableBuilder(column: $table.betrag, builder: (column) => column);

  GeneratedColumn<String> get kategorieManuell => $composableBuilder(
    column: $table.kategorieManuell,
    builder: (column) => column,
  );

  GeneratedColumn<String> get zielManuell => $composableBuilder(
    column: $table.zielManuell,
    builder: (column) => column,
  );

  GeneratedColumn<String> get zahlungsart => $composableBuilder(
    column: $table.zahlungsart,
    builder: (column) => column,
  );

  GeneratedColumn<String> get zuordnung =>
      $composableBuilder(column: $table.zuordnung, builder: (column) => column);
}

class $$ImportzeilenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $ImportzeilenTable,
          ImportZeile,
          $$ImportzeilenTableFilterComposer,
          $$ImportzeilenTableOrderingComposer,
          $$ImportzeilenTableAnnotationComposer,
          $$ImportzeilenTableCreateCompanionBuilder,
          $$ImportzeilenTableUpdateCompanionBuilder,
          (
            ImportZeile,
            BaseReferences<_$AppDatenbank, $ImportzeilenTable, ImportZeile>,
          ),
          ImportZeile,
          PrefetchHooks Function()
        > {
  $$ImportzeilenTableTableManager(_$AppDatenbank db, $ImportzeilenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ImportzeilenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ImportzeilenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ImportzeilenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<DateTime> buchungstag = const Value.absent(),
                Value<String> verwendungszweck = const Value.absent(),
                Value<double> betrag = const Value.absent(),
                Value<String> kategorieManuell = const Value.absent(),
                Value<String> zielManuell = const Value.absent(),
                Value<String> zahlungsart = const Value.absent(),
                Value<String> zuordnung = const Value.absent(),
              }) => ImportzeilenCompanion(
                id: id,
                buchungstag: buchungstag,
                verwendungszweck: verwendungszweck,
                betrag: betrag,
                kategorieManuell: kategorieManuell,
                zielManuell: zielManuell,
                zahlungsart: zahlungsart,
                zuordnung: zuordnung,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required DateTime buchungstag,
                required String verwendungszweck,
                required double betrag,
                Value<String> kategorieManuell = const Value.absent(),
                Value<String> zielManuell = const Value.absent(),
                Value<String> zahlungsart = const Value.absent(),
                Value<String> zuordnung = const Value.absent(),
              }) => ImportzeilenCompanion.insert(
                id: id,
                buchungstag: buchungstag,
                verwendungszweck: verwendungszweck,
                betrag: betrag,
                kategorieManuell: kategorieManuell,
                zielManuell: zielManuell,
                zahlungsart: zahlungsart,
                zuordnung: zuordnung,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ImportzeilenTable, ImportZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $ImportzeilenTable,
                    ImportZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ImportzeilenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $ImportzeilenTable,
      ImportZeile,
      $$ImportzeilenTableFilterComposer,
      $$ImportzeilenTableOrderingComposer,
      $$ImportzeilenTableAnnotationComposer,
      $$ImportzeilenTableCreateCompanionBuilder,
      $$ImportzeilenTableUpdateCompanionBuilder,
      (
        ImportZeile,
        BaseReferences<_$AppDatenbank, $ImportzeilenTable, ImportZeile>,
      ),
      ImportZeile,
      PrefetchHooks Function()
    >;
typedef $$PersonenTableCreateCompanionBuilder = PersonenCompanion Function({
  Value<int> id,
  required String person,
  required String name,
  Value<DateTime?> geburtsdatum,
  Value<String> status,
  Value<bool> kirchensteuer,
});
typedef $$PersonenTableUpdateCompanionBuilder = PersonenCompanion Function({
  Value<int> id,
  Value<String> person,
  Value<String> name,
  Value<DateTime?> geburtsdatum,
  Value<String> status,
  Value<bool> kirchensteuer,
});

class $$PersonenTableFilterComposer
    extends Composer<_$AppDatenbank, $PersonenTable> {
  $$PersonenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DateTime?, DateTime, String>
  get geburtsdatum => $composableBuilder(
    column: $table.geburtsdatum,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get kirchensteuer => $composableBuilder(
    column: $table.kirchensteuer,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PersonenTableOrderingComposer
    extends Composer<_$AppDatenbank, $PersonenTable> {
  $$PersonenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get person => $composableBuilder(
    column: $table.person,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get geburtsdatum => $composableBuilder(
    column: $table.geburtsdatum,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get kirchensteuer => $composableBuilder(
    column: $table.kirchensteuer,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PersonenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $PersonenTable> {
  $$PersonenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get person =>
      $composableBuilder(column: $table.person, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DateTime?, String> get geburtsdatum =>
      $composableBuilder(
        column: $table.geburtsdatum,
        builder: (column) => column,
      );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<bool> get kirchensteuer => $composableBuilder(
    column: $table.kirchensteuer,
    builder: (column) => column,
  );
}

class $$PersonenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $PersonenTable,
          PersonZeile,
          $$PersonenTableFilterComposer,
          $$PersonenTableOrderingComposer,
          $$PersonenTableAnnotationComposer,
          $$PersonenTableCreateCompanionBuilder,
          $$PersonenTableUpdateCompanionBuilder,
          (
            PersonZeile,
            BaseReferences<_$AppDatenbank, $PersonenTable, PersonZeile>,
          ),
          PersonZeile,
          PrefetchHooks Function()
        > {
  $$PersonenTableTableManager(_$AppDatenbank db, $PersonenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PersonenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PersonenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PersonenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> person = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<DateTime?> geburtsdatum = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<bool> kirchensteuer = const Value.absent(),
              }) => PersonenCompanion(
                id: id,
                person: person,
                name: name,
                geburtsdatum: geburtsdatum,
                status: status,
                kirchensteuer: kirchensteuer,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String person,
                required String name,
                Value<DateTime?> geburtsdatum = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<bool> kirchensteuer = const Value.absent(),
              }) => PersonenCompanion.insert(
                id: id,
                person: person,
                name: name,
                geburtsdatum: geburtsdatum,
                status: status,
                kirchensteuer: kirchensteuer,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PersonenTable, PersonZeile>(table),
                  BaseReferences<_$AppDatenbank, $PersonenTable, PersonZeile>(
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

typedef $$PersonenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $PersonenTable,
      PersonZeile,
      $$PersonenTableFilterComposer,
      $$PersonenTableOrderingComposer,
      $$PersonenTableAnnotationComposer,
      $$PersonenTableCreateCompanionBuilder,
      $$PersonenTableUpdateCompanionBuilder,
      (
        PersonZeile,
        BaseReferences<_$AppDatenbank, $PersonenTable, PersonZeile>,
      ),
      PersonZeile,
      PrefetchHooks Function()
    >;
typedef $$IntervalleTableCreateCompanionBuilder = IntervalleCompanion Function({
  required String intervall,
  required int zahlungenProJahr,
  Value<int> rowid,
});
typedef $$IntervalleTableUpdateCompanionBuilder = IntervalleCompanion Function({
  Value<String> intervall,
  Value<int> zahlungenProJahr,
  Value<int> rowid,
});

class $$IntervalleTableFilterComposer
    extends Composer<_$AppDatenbank, $IntervalleTable> {
  $$IntervalleTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get intervall => $composableBuilder(
    column: $table.intervall,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get zahlungenProJahr => $composableBuilder(
    column: $table.zahlungenProJahr,
    builder: (column) => ColumnFilters(column),
  );
}

class $$IntervalleTableOrderingComposer
    extends Composer<_$AppDatenbank, $IntervalleTable> {
  $$IntervalleTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get intervall => $composableBuilder(
    column: $table.intervall,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get zahlungenProJahr => $composableBuilder(
    column: $table.zahlungenProJahr,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$IntervalleTableAnnotationComposer
    extends Composer<_$AppDatenbank, $IntervalleTable> {
  $$IntervalleTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get intervall =>
      $composableBuilder(column: $table.intervall, builder: (column) => column);

  GeneratedColumn<int> get zahlungenProJahr => $composableBuilder(
    column: $table.zahlungenProJahr,
    builder: (column) => column,
  );
}

class $$IntervalleTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $IntervalleTable,
          IntervallZeile,
          $$IntervalleTableFilterComposer,
          $$IntervalleTableOrderingComposer,
          $$IntervalleTableAnnotationComposer,
          $$IntervalleTableCreateCompanionBuilder,
          $$IntervalleTableUpdateCompanionBuilder,
          (
            IntervallZeile,
            BaseReferences<_$AppDatenbank, $IntervalleTable, IntervallZeile>,
          ),
          IntervallZeile,
          PrefetchHooks Function()
        > {
  $$IntervalleTableTableManager(_$AppDatenbank db, $IntervalleTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$IntervalleTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$IntervalleTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$IntervalleTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> intervall = const Value.absent(),
                Value<int> zahlungenProJahr = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => IntervalleCompanion(
                intervall: intervall,
                zahlungenProJahr: zahlungenProJahr,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String intervall,
                required int zahlungenProJahr,
                Value<int> rowid = const Value.absent(),
              }) => IntervalleCompanion.insert(
                intervall: intervall,
                zahlungenProJahr: zahlungenProJahr,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$IntervalleTable, IntervallZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $IntervalleTable,
                    IntervallZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$IntervalleTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $IntervalleTable,
      IntervallZeile,
      $$IntervalleTableFilterComposer,
      $$IntervalleTableOrderingComposer,
      $$IntervalleTableAnnotationComposer,
      $$IntervalleTableCreateCompanionBuilder,
      $$IntervalleTableUpdateCompanionBuilder,
      (
        IntervallZeile,
        BaseReferences<_$AppDatenbank, $IntervalleTable, IntervallZeile>,
      ),
      IntervallZeile,
      PrefetchHooks Function()
    >;
typedef $$ListenwerteTableCreateCompanionBuilder =
    ListenwerteCompanion Function({
      required String liste,
      required String wert,
      required int position,
      Value<int> rowid,
    });
typedef $$ListenwerteTableUpdateCompanionBuilder =
    ListenwerteCompanion Function({
      Value<String> liste,
      Value<String> wert,
      Value<int> position,
      Value<int> rowid,
    });

class $$ListenwerteTableFilterComposer
    extends Composer<_$AppDatenbank, $ListenwerteTable> {
  $$ListenwerteTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get liste => $composableBuilder(
    column: $table.liste,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get wert => $composableBuilder(
    column: $table.wert,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ListenwerteTableOrderingComposer
    extends Composer<_$AppDatenbank, $ListenwerteTable> {
  $$ListenwerteTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get liste => $composableBuilder(
    column: $table.liste,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get wert => $composableBuilder(
    column: $table.wert,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ListenwerteTableAnnotationComposer
    extends Composer<_$AppDatenbank, $ListenwerteTable> {
  $$ListenwerteTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get liste =>
      $composableBuilder(column: $table.liste, builder: (column) => column);

  GeneratedColumn<String> get wert =>
      $composableBuilder(column: $table.wert, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);
}

class $$ListenwerteTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $ListenwerteTable,
          ListenwertZeile,
          $$ListenwerteTableFilterComposer,
          $$ListenwerteTableOrderingComposer,
          $$ListenwerteTableAnnotationComposer,
          $$ListenwerteTableCreateCompanionBuilder,
          $$ListenwerteTableUpdateCompanionBuilder,
          (
            ListenwertZeile,
            BaseReferences<_$AppDatenbank, $ListenwerteTable, ListenwertZeile>,
          ),
          ListenwertZeile,
          PrefetchHooks Function()
        > {
  $$ListenwerteTableTableManager(_$AppDatenbank db, $ListenwerteTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ListenwerteTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ListenwerteTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ListenwerteTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> liste = const Value.absent(),
                Value<String> wert = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ListenwerteCompanion(
                liste: liste,
                wert: wert,
                position: position,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String liste,
                required String wert,
                required int position,
                Value<int> rowid = const Value.absent(),
              }) => ListenwerteCompanion.insert(
                liste: liste,
                wert: wert,
                position: position,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ListenwerteTable, ListenwertZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $ListenwerteTable,
                    ListenwertZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ListenwerteTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $ListenwerteTable,
      ListenwertZeile,
      $$ListenwerteTableFilterComposer,
      $$ListenwerteTableOrderingComposer,
      $$ListenwerteTableAnnotationComposer,
      $$ListenwerteTableCreateCompanionBuilder,
      $$ListenwerteTableUpdateCompanionBuilder,
      (
        ListenwertZeile,
        BaseReferences<_$AppDatenbank, $ListenwerteTable, ListenwertZeile>,
      ),
      ListenwertZeile,
      PrefetchHooks Function()
    >;
typedef $$EinstellungenTableCreateCompanionBuilder =
    EinstellungenCompanion Function({
      required String schluessel,
      required String wert,
      Value<int> rowid,
    });
typedef $$EinstellungenTableUpdateCompanionBuilder =
    EinstellungenCompanion Function({
      Value<String> schluessel,
      Value<String> wert,
      Value<int> rowid,
    });

class $$EinstellungenTableFilterComposer
    extends Composer<_$AppDatenbank, $EinstellungenTable> {
  $$EinstellungenTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get wert => $composableBuilder(
    column: $table.wert,
    builder: (column) => ColumnFilters(column),
  );
}

class $$EinstellungenTableOrderingComposer
    extends Composer<_$AppDatenbank, $EinstellungenTable> {
  $$EinstellungenTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get wert => $composableBuilder(
    column: $table.wert,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$EinstellungenTableAnnotationComposer
    extends Composer<_$AppDatenbank, $EinstellungenTable> {
  $$EinstellungenTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get wert =>
      $composableBuilder(column: $table.wert, builder: (column) => column);
}

class $$EinstellungenTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $EinstellungenTable,
          EinstellungZeile,
          $$EinstellungenTableFilterComposer,
          $$EinstellungenTableOrderingComposer,
          $$EinstellungenTableAnnotationComposer,
          $$EinstellungenTableCreateCompanionBuilder,
          $$EinstellungenTableUpdateCompanionBuilder,
          (
            EinstellungZeile,
            BaseReferences<
              _$AppDatenbank,
              $EinstellungenTable,
              EinstellungZeile
            >,
          ),
          EinstellungZeile,
          PrefetchHooks Function()
        > {
  $$EinstellungenTableTableManager(_$AppDatenbank db, $EinstellungenTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$EinstellungenTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$EinstellungenTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$EinstellungenTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> schluessel = const Value.absent(),
                Value<String> wert = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => EinstellungenCompanion(
                schluessel: schluessel,
                wert: wert,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String schluessel,
                required String wert,
                Value<int> rowid = const Value.absent(),
              }) => EinstellungenCompanion.insert(
                schluessel: schluessel,
                wert: wert,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$EinstellungenTable, EinstellungZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $EinstellungenTable,
                    EinstellungZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$EinstellungenTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $EinstellungenTable,
      EinstellungZeile,
      $$EinstellungenTableFilterComposer,
      $$EinstellungenTableOrderingComposer,
      $$EinstellungenTableAnnotationComposer,
      $$EinstellungenTableCreateCompanionBuilder,
      $$EinstellungenTableUpdateCompanionBuilder,
      (
        EinstellungZeile,
        BaseReferences<_$AppDatenbank, $EinstellungenTable, EinstellungZeile>,
      ),
      EinstellungZeile,
      PrefetchHooks Function()
    >;
typedef $$ParameterwerteTableCreateCompanionBuilder =
    ParameterwerteCompanion Function({
      required String schluessel,
      required int gueltigAbJahr,
      required double wert,
      required String bezeichnung,
      Value<String> hinweis,
      Value<int> rowid,
    });
typedef $$ParameterwerteTableUpdateCompanionBuilder =
    ParameterwerteCompanion Function({
      Value<String> schluessel,
      Value<int> gueltigAbJahr,
      Value<double> wert,
      Value<String> bezeichnung,
      Value<String> hinweis,
      Value<int> rowid,
    });

class $$ParameterwerteTableFilterComposer
    extends Composer<_$AppDatenbank, $ParameterwerteTable> {
  $$ParameterwerteTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get gueltigAbJahr => $composableBuilder(
    column: $table.gueltigAbJahr,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get wert => $composableBuilder(
    column: $table.wert,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hinweis => $composableBuilder(
    column: $table.hinweis,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ParameterwerteTableOrderingComposer
    extends Composer<_$AppDatenbank, $ParameterwerteTable> {
  $$ParameterwerteTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get gueltigAbJahr => $composableBuilder(
    column: $table.gueltigAbJahr,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get wert => $composableBuilder(
    column: $table.wert,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hinweis => $composableBuilder(
    column: $table.hinweis,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ParameterwerteTableAnnotationComposer
    extends Composer<_$AppDatenbank, $ParameterwerteTable> {
  $$ParameterwerteTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get schluessel => $composableBuilder(
    column: $table.schluessel,
    builder: (column) => column,
  );

  GeneratedColumn<int> get gueltigAbJahr => $composableBuilder(
    column: $table.gueltigAbJahr,
    builder: (column) => column,
  );

  GeneratedColumn<double> get wert =>
      $composableBuilder(column: $table.wert, builder: (column) => column);

  GeneratedColumn<String> get bezeichnung => $composableBuilder(
    column: $table.bezeichnung,
    builder: (column) => column,
  );

  GeneratedColumn<String> get hinweis =>
      $composableBuilder(column: $table.hinweis, builder: (column) => column);
}

class $$ParameterwerteTableTableManager
    extends
        RootTableManager<
          _$AppDatenbank,
          $ParameterwerteTable,
          ParameterwertZeile,
          $$ParameterwerteTableFilterComposer,
          $$ParameterwerteTableOrderingComposer,
          $$ParameterwerteTableAnnotationComposer,
          $$ParameterwerteTableCreateCompanionBuilder,
          $$ParameterwerteTableUpdateCompanionBuilder,
          (
            ParameterwertZeile,
            BaseReferences<
              _$AppDatenbank,
              $ParameterwerteTable,
              ParameterwertZeile
            >,
          ),
          ParameterwertZeile,
          PrefetchHooks Function()
        > {
  $$ParameterwerteTableTableManager(
    _$AppDatenbank db,
    $ParameterwerteTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ParameterwerteTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ParameterwerteTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ParameterwerteTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> schluessel = const Value.absent(),
                Value<int> gueltigAbJahr = const Value.absent(),
                Value<double> wert = const Value.absent(),
                Value<String> bezeichnung = const Value.absent(),
                Value<String> hinweis = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ParameterwerteCompanion(
                schluessel: schluessel,
                gueltigAbJahr: gueltigAbJahr,
                wert: wert,
                bezeichnung: bezeichnung,
                hinweis: hinweis,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String schluessel,
                required int gueltigAbJahr,
                required double wert,
                required String bezeichnung,
                Value<String> hinweis = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ParameterwerteCompanion.insert(
                schluessel: schluessel,
                gueltigAbJahr: gueltigAbJahr,
                wert: wert,
                bezeichnung: bezeichnung,
                hinweis: hinweis,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ParameterwerteTable, ParameterwertZeile>(table),
                  BaseReferences<
                    _$AppDatenbank,
                    $ParameterwerteTable,
                    ParameterwertZeile
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ParameterwerteTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatenbank,
      $ParameterwerteTable,
      ParameterwertZeile,
      $$ParameterwerteTableFilterComposer,
      $$ParameterwerteTableOrderingComposer,
      $$ParameterwerteTableAnnotationComposer,
      $$ParameterwerteTableCreateCompanionBuilder,
      $$ParameterwerteTableUpdateCompanionBuilder,
      (
        ParameterwertZeile,
        BaseReferences<
          _$AppDatenbank,
          $ParameterwerteTable,
          ParameterwertZeile
        >,
      ),
      ParameterwertZeile,
      PrefetchHooks Function()
    >;

class $AppDatenbankManager {
  final _$AppDatenbank _db;
  $AppDatenbankManager(this._db);
  $$EinnahmenTableTableManager get einnahmen =>
      $$EinnahmenTableTableManager(_db, _db.einnahmen);
  $$AusgabenTableTableManager get ausgaben =>
      $$AusgabenTableTableManager(_db, _db.ausgaben);
  $$VertraegeTableTableManager get vertraege =>
      $$VertraegeTableTableManager(_db, _db.vertraege);
  $$KrediteTableTableManager get kredite =>
      $$KrediteTableTableManager(_db, _db.kredite);
  $$ZahlungenTableTableManager get zahlungen =>
      $$ZahlungenTableTableManager(_db, _db.zahlungen);
  $$BuchungenTableTableManager get buchungen =>
      $$BuchungenTableTableManager(_db, _db.buchungen);
  $$TermineTableTableManager get termine =>
      $$TermineTableTableManager(_db, _db.termine);
  $$AbrechnungenTableTableManager get abrechnungen =>
      $$AbrechnungenTableTableManager(_db, _db.abrechnungen);
  $$BudgetsTableTableManager get budgets =>
      $$BudgetsTableTableManager(_db, _db.budgets);
  $$VermoegenspositionenTableTableManager get vermoegenspositionen =>
      $$VermoegenspositionenTableTableManager(_db, _db.vermoegenspositionen);
  $$SparzieleTableTableManager get sparziele =>
      $$SparzieleTableTableManager(_db, _db.sparziele);
  $$VermoegensstaendeTableTableManager get vermoegensstaende =>
      $$VermoegensstaendeTableTableManager(_db, _db.vermoegensstaende);
  $$ZaehlerTableTableManager get zaehler =>
      $$ZaehlerTableTableManager(_db, _db.zaehler);
  $$ZaehlerstaendeTableTableManager get zaehlerstaende =>
      $$ZaehlerstaendeTableTableManager(_db, _db.zaehlerstaende);
  $$NebenkosteneckdatenTableTableManager get nebenkosteneckdaten =>
      $$NebenkosteneckdatenTableTableManager(_db, _db.nebenkosteneckdaten);
  $$NebenkostenpositionenTableTableManager get nebenkostenpositionen =>
      $$NebenkostenpositionenTableTableManager(_db, _db.nebenkostenpositionen);
  $$BaufinanzierungenTableTableManager get baufinanzierungen =>
      $$BaufinanzierungenTableTableManager(_db, _db.baufinanzierungen);
  $$JahreTableTableManager get jahre =>
      $$JahreTableTableManager(_db, _db.jahre);
  $$ErledigteAufgabenTableTableManager get erledigteAufgaben =>
      $$ErledigteAufgabenTableTableManager(_db, _db.erledigteAufgaben);
  $$SteuerbelegeTableTableManager get steuerbelege =>
      $$SteuerbelegeTableTableManager(_db, _db.steuerbelege);
  $$SteuerangabenTableTableManager get steuerangaben =>
      $$SteuerangabenTableTableManager(_db, _db.steuerangaben);
  $$SteuerjahreTableTableManager get steuerjahre =>
      $$SteuerjahreTableTableManager(_db, _db.steuerjahre);
  $$RentenangabenTableTableManager get rentenangaben =>
      $$RentenangabenTableTableManager(_db, _db.rentenangaben);
  $$RentenanpassungenTableTableManager get rentenanpassungen =>
      $$RentenanpassungenTableTableManager(_db, _db.rentenanpassungen);
  $$ZuschussangabenTableTableManager get zuschussangaben =>
      $$ZuschussangabenTableTableManager(_db, _db.zuschussangaben);
  $$SzenarioangabenTableTableManager get szenarioangaben =>
      $$SzenarioangabenTableTableManager(_db, _db.szenarioangaben);
  $$VersicherungenTableTableManager get versicherungen =>
      $$VersicherungenTableTableManager(_db, _db.versicherungen);
  $$StichworteTableTableManager get stichworte =>
      $$StichworteTableTableManager(_db, _db.stichworte);
  $$ImportzeilenTableTableManager get importzeilen =>
      $$ImportzeilenTableTableManager(_db, _db.importzeilen);
  $$PersonenTableTableManager get personen =>
      $$PersonenTableTableManager(_db, _db.personen);
  $$IntervalleTableTableManager get intervalle =>
      $$IntervalleTableTableManager(_db, _db.intervalle);
  $$ListenwerteTableTableManager get listenwerte =>
      $$ListenwerteTableTableManager(_db, _db.listenwerte);
  $$EinstellungenTableTableManager get einstellungen =>
      $$EinstellungenTableTableManager(_db, _db.einstellungen);
  $$ParameterwerteTableTableManager get parameterwerte =>
      $$ParameterwerteTableTableManager(_db, _db.parameterwerte);
}
