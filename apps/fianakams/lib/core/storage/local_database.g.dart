// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'local_database.dart';

// ignore_for_file: type=lint
class $StorageProbesTable extends StorageProbes with TableInfo<$StorageProbesTable, StorageProbe> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StorageProbesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'),
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, label, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'storage_probes';
  @override
  VerificationContext validateIntegrity(Insertable<StorageProbe> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('label')) {
      context.handle(_labelMeta, label.isAcceptableOrUnknown(data['label']!, _labelMeta));
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta, createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StorageProbe map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StorageProbe(
      id: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      label: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}label'])!,
      createdAt: attachedDatabase.typeMapping.read(DriftSqlType.dateTime, data['${effectivePrefix}created_at'])!,
    );
  }

  @override
  $StorageProbesTable createAlias(String alias) {
    return $StorageProbesTable(attachedDatabase, alias);
  }
}

class StorageProbe extends DataClass implements Insertable<StorageProbe> {
  final int id;
  final String label;
  final DateTime createdAt;
  const StorageProbe({required this.id, required this.label, required this.createdAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['label'] = Variable<String>(label);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  StorageProbesCompanion toCompanion(bool nullToAbsent) {
    return StorageProbesCompanion(id: Value(id), label: Value(label), createdAt: Value(createdAt));
  }

  factory StorageProbe.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StorageProbe(
      id: serializer.fromJson<int>(json['id']),
      label: serializer.fromJson<String>(json['label']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'label': serializer.toJson<String>(label),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  StorageProbe copyWith({int? id, String? label, DateTime? createdAt}) =>
      StorageProbe(id: id ?? this.id, label: label ?? this.label, createdAt: createdAt ?? this.createdAt);
  StorageProbe copyWithCompanion(StorageProbesCompanion data) {
    return StorageProbe(
      id: data.id.present ? data.id.value : this.id,
      label: data.label.present ? data.label.value : this.label,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StorageProbe(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, label, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StorageProbe && other.id == this.id && other.label == this.label && other.createdAt == this.createdAt);
}

class StorageProbesCompanion extends UpdateCompanion<StorageProbe> {
  final Value<int> id;
  final Value<String> label;
  final Value<DateTime> createdAt;
  const StorageProbesCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  StorageProbesCompanion.insert({this.id = const Value.absent(), required String label, required DateTime createdAt})
    : label = Value(label),
      createdAt = Value(createdAt);
  static Insertable<StorageProbe> custom({
    Expression<int>? id,
    Expression<String>? label,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (label != null) 'label': label,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  StorageProbesCompanion copyWith({Value<int>? id, Value<String>? label, Value<DateTime>? createdAt}) {
    return StorageProbesCompanion(
      id: id ?? this.id,
      label: label ?? this.label,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StorageProbesCompanion(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $TaskReportDraftsTable extends TaskReportDrafts with TableInfo<$TaskReportDraftsTable, TaskReportDraftRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TaskReportDraftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _organizationIdMeta = const VerificationMeta('organizationId');
  @override
  late final GeneratedColumn<String> organizationId = GeneratedColumn<String>(
    'organization_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _farmIdMeta = const VerificationMeta('farmId');
  @override
  late final GeneratedColumn<String> farmId = GeneratedColumn<String>(
    'farm_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _taskIdMeta = const VerificationMeta('taskId');
  @override
  late final GeneratedColumn<String> taskId = GeneratedColumn<String>(
    'task_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _commentMeta = const VerificationMeta('comment');
  @override
  late final GeneratedColumn<String> comment = GeneratedColumn<String>(
    'comment',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _quantityNoteMeta = const VerificationMeta('quantityNote');
  @override
  late final GeneratedColumn<String> quantityNote = GeneratedColumn<String>(
    'quantity_note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta('syncStatus');
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('local_draft'),
  );
  static const VerificationMeta _idempotencyKeyMeta = const VerificationMeta('idempotencyKey');
  @override
  late final GeneratedColumn<String> idempotencyKey = GeneratedColumn<String>(
    'idempotency_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _serverReportIdMeta = const VerificationMeta('serverReportId');
  @override
  late final GeneratedColumn<String> serverReportId = GeneratedColumn<String>(
    'server_report_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastSyncErrorMeta = const VerificationMeta('lastSyncError');
  @override
  late final GeneratedColumn<String> lastSyncError = GeneratedColumn<String>(
    'last_sync_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _previousRevisionMeta = const VerificationMeta('previousRevision');
  @override
  late final GeneratedColumn<int> previousRevision = GeneratedColumn<int>(
    'previous_revision',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta('updatedAt');
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    organizationId,
    farmId,
    taskId,
    userId,
    comment,
    quantityNote,
    syncStatus,
    idempotencyKey,
    serverReportId,
    lastSyncError,
    previousRevision,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'task_report_drafts';
  @override
  VerificationContext validateIntegrity(Insertable<TaskReportDraftRow> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('organization_id')) {
      context.handle(
        _organizationIdMeta,
        organizationId.isAcceptableOrUnknown(data['organization_id']!, _organizationIdMeta),
      );
    } else if (isInserting) {
      context.missing(_organizationIdMeta);
    }
    if (data.containsKey('farm_id')) {
      context.handle(_farmIdMeta, farmId.isAcceptableOrUnknown(data['farm_id']!, _farmIdMeta));
    } else if (isInserting) {
      context.missing(_farmIdMeta);
    }
    if (data.containsKey('task_id')) {
      context.handle(_taskIdMeta, taskId.isAcceptableOrUnknown(data['task_id']!, _taskIdMeta));
    } else if (isInserting) {
      context.missing(_taskIdMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(_userIdMeta, userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta));
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('comment')) {
      context.handle(_commentMeta, comment.isAcceptableOrUnknown(data['comment']!, _commentMeta));
    } else if (isInserting) {
      context.missing(_commentMeta);
    }
    if (data.containsKey('quantity_note')) {
      context.handle(_quantityNoteMeta, quantityNote.isAcceptableOrUnknown(data['quantity_note']!, _quantityNoteMeta));
    }
    if (data.containsKey('sync_status')) {
      context.handle(_syncStatusMeta, syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta));
    }
    if (data.containsKey('idempotency_key')) {
      context.handle(
        _idempotencyKeyMeta,
        idempotencyKey.isAcceptableOrUnknown(data['idempotency_key']!, _idempotencyKeyMeta),
      );
    }
    if (data.containsKey('server_report_id')) {
      context.handle(
        _serverReportIdMeta,
        serverReportId.isAcceptableOrUnknown(data['server_report_id']!, _serverReportIdMeta),
      );
    }
    if (data.containsKey('last_sync_error')) {
      context.handle(
        _lastSyncErrorMeta,
        lastSyncError.isAcceptableOrUnknown(data['last_sync_error']!, _lastSyncErrorMeta),
      );
    }
    if (data.containsKey('previous_revision')) {
      context.handle(
        _previousRevisionMeta,
        previousRevision.isAcceptableOrUnknown(data['previous_revision']!, _previousRevisionMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta, createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(_updatedAtMeta, updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta));
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {organizationId, userId, taskId},
  ];
  @override
  TaskReportDraftRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TaskReportDraftRow(
      id: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      organizationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}organization_id'],
      )!,
      farmId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}farm_id'])!,
      taskId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}task_id'])!,
      userId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}user_id'])!,
      comment: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}comment'])!,
      quantityNote: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}quantity_note']),
      syncStatus: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}sync_status'])!,
      idempotencyKey: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}idempotency_key']),
      serverReportId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}server_report_id'],
      ),
      lastSyncError: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}last_sync_error']),
      previousRevision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}previous_revision'],
      ),
      createdAt: attachedDatabase.typeMapping.read(DriftSqlType.dateTime, data['${effectivePrefix}created_at'])!,
      updatedAt: attachedDatabase.typeMapping.read(DriftSqlType.dateTime, data['${effectivePrefix}updated_at'])!,
    );
  }

  @override
  $TaskReportDraftsTable createAlias(String alias) {
    return $TaskReportDraftsTable(attachedDatabase, alias);
  }
}

class TaskReportDraftRow extends DataClass implements Insertable<TaskReportDraftRow> {
  final String id;
  final String organizationId;
  final String farmId;
  final String taskId;
  final String userId;
  final String comment;
  final String? quantityNote;
  final String syncStatus;
  final String? idempotencyKey;
  final String? serverReportId;
  final String? lastSyncError;
  final int? previousRevision;
  final DateTime createdAt;
  final DateTime updatedAt;
  const TaskReportDraftRow({
    required this.id,
    required this.organizationId,
    required this.farmId,
    required this.taskId,
    required this.userId,
    required this.comment,
    this.quantityNote,
    required this.syncStatus,
    this.idempotencyKey,
    this.serverReportId,
    this.lastSyncError,
    this.previousRevision,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['organization_id'] = Variable<String>(organizationId);
    map['farm_id'] = Variable<String>(farmId);
    map['task_id'] = Variable<String>(taskId);
    map['user_id'] = Variable<String>(userId);
    map['comment'] = Variable<String>(comment);
    if (!nullToAbsent || quantityNote != null) {
      map['quantity_note'] = Variable<String>(quantityNote);
    }
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || idempotencyKey != null) {
      map['idempotency_key'] = Variable<String>(idempotencyKey);
    }
    if (!nullToAbsent || serverReportId != null) {
      map['server_report_id'] = Variable<String>(serverReportId);
    }
    if (!nullToAbsent || lastSyncError != null) {
      map['last_sync_error'] = Variable<String>(lastSyncError);
    }
    if (!nullToAbsent || previousRevision != null) {
      map['previous_revision'] = Variable<int>(previousRevision);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  TaskReportDraftsCompanion toCompanion(bool nullToAbsent) {
    return TaskReportDraftsCompanion(
      id: Value(id),
      organizationId: Value(organizationId),
      farmId: Value(farmId),
      taskId: Value(taskId),
      userId: Value(userId),
      comment: Value(comment),
      quantityNote: quantityNote == null && nullToAbsent ? const Value.absent() : Value(quantityNote),
      syncStatus: Value(syncStatus),
      idempotencyKey: idempotencyKey == null && nullToAbsent ? const Value.absent() : Value(idempotencyKey),
      serverReportId: serverReportId == null && nullToAbsent ? const Value.absent() : Value(serverReportId),
      lastSyncError: lastSyncError == null && nullToAbsent ? const Value.absent() : Value(lastSyncError),
      previousRevision: previousRevision == null && nullToAbsent ? const Value.absent() : Value(previousRevision),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory TaskReportDraftRow.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TaskReportDraftRow(
      id: serializer.fromJson<String>(json['id']),
      organizationId: serializer.fromJson<String>(json['organizationId']),
      farmId: serializer.fromJson<String>(json['farmId']),
      taskId: serializer.fromJson<String>(json['taskId']),
      userId: serializer.fromJson<String>(json['userId']),
      comment: serializer.fromJson<String>(json['comment']),
      quantityNote: serializer.fromJson<String?>(json['quantityNote']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      idempotencyKey: serializer.fromJson<String?>(json['idempotencyKey']),
      serverReportId: serializer.fromJson<String?>(json['serverReportId']),
      lastSyncError: serializer.fromJson<String?>(json['lastSyncError']),
      previousRevision: serializer.fromJson<int?>(json['previousRevision']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'organizationId': serializer.toJson<String>(organizationId),
      'farmId': serializer.toJson<String>(farmId),
      'taskId': serializer.toJson<String>(taskId),
      'userId': serializer.toJson<String>(userId),
      'comment': serializer.toJson<String>(comment),
      'quantityNote': serializer.toJson<String?>(quantityNote),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'idempotencyKey': serializer.toJson<String?>(idempotencyKey),
      'serverReportId': serializer.toJson<String?>(serverReportId),
      'lastSyncError': serializer.toJson<String?>(lastSyncError),
      'previousRevision': serializer.toJson<int?>(previousRevision),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  TaskReportDraftRow copyWith({
    String? id,
    String? organizationId,
    String? farmId,
    String? taskId,
    String? userId,
    String? comment,
    Value<String?> quantityNote = const Value.absent(),
    String? syncStatus,
    Value<String?> idempotencyKey = const Value.absent(),
    Value<String?> serverReportId = const Value.absent(),
    Value<String?> lastSyncError = const Value.absent(),
    Value<int?> previousRevision = const Value.absent(),
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TaskReportDraftRow(
    id: id ?? this.id,
    organizationId: organizationId ?? this.organizationId,
    farmId: farmId ?? this.farmId,
    taskId: taskId ?? this.taskId,
    userId: userId ?? this.userId,
    comment: comment ?? this.comment,
    quantityNote: quantityNote.present ? quantityNote.value : this.quantityNote,
    syncStatus: syncStatus ?? this.syncStatus,
    idempotencyKey: idempotencyKey.present ? idempotencyKey.value : this.idempotencyKey,
    serverReportId: serverReportId.present ? serverReportId.value : this.serverReportId,
    lastSyncError: lastSyncError.present ? lastSyncError.value : this.lastSyncError,
    previousRevision: previousRevision.present ? previousRevision.value : this.previousRevision,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  TaskReportDraftRow copyWithCompanion(TaskReportDraftsCompanion data) {
    return TaskReportDraftRow(
      id: data.id.present ? data.id.value : this.id,
      organizationId: data.organizationId.present ? data.organizationId.value : this.organizationId,
      farmId: data.farmId.present ? data.farmId.value : this.farmId,
      taskId: data.taskId.present ? data.taskId.value : this.taskId,
      userId: data.userId.present ? data.userId.value : this.userId,
      comment: data.comment.present ? data.comment.value : this.comment,
      quantityNote: data.quantityNote.present ? data.quantityNote.value : this.quantityNote,
      syncStatus: data.syncStatus.present ? data.syncStatus.value : this.syncStatus,
      idempotencyKey: data.idempotencyKey.present ? data.idempotencyKey.value : this.idempotencyKey,
      serverReportId: data.serverReportId.present ? data.serverReportId.value : this.serverReportId,
      lastSyncError: data.lastSyncError.present ? data.lastSyncError.value : this.lastSyncError,
      previousRevision: data.previousRevision.present ? data.previousRevision.value : this.previousRevision,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TaskReportDraftRow(')
          ..write('id: $id, ')
          ..write('organizationId: $organizationId, ')
          ..write('farmId: $farmId, ')
          ..write('taskId: $taskId, ')
          ..write('userId: $userId, ')
          ..write('comment: $comment, ')
          ..write('quantityNote: $quantityNote, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('idempotencyKey: $idempotencyKey, ')
          ..write('serverReportId: $serverReportId, ')
          ..write('lastSyncError: $lastSyncError, ')
          ..write('previousRevision: $previousRevision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    organizationId,
    farmId,
    taskId,
    userId,
    comment,
    quantityNote,
    syncStatus,
    idempotencyKey,
    serverReportId,
    lastSyncError,
    previousRevision,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TaskReportDraftRow &&
          other.id == this.id &&
          other.organizationId == this.organizationId &&
          other.farmId == this.farmId &&
          other.taskId == this.taskId &&
          other.userId == this.userId &&
          other.comment == this.comment &&
          other.quantityNote == this.quantityNote &&
          other.syncStatus == this.syncStatus &&
          other.idempotencyKey == this.idempotencyKey &&
          other.serverReportId == this.serverReportId &&
          other.lastSyncError == this.lastSyncError &&
          other.previousRevision == this.previousRevision &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class TaskReportDraftsCompanion extends UpdateCompanion<TaskReportDraftRow> {
  final Value<String> id;
  final Value<String> organizationId;
  final Value<String> farmId;
  final Value<String> taskId;
  final Value<String> userId;
  final Value<String> comment;
  final Value<String?> quantityNote;
  final Value<String> syncStatus;
  final Value<String?> idempotencyKey;
  final Value<String?> serverReportId;
  final Value<String?> lastSyncError;
  final Value<int?> previousRevision;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const TaskReportDraftsCompanion({
    this.id = const Value.absent(),
    this.organizationId = const Value.absent(),
    this.farmId = const Value.absent(),
    this.taskId = const Value.absent(),
    this.userId = const Value.absent(),
    this.comment = const Value.absent(),
    this.quantityNote = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.idempotencyKey = const Value.absent(),
    this.serverReportId = const Value.absent(),
    this.lastSyncError = const Value.absent(),
    this.previousRevision = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TaskReportDraftsCompanion.insert({
    required String id,
    required String organizationId,
    required String farmId,
    required String taskId,
    required String userId,
    required String comment,
    this.quantityNote = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.idempotencyKey = const Value.absent(),
    this.serverReportId = const Value.absent(),
    this.lastSyncError = const Value.absent(),
    this.previousRevision = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       organizationId = Value(organizationId),
       farmId = Value(farmId),
       taskId = Value(taskId),
       userId = Value(userId),
       comment = Value(comment),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<TaskReportDraftRow> custom({
    Expression<String>? id,
    Expression<String>? organizationId,
    Expression<String>? farmId,
    Expression<String>? taskId,
    Expression<String>? userId,
    Expression<String>? comment,
    Expression<String>? quantityNote,
    Expression<String>? syncStatus,
    Expression<String>? idempotencyKey,
    Expression<String>? serverReportId,
    Expression<String>? lastSyncError,
    Expression<int>? previousRevision,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (organizationId != null) 'organization_id': organizationId,
      if (farmId != null) 'farm_id': farmId,
      if (taskId != null) 'task_id': taskId,
      if (userId != null) 'user_id': userId,
      if (comment != null) 'comment': comment,
      if (quantityNote != null) 'quantity_note': quantityNote,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (idempotencyKey != null) 'idempotency_key': idempotencyKey,
      if (serverReportId != null) 'server_report_id': serverReportId,
      if (lastSyncError != null) 'last_sync_error': lastSyncError,
      if (previousRevision != null) 'previous_revision': previousRevision,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TaskReportDraftsCompanion copyWith({
    Value<String>? id,
    Value<String>? organizationId,
    Value<String>? farmId,
    Value<String>? taskId,
    Value<String>? userId,
    Value<String>? comment,
    Value<String?>? quantityNote,
    Value<String>? syncStatus,
    Value<String?>? idempotencyKey,
    Value<String?>? serverReportId,
    Value<String?>? lastSyncError,
    Value<int?>? previousRevision,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return TaskReportDraftsCompanion(
      id: id ?? this.id,
      organizationId: organizationId ?? this.organizationId,
      farmId: farmId ?? this.farmId,
      taskId: taskId ?? this.taskId,
      userId: userId ?? this.userId,
      comment: comment ?? this.comment,
      quantityNote: quantityNote ?? this.quantityNote,
      syncStatus: syncStatus ?? this.syncStatus,
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
      serverReportId: serverReportId ?? this.serverReportId,
      lastSyncError: lastSyncError ?? this.lastSyncError,
      previousRevision: previousRevision ?? this.previousRevision,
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
    if (organizationId.present) {
      map['organization_id'] = Variable<String>(organizationId.value);
    }
    if (farmId.present) {
      map['farm_id'] = Variable<String>(farmId.value);
    }
    if (taskId.present) {
      map['task_id'] = Variable<String>(taskId.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (comment.present) {
      map['comment'] = Variable<String>(comment.value);
    }
    if (quantityNote.present) {
      map['quantity_note'] = Variable<String>(quantityNote.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (idempotencyKey.present) {
      map['idempotency_key'] = Variable<String>(idempotencyKey.value);
    }
    if (serverReportId.present) {
      map['server_report_id'] = Variable<String>(serverReportId.value);
    }
    if (lastSyncError.present) {
      map['last_sync_error'] = Variable<String>(lastSyncError.value);
    }
    if (previousRevision.present) {
      map['previous_revision'] = Variable<int>(previousRevision.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TaskReportDraftsCompanion(')
          ..write('id: $id, ')
          ..write('organizationId: $organizationId, ')
          ..write('farmId: $farmId, ')
          ..write('taskId: $taskId, ')
          ..write('userId: $userId, ')
          ..write('comment: $comment, ')
          ..write('quantityNote: $quantityNote, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('idempotencyKey: $idempotencyKey, ')
          ..write('serverReportId: $serverReportId, ')
          ..write('lastSyncError: $lastSyncError, ')
          ..write('previousRevision: $previousRevision, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PendingTaskReportPhotosTable extends PendingTaskReportPhotos
    with TableInfo<$PendingTaskReportPhotosTable, PendingTaskReportPhotoRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PendingTaskReportPhotosTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _draftIdMeta = const VerificationMeta('draftId');
  @override
  late final GeneratedColumn<String> draftId = GeneratedColumn<String>(
    'draft_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('REFERENCES task_report_drafts (id) ON DELETE CASCADE'),
  );
  static const VerificationMeta _organizationIdMeta = const VerificationMeta('organizationId');
  @override
  late final GeneratedColumn<String> organizationId = GeneratedColumn<String>(
    'organization_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _farmIdMeta = const VerificationMeta('farmId');
  @override
  late final GeneratedColumn<String> farmId = GeneratedColumn<String>(
    'farm_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _taskIdMeta = const VerificationMeta('taskId');
  @override
  late final GeneratedColumn<String> taskId = GeneratedColumn<String>(
    'task_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta('fileName');
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta('mimeType');
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta('sizeBytes');
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bytesMeta = const VerificationMeta('bytes');
  @override
  late final GeneratedColumn<Uint8List> bytes = GeneratedColumn<Uint8List>(
    'bytes',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _uploadStatusMeta = const VerificationMeta('uploadStatus');
  @override
  late final GeneratedColumn<String> uploadStatus = GeneratedColumn<String>(
    'upload_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending_upload'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    draftId,
    organizationId,
    farmId,
    taskId,
    userId,
    fileName,
    mimeType,
    sizeBytes,
    bytes,
    uploadStatus,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pending_task_report_photos';
  @override
  VerificationContext validateIntegrity(Insertable<PendingTaskReportPhotoRow> instance, {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('draft_id')) {
      context.handle(_draftIdMeta, draftId.isAcceptableOrUnknown(data['draft_id']!, _draftIdMeta));
    } else if (isInserting) {
      context.missing(_draftIdMeta);
    }
    if (data.containsKey('organization_id')) {
      context.handle(
        _organizationIdMeta,
        organizationId.isAcceptableOrUnknown(data['organization_id']!, _organizationIdMeta),
      );
    } else if (isInserting) {
      context.missing(_organizationIdMeta);
    }
    if (data.containsKey('farm_id')) {
      context.handle(_farmIdMeta, farmId.isAcceptableOrUnknown(data['farm_id']!, _farmIdMeta));
    } else if (isInserting) {
      context.missing(_farmIdMeta);
    }
    if (data.containsKey('task_id')) {
      context.handle(_taskIdMeta, taskId.isAcceptableOrUnknown(data['task_id']!, _taskIdMeta));
    } else if (isInserting) {
      context.missing(_taskIdMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(_userIdMeta, userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta));
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('file_name')) {
      context.handle(_fileNameMeta, fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta));
    } else if (isInserting) {
      context.missing(_fileNameMeta);
    }
    if (data.containsKey('mime_type')) {
      context.handle(_mimeTypeMeta, mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta));
    } else if (isInserting) {
      context.missing(_mimeTypeMeta);
    }
    if (data.containsKey('size_bytes')) {
      context.handle(_sizeBytesMeta, sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta));
    } else if (isInserting) {
      context.missing(_sizeBytesMeta);
    }
    if (data.containsKey('bytes')) {
      context.handle(_bytesMeta, bytes.isAcceptableOrUnknown(data['bytes']!, _bytesMeta));
    } else if (isInserting) {
      context.missing(_bytesMeta);
    }
    if (data.containsKey('upload_status')) {
      context.handle(_uploadStatusMeta, uploadStatus.isAcceptableOrUnknown(data['upload_status']!, _uploadStatusMeta));
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta, createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PendingTaskReportPhotoRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PendingTaskReportPhotoRow(
      id: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      draftId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}draft_id'])!,
      organizationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}organization_id'],
      )!,
      farmId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}farm_id'])!,
      taskId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}task_id'])!,
      userId: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}user_id'])!,
      fileName: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}file_name'])!,
      mimeType: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}mime_type'])!,
      sizeBytes: attachedDatabase.typeMapping.read(DriftSqlType.int, data['${effectivePrefix}size_bytes'])!,
      bytes: attachedDatabase.typeMapping.read(DriftSqlType.blob, data['${effectivePrefix}bytes'])!,
      uploadStatus: attachedDatabase.typeMapping.read(DriftSqlType.string, data['${effectivePrefix}upload_status'])!,
      createdAt: attachedDatabase.typeMapping.read(DriftSqlType.dateTime, data['${effectivePrefix}created_at'])!,
    );
  }

  @override
  $PendingTaskReportPhotosTable createAlias(String alias) {
    return $PendingTaskReportPhotosTable(attachedDatabase, alias);
  }
}

class PendingTaskReportPhotoRow extends DataClass implements Insertable<PendingTaskReportPhotoRow> {
  final String id;
  final String draftId;
  final String organizationId;
  final String farmId;
  final String taskId;
  final String userId;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final Uint8List bytes;
  final String uploadStatus;
  final DateTime createdAt;
  const PendingTaskReportPhotoRow({
    required this.id,
    required this.draftId,
    required this.organizationId,
    required this.farmId,
    required this.taskId,
    required this.userId,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    required this.bytes,
    required this.uploadStatus,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['draft_id'] = Variable<String>(draftId);
    map['organization_id'] = Variable<String>(organizationId);
    map['farm_id'] = Variable<String>(farmId);
    map['task_id'] = Variable<String>(taskId);
    map['user_id'] = Variable<String>(userId);
    map['file_name'] = Variable<String>(fileName);
    map['mime_type'] = Variable<String>(mimeType);
    map['size_bytes'] = Variable<int>(sizeBytes);
    map['bytes'] = Variable<Uint8List>(bytes);
    map['upload_status'] = Variable<String>(uploadStatus);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  PendingTaskReportPhotosCompanion toCompanion(bool nullToAbsent) {
    return PendingTaskReportPhotosCompanion(
      id: Value(id),
      draftId: Value(draftId),
      organizationId: Value(organizationId),
      farmId: Value(farmId),
      taskId: Value(taskId),
      userId: Value(userId),
      fileName: Value(fileName),
      mimeType: Value(mimeType),
      sizeBytes: Value(sizeBytes),
      bytes: Value(bytes),
      uploadStatus: Value(uploadStatus),
      createdAt: Value(createdAt),
    );
  }

  factory PendingTaskReportPhotoRow.fromJson(Map<String, dynamic> json, {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PendingTaskReportPhotoRow(
      id: serializer.fromJson<String>(json['id']),
      draftId: serializer.fromJson<String>(json['draftId']),
      organizationId: serializer.fromJson<String>(json['organizationId']),
      farmId: serializer.fromJson<String>(json['farmId']),
      taskId: serializer.fromJson<String>(json['taskId']),
      userId: serializer.fromJson<String>(json['userId']),
      fileName: serializer.fromJson<String>(json['fileName']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      bytes: serializer.fromJson<Uint8List>(json['bytes']),
      uploadStatus: serializer.fromJson<String>(json['uploadStatus']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'draftId': serializer.toJson<String>(draftId),
      'organizationId': serializer.toJson<String>(organizationId),
      'farmId': serializer.toJson<String>(farmId),
      'taskId': serializer.toJson<String>(taskId),
      'userId': serializer.toJson<String>(userId),
      'fileName': serializer.toJson<String>(fileName),
      'mimeType': serializer.toJson<String>(mimeType),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'bytes': serializer.toJson<Uint8List>(bytes),
      'uploadStatus': serializer.toJson<String>(uploadStatus),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  PendingTaskReportPhotoRow copyWith({
    String? id,
    String? draftId,
    String? organizationId,
    String? farmId,
    String? taskId,
    String? userId,
    String? fileName,
    String? mimeType,
    int? sizeBytes,
    Uint8List? bytes,
    String? uploadStatus,
    DateTime? createdAt,
  }) => PendingTaskReportPhotoRow(
    id: id ?? this.id,
    draftId: draftId ?? this.draftId,
    organizationId: organizationId ?? this.organizationId,
    farmId: farmId ?? this.farmId,
    taskId: taskId ?? this.taskId,
    userId: userId ?? this.userId,
    fileName: fileName ?? this.fileName,
    mimeType: mimeType ?? this.mimeType,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    bytes: bytes ?? this.bytes,
    uploadStatus: uploadStatus ?? this.uploadStatus,
    createdAt: createdAt ?? this.createdAt,
  );
  PendingTaskReportPhotoRow copyWithCompanion(PendingTaskReportPhotosCompanion data) {
    return PendingTaskReportPhotoRow(
      id: data.id.present ? data.id.value : this.id,
      draftId: data.draftId.present ? data.draftId.value : this.draftId,
      organizationId: data.organizationId.present ? data.organizationId.value : this.organizationId,
      farmId: data.farmId.present ? data.farmId.value : this.farmId,
      taskId: data.taskId.present ? data.taskId.value : this.taskId,
      userId: data.userId.present ? data.userId.value : this.userId,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      bytes: data.bytes.present ? data.bytes.value : this.bytes,
      uploadStatus: data.uploadStatus.present ? data.uploadStatus.value : this.uploadStatus,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PendingTaskReportPhotoRow(')
          ..write('id: $id, ')
          ..write('draftId: $draftId, ')
          ..write('organizationId: $organizationId, ')
          ..write('farmId: $farmId, ')
          ..write('taskId: $taskId, ')
          ..write('userId: $userId, ')
          ..write('fileName: $fileName, ')
          ..write('mimeType: $mimeType, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('bytes: $bytes, ')
          ..write('uploadStatus: $uploadStatus, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    draftId,
    organizationId,
    farmId,
    taskId,
    userId,
    fileName,
    mimeType,
    sizeBytes,
    $driftBlobEquality.hash(bytes),
    uploadStatus,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PendingTaskReportPhotoRow &&
          other.id == this.id &&
          other.draftId == this.draftId &&
          other.organizationId == this.organizationId &&
          other.farmId == this.farmId &&
          other.taskId == this.taskId &&
          other.userId == this.userId &&
          other.fileName == this.fileName &&
          other.mimeType == this.mimeType &&
          other.sizeBytes == this.sizeBytes &&
          $driftBlobEquality.equals(other.bytes, this.bytes) &&
          other.uploadStatus == this.uploadStatus &&
          other.createdAt == this.createdAt);
}

class PendingTaskReportPhotosCompanion extends UpdateCompanion<PendingTaskReportPhotoRow> {
  final Value<String> id;
  final Value<String> draftId;
  final Value<String> organizationId;
  final Value<String> farmId;
  final Value<String> taskId;
  final Value<String> userId;
  final Value<String> fileName;
  final Value<String> mimeType;
  final Value<int> sizeBytes;
  final Value<Uint8List> bytes;
  final Value<String> uploadStatus;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const PendingTaskReportPhotosCompanion({
    this.id = const Value.absent(),
    this.draftId = const Value.absent(),
    this.organizationId = const Value.absent(),
    this.farmId = const Value.absent(),
    this.taskId = const Value.absent(),
    this.userId = const Value.absent(),
    this.fileName = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.bytes = const Value.absent(),
    this.uploadStatus = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PendingTaskReportPhotosCompanion.insert({
    required String id,
    required String draftId,
    required String organizationId,
    required String farmId,
    required String taskId,
    required String userId,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    required Uint8List bytes,
    this.uploadStatus = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       draftId = Value(draftId),
       organizationId = Value(organizationId),
       farmId = Value(farmId),
       taskId = Value(taskId),
       userId = Value(userId),
       fileName = Value(fileName),
       mimeType = Value(mimeType),
       sizeBytes = Value(sizeBytes),
       bytes = Value(bytes),
       createdAt = Value(createdAt);
  static Insertable<PendingTaskReportPhotoRow> custom({
    Expression<String>? id,
    Expression<String>? draftId,
    Expression<String>? organizationId,
    Expression<String>? farmId,
    Expression<String>? taskId,
    Expression<String>? userId,
    Expression<String>? fileName,
    Expression<String>? mimeType,
    Expression<int>? sizeBytes,
    Expression<Uint8List>? bytes,
    Expression<String>? uploadStatus,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (draftId != null) 'draft_id': draftId,
      if (organizationId != null) 'organization_id': organizationId,
      if (farmId != null) 'farm_id': farmId,
      if (taskId != null) 'task_id': taskId,
      if (userId != null) 'user_id': userId,
      if (fileName != null) 'file_name': fileName,
      if (mimeType != null) 'mime_type': mimeType,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (bytes != null) 'bytes': bytes,
      if (uploadStatus != null) 'upload_status': uploadStatus,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PendingTaskReportPhotosCompanion copyWith({
    Value<String>? id,
    Value<String>? draftId,
    Value<String>? organizationId,
    Value<String>? farmId,
    Value<String>? taskId,
    Value<String>? userId,
    Value<String>? fileName,
    Value<String>? mimeType,
    Value<int>? sizeBytes,
    Value<Uint8List>? bytes,
    Value<String>? uploadStatus,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return PendingTaskReportPhotosCompanion(
      id: id ?? this.id,
      draftId: draftId ?? this.draftId,
      organizationId: organizationId ?? this.organizationId,
      farmId: farmId ?? this.farmId,
      taskId: taskId ?? this.taskId,
      userId: userId ?? this.userId,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      bytes: bytes ?? this.bytes,
      uploadStatus: uploadStatus ?? this.uploadStatus,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (draftId.present) {
      map['draft_id'] = Variable<String>(draftId.value);
    }
    if (organizationId.present) {
      map['organization_id'] = Variable<String>(organizationId.value);
    }
    if (farmId.present) {
      map['farm_id'] = Variable<String>(farmId.value);
    }
    if (taskId.present) {
      map['task_id'] = Variable<String>(taskId.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (bytes.present) {
      map['bytes'] = Variable<Uint8List>(bytes.value);
    }
    if (uploadStatus.present) {
      map['upload_status'] = Variable<String>(uploadStatus.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PendingTaskReportPhotosCompanion(')
          ..write('id: $id, ')
          ..write('draftId: $draftId, ')
          ..write('organizationId: $organizationId, ')
          ..write('farmId: $farmId, ')
          ..write('taskId: $taskId, ')
          ..write('userId: $userId, ')
          ..write('fileName: $fileName, ')
          ..write('mimeType: $mimeType, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('bytes: $bytes, ')
          ..write('uploadStatus: $uploadStatus, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$LocalDatabase extends GeneratedDatabase {
  _$LocalDatabase(QueryExecutor e) : super(e);
  $LocalDatabaseManager get managers => $LocalDatabaseManager(this);
  late final $StorageProbesTable storageProbes = $StorageProbesTable(this);
  late final $TaskReportDraftsTable taskReportDrafts = $TaskReportDraftsTable(this);
  late final $PendingTaskReportPhotosTable pendingTaskReportPhotos = $PendingTaskReportPhotosTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [storageProbes, taskReportDrafts, pendingTaskReportPhotos];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName('task_report_drafts', limitUpdateKind: UpdateKind.delete),
      result: [TableUpdate('pending_task_report_photos', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$StorageProbesTableCreateCompanionBuilder =
    StorageProbesCompanion Function({Value<int> id, required String label, required DateTime createdAt});
typedef $$StorageProbesTableUpdateCompanionBuilder =
    StorageProbesCompanion Function({Value<int> id, Value<String> label, Value<DateTime> createdAt});

class $$StorageProbesTableFilterComposer extends Composer<_$LocalDatabase, $StorageProbesTable> {
  $$StorageProbesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnFilters(column));
}

class $$StorageProbesTableOrderingComposer extends Composer<_$LocalDatabase, $StorageProbesTable> {
  $$StorageProbesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnOrderings(column));
}

class $$StorageProbesTableAnnotationComposer extends Composer<_$LocalDatabase, $StorageProbesTable> {
  $$StorageProbesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get label => $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt => $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$StorageProbesTableTableManager
    extends
        RootTableManager<
          _$LocalDatabase,
          $StorageProbesTable,
          StorageProbe,
          $$StorageProbesTableFilterComposer,
          $$StorageProbesTableOrderingComposer,
          $$StorageProbesTableAnnotationComposer,
          $$StorageProbesTableCreateCompanionBuilder,
          $$StorageProbesTableUpdateCompanionBuilder,
          (StorageProbe, BaseReferences<_$LocalDatabase, $StorageProbesTable, StorageProbe>),
          StorageProbe,
          PrefetchHooks Function()
        > {
  $$StorageProbesTableTableManager(_$LocalDatabase db, $StorageProbesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$StorageProbesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$StorageProbesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$StorageProbesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => StorageProbesCompanion(id: id, label: label, createdAt: createdAt),
          createCompanionCallback:
              ({Value<int> id = const Value.absent(), required String label, required DateTime createdAt}) =>
                  StorageProbesCompanion.insert(id: id, label: label, createdAt: createdAt),
          withReferenceMapper: (p0) => p0.map((e) => (e.readTable(table), BaseReferences(db, table, e))).toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StorageProbesTableProcessedTableManager =
    ProcessedTableManager<
      _$LocalDatabase,
      $StorageProbesTable,
      StorageProbe,
      $$StorageProbesTableFilterComposer,
      $$StorageProbesTableOrderingComposer,
      $$StorageProbesTableAnnotationComposer,
      $$StorageProbesTableCreateCompanionBuilder,
      $$StorageProbesTableUpdateCompanionBuilder,
      (StorageProbe, BaseReferences<_$LocalDatabase, $StorageProbesTable, StorageProbe>),
      StorageProbe,
      PrefetchHooks Function()
    >;
typedef $$TaskReportDraftsTableCreateCompanionBuilder =
    TaskReportDraftsCompanion Function({
      required String id,
      required String organizationId,
      required String farmId,
      required String taskId,
      required String userId,
      required String comment,
      Value<String?> quantityNote,
      Value<String> syncStatus,
      Value<String?> idempotencyKey,
      Value<String?> serverReportId,
      Value<String?> lastSyncError,
      Value<int?> previousRevision,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$TaskReportDraftsTableUpdateCompanionBuilder =
    TaskReportDraftsCompanion Function({
      Value<String> id,
      Value<String> organizationId,
      Value<String> farmId,
      Value<String> taskId,
      Value<String> userId,
      Value<String> comment,
      Value<String?> quantityNote,
      Value<String> syncStatus,
      Value<String?> idempotencyKey,
      Value<String?> serverReportId,
      Value<String?> lastSyncError,
      Value<int?> previousRevision,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

final class $$TaskReportDraftsTableReferences
    extends BaseReferences<_$LocalDatabase, $TaskReportDraftsTable, TaskReportDraftRow> {
  $$TaskReportDraftsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$PendingTaskReportPhotosTable, List<PendingTaskReportPhotoRow>>
  _pendingTaskReportPhotosRefsTable(_$LocalDatabase db) => MultiTypedResultKey.fromTable(
    db.pendingTaskReportPhotos,
    aliasName: 'task_report_drafts__id__pending_task_report_photos__draft_id',
  );

  $$PendingTaskReportPhotosTableProcessedTableManager get pendingTaskReportPhotosRefs {
    final manager = $$PendingTaskReportPhotosTableTableManager(
      $_db,
      $_db.pendingTaskReportPhotos,
    ).filter((f) => f.draftId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_pendingTaskReportPhotosRefsTable($_db));
    return ProcessedTableManager(manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$TaskReportDraftsTableFilterComposer extends Composer<_$LocalDatabase, $TaskReportDraftsTable> {
  $$TaskReportDraftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get organizationId =>
      $composableBuilder(column: $table.organizationId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get farmId =>
      $composableBuilder(column: $table.farmId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get taskId =>
      $composableBuilder(column: $table.taskId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get comment =>
      $composableBuilder(column: $table.comment, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get quantityNote =>
      $composableBuilder(column: $table.quantityNote, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get syncStatus =>
      $composableBuilder(column: $table.syncStatus, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get idempotencyKey =>
      $composableBuilder(column: $table.idempotencyKey, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get serverReportId =>
      $composableBuilder(column: $table.serverReportId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get lastSyncError =>
      $composableBuilder(column: $table.lastSyncError, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get previousRevision =>
      $composableBuilder(column: $table.previousRevision, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => ColumnFilters(column));

  Expression<bool> pendingTaskReportPhotosRefs(
    Expression<bool> Function($$PendingTaskReportPhotosTableFilterComposer f) f,
  ) {
    final $$PendingTaskReportPhotosTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pendingTaskReportPhotos,
      getReferencedColumn: (t) => t.draftId,
      builder: (joinBuilder, {$addJoinBuilderToRootComposer, $removeJoinBuilderFromRootComposer}) =>
          $$PendingTaskReportPhotosTableFilterComposer(
            $db: $db,
            $table: $db.pendingTaskReportPhotos,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer: $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TaskReportDraftsTableOrderingComposer extends Composer<_$LocalDatabase, $TaskReportDraftsTable> {
  $$TaskReportDraftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get organizationId =>
      $composableBuilder(column: $table.organizationId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get farmId =>
      $composableBuilder(column: $table.farmId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get taskId =>
      $composableBuilder(column: $table.taskId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get comment =>
      $composableBuilder(column: $table.comment, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get quantityNote =>
      $composableBuilder(column: $table.quantityNote, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get syncStatus =>
      $composableBuilder(column: $table.syncStatus, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get idempotencyKey =>
      $composableBuilder(column: $table.idempotencyKey, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get serverReportId =>
      $composableBuilder(column: $table.serverReportId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get lastSyncError =>
      $composableBuilder(column: $table.lastSyncError, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get previousRevision =>
      $composableBuilder(column: $table.previousRevision, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => ColumnOrderings(column));
}

class $$TaskReportDraftsTableAnnotationComposer extends Composer<_$LocalDatabase, $TaskReportDraftsTable> {
  $$TaskReportDraftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get organizationId =>
      $composableBuilder(column: $table.organizationId, builder: (column) => column);

  GeneratedColumn<String> get farmId => $composableBuilder(column: $table.farmId, builder: (column) => column);

  GeneratedColumn<String> get taskId => $composableBuilder(column: $table.taskId, builder: (column) => column);

  GeneratedColumn<String> get userId => $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get comment => $composableBuilder(column: $table.comment, builder: (column) => column);

  GeneratedColumn<String> get quantityNote =>
      $composableBuilder(column: $table.quantityNote, builder: (column) => column);

  GeneratedColumn<String> get syncStatus => $composableBuilder(column: $table.syncStatus, builder: (column) => column);

  GeneratedColumn<String> get idempotencyKey =>
      $composableBuilder(column: $table.idempotencyKey, builder: (column) => column);

  GeneratedColumn<String> get serverReportId =>
      $composableBuilder(column: $table.serverReportId, builder: (column) => column);

  GeneratedColumn<String> get lastSyncError =>
      $composableBuilder(column: $table.lastSyncError, builder: (column) => column);

  GeneratedColumn<int> get previousRevision =>
      $composableBuilder(column: $table.previousRevision, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt => $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt => $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  Expression<T> pendingTaskReportPhotosRefs<T extends Object>(
    Expression<T> Function($$PendingTaskReportPhotosTableAnnotationComposer a) f,
  ) {
    final $$PendingTaskReportPhotosTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pendingTaskReportPhotos,
      getReferencedColumn: (t) => t.draftId,
      builder: (joinBuilder, {$addJoinBuilderToRootComposer, $removeJoinBuilderFromRootComposer}) =>
          $$PendingTaskReportPhotosTableAnnotationComposer(
            $db: $db,
            $table: $db.pendingTaskReportPhotos,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer: $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TaskReportDraftsTableTableManager
    extends
        RootTableManager<
          _$LocalDatabase,
          $TaskReportDraftsTable,
          TaskReportDraftRow,
          $$TaskReportDraftsTableFilterComposer,
          $$TaskReportDraftsTableOrderingComposer,
          $$TaskReportDraftsTableAnnotationComposer,
          $$TaskReportDraftsTableCreateCompanionBuilder,
          $$TaskReportDraftsTableUpdateCompanionBuilder,
          (TaskReportDraftRow, $$TaskReportDraftsTableReferences),
          TaskReportDraftRow,
          PrefetchHooks Function({bool pendingTaskReportPhotosRefs})
        > {
  $$TaskReportDraftsTableTableManager(_$LocalDatabase db, $TaskReportDraftsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$TaskReportDraftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$TaskReportDraftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$TaskReportDraftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> organizationId = const Value.absent(),
                Value<String> farmId = const Value.absent(),
                Value<String> taskId = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<String> comment = const Value.absent(),
                Value<String?> quantityNote = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<String?> idempotencyKey = const Value.absent(),
                Value<String?> serverReportId = const Value.absent(),
                Value<String?> lastSyncError = const Value.absent(),
                Value<int?> previousRevision = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TaskReportDraftsCompanion(
                id: id,
                organizationId: organizationId,
                farmId: farmId,
                taskId: taskId,
                userId: userId,
                comment: comment,
                quantityNote: quantityNote,
                syncStatus: syncStatus,
                idempotencyKey: idempotencyKey,
                serverReportId: serverReportId,
                lastSyncError: lastSyncError,
                previousRevision: previousRevision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String organizationId,
                required String farmId,
                required String taskId,
                required String userId,
                required String comment,
                Value<String?> quantityNote = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<String?> idempotencyKey = const Value.absent(),
                Value<String?> serverReportId = const Value.absent(),
                Value<String?> lastSyncError = const Value.absent(),
                Value<int?> previousRevision = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => TaskReportDraftsCompanion.insert(
                id: id,
                organizationId: organizationId,
                farmId: farmId,
                taskId: taskId,
                userId: userId,
                comment: comment,
                quantityNote: quantityNote,
                syncStatus: syncStatus,
                idempotencyKey: idempotencyKey,
                serverReportId: serverReportId,
                lastSyncError: lastSyncError,
                previousRevision: previousRevision,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) =>
              p0.map((e) => (e.readTable(table), $$TaskReportDraftsTableReferences(db, table, e))).toList(),
          prefetchHooksCallback: ({pendingTaskReportPhotosRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (pendingTaskReportPhotosRefs) db.pendingTaskReportPhotos],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (pendingTaskReportPhotosRefs)
                    await $_getPrefetchedData<TaskReportDraftRow, $TaskReportDraftsTable, PendingTaskReportPhotoRow>(
                      currentTable: table,
                      referencedTable: $$TaskReportDraftsTableReferences._pendingTaskReportPhotosRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$TaskReportDraftsTableReferences(db, table, p0).pendingTaskReportPhotosRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where((e) => e.draftId == item.id),
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$TaskReportDraftsTableProcessedTableManager =
    ProcessedTableManager<
      _$LocalDatabase,
      $TaskReportDraftsTable,
      TaskReportDraftRow,
      $$TaskReportDraftsTableFilterComposer,
      $$TaskReportDraftsTableOrderingComposer,
      $$TaskReportDraftsTableAnnotationComposer,
      $$TaskReportDraftsTableCreateCompanionBuilder,
      $$TaskReportDraftsTableUpdateCompanionBuilder,
      (TaskReportDraftRow, $$TaskReportDraftsTableReferences),
      TaskReportDraftRow,
      PrefetchHooks Function({bool pendingTaskReportPhotosRefs})
    >;
typedef $$PendingTaskReportPhotosTableCreateCompanionBuilder =
    PendingTaskReportPhotosCompanion Function({
      required String id,
      required String draftId,
      required String organizationId,
      required String farmId,
      required String taskId,
      required String userId,
      required String fileName,
      required String mimeType,
      required int sizeBytes,
      required Uint8List bytes,
      Value<String> uploadStatus,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$PendingTaskReportPhotosTableUpdateCompanionBuilder =
    PendingTaskReportPhotosCompanion Function({
      Value<String> id,
      Value<String> draftId,
      Value<String> organizationId,
      Value<String> farmId,
      Value<String> taskId,
      Value<String> userId,
      Value<String> fileName,
      Value<String> mimeType,
      Value<int> sizeBytes,
      Value<Uint8List> bytes,
      Value<String> uploadStatus,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

final class $$PendingTaskReportPhotosTableReferences
    extends BaseReferences<_$LocalDatabase, $PendingTaskReportPhotosTable, PendingTaskReportPhotoRow> {
  $$PendingTaskReportPhotosTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $TaskReportDraftsTable _draftIdTable(_$LocalDatabase db) =>
      db.taskReportDrafts.createAlias('pending_task_report_photos__draft_id__task_report_drafts__id');

  $$TaskReportDraftsTableProcessedTableManager get draftId {
    final $_column = $_itemColumn<String>('draft_id')!;

    final manager = $$TaskReportDraftsTableTableManager(
      $_db,
      $_db.taskReportDrafts,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_draftIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$PendingTaskReportPhotosTableFilterComposer extends Composer<_$LocalDatabase, $PendingTaskReportPhotosTable> {
  $$PendingTaskReportPhotosTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get organizationId =>
      $composableBuilder(column: $table.organizationId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get farmId =>
      $composableBuilder(column: $table.farmId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get taskId =>
      $composableBuilder(column: $table.taskId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => ColumnFilters(column));

  ColumnFilters<Uint8List> get bytes =>
      $composableBuilder(column: $table.bytes, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get uploadStatus =>
      $composableBuilder(column: $table.uploadStatus, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnFilters(column));

  $$TaskReportDraftsTableFilterComposer get draftId {
    final $$TaskReportDraftsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.draftId,
      referencedTable: $db.taskReportDrafts,
      getReferencedColumn: (t) => t.id,
      builder: (joinBuilder, {$addJoinBuilderToRootComposer, $removeJoinBuilderFromRootComposer}) =>
          $$TaskReportDraftsTableFilterComposer(
            $db: $db,
            $table: $db.taskReportDrafts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer: $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PendingTaskReportPhotosTableOrderingComposer extends Composer<_$LocalDatabase, $PendingTaskReportPhotosTable> {
  $$PendingTaskReportPhotosTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get organizationId =>
      $composableBuilder(column: $table.organizationId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get farmId =>
      $composableBuilder(column: $table.farmId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get taskId =>
      $composableBuilder(column: $table.taskId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<Uint8List> get bytes =>
      $composableBuilder(column: $table.bytes, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get uploadStatus =>
      $composableBuilder(column: $table.uploadStatus, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  $$TaskReportDraftsTableOrderingComposer get draftId {
    final $$TaskReportDraftsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.draftId,
      referencedTable: $db.taskReportDrafts,
      getReferencedColumn: (t) => t.id,
      builder: (joinBuilder, {$addJoinBuilderToRootComposer, $removeJoinBuilderFromRootComposer}) =>
          $$TaskReportDraftsTableOrderingComposer(
            $db: $db,
            $table: $db.taskReportDrafts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer: $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PendingTaskReportPhotosTableAnnotationComposer
    extends Composer<_$LocalDatabase, $PendingTaskReportPhotosTable> {
  $$PendingTaskReportPhotosTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id => $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get organizationId =>
      $composableBuilder(column: $table.organizationId, builder: (column) => column);

  GeneratedColumn<String> get farmId => $composableBuilder(column: $table.farmId, builder: (column) => column);

  GeneratedColumn<String> get taskId => $composableBuilder(column: $table.taskId, builder: (column) => column);

  GeneratedColumn<String> get userId => $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get fileName => $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<String> get mimeType => $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<int> get sizeBytes => $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<Uint8List> get bytes => $composableBuilder(column: $table.bytes, builder: (column) => column);

  GeneratedColumn<String> get uploadStatus =>
      $composableBuilder(column: $table.uploadStatus, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt => $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$TaskReportDraftsTableAnnotationComposer get draftId {
    final $$TaskReportDraftsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.draftId,
      referencedTable: $db.taskReportDrafts,
      getReferencedColumn: (t) => t.id,
      builder: (joinBuilder, {$addJoinBuilderToRootComposer, $removeJoinBuilderFromRootComposer}) =>
          $$TaskReportDraftsTableAnnotationComposer(
            $db: $db,
            $table: $db.taskReportDrafts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer: $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PendingTaskReportPhotosTableTableManager
    extends
        RootTableManager<
          _$LocalDatabase,
          $PendingTaskReportPhotosTable,
          PendingTaskReportPhotoRow,
          $$PendingTaskReportPhotosTableFilterComposer,
          $$PendingTaskReportPhotosTableOrderingComposer,
          $$PendingTaskReportPhotosTableAnnotationComposer,
          $$PendingTaskReportPhotosTableCreateCompanionBuilder,
          $$PendingTaskReportPhotosTableUpdateCompanionBuilder,
          (PendingTaskReportPhotoRow, $$PendingTaskReportPhotosTableReferences),
          PendingTaskReportPhotoRow,
          PrefetchHooks Function({bool draftId})
        > {
  $$PendingTaskReportPhotosTableTableManager(_$LocalDatabase db, $PendingTaskReportPhotosTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () => $$PendingTaskReportPhotosTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => $$PendingTaskReportPhotosTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => $$PendingTaskReportPhotosTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> draftId = const Value.absent(),
                Value<String> organizationId = const Value.absent(),
                Value<String> farmId = const Value.absent(),
                Value<String> taskId = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<String> mimeType = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<Uint8List> bytes = const Value.absent(),
                Value<String> uploadStatus = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PendingTaskReportPhotosCompanion(
                id: id,
                draftId: draftId,
                organizationId: organizationId,
                farmId: farmId,
                taskId: taskId,
                userId: userId,
                fileName: fileName,
                mimeType: mimeType,
                sizeBytes: sizeBytes,
                bytes: bytes,
                uploadStatus: uploadStatus,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String draftId,
                required String organizationId,
                required String farmId,
                required String taskId,
                required String userId,
                required String fileName,
                required String mimeType,
                required int sizeBytes,
                required Uint8List bytes,
                Value<String> uploadStatus = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => PendingTaskReportPhotosCompanion.insert(
                id: id,
                draftId: draftId,
                organizationId: organizationId,
                farmId: farmId,
                taskId: taskId,
                userId: userId,
                fileName: fileName,
                mimeType: mimeType,
                sizeBytes: sizeBytes,
                bytes: bytes,
                uploadStatus: uploadStatus,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) =>
              p0.map((e) => (e.readTable(table), $$PendingTaskReportPhotosTableReferences(db, table, e))).toList(),
          prefetchHooksCallback: ({draftId = false}) {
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
                    if (draftId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.draftId,
                                referencedTable: $$PendingTaskReportPhotosTableReferences._draftIdTable(db),
                                referencedColumn: $$PendingTaskReportPhotosTableReferences._draftIdTable(db).id,
                              )
                              as T;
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

typedef $$PendingTaskReportPhotosTableProcessedTableManager =
    ProcessedTableManager<
      _$LocalDatabase,
      $PendingTaskReportPhotosTable,
      PendingTaskReportPhotoRow,
      $$PendingTaskReportPhotosTableFilterComposer,
      $$PendingTaskReportPhotosTableOrderingComposer,
      $$PendingTaskReportPhotosTableAnnotationComposer,
      $$PendingTaskReportPhotosTableCreateCompanionBuilder,
      $$PendingTaskReportPhotosTableUpdateCompanionBuilder,
      (PendingTaskReportPhotoRow, $$PendingTaskReportPhotosTableReferences),
      PendingTaskReportPhotoRow,
      PrefetchHooks Function({bool draftId})
    >;

class $LocalDatabaseManager {
  final _$LocalDatabase _db;
  $LocalDatabaseManager(this._db);
  $$StorageProbesTableTableManager get storageProbes => $$StorageProbesTableTableManager(_db, _db.storageProbes);
  $$TaskReportDraftsTableTableManager get taskReportDrafts =>
      $$TaskReportDraftsTableTableManager(_db, _db.taskReportDrafts);
  $$PendingTaskReportPhotosTableTableManager get pendingTaskReportPhotos =>
      $$PendingTaskReportPhotosTableTableManager(_db, _db.pendingTaskReportPhotos);
}
