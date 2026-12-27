// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $ContactsTable extends Contacts with TableInfo<$ContactsTable, Contact> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ContactsTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _nicknameMeta = const VerificationMeta(
    'nickname',
  );
  @override
  late final GeneratedColumn<String> nickname = GeneratedColumn<String>(
    'nickname',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _publicKeyMeta = const VerificationMeta(
    'publicKey',
  );
  @override
  late final GeneratedColumn<String> publicKey = GeneratedColumn<String>(
    'public_key',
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
    defaultValue: const Constant('active'),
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
  @override
  List<GeneratedColumn> get $columns => [
    deviceId,
    nickname,
    publicKey,
    status,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'contacts';
  @override
  VerificationContext validateIntegrity(
    Insertable<Contact> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('nickname')) {
      context.handle(
        _nicknameMeta,
        nickname.isAcceptableOrUnknown(data['nickname']!, _nicknameMeta),
      );
    }
    if (data.containsKey('public_key')) {
      context.handle(
        _publicKeyMeta,
        publicKey.isAcceptableOrUnknown(data['public_key']!, _publicKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_publicKeyMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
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
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {deviceId};
  @override
  Contact map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Contact(
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      nickname: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}nickname'],
      ),
      publicKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}public_key'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ContactsTable createAlias(String alias) {
    return $ContactsTable(attachedDatabase, alias);
  }
}

class Contact extends DataClass implements Insertable<Contact> {
  final String deviceId;
  final String? nickname;
  final String publicKey;
  final String status;
  final int createdAt;
  const Contact({
    required this.deviceId,
    this.nickname,
    required this.publicKey,
    required this.status,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['device_id'] = Variable<String>(deviceId);
    if (!nullToAbsent || nickname != null) {
      map['nickname'] = Variable<String>(nickname);
    }
    map['public_key'] = Variable<String>(publicKey);
    map['status'] = Variable<String>(status);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  ContactsCompanion toCompanion(bool nullToAbsent) {
    return ContactsCompanion(
      deviceId: Value(deviceId),
      nickname: nickname == null && nullToAbsent
          ? const Value.absent()
          : Value(nickname),
      publicKey: Value(publicKey),
      status: Value(status),
      createdAt: Value(createdAt),
    );
  }

  factory Contact.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Contact(
      deviceId: serializer.fromJson<String>(json['deviceId']),
      nickname: serializer.fromJson<String?>(json['nickname']),
      publicKey: serializer.fromJson<String>(json['publicKey']),
      status: serializer.fromJson<String>(json['status']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'deviceId': serializer.toJson<String>(deviceId),
      'nickname': serializer.toJson<String?>(nickname),
      'publicKey': serializer.toJson<String>(publicKey),
      'status': serializer.toJson<String>(status),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  Contact copyWith({
    String? deviceId,
    Value<String?> nickname = const Value.absent(),
    String? publicKey,
    String? status,
    int? createdAt,
  }) => Contact(
    deviceId: deviceId ?? this.deviceId,
    nickname: nickname.present ? nickname.value : this.nickname,
    publicKey: publicKey ?? this.publicKey,
    status: status ?? this.status,
    createdAt: createdAt ?? this.createdAt,
  );
  Contact copyWithCompanion(ContactsCompanion data) {
    return Contact(
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      nickname: data.nickname.present ? data.nickname.value : this.nickname,
      publicKey: data.publicKey.present ? data.publicKey.value : this.publicKey,
      status: data.status.present ? data.status.value : this.status,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Contact(')
          ..write('deviceId: $deviceId, ')
          ..write('nickname: $nickname, ')
          ..write('publicKey: $publicKey, ')
          ..write('status: $status, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(deviceId, nickname, publicKey, status, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Contact &&
          other.deviceId == this.deviceId &&
          other.nickname == this.nickname &&
          other.publicKey == this.publicKey &&
          other.status == this.status &&
          other.createdAt == this.createdAt);
}

class ContactsCompanion extends UpdateCompanion<Contact> {
  final Value<String> deviceId;
  final Value<String?> nickname;
  final Value<String> publicKey;
  final Value<String> status;
  final Value<int> createdAt;
  final Value<int> rowid;
  const ContactsCompanion({
    this.deviceId = const Value.absent(),
    this.nickname = const Value.absent(),
    this.publicKey = const Value.absent(),
    this.status = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ContactsCompanion.insert({
    required String deviceId,
    this.nickname = const Value.absent(),
    required String publicKey,
    this.status = const Value.absent(),
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : deviceId = Value(deviceId),
       publicKey = Value(publicKey),
       createdAt = Value(createdAt);
  static Insertable<Contact> custom({
    Expression<String>? deviceId,
    Expression<String>? nickname,
    Expression<String>? publicKey,
    Expression<String>? status,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (deviceId != null) 'device_id': deviceId,
      if (nickname != null) 'nickname': nickname,
      if (publicKey != null) 'public_key': publicKey,
      if (status != null) 'status': status,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ContactsCompanion copyWith({
    Value<String>? deviceId,
    Value<String?>? nickname,
    Value<String>? publicKey,
    Value<String>? status,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return ContactsCompanion(
      deviceId: deviceId ?? this.deviceId,
      nickname: nickname ?? this.nickname,
      publicKey: publicKey ?? this.publicKey,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (nickname.present) {
      map['nickname'] = Variable<String>(nickname.value);
    }
    if (publicKey.present) {
      map['public_key'] = Variable<String>(publicKey.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ContactsCompanion(')
          ..write('deviceId: $deviceId, ')
          ..write('nickname: $nickname, ')
          ..write('publicKey: $publicKey, ')
          ..write('status: $status, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MessagesTable extends Messages with TableInfo<$MessagesTable, Message> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MessagesTable(this.attachedDatabase, [this._alias]);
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
  static const VerificationMeta _conversationIdMeta = const VerificationMeta(
    'conversationId',
  );
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fromIdMeta = const VerificationMeta('fromId');
  @override
  late final GeneratedColumn<String> fromId = GeneratedColumn<String>(
    'from_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ciphertextMeta = const VerificationMeta(
    'ciphertext',
  );
  @override
  late final GeneratedColumn<String> ciphertext = GeneratedColumn<String>(
    'ciphertext',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _plaintextMeta = const VerificationMeta(
    'plaintext',
  );
  @override
  late final GeneratedColumn<String> plaintext = GeneratedColumn<String>(
    'plaintext',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sentAtMeta = const VerificationMeta('sentAt');
  @override
  late final GeneratedColumn<int> sentAt = GeneratedColumn<int>(
    'sent_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deliveredMeta = const VerificationMeta(
    'delivered',
  );
  @override
  late final GeneratedColumn<bool> delivered = GeneratedColumn<bool>(
    'delivered',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("delivered" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _readMeta = const VerificationMeta('read');
  @override
  late final GeneratedColumn<bool> read = GeneratedColumn<bool>(
    'read',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("read" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _isQueuedMeta = const VerificationMeta(
    'isQueued',
  );
  @override
  late final GeneratedColumn<bool> isQueued = GeneratedColumn<bool>(
    'is_queued',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_queued" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _seenAtMeta = const VerificationMeta('seenAt');
  @override
  late final GeneratedColumn<int> seenAt = GeneratedColumn<int>(
    'seen_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    conversationId,
    fromId,
    ciphertext,
    plaintext,
    sentAt,
    delivered,
    read,
    messageId,
    isQueued,
    seenAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<Message> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(
          data['conversation_id']!,
          _conversationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_conversationIdMeta);
    }
    if (data.containsKey('from_id')) {
      context.handle(
        _fromIdMeta,
        fromId.isAcceptableOrUnknown(data['from_id']!, _fromIdMeta),
      );
    } else if (isInserting) {
      context.missing(_fromIdMeta);
    }
    if (data.containsKey('ciphertext')) {
      context.handle(
        _ciphertextMeta,
        ciphertext.isAcceptableOrUnknown(data['ciphertext']!, _ciphertextMeta),
      );
    } else if (isInserting) {
      context.missing(_ciphertextMeta);
    }
    if (data.containsKey('plaintext')) {
      context.handle(
        _plaintextMeta,
        plaintext.isAcceptableOrUnknown(data['plaintext']!, _plaintextMeta),
      );
    }
    if (data.containsKey('sent_at')) {
      context.handle(
        _sentAtMeta,
        sentAt.isAcceptableOrUnknown(data['sent_at']!, _sentAtMeta),
      );
    } else if (isInserting) {
      context.missing(_sentAtMeta);
    }
    if (data.containsKey('delivered')) {
      context.handle(
        _deliveredMeta,
        delivered.isAcceptableOrUnknown(data['delivered']!, _deliveredMeta),
      );
    }
    if (data.containsKey('read')) {
      context.handle(
        _readMeta,
        read.isAcceptableOrUnknown(data['read']!, _readMeta),
      );
    }
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('is_queued')) {
      context.handle(
        _isQueuedMeta,
        isQueued.isAcceptableOrUnknown(data['is_queued']!, _isQueuedMeta),
      );
    }
    if (data.containsKey('seen_at')) {
      context.handle(
        _seenAtMeta,
        seenAt.isAcceptableOrUnknown(data['seen_at']!, _seenAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Message map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Message(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      fromId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}from_id'],
      )!,
      ciphertext: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ciphertext'],
      )!,
      plaintext: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plaintext'],
      ),
      sentAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sent_at'],
      )!,
      delivered: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}delivered'],
      )!,
      read: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}read'],
      )!,
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      isQueued: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_queued'],
      )!,
      seenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seen_at'],
      ),
    );
  }

  @override
  $MessagesTable createAlias(String alias) {
    return $MessagesTable(attachedDatabase, alias);
  }
}

class Message extends DataClass implements Insertable<Message> {
  final int id;
  final String conversationId;
  final String fromId;
  final String ciphertext;
  final String? plaintext;
  final int sentAt;
  final bool delivered;
  final bool read;
  final String messageId;
  final bool isQueued;

  /// When the other person saw this message (only for messages I sent).
  final int? seenAt;
  const Message({
    required this.id,
    required this.conversationId,
    required this.fromId,
    required this.ciphertext,
    this.plaintext,
    required this.sentAt,
    required this.delivered,
    required this.read,
    required this.messageId,
    required this.isQueued,
    this.seenAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['conversation_id'] = Variable<String>(conversationId);
    map['from_id'] = Variable<String>(fromId);
    map['ciphertext'] = Variable<String>(ciphertext);
    if (!nullToAbsent || plaintext != null) {
      map['plaintext'] = Variable<String>(plaintext);
    }
    map['sent_at'] = Variable<int>(sentAt);
    map['delivered'] = Variable<bool>(delivered);
    map['read'] = Variable<bool>(read);
    map['message_id'] = Variable<String>(messageId);
    map['is_queued'] = Variable<bool>(isQueued);
    if (!nullToAbsent || seenAt != null) {
      map['seen_at'] = Variable<int>(seenAt);
    }
    return map;
  }

  MessagesCompanion toCompanion(bool nullToAbsent) {
    return MessagesCompanion(
      id: Value(id),
      conversationId: Value(conversationId),
      fromId: Value(fromId),
      ciphertext: Value(ciphertext),
      plaintext: plaintext == null && nullToAbsent
          ? const Value.absent()
          : Value(plaintext),
      sentAt: Value(sentAt),
      delivered: Value(delivered),
      read: Value(read),
      messageId: Value(messageId),
      isQueued: Value(isQueued),
      seenAt: seenAt == null && nullToAbsent
          ? const Value.absent()
          : Value(seenAt),
    );
  }

  factory Message.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Message(
      id: serializer.fromJson<int>(json['id']),
      conversationId: serializer.fromJson<String>(json['conversationId']),
      fromId: serializer.fromJson<String>(json['fromId']),
      ciphertext: serializer.fromJson<String>(json['ciphertext']),
      plaintext: serializer.fromJson<String?>(json['plaintext']),
      sentAt: serializer.fromJson<int>(json['sentAt']),
      delivered: serializer.fromJson<bool>(json['delivered']),
      read: serializer.fromJson<bool>(json['read']),
      messageId: serializer.fromJson<String>(json['messageId']),
      isQueued: serializer.fromJson<bool>(json['isQueued']),
      seenAt: serializer.fromJson<int?>(json['seenAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'conversationId': serializer.toJson<String>(conversationId),
      'fromId': serializer.toJson<String>(fromId),
      'ciphertext': serializer.toJson<String>(ciphertext),
      'plaintext': serializer.toJson<String?>(plaintext),
      'sentAt': serializer.toJson<int>(sentAt),
      'delivered': serializer.toJson<bool>(delivered),
      'read': serializer.toJson<bool>(read),
      'messageId': serializer.toJson<String>(messageId),
      'isQueued': serializer.toJson<bool>(isQueued),
      'seenAt': serializer.toJson<int?>(seenAt),
    };
  }

  Message copyWith({
    int? id,
    String? conversationId,
    String? fromId,
    String? ciphertext,
    Value<String?> plaintext = const Value.absent(),
    int? sentAt,
    bool? delivered,
    bool? read,
    String? messageId,
    bool? isQueued,
    Value<int?> seenAt = const Value.absent(),
  }) => Message(
    id: id ?? this.id,
    conversationId: conversationId ?? this.conversationId,
    fromId: fromId ?? this.fromId,
    ciphertext: ciphertext ?? this.ciphertext,
    plaintext: plaintext.present ? plaintext.value : this.plaintext,
    sentAt: sentAt ?? this.sentAt,
    delivered: delivered ?? this.delivered,
    read: read ?? this.read,
    messageId: messageId ?? this.messageId,
    isQueued: isQueued ?? this.isQueued,
    seenAt: seenAt.present ? seenAt.value : this.seenAt,
  );
  Message copyWithCompanion(MessagesCompanion data) {
    return Message(
      id: data.id.present ? data.id.value : this.id,
      conversationId: data.conversationId.present
          ? data.conversationId.value
          : this.conversationId,
      fromId: data.fromId.present ? data.fromId.value : this.fromId,
      ciphertext: data.ciphertext.present
          ? data.ciphertext.value
          : this.ciphertext,
      plaintext: data.plaintext.present ? data.plaintext.value : this.plaintext,
      sentAt: data.sentAt.present ? data.sentAt.value : this.sentAt,
      delivered: data.delivered.present ? data.delivered.value : this.delivered,
      read: data.read.present ? data.read.value : this.read,
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      isQueued: data.isQueued.present ? data.isQueued.value : this.isQueued,
      seenAt: data.seenAt.present ? data.seenAt.value : this.seenAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Message(')
          ..write('id: $id, ')
          ..write('conversationId: $conversationId, ')
          ..write('fromId: $fromId, ')
          ..write('ciphertext: $ciphertext, ')
          ..write('plaintext: $plaintext, ')
          ..write('sentAt: $sentAt, ')
          ..write('delivered: $delivered, ')
          ..write('read: $read, ')
          ..write('messageId: $messageId, ')
          ..write('isQueued: $isQueued, ')
          ..write('seenAt: $seenAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    conversationId,
    fromId,
    ciphertext,
    plaintext,
    sentAt,
    delivered,
    read,
    messageId,
    isQueued,
    seenAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Message &&
          other.id == this.id &&
          other.conversationId == this.conversationId &&
          other.fromId == this.fromId &&
          other.ciphertext == this.ciphertext &&
          other.plaintext == this.plaintext &&
          other.sentAt == this.sentAt &&
          other.delivered == this.delivered &&
          other.read == this.read &&
          other.messageId == this.messageId &&
          other.isQueued == this.isQueued &&
          other.seenAt == this.seenAt);
}

class MessagesCompanion extends UpdateCompanion<Message> {
  final Value<int> id;
  final Value<String> conversationId;
  final Value<String> fromId;
  final Value<String> ciphertext;
  final Value<String?> plaintext;
  final Value<int> sentAt;
  final Value<bool> delivered;
  final Value<bool> read;
  final Value<String> messageId;
  final Value<bool> isQueued;
  final Value<int?> seenAt;
  const MessagesCompanion({
    this.id = const Value.absent(),
    this.conversationId = const Value.absent(),
    this.fromId = const Value.absent(),
    this.ciphertext = const Value.absent(),
    this.plaintext = const Value.absent(),
    this.sentAt = const Value.absent(),
    this.delivered = const Value.absent(),
    this.read = const Value.absent(),
    this.messageId = const Value.absent(),
    this.isQueued = const Value.absent(),
    this.seenAt = const Value.absent(),
  });
  MessagesCompanion.insert({
    this.id = const Value.absent(),
    required String conversationId,
    required String fromId,
    required String ciphertext,
    this.plaintext = const Value.absent(),
    required int sentAt,
    this.delivered = const Value.absent(),
    this.read = const Value.absent(),
    required String messageId,
    this.isQueued = const Value.absent(),
    this.seenAt = const Value.absent(),
  }) : conversationId = Value(conversationId),
       fromId = Value(fromId),
       ciphertext = Value(ciphertext),
       sentAt = Value(sentAt),
       messageId = Value(messageId);
  static Insertable<Message> custom({
    Expression<int>? id,
    Expression<String>? conversationId,
    Expression<String>? fromId,
    Expression<String>? ciphertext,
    Expression<String>? plaintext,
    Expression<int>? sentAt,
    Expression<bool>? delivered,
    Expression<bool>? read,
    Expression<String>? messageId,
    Expression<bool>? isQueued,
    Expression<int>? seenAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (conversationId != null) 'conversation_id': conversationId,
      if (fromId != null) 'from_id': fromId,
      if (ciphertext != null) 'ciphertext': ciphertext,
      if (plaintext != null) 'plaintext': plaintext,
      if (sentAt != null) 'sent_at': sentAt,
      if (delivered != null) 'delivered': delivered,
      if (read != null) 'read': read,
      if (messageId != null) 'message_id': messageId,
      if (isQueued != null) 'is_queued': isQueued,
      if (seenAt != null) 'seen_at': seenAt,
    });
  }

  MessagesCompanion copyWith({
    Value<int>? id,
    Value<String>? conversationId,
    Value<String>? fromId,
    Value<String>? ciphertext,
    Value<String?>? plaintext,
    Value<int>? sentAt,
    Value<bool>? delivered,
    Value<bool>? read,
    Value<String>? messageId,
    Value<bool>? isQueued,
    Value<int?>? seenAt,
  }) {
    return MessagesCompanion(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      fromId: fromId ?? this.fromId,
      ciphertext: ciphertext ?? this.ciphertext,
      plaintext: plaintext ?? this.plaintext,
      sentAt: sentAt ?? this.sentAt,
      delivered: delivered ?? this.delivered,
      read: read ?? this.read,
      messageId: messageId ?? this.messageId,
      isQueued: isQueued ?? this.isQueued,
      seenAt: seenAt ?? this.seenAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (fromId.present) {
      map['from_id'] = Variable<String>(fromId.value);
    }
    if (ciphertext.present) {
      map['ciphertext'] = Variable<String>(ciphertext.value);
    }
    if (plaintext.present) {
      map['plaintext'] = Variable<String>(plaintext.value);
    }
    if (sentAt.present) {
      map['sent_at'] = Variable<int>(sentAt.value);
    }
    if (delivered.present) {
      map['delivered'] = Variable<bool>(delivered.value);
    }
    if (read.present) {
      map['read'] = Variable<bool>(read.value);
    }
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (isQueued.present) {
      map['is_queued'] = Variable<bool>(isQueued.value);
    }
    if (seenAt.present) {
      map['seen_at'] = Variable<int>(seenAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessagesCompanion(')
          ..write('id: $id, ')
          ..write('conversationId: $conversationId, ')
          ..write('fromId: $fromId, ')
          ..write('ciphertext: $ciphertext, ')
          ..write('plaintext: $plaintext, ')
          ..write('sentAt: $sentAt, ')
          ..write('delivered: $delivered, ')
          ..write('read: $read, ')
          ..write('messageId: $messageId, ')
          ..write('isQueued: $isQueued, ')
          ..write('seenAt: $seenAt')
          ..write(')'))
        .toString();
  }
}

class $PeerRequestsTable extends PeerRequests
    with TableInfo<$PeerRequestsTable, PeerRequest> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PeerRequestsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fromDeviceIdMeta = const VerificationMeta(
    'fromDeviceId',
  );
  @override
  late final GeneratedColumn<String> fromDeviceId = GeneratedColumn<String>(
    'from_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _receivedAtMeta = const VerificationMeta(
    'receivedAt',
  );
  @override
  late final GeneratedColumn<int> receivedAt = GeneratedColumn<int>(
    'received_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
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
  @override
  List<GeneratedColumn> get $columns => [id, fromDeviceId, receivedAt, status];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'peer_requests';
  @override
  VerificationContext validateIntegrity(
    Insertable<PeerRequest> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('from_device_id')) {
      context.handle(
        _fromDeviceIdMeta,
        fromDeviceId.isAcceptableOrUnknown(
          data['from_device_id']!,
          _fromDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fromDeviceIdMeta);
    }
    if (data.containsKey('received_at')) {
      context.handle(
        _receivedAtMeta,
        receivedAt.isAcceptableOrUnknown(data['received_at']!, _receivedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_receivedAtMeta);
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
  PeerRequest map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PeerRequest(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      fromDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}from_device_id'],
      )!,
      receivedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}received_at'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
    );
  }

  @override
  $PeerRequestsTable createAlias(String alias) {
    return $PeerRequestsTable(attachedDatabase, alias);
  }
}

class PeerRequest extends DataClass implements Insertable<PeerRequest> {
  final String id;
  final String fromDeviceId;
  final int receivedAt;
  final String status;
  const PeerRequest({
    required this.id,
    required this.fromDeviceId,
    required this.receivedAt,
    required this.status,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['from_device_id'] = Variable<String>(fromDeviceId);
    map['received_at'] = Variable<int>(receivedAt);
    map['status'] = Variable<String>(status);
    return map;
  }

  PeerRequestsCompanion toCompanion(bool nullToAbsent) {
    return PeerRequestsCompanion(
      id: Value(id),
      fromDeviceId: Value(fromDeviceId),
      receivedAt: Value(receivedAt),
      status: Value(status),
    );
  }

  factory PeerRequest.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PeerRequest(
      id: serializer.fromJson<String>(json['id']),
      fromDeviceId: serializer.fromJson<String>(json['fromDeviceId']),
      receivedAt: serializer.fromJson<int>(json['receivedAt']),
      status: serializer.fromJson<String>(json['status']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'fromDeviceId': serializer.toJson<String>(fromDeviceId),
      'receivedAt': serializer.toJson<int>(receivedAt),
      'status': serializer.toJson<String>(status),
    };
  }

  PeerRequest copyWith({
    String? id,
    String? fromDeviceId,
    int? receivedAt,
    String? status,
  }) => PeerRequest(
    id: id ?? this.id,
    fromDeviceId: fromDeviceId ?? this.fromDeviceId,
    receivedAt: receivedAt ?? this.receivedAt,
    status: status ?? this.status,
  );
  PeerRequest copyWithCompanion(PeerRequestsCompanion data) {
    return PeerRequest(
      id: data.id.present ? data.id.value : this.id,
      fromDeviceId: data.fromDeviceId.present
          ? data.fromDeviceId.value
          : this.fromDeviceId,
      receivedAt: data.receivedAt.present
          ? data.receivedAt.value
          : this.receivedAt,
      status: data.status.present ? data.status.value : this.status,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PeerRequest(')
          ..write('id: $id, ')
          ..write('fromDeviceId: $fromDeviceId, ')
          ..write('receivedAt: $receivedAt, ')
          ..write('status: $status')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, fromDeviceId, receivedAt, status);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PeerRequest &&
          other.id == this.id &&
          other.fromDeviceId == this.fromDeviceId &&
          other.receivedAt == this.receivedAt &&
          other.status == this.status);
}

class PeerRequestsCompanion extends UpdateCompanion<PeerRequest> {
  final Value<String> id;
  final Value<String> fromDeviceId;
  final Value<int> receivedAt;
  final Value<String> status;
  final Value<int> rowid;
  const PeerRequestsCompanion({
    this.id = const Value.absent(),
    this.fromDeviceId = const Value.absent(),
    this.receivedAt = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PeerRequestsCompanion.insert({
    required String id,
    required String fromDeviceId,
    required int receivedAt,
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       fromDeviceId = Value(fromDeviceId),
       receivedAt = Value(receivedAt);
  static Insertable<PeerRequest> custom({
    Expression<String>? id,
    Expression<String>? fromDeviceId,
    Expression<int>? receivedAt,
    Expression<String>? status,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (fromDeviceId != null) 'from_device_id': fromDeviceId,
      if (receivedAt != null) 'received_at': receivedAt,
      if (status != null) 'status': status,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PeerRequestsCompanion copyWith({
    Value<String>? id,
    Value<String>? fromDeviceId,
    Value<int>? receivedAt,
    Value<String>? status,
    Value<int>? rowid,
  }) {
    return PeerRequestsCompanion(
      id: id ?? this.id,
      fromDeviceId: fromDeviceId ?? this.fromDeviceId,
      receivedAt: receivedAt ?? this.receivedAt,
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
    if (fromDeviceId.present) {
      map['from_device_id'] = Variable<String>(fromDeviceId.value);
    }
    if (receivedAt.present) {
      map['received_at'] = Variable<int>(receivedAt.value);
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
    return (StringBuffer('PeerRequestsCompanion(')
          ..write('id: $id, ')
          ..write('fromDeviceId: $fromDeviceId, ')
          ..write('receivedAt: $receivedAt, ')
          ..write('status: $status, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReactionsTable extends Reactions
    with TableInfo<$ReactionsTable, Reaction> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReactionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reactorIdMeta = const VerificationMeta(
    'reactorId',
  );
  @override
  late final GeneratedColumn<String> reactorId = GeneratedColumn<String>(
    'reactor_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _emojiMeta = const VerificationMeta('emoji');
  @override
  late final GeneratedColumn<String> emoji = GeneratedColumn<String>(
    'emoji',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<int> at = GeneratedColumn<int>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [messageId, reactorId, emoji, at];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'reactions';
  @override
  VerificationContext validateIntegrity(
    Insertable<Reaction> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('reactor_id')) {
      context.handle(
        _reactorIdMeta,
        reactorId.isAcceptableOrUnknown(data['reactor_id']!, _reactorIdMeta),
      );
    } else if (isInserting) {
      context.missing(_reactorIdMeta);
    }
    if (data.containsKey('emoji')) {
      context.handle(
        _emojiMeta,
        emoji.isAcceptableOrUnknown(data['emoji']!, _emojiMeta),
      );
    } else if (isInserting) {
      context.missing(_emojiMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {messageId, reactorId};
  @override
  Reaction map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Reaction(
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      reactorId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reactor_id'],
      )!,
      emoji: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}emoji'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}at'],
      )!,
    );
  }

  @override
  $ReactionsTable createAlias(String alias) {
    return $ReactionsTable(attachedDatabase, alias);
  }
}

class Reaction extends DataClass implements Insertable<Reaction> {
  final String messageId;
  final String reactorId;
  final String emoji;
  final int at;
  const Reaction({
    required this.messageId,
    required this.reactorId,
    required this.emoji,
    required this.at,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['message_id'] = Variable<String>(messageId);
    map['reactor_id'] = Variable<String>(reactorId);
    map['emoji'] = Variable<String>(emoji);
    map['at'] = Variable<int>(at);
    return map;
  }

  ReactionsCompanion toCompanion(bool nullToAbsent) {
    return ReactionsCompanion(
      messageId: Value(messageId),
      reactorId: Value(reactorId),
      emoji: Value(emoji),
      at: Value(at),
    );
  }

  factory Reaction.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Reaction(
      messageId: serializer.fromJson<String>(json['messageId']),
      reactorId: serializer.fromJson<String>(json['reactorId']),
      emoji: serializer.fromJson<String>(json['emoji']),
      at: serializer.fromJson<int>(json['at']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'messageId': serializer.toJson<String>(messageId),
      'reactorId': serializer.toJson<String>(reactorId),
      'emoji': serializer.toJson<String>(emoji),
      'at': serializer.toJson<int>(at),
    };
  }

  Reaction copyWith({
    String? messageId,
    String? reactorId,
    String? emoji,
    int? at,
  }) => Reaction(
    messageId: messageId ?? this.messageId,
    reactorId: reactorId ?? this.reactorId,
    emoji: emoji ?? this.emoji,
    at: at ?? this.at,
  );
  Reaction copyWithCompanion(ReactionsCompanion data) {
    return Reaction(
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      reactorId: data.reactorId.present ? data.reactorId.value : this.reactorId,
      emoji: data.emoji.present ? data.emoji.value : this.emoji,
      at: data.at.present ? data.at.value : this.at,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Reaction(')
          ..write('messageId: $messageId, ')
          ..write('reactorId: $reactorId, ')
          ..write('emoji: $emoji, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(messageId, reactorId, emoji, at);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Reaction &&
          other.messageId == this.messageId &&
          other.reactorId == this.reactorId &&
          other.emoji == this.emoji &&
          other.at == this.at);
}

class ReactionsCompanion extends UpdateCompanion<Reaction> {
  final Value<String> messageId;
  final Value<String> reactorId;
  final Value<String> emoji;
  final Value<int> at;
  final Value<int> rowid;
  const ReactionsCompanion({
    this.messageId = const Value.absent(),
    this.reactorId = const Value.absent(),
    this.emoji = const Value.absent(),
    this.at = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReactionsCompanion.insert({
    required String messageId,
    required String reactorId,
    required String emoji,
    required int at,
    this.rowid = const Value.absent(),
  }) : messageId = Value(messageId),
       reactorId = Value(reactorId),
       emoji = Value(emoji),
       at = Value(at);
  static Insertable<Reaction> custom({
    Expression<String>? messageId,
    Expression<String>? reactorId,
    Expression<String>? emoji,
    Expression<int>? at,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (messageId != null) 'message_id': messageId,
      if (reactorId != null) 'reactor_id': reactorId,
      if (emoji != null) 'emoji': emoji,
      if (at != null) 'at': at,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReactionsCompanion copyWith({
    Value<String>? messageId,
    Value<String>? reactorId,
    Value<String>? emoji,
    Value<int>? at,
    Value<int>? rowid,
  }) {
    return ReactionsCompanion(
      messageId: messageId ?? this.messageId,
      reactorId: reactorId ?? this.reactorId,
      emoji: emoji ?? this.emoji,
      at: at ?? this.at,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (reactorId.present) {
      map['reactor_id'] = Variable<String>(reactorId.value);
    }
    if (emoji.present) {
      map['emoji'] = Variable<String>(emoji.value);
    }
    if (at.present) {
      map['at'] = Variable<int>(at.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReactionsCompanion(')
          ..write('messageId: $messageId, ')
          ..write('reactorId: $reactorId, ')
          ..write('emoji: $emoji, ')
          ..write('at: $at, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $GroupsTable extends Groups with TableInfo<$GroupsTable, Group> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GroupsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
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
  static const VerificationMeta _ownerIdMeta = const VerificationMeta(
    'ownerId',
  );
  @override
  late final GeneratedColumn<String> ownerId = GeneratedColumn<String>(
    'owner_id',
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
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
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
    name,
    ownerId,
    createdAt,
    version,
    status,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'groups';
  @override
  VerificationContext validateIntegrity(
    Insertable<Group> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('owner_id')) {
      context.handle(
        _ownerIdMeta,
        ownerId.isAcceptableOrUnknown(data['owner_id']!, _ownerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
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
  Group map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Group(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      ownerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
    );
  }

  @override
  $GroupsTable createAlias(String alias) {
    return $GroupsTable(attachedDatabase, alias);
  }
}

class Group extends DataClass implements Insertable<Group> {
  final String id;
  final String name;
  final String ownerId;
  final int createdAt;
  final int version;
  final String status;
  const Group({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.createdAt,
    required this.version,
    required this.status,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['owner_id'] = Variable<String>(ownerId);
    map['created_at'] = Variable<int>(createdAt);
    map['version'] = Variable<int>(version);
    map['status'] = Variable<String>(status);
    return map;
  }

  GroupsCompanion toCompanion(bool nullToAbsent) {
    return GroupsCompanion(
      id: Value(id),
      name: Value(name),
      ownerId: Value(ownerId),
      createdAt: Value(createdAt),
      version: Value(version),
      status: Value(status),
    );
  }

  factory Group.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Group(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      ownerId: serializer.fromJson<String>(json['ownerId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      version: serializer.fromJson<int>(json['version']),
      status: serializer.fromJson<String>(json['status']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'ownerId': serializer.toJson<String>(ownerId),
      'createdAt': serializer.toJson<int>(createdAt),
      'version': serializer.toJson<int>(version),
      'status': serializer.toJson<String>(status),
    };
  }

  Group copyWith({
    String? id,
    String? name,
    String? ownerId,
    int? createdAt,
    int? version,
    String? status,
  }) => Group(
    id: id ?? this.id,
    name: name ?? this.name,
    ownerId: ownerId ?? this.ownerId,
    createdAt: createdAt ?? this.createdAt,
    version: version ?? this.version,
    status: status ?? this.status,
  );
  Group copyWithCompanion(GroupsCompanion data) {
    return Group(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      ownerId: data.ownerId.present ? data.ownerId.value : this.ownerId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      version: data.version.present ? data.version.value : this.version,
      status: data.status.present ? data.status.value : this.status,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Group(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('ownerId: $ownerId, ')
          ..write('createdAt: $createdAt, ')
          ..write('version: $version, ')
          ..write('status: $status')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, ownerId, createdAt, version, status);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Group &&
          other.id == this.id &&
          other.name == this.name &&
          other.ownerId == this.ownerId &&
          other.createdAt == this.createdAt &&
          other.version == this.version &&
          other.status == this.status);
}

class GroupsCompanion extends UpdateCompanion<Group> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> ownerId;
  final Value<int> createdAt;
  final Value<int> version;
  final Value<String> status;
  final Value<int> rowid;
  const GroupsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.ownerId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.version = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GroupsCompanion.insert({
    required String id,
    required String name,
    required String ownerId,
    required int createdAt,
    this.version = const Value.absent(),
    this.status = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       ownerId = Value(ownerId),
       createdAt = Value(createdAt);
  static Insertable<Group> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? ownerId,
    Expression<int>? createdAt,
    Expression<int>? version,
    Expression<String>? status,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (ownerId != null) 'owner_id': ownerId,
      if (createdAt != null) 'created_at': createdAt,
      if (version != null) 'version': version,
      if (status != null) 'status': status,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GroupsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? ownerId,
    Value<int>? createdAt,
    Value<int>? version,
    Value<String>? status,
    Value<int>? rowid,
  }) {
    return GroupsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      ownerId: ownerId ?? this.ownerId,
      createdAt: createdAt ?? this.createdAt,
      version: version ?? this.version,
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
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (ownerId.present) {
      map['owner_id'] = Variable<String>(ownerId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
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
    return (StringBuffer('GroupsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('ownerId: $ownerId, ')
          ..write('createdAt: $createdAt, ')
          ..write('version: $version, ')
          ..write('status: $status, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $GroupMembersTable extends GroupMembers
    with TableInfo<$GroupMembersTable, GroupMember> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GroupMembersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _groupIdMeta = const VerificationMeta(
    'groupId',
  );
  @override
  late final GeneratedColumn<String> groupId = GeneratedColumn<String>(
    'group_id',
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
  static const VerificationMeta _publicKeyMeta = const VerificationMeta(
    'publicKey',
  );
  @override
  late final GeneratedColumn<String> publicKey = GeneratedColumn<String>(
    'public_key',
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
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [groupId, deviceId, publicKey, name];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'group_members';
  @override
  VerificationContext validateIntegrity(
    Insertable<GroupMember> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('group_id')) {
      context.handle(
        _groupIdMeta,
        groupId.isAcceptableOrUnknown(data['group_id']!, _groupIdMeta),
      );
    } else if (isInserting) {
      context.missing(_groupIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('public_key')) {
      context.handle(
        _publicKeyMeta,
        publicKey.isAcceptableOrUnknown(data['public_key']!, _publicKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_publicKeyMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {groupId, deviceId};
  @override
  GroupMember map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GroupMember(
      groupId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}group_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      publicKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}public_key'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      ),
    );
  }

  @override
  $GroupMembersTable createAlias(String alias) {
    return $GroupMembersTable(attachedDatabase, alias);
  }
}

class GroupMember extends DataClass implements Insertable<GroupMember> {
  final String groupId;
  final String deviceId;
  final String publicKey;
  final String? name;
  const GroupMember({
    required this.groupId,
    required this.deviceId,
    required this.publicKey,
    this.name,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['group_id'] = Variable<String>(groupId);
    map['device_id'] = Variable<String>(deviceId);
    map['public_key'] = Variable<String>(publicKey);
    if (!nullToAbsent || name != null) {
      map['name'] = Variable<String>(name);
    }
    return map;
  }

  GroupMembersCompanion toCompanion(bool nullToAbsent) {
    return GroupMembersCompanion(
      groupId: Value(groupId),
      deviceId: Value(deviceId),
      publicKey: Value(publicKey),
      name: name == null && nullToAbsent ? const Value.absent() : Value(name),
    );
  }

  factory GroupMember.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GroupMember(
      groupId: serializer.fromJson<String>(json['groupId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      publicKey: serializer.fromJson<String>(json['publicKey']),
      name: serializer.fromJson<String?>(json['name']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'groupId': serializer.toJson<String>(groupId),
      'deviceId': serializer.toJson<String>(deviceId),
      'publicKey': serializer.toJson<String>(publicKey),
      'name': serializer.toJson<String?>(name),
    };
  }

  GroupMember copyWith({
    String? groupId,
    String? deviceId,
    String? publicKey,
    Value<String?> name = const Value.absent(),
  }) => GroupMember(
    groupId: groupId ?? this.groupId,
    deviceId: deviceId ?? this.deviceId,
    publicKey: publicKey ?? this.publicKey,
    name: name.present ? name.value : this.name,
  );
  GroupMember copyWithCompanion(GroupMembersCompanion data) {
    return GroupMember(
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      publicKey: data.publicKey.present ? data.publicKey.value : this.publicKey,
      name: data.name.present ? data.name.value : this.name,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GroupMember(')
          ..write('groupId: $groupId, ')
          ..write('deviceId: $deviceId, ')
          ..write('publicKey: $publicKey, ')
          ..write('name: $name')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(groupId, deviceId, publicKey, name);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GroupMember &&
          other.groupId == this.groupId &&
          other.deviceId == this.deviceId &&
          other.publicKey == this.publicKey &&
          other.name == this.name);
}

class GroupMembersCompanion extends UpdateCompanion<GroupMember> {
  final Value<String> groupId;
  final Value<String> deviceId;
  final Value<String> publicKey;
  final Value<String?> name;
  final Value<int> rowid;
  const GroupMembersCompanion({
    this.groupId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.publicKey = const Value.absent(),
    this.name = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GroupMembersCompanion.insert({
    required String groupId,
    required String deviceId,
    required String publicKey,
    this.name = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : groupId = Value(groupId),
       deviceId = Value(deviceId),
       publicKey = Value(publicKey);
  static Insertable<GroupMember> custom({
    Expression<String>? groupId,
    Expression<String>? deviceId,
    Expression<String>? publicKey,
    Expression<String>? name,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (groupId != null) 'group_id': groupId,
      if (deviceId != null) 'device_id': deviceId,
      if (publicKey != null) 'public_key': publicKey,
      if (name != null) 'name': name,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GroupMembersCompanion copyWith({
    Value<String>? groupId,
    Value<String>? deviceId,
    Value<String>? publicKey,
    Value<String?>? name,
    Value<int>? rowid,
  }) {
    return GroupMembersCompanion(
      groupId: groupId ?? this.groupId,
      deviceId: deviceId ?? this.deviceId,
      publicKey: publicKey ?? this.publicKey,
      name: name ?? this.name,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (groupId.present) {
      map['group_id'] = Variable<String>(groupId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (publicKey.present) {
      map['public_key'] = Variable<String>(publicKey.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GroupMembersCompanion(')
          ..write('groupId: $groupId, ')
          ..write('deviceId: $deviceId, ')
          ..write('publicKey: $publicKey, ')
          ..write('name: $name, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ChatPrefsTable extends ChatPrefs
    with TableInfo<$ChatPrefsTable, ChatPref> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChatPrefsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _conversationIdMeta = const VerificationMeta(
    'conversationId',
  );
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pinnedMeta = const VerificationMeta('pinned');
  @override
  late final GeneratedColumn<bool> pinned = GeneratedColumn<bool>(
    'pinned',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("pinned" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _pinnedAtMeta = const VerificationMeta(
    'pinnedAt',
  );
  @override
  late final GeneratedColumn<int> pinnedAt = GeneratedColumn<int>(
    'pinned_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _archivedMeta = const VerificationMeta(
    'archived',
  );
  @override
  late final GeneratedColumn<bool> archived = GeneratedColumn<bool>(
    'archived',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("archived" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _favouriteMeta = const VerificationMeta(
    'favourite',
  );
  @override
  late final GeneratedColumn<bool> favourite = GeneratedColumn<bool>(
    'favourite',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("favourite" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _hiddenMeta = const VerificationMeta('hidden');
  @override
  late final GeneratedColumn<bool> hidden = GeneratedColumn<bool>(
    'hidden',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("hidden" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _lockedMeta = const VerificationMeta('locked');
  @override
  late final GeneratedColumn<bool> locked = GeneratedColumn<bool>(
    'locked',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("locked" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _alwaysNotifyMeta = const VerificationMeta(
    'alwaysNotify',
  );
  @override
  late final GeneratedColumn<bool> alwaysNotify = GeneratedColumn<bool>(
    'always_notify',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("always_notify" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _draftMeta = const VerificationMeta('draft');
  @override
  late final GeneratedColumn<String> draft = GeneratedColumn<String>(
    'draft',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _disappearSecsMeta = const VerificationMeta(
    'disappearSecs',
  );
  @override
  late final GeneratedColumn<int> disappearSecs = GeneratedColumn<int>(
    'disappear_secs',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _wallpaperMeta = const VerificationMeta(
    'wallpaper',
  );
  @override
  late final GeneratedColumn<String> wallpaper = GeneratedColumn<String>(
    'wallpaper',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bubbleColorMeta = const VerificationMeta(
    'bubbleColor',
  );
  @override
  late final GeneratedColumn<int> bubbleColor = GeneratedColumn<int>(
    'bubble_color',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _quickEmojiMeta = const VerificationMeta(
    'quickEmoji',
  );
  @override
  late final GeneratedColumn<String> quickEmoji = GeneratedColumn<String>(
    'quick_emoji',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _contactColorMeta = const VerificationMeta(
    'contactColor',
  );
  @override
  late final GeneratedColumn<int> contactColor = GeneratedColumn<int>(
    'contact_color',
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
  static const VerificationMeta _soundMeta = const VerificationMeta('sound');
  @override
  late final GeneratedColumn<String> sound = GeneratedColumn<String>(
    'sound',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _vibrationMeta = const VerificationMeta(
    'vibration',
  );
  @override
  late final GeneratedColumn<String> vibration = GeneratedColumn<String>(
    'vibration',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _ringtoneMeta = const VerificationMeta(
    'ringtone',
  );
  @override
  late final GeneratedColumn<String> ringtone = GeneratedColumn<String>(
    'ringtone',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _hideLastSeenMeta = const VerificationMeta(
    'hideLastSeen',
  );
  @override
  late final GeneratedColumn<bool> hideLastSeen = GeneratedColumn<bool>(
    'hide_last_seen',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("hide_last_seen" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _noReadReceiptsMeta = const VerificationMeta(
    'noReadReceipts',
  );
  @override
  late final GeneratedColumn<bool> noReadReceipts = GeneratedColumn<bool>(
    'no_read_receipts',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("no_read_receipts" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    conversationId,
    pinned,
    pinnedAt,
    archived,
    favourite,
    hidden,
    locked,
    alwaysNotify,
    draft,
    disappearSecs,
    wallpaper,
    bubbleColor,
    quickEmoji,
    contactColor,
    notes,
    sound,
    vibration,
    ringtone,
    hideLastSeen,
    noReadReceipts,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chat_prefs';
  @override
  VerificationContext validateIntegrity(
    Insertable<ChatPref> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(
          data['conversation_id']!,
          _conversationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_conversationIdMeta);
    }
    if (data.containsKey('pinned')) {
      context.handle(
        _pinnedMeta,
        pinned.isAcceptableOrUnknown(data['pinned']!, _pinnedMeta),
      );
    }
    if (data.containsKey('pinned_at')) {
      context.handle(
        _pinnedAtMeta,
        pinnedAt.isAcceptableOrUnknown(data['pinned_at']!, _pinnedAtMeta),
      );
    }
    if (data.containsKey('archived')) {
      context.handle(
        _archivedMeta,
        archived.isAcceptableOrUnknown(data['archived']!, _archivedMeta),
      );
    }
    if (data.containsKey('favourite')) {
      context.handle(
        _favouriteMeta,
        favourite.isAcceptableOrUnknown(data['favourite']!, _favouriteMeta),
      );
    }
    if (data.containsKey('hidden')) {
      context.handle(
        _hiddenMeta,
        hidden.isAcceptableOrUnknown(data['hidden']!, _hiddenMeta),
      );
    }
    if (data.containsKey('locked')) {
      context.handle(
        _lockedMeta,
        locked.isAcceptableOrUnknown(data['locked']!, _lockedMeta),
      );
    }
    if (data.containsKey('always_notify')) {
      context.handle(
        _alwaysNotifyMeta,
        alwaysNotify.isAcceptableOrUnknown(
          data['always_notify']!,
          _alwaysNotifyMeta,
        ),
      );
    }
    if (data.containsKey('draft')) {
      context.handle(
        _draftMeta,
        draft.isAcceptableOrUnknown(data['draft']!, _draftMeta),
      );
    }
    if (data.containsKey('disappear_secs')) {
      context.handle(
        _disappearSecsMeta,
        disappearSecs.isAcceptableOrUnknown(
          data['disappear_secs']!,
          _disappearSecsMeta,
        ),
      );
    }
    if (data.containsKey('wallpaper')) {
      context.handle(
        _wallpaperMeta,
        wallpaper.isAcceptableOrUnknown(data['wallpaper']!, _wallpaperMeta),
      );
    }
    if (data.containsKey('bubble_color')) {
      context.handle(
        _bubbleColorMeta,
        bubbleColor.isAcceptableOrUnknown(
          data['bubble_color']!,
          _bubbleColorMeta,
        ),
      );
    }
    if (data.containsKey('quick_emoji')) {
      context.handle(
        _quickEmojiMeta,
        quickEmoji.isAcceptableOrUnknown(data['quick_emoji']!, _quickEmojiMeta),
      );
    }
    if (data.containsKey('contact_color')) {
      context.handle(
        _contactColorMeta,
        contactColor.isAcceptableOrUnknown(
          data['contact_color']!,
          _contactColorMeta,
        ),
      );
    }
    if (data.containsKey('notes')) {
      context.handle(
        _notesMeta,
        notes.isAcceptableOrUnknown(data['notes']!, _notesMeta),
      );
    }
    if (data.containsKey('sound')) {
      context.handle(
        _soundMeta,
        sound.isAcceptableOrUnknown(data['sound']!, _soundMeta),
      );
    }
    if (data.containsKey('vibration')) {
      context.handle(
        _vibrationMeta,
        vibration.isAcceptableOrUnknown(data['vibration']!, _vibrationMeta),
      );
    }
    if (data.containsKey('ringtone')) {
      context.handle(
        _ringtoneMeta,
        ringtone.isAcceptableOrUnknown(data['ringtone']!, _ringtoneMeta),
      );
    }
    if (data.containsKey('hide_last_seen')) {
      context.handle(
        _hideLastSeenMeta,
        hideLastSeen.isAcceptableOrUnknown(
          data['hide_last_seen']!,
          _hideLastSeenMeta,
        ),
      );
    }
    if (data.containsKey('no_read_receipts')) {
      context.handle(
        _noReadReceiptsMeta,
        noReadReceipts.isAcceptableOrUnknown(
          data['no_read_receipts']!,
          _noReadReceiptsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {conversationId};
  @override
  ChatPref map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ChatPref(
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      pinned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}pinned'],
      )!,
      pinnedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}pinned_at'],
      ),
      archived: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}archived'],
      )!,
      favourite: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}favourite'],
      )!,
      hidden: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}hidden'],
      )!,
      locked: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}locked'],
      )!,
      alwaysNotify: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}always_notify'],
      )!,
      draft: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}draft'],
      ),
      disappearSecs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}disappear_secs'],
      )!,
      wallpaper: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}wallpaper'],
      ),
      bubbleColor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bubble_color'],
      ),
      quickEmoji: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}quick_emoji'],
      ),
      contactColor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}contact_color'],
      ),
      notes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notes'],
      ),
      sound: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sound'],
      ),
      vibration: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}vibration'],
      ),
      ringtone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ringtone'],
      ),
      hideLastSeen: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}hide_last_seen'],
      )!,
      noReadReceipts: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}no_read_receipts'],
      )!,
    );
  }

  @override
  $ChatPrefsTable createAlias(String alias) {
    return $ChatPrefsTable(attachedDatabase, alias);
  }
}

class ChatPref extends DataClass implements Insertable<ChatPref> {
  final String conversationId;
  final bool pinned;
  final int? pinnedAt;
  final bool archived;
  final bool favourite;
  final bool hidden;
  final bool locked;
  final bool alwaysNotify;
  final String? draft;
  final int disappearSecs;
  final String? wallpaper;
  final int? bubbleColor;
  final String? quickEmoji;
  final int? contactColor;
  final String? notes;
  final String? sound;
  final String? vibration;
  final String? ringtone;
  final bool hideLastSeen;
  final bool noReadReceipts;
  const ChatPref({
    required this.conversationId,
    required this.pinned,
    this.pinnedAt,
    required this.archived,
    required this.favourite,
    required this.hidden,
    required this.locked,
    required this.alwaysNotify,
    this.draft,
    required this.disappearSecs,
    this.wallpaper,
    this.bubbleColor,
    this.quickEmoji,
    this.contactColor,
    this.notes,
    this.sound,
    this.vibration,
    this.ringtone,
    required this.hideLastSeen,
    required this.noReadReceipts,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['conversation_id'] = Variable<String>(conversationId);
    map['pinned'] = Variable<bool>(pinned);
    if (!nullToAbsent || pinnedAt != null) {
      map['pinned_at'] = Variable<int>(pinnedAt);
    }
    map['archived'] = Variable<bool>(archived);
    map['favourite'] = Variable<bool>(favourite);
    map['hidden'] = Variable<bool>(hidden);
    map['locked'] = Variable<bool>(locked);
    map['always_notify'] = Variable<bool>(alwaysNotify);
    if (!nullToAbsent || draft != null) {
      map['draft'] = Variable<String>(draft);
    }
    map['disappear_secs'] = Variable<int>(disappearSecs);
    if (!nullToAbsent || wallpaper != null) {
      map['wallpaper'] = Variable<String>(wallpaper);
    }
    if (!nullToAbsent || bubbleColor != null) {
      map['bubble_color'] = Variable<int>(bubbleColor);
    }
    if (!nullToAbsent || quickEmoji != null) {
      map['quick_emoji'] = Variable<String>(quickEmoji);
    }
    if (!nullToAbsent || contactColor != null) {
      map['contact_color'] = Variable<int>(contactColor);
    }
    if (!nullToAbsent || notes != null) {
      map['notes'] = Variable<String>(notes);
    }
    if (!nullToAbsent || sound != null) {
      map['sound'] = Variable<String>(sound);
    }
    if (!nullToAbsent || vibration != null) {
      map['vibration'] = Variable<String>(vibration);
    }
    if (!nullToAbsent || ringtone != null) {
      map['ringtone'] = Variable<String>(ringtone);
    }
    map['hide_last_seen'] = Variable<bool>(hideLastSeen);
    map['no_read_receipts'] = Variable<bool>(noReadReceipts);
    return map;
  }

  ChatPrefsCompanion toCompanion(bool nullToAbsent) {
    return ChatPrefsCompanion(
      conversationId: Value(conversationId),
      pinned: Value(pinned),
      pinnedAt: pinnedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(pinnedAt),
      archived: Value(archived),
      favourite: Value(favourite),
      hidden: Value(hidden),
      locked: Value(locked),
      alwaysNotify: Value(alwaysNotify),
      draft: draft == null && nullToAbsent
          ? const Value.absent()
          : Value(draft),
      disappearSecs: Value(disappearSecs),
      wallpaper: wallpaper == null && nullToAbsent
          ? const Value.absent()
          : Value(wallpaper),
      bubbleColor: bubbleColor == null && nullToAbsent
          ? const Value.absent()
          : Value(bubbleColor),
      quickEmoji: quickEmoji == null && nullToAbsent
          ? const Value.absent()
          : Value(quickEmoji),
      contactColor: contactColor == null && nullToAbsent
          ? const Value.absent()
          : Value(contactColor),
      notes: notes == null && nullToAbsent
          ? const Value.absent()
          : Value(notes),
      sound: sound == null && nullToAbsent
          ? const Value.absent()
          : Value(sound),
      vibration: vibration == null && nullToAbsent
          ? const Value.absent()
          : Value(vibration),
      ringtone: ringtone == null && nullToAbsent
          ? const Value.absent()
          : Value(ringtone),
      hideLastSeen: Value(hideLastSeen),
      noReadReceipts: Value(noReadReceipts),
    );
  }

  factory ChatPref.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ChatPref(
      conversationId: serializer.fromJson<String>(json['conversationId']),
      pinned: serializer.fromJson<bool>(json['pinned']),
      pinnedAt: serializer.fromJson<int?>(json['pinnedAt']),
      archived: serializer.fromJson<bool>(json['archived']),
      favourite: serializer.fromJson<bool>(json['favourite']),
      hidden: serializer.fromJson<bool>(json['hidden']),
      locked: serializer.fromJson<bool>(json['locked']),
      alwaysNotify: serializer.fromJson<bool>(json['alwaysNotify']),
      draft: serializer.fromJson<String?>(json['draft']),
      disappearSecs: serializer.fromJson<int>(json['disappearSecs']),
      wallpaper: serializer.fromJson<String?>(json['wallpaper']),
      bubbleColor: serializer.fromJson<int?>(json['bubbleColor']),
      quickEmoji: serializer.fromJson<String?>(json['quickEmoji']),
      contactColor: serializer.fromJson<int?>(json['contactColor']),
      notes: serializer.fromJson<String?>(json['notes']),
      sound: serializer.fromJson<String?>(json['sound']),
      vibration: serializer.fromJson<String?>(json['vibration']),
      ringtone: serializer.fromJson<String?>(json['ringtone']),
      hideLastSeen: serializer.fromJson<bool>(json['hideLastSeen']),
      noReadReceipts: serializer.fromJson<bool>(json['noReadReceipts']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'conversationId': serializer.toJson<String>(conversationId),
      'pinned': serializer.toJson<bool>(pinned),
      'pinnedAt': serializer.toJson<int?>(pinnedAt),
      'archived': serializer.toJson<bool>(archived),
      'favourite': serializer.toJson<bool>(favourite),
      'hidden': serializer.toJson<bool>(hidden),
      'locked': serializer.toJson<bool>(locked),
      'alwaysNotify': serializer.toJson<bool>(alwaysNotify),
      'draft': serializer.toJson<String?>(draft),
      'disappearSecs': serializer.toJson<int>(disappearSecs),
      'wallpaper': serializer.toJson<String?>(wallpaper),
      'bubbleColor': serializer.toJson<int?>(bubbleColor),
      'quickEmoji': serializer.toJson<String?>(quickEmoji),
      'contactColor': serializer.toJson<int?>(contactColor),
      'notes': serializer.toJson<String?>(notes),
      'sound': serializer.toJson<String?>(sound),
      'vibration': serializer.toJson<String?>(vibration),
      'ringtone': serializer.toJson<String?>(ringtone),
      'hideLastSeen': serializer.toJson<bool>(hideLastSeen),
      'noReadReceipts': serializer.toJson<bool>(noReadReceipts),
    };
  }

  ChatPref copyWith({
    String? conversationId,
    bool? pinned,
    Value<int?> pinnedAt = const Value.absent(),
    bool? archived,
    bool? favourite,
    bool? hidden,
    bool? locked,
    bool? alwaysNotify,
    Value<String?> draft = const Value.absent(),
    int? disappearSecs,
    Value<String?> wallpaper = const Value.absent(),
    Value<int?> bubbleColor = const Value.absent(),
    Value<String?> quickEmoji = const Value.absent(),
    Value<int?> contactColor = const Value.absent(),
    Value<String?> notes = const Value.absent(),
    Value<String?> sound = const Value.absent(),
    Value<String?> vibration = const Value.absent(),
    Value<String?> ringtone = const Value.absent(),
    bool? hideLastSeen,
    bool? noReadReceipts,
  }) => ChatPref(
    conversationId: conversationId ?? this.conversationId,
    pinned: pinned ?? this.pinned,
    pinnedAt: pinnedAt.present ? pinnedAt.value : this.pinnedAt,
    archived: archived ?? this.archived,
    favourite: favourite ?? this.favourite,
    hidden: hidden ?? this.hidden,
    locked: locked ?? this.locked,
    alwaysNotify: alwaysNotify ?? this.alwaysNotify,
    draft: draft.present ? draft.value : this.draft,
    disappearSecs: disappearSecs ?? this.disappearSecs,
    wallpaper: wallpaper.present ? wallpaper.value : this.wallpaper,
    bubbleColor: bubbleColor.present ? bubbleColor.value : this.bubbleColor,
    quickEmoji: quickEmoji.present ? quickEmoji.value : this.quickEmoji,
    contactColor: contactColor.present ? contactColor.value : this.contactColor,
    notes: notes.present ? notes.value : this.notes,
    sound: sound.present ? sound.value : this.sound,
    vibration: vibration.present ? vibration.value : this.vibration,
    ringtone: ringtone.present ? ringtone.value : this.ringtone,
    hideLastSeen: hideLastSeen ?? this.hideLastSeen,
    noReadReceipts: noReadReceipts ?? this.noReadReceipts,
  );
  ChatPref copyWithCompanion(ChatPrefsCompanion data) {
    return ChatPref(
      conversationId: data.conversationId.present
          ? data.conversationId.value
          : this.conversationId,
      pinned: data.pinned.present ? data.pinned.value : this.pinned,
      pinnedAt: data.pinnedAt.present ? data.pinnedAt.value : this.pinnedAt,
      archived: data.archived.present ? data.archived.value : this.archived,
      favourite: data.favourite.present ? data.favourite.value : this.favourite,
      hidden: data.hidden.present ? data.hidden.value : this.hidden,
      locked: data.locked.present ? data.locked.value : this.locked,
      alwaysNotify: data.alwaysNotify.present
          ? data.alwaysNotify.value
          : this.alwaysNotify,
      draft: data.draft.present ? data.draft.value : this.draft,
      disappearSecs: data.disappearSecs.present
          ? data.disappearSecs.value
          : this.disappearSecs,
      wallpaper: data.wallpaper.present ? data.wallpaper.value : this.wallpaper,
      bubbleColor: data.bubbleColor.present
          ? data.bubbleColor.value
          : this.bubbleColor,
      quickEmoji: data.quickEmoji.present
          ? data.quickEmoji.value
          : this.quickEmoji,
      contactColor: data.contactColor.present
          ? data.contactColor.value
          : this.contactColor,
      notes: data.notes.present ? data.notes.value : this.notes,
      sound: data.sound.present ? data.sound.value : this.sound,
      vibration: data.vibration.present ? data.vibration.value : this.vibration,
      ringtone: data.ringtone.present ? data.ringtone.value : this.ringtone,
      hideLastSeen: data.hideLastSeen.present
          ? data.hideLastSeen.value
          : this.hideLastSeen,
      noReadReceipts: data.noReadReceipts.present
          ? data.noReadReceipts.value
          : this.noReadReceipts,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ChatPref(')
          ..write('conversationId: $conversationId, ')
          ..write('pinned: $pinned, ')
          ..write('pinnedAt: $pinnedAt, ')
          ..write('archived: $archived, ')
          ..write('favourite: $favourite, ')
          ..write('hidden: $hidden, ')
          ..write('locked: $locked, ')
          ..write('alwaysNotify: $alwaysNotify, ')
          ..write('draft: $draft, ')
          ..write('disappearSecs: $disappearSecs, ')
          ..write('wallpaper: $wallpaper, ')
          ..write('bubbleColor: $bubbleColor, ')
          ..write('quickEmoji: $quickEmoji, ')
          ..write('contactColor: $contactColor, ')
          ..write('notes: $notes, ')
          ..write('sound: $sound, ')
          ..write('vibration: $vibration, ')
          ..write('ringtone: $ringtone, ')
          ..write('hideLastSeen: $hideLastSeen, ')
          ..write('noReadReceipts: $noReadReceipts')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    pinned,
    pinnedAt,
    archived,
    favourite,
    hidden,
    locked,
    alwaysNotify,
    draft,
    disappearSecs,
    wallpaper,
    bubbleColor,
    quickEmoji,
    contactColor,
    notes,
    sound,
    vibration,
    ringtone,
    hideLastSeen,
    noReadReceipts,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatPref &&
          other.conversationId == this.conversationId &&
          other.pinned == this.pinned &&
          other.pinnedAt == this.pinnedAt &&
          other.archived == this.archived &&
          other.favourite == this.favourite &&
          other.hidden == this.hidden &&
          other.locked == this.locked &&
          other.alwaysNotify == this.alwaysNotify &&
          other.draft == this.draft &&
          other.disappearSecs == this.disappearSecs &&
          other.wallpaper == this.wallpaper &&
          other.bubbleColor == this.bubbleColor &&
          other.quickEmoji == this.quickEmoji &&
          other.contactColor == this.contactColor &&
          other.notes == this.notes &&
          other.sound == this.sound &&
          other.vibration == this.vibration &&
          other.ringtone == this.ringtone &&
          other.hideLastSeen == this.hideLastSeen &&
          other.noReadReceipts == this.noReadReceipts);
}

class ChatPrefsCompanion extends UpdateCompanion<ChatPref> {
  final Value<String> conversationId;
  final Value<bool> pinned;
  final Value<int?> pinnedAt;
  final Value<bool> archived;
  final Value<bool> favourite;
  final Value<bool> hidden;
  final Value<bool> locked;
  final Value<bool> alwaysNotify;
  final Value<String?> draft;
  final Value<int> disappearSecs;
  final Value<String?> wallpaper;
  final Value<int?> bubbleColor;
  final Value<String?> quickEmoji;
  final Value<int?> contactColor;
  final Value<String?> notes;
  final Value<String?> sound;
  final Value<String?> vibration;
  final Value<String?> ringtone;
  final Value<bool> hideLastSeen;
  final Value<bool> noReadReceipts;
  final Value<int> rowid;
  const ChatPrefsCompanion({
    this.conversationId = const Value.absent(),
    this.pinned = const Value.absent(),
    this.pinnedAt = const Value.absent(),
    this.archived = const Value.absent(),
    this.favourite = const Value.absent(),
    this.hidden = const Value.absent(),
    this.locked = const Value.absent(),
    this.alwaysNotify = const Value.absent(),
    this.draft = const Value.absent(),
    this.disappearSecs = const Value.absent(),
    this.wallpaper = const Value.absent(),
    this.bubbleColor = const Value.absent(),
    this.quickEmoji = const Value.absent(),
    this.contactColor = const Value.absent(),
    this.notes = const Value.absent(),
    this.sound = const Value.absent(),
    this.vibration = const Value.absent(),
    this.ringtone = const Value.absent(),
    this.hideLastSeen = const Value.absent(),
    this.noReadReceipts = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ChatPrefsCompanion.insert({
    required String conversationId,
    this.pinned = const Value.absent(),
    this.pinnedAt = const Value.absent(),
    this.archived = const Value.absent(),
    this.favourite = const Value.absent(),
    this.hidden = const Value.absent(),
    this.locked = const Value.absent(),
    this.alwaysNotify = const Value.absent(),
    this.draft = const Value.absent(),
    this.disappearSecs = const Value.absent(),
    this.wallpaper = const Value.absent(),
    this.bubbleColor = const Value.absent(),
    this.quickEmoji = const Value.absent(),
    this.contactColor = const Value.absent(),
    this.notes = const Value.absent(),
    this.sound = const Value.absent(),
    this.vibration = const Value.absent(),
    this.ringtone = const Value.absent(),
    this.hideLastSeen = const Value.absent(),
    this.noReadReceipts = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : conversationId = Value(conversationId);
  static Insertable<ChatPref> custom({
    Expression<String>? conversationId,
    Expression<bool>? pinned,
    Expression<int>? pinnedAt,
    Expression<bool>? archived,
    Expression<bool>? favourite,
    Expression<bool>? hidden,
    Expression<bool>? locked,
    Expression<bool>? alwaysNotify,
    Expression<String>? draft,
    Expression<int>? disappearSecs,
    Expression<String>? wallpaper,
    Expression<int>? bubbleColor,
    Expression<String>? quickEmoji,
    Expression<int>? contactColor,
    Expression<String>? notes,
    Expression<String>? sound,
    Expression<String>? vibration,
    Expression<String>? ringtone,
    Expression<bool>? hideLastSeen,
    Expression<bool>? noReadReceipts,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (conversationId != null) 'conversation_id': conversationId,
      if (pinned != null) 'pinned': pinned,
      if (pinnedAt != null) 'pinned_at': pinnedAt,
      if (archived != null) 'archived': archived,
      if (favourite != null) 'favourite': favourite,
      if (hidden != null) 'hidden': hidden,
      if (locked != null) 'locked': locked,
      if (alwaysNotify != null) 'always_notify': alwaysNotify,
      if (draft != null) 'draft': draft,
      if (disappearSecs != null) 'disappear_secs': disappearSecs,
      if (wallpaper != null) 'wallpaper': wallpaper,
      if (bubbleColor != null) 'bubble_color': bubbleColor,
      if (quickEmoji != null) 'quick_emoji': quickEmoji,
      if (contactColor != null) 'contact_color': contactColor,
      if (notes != null) 'notes': notes,
      if (sound != null) 'sound': sound,
      if (vibration != null) 'vibration': vibration,
      if (ringtone != null) 'ringtone': ringtone,
      if (hideLastSeen != null) 'hide_last_seen': hideLastSeen,
      if (noReadReceipts != null) 'no_read_receipts': noReadReceipts,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ChatPrefsCompanion copyWith({
    Value<String>? conversationId,
    Value<bool>? pinned,
    Value<int?>? pinnedAt,
    Value<bool>? archived,
    Value<bool>? favourite,
    Value<bool>? hidden,
    Value<bool>? locked,
    Value<bool>? alwaysNotify,
    Value<String?>? draft,
    Value<int>? disappearSecs,
    Value<String?>? wallpaper,
    Value<int?>? bubbleColor,
    Value<String?>? quickEmoji,
    Value<int?>? contactColor,
    Value<String?>? notes,
    Value<String?>? sound,
    Value<String?>? vibration,
    Value<String?>? ringtone,
    Value<bool>? hideLastSeen,
    Value<bool>? noReadReceipts,
    Value<int>? rowid,
  }) {
    return ChatPrefsCompanion(
      conversationId: conversationId ?? this.conversationId,
      pinned: pinned ?? this.pinned,
      pinnedAt: pinnedAt ?? this.pinnedAt,
      archived: archived ?? this.archived,
      favourite: favourite ?? this.favourite,
      hidden: hidden ?? this.hidden,
      locked: locked ?? this.locked,
      alwaysNotify: alwaysNotify ?? this.alwaysNotify,
      draft: draft ?? this.draft,
      disappearSecs: disappearSecs ?? this.disappearSecs,
      wallpaper: wallpaper ?? this.wallpaper,
      bubbleColor: bubbleColor ?? this.bubbleColor,
      quickEmoji: quickEmoji ?? this.quickEmoji,
      contactColor: contactColor ?? this.contactColor,
      notes: notes ?? this.notes,
      sound: sound ?? this.sound,
      vibration: vibration ?? this.vibration,
      ringtone: ringtone ?? this.ringtone,
      hideLastSeen: hideLastSeen ?? this.hideLastSeen,
      noReadReceipts: noReadReceipts ?? this.noReadReceipts,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (pinned.present) {
      map['pinned'] = Variable<bool>(pinned.value);
    }
    if (pinnedAt.present) {
      map['pinned_at'] = Variable<int>(pinnedAt.value);
    }
    if (archived.present) {
      map['archived'] = Variable<bool>(archived.value);
    }
    if (favourite.present) {
      map['favourite'] = Variable<bool>(favourite.value);
    }
    if (hidden.present) {
      map['hidden'] = Variable<bool>(hidden.value);
    }
    if (locked.present) {
      map['locked'] = Variable<bool>(locked.value);
    }
    if (alwaysNotify.present) {
      map['always_notify'] = Variable<bool>(alwaysNotify.value);
    }
    if (draft.present) {
      map['draft'] = Variable<String>(draft.value);
    }
    if (disappearSecs.present) {
      map['disappear_secs'] = Variable<int>(disappearSecs.value);
    }
    if (wallpaper.present) {
      map['wallpaper'] = Variable<String>(wallpaper.value);
    }
    if (bubbleColor.present) {
      map['bubble_color'] = Variable<int>(bubbleColor.value);
    }
    if (quickEmoji.present) {
      map['quick_emoji'] = Variable<String>(quickEmoji.value);
    }
    if (contactColor.present) {
      map['contact_color'] = Variable<int>(contactColor.value);
    }
    if (notes.present) {
      map['notes'] = Variable<String>(notes.value);
    }
    if (sound.present) {
      map['sound'] = Variable<String>(sound.value);
    }
    if (vibration.present) {
      map['vibration'] = Variable<String>(vibration.value);
    }
    if (ringtone.present) {
      map['ringtone'] = Variable<String>(ringtone.value);
    }
    if (hideLastSeen.present) {
      map['hide_last_seen'] = Variable<bool>(hideLastSeen.value);
    }
    if (noReadReceipts.present) {
      map['no_read_receipts'] = Variable<bool>(noReadReceipts.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChatPrefsCompanion(')
          ..write('conversationId: $conversationId, ')
          ..write('pinned: $pinned, ')
          ..write('pinnedAt: $pinnedAt, ')
          ..write('archived: $archived, ')
          ..write('favourite: $favourite, ')
          ..write('hidden: $hidden, ')
          ..write('locked: $locked, ')
          ..write('alwaysNotify: $alwaysNotify, ')
          ..write('draft: $draft, ')
          ..write('disappearSecs: $disappearSecs, ')
          ..write('wallpaper: $wallpaper, ')
          ..write('bubbleColor: $bubbleColor, ')
          ..write('quickEmoji: $quickEmoji, ')
          ..write('contactColor: $contactColor, ')
          ..write('notes: $notes, ')
          ..write('sound: $sound, ')
          ..write('vibration: $vibration, ')
          ..write('ringtone: $ringtone, ')
          ..write('hideLastSeen: $hideLastSeen, ')
          ..write('noReadReceipts: $noReadReceipts, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CallRecordsTable extends CallRecords
    with TableInfo<$CallRecordsTable, CallRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CallRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _peerIdMeta = const VerificationMeta('peerId');
  @override
  late final GeneratedColumn<String> peerId = GeneratedColumn<String>(
    'peer_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _outgoingMeta = const VerificationMeta(
    'outgoing',
  );
  @override
  late final GeneratedColumn<bool> outgoing = GeneratedColumn<bool>(
    'outgoing',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("outgoing" IN (0, 1))',
    ),
  );
  static const VerificationMeta _resultMeta = const VerificationMeta('result');
  @override
  late final GeneratedColumn<String> result = GeneratedColumn<String>(
    'result',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _secondsMeta = const VerificationMeta(
    'seconds',
  );
  @override
  late final GeneratedColumn<int> seconds = GeneratedColumn<int>(
    'seconds',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _videoMeta = const VerificationMeta('video');
  @override
  late final GeneratedColumn<bool> video = GeneratedColumn<bool>(
    'video',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("video" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<int> at = GeneratedColumn<int>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    peerId,
    outgoing,
    result,
    seconds,
    video,
    at,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'call_records';
  @override
  VerificationContext validateIntegrity(
    Insertable<CallRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('peer_id')) {
      context.handle(
        _peerIdMeta,
        peerId.isAcceptableOrUnknown(data['peer_id']!, _peerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_peerIdMeta);
    }
    if (data.containsKey('outgoing')) {
      context.handle(
        _outgoingMeta,
        outgoing.isAcceptableOrUnknown(data['outgoing']!, _outgoingMeta),
      );
    } else if (isInserting) {
      context.missing(_outgoingMeta);
    }
    if (data.containsKey('result')) {
      context.handle(
        _resultMeta,
        result.isAcceptableOrUnknown(data['result']!, _resultMeta),
      );
    } else if (isInserting) {
      context.missing(_resultMeta);
    }
    if (data.containsKey('seconds')) {
      context.handle(
        _secondsMeta,
        seconds.isAcceptableOrUnknown(data['seconds']!, _secondsMeta),
      );
    }
    if (data.containsKey('video')) {
      context.handle(
        _videoMeta,
        video.isAcceptableOrUnknown(data['video']!, _videoMeta),
      );
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CallRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CallRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      peerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}peer_id'],
      )!,
      outgoing: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}outgoing'],
      )!,
      result: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}result'],
      )!,
      seconds: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seconds'],
      )!,
      video: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}video'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}at'],
      )!,
    );
  }

  @override
  $CallRecordsTable createAlias(String alias) {
    return $CallRecordsTable(attachedDatabase, alias);
  }
}

class CallRecord extends DataClass implements Insertable<CallRecord> {
  final String id;
  final String peerId;
  final bool outgoing;
  final String result;
  final int seconds;
  final bool video;
  final int at;
  const CallRecord({
    required this.id,
    required this.peerId,
    required this.outgoing,
    required this.result,
    required this.seconds,
    required this.video,
    required this.at,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['peer_id'] = Variable<String>(peerId);
    map['outgoing'] = Variable<bool>(outgoing);
    map['result'] = Variable<String>(result);
    map['seconds'] = Variable<int>(seconds);
    map['video'] = Variable<bool>(video);
    map['at'] = Variable<int>(at);
    return map;
  }

  CallRecordsCompanion toCompanion(bool nullToAbsent) {
    return CallRecordsCompanion(
      id: Value(id),
      peerId: Value(peerId),
      outgoing: Value(outgoing),
      result: Value(result),
      seconds: Value(seconds),
      video: Value(video),
      at: Value(at),
    );
  }

  factory CallRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CallRecord(
      id: serializer.fromJson<String>(json['id']),
      peerId: serializer.fromJson<String>(json['peerId']),
      outgoing: serializer.fromJson<bool>(json['outgoing']),
      result: serializer.fromJson<String>(json['result']),
      seconds: serializer.fromJson<int>(json['seconds']),
      video: serializer.fromJson<bool>(json['video']),
      at: serializer.fromJson<int>(json['at']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'peerId': serializer.toJson<String>(peerId),
      'outgoing': serializer.toJson<bool>(outgoing),
      'result': serializer.toJson<String>(result),
      'seconds': serializer.toJson<int>(seconds),
      'video': serializer.toJson<bool>(video),
      'at': serializer.toJson<int>(at),
    };
  }

  CallRecord copyWith({
    String? id,
    String? peerId,
    bool? outgoing,
    String? result,
    int? seconds,
    bool? video,
    int? at,
  }) => CallRecord(
    id: id ?? this.id,
    peerId: peerId ?? this.peerId,
    outgoing: outgoing ?? this.outgoing,
    result: result ?? this.result,
    seconds: seconds ?? this.seconds,
    video: video ?? this.video,
    at: at ?? this.at,
  );
  CallRecord copyWithCompanion(CallRecordsCompanion data) {
    return CallRecord(
      id: data.id.present ? data.id.value : this.id,
      peerId: data.peerId.present ? data.peerId.value : this.peerId,
      outgoing: data.outgoing.present ? data.outgoing.value : this.outgoing,
      result: data.result.present ? data.result.value : this.result,
      seconds: data.seconds.present ? data.seconds.value : this.seconds,
      video: data.video.present ? data.video.value : this.video,
      at: data.at.present ? data.at.value : this.at,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CallRecord(')
          ..write('id: $id, ')
          ..write('peerId: $peerId, ')
          ..write('outgoing: $outgoing, ')
          ..write('result: $result, ')
          ..write('seconds: $seconds, ')
          ..write('video: $video, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, peerId, outgoing, result, seconds, video, at);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CallRecord &&
          other.id == this.id &&
          other.peerId == this.peerId &&
          other.outgoing == this.outgoing &&
          other.result == this.result &&
          other.seconds == this.seconds &&
          other.video == this.video &&
          other.at == this.at);
}

class CallRecordsCompanion extends UpdateCompanion<CallRecord> {
  final Value<String> id;
  final Value<String> peerId;
  final Value<bool> outgoing;
  final Value<String> result;
  final Value<int> seconds;
  final Value<bool> video;
  final Value<int> at;
  final Value<int> rowid;
  const CallRecordsCompanion({
    this.id = const Value.absent(),
    this.peerId = const Value.absent(),
    this.outgoing = const Value.absent(),
    this.result = const Value.absent(),
    this.seconds = const Value.absent(),
    this.video = const Value.absent(),
    this.at = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CallRecordsCompanion.insert({
    required String id,
    required String peerId,
    required bool outgoing,
    required String result,
    this.seconds = const Value.absent(),
    this.video = const Value.absent(),
    required int at,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       peerId = Value(peerId),
       outgoing = Value(outgoing),
       result = Value(result),
       at = Value(at);
  static Insertable<CallRecord> custom({
    Expression<String>? id,
    Expression<String>? peerId,
    Expression<bool>? outgoing,
    Expression<String>? result,
    Expression<int>? seconds,
    Expression<bool>? video,
    Expression<int>? at,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (peerId != null) 'peer_id': peerId,
      if (outgoing != null) 'outgoing': outgoing,
      if (result != null) 'result': result,
      if (seconds != null) 'seconds': seconds,
      if (video != null) 'video': video,
      if (at != null) 'at': at,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CallRecordsCompanion copyWith({
    Value<String>? id,
    Value<String>? peerId,
    Value<bool>? outgoing,
    Value<String>? result,
    Value<int>? seconds,
    Value<bool>? video,
    Value<int>? at,
    Value<int>? rowid,
  }) {
    return CallRecordsCompanion(
      id: id ?? this.id,
      peerId: peerId ?? this.peerId,
      outgoing: outgoing ?? this.outgoing,
      result: result ?? this.result,
      seconds: seconds ?? this.seconds,
      video: video ?? this.video,
      at: at ?? this.at,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (peerId.present) {
      map['peer_id'] = Variable<String>(peerId.value);
    }
    if (outgoing.present) {
      map['outgoing'] = Variable<bool>(outgoing.value);
    }
    if (result.present) {
      map['result'] = Variable<String>(result.value);
    }
    if (seconds.present) {
      map['seconds'] = Variable<int>(seconds.value);
    }
    if (video.present) {
      map['video'] = Variable<bool>(video.value);
    }
    if (at.present) {
      map['at'] = Variable<int>(at.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CallRecordsCompanion(')
          ..write('id: $id, ')
          ..write('peerId: $peerId, ')
          ..write('outgoing: $outgoing, ')
          ..write('result: $result, ')
          ..write('seconds: $seconds, ')
          ..write('video: $video, ')
          ..write('at: $at, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ContactsTable contacts = $ContactsTable(this);
  late final $MessagesTable messages = $MessagesTable(this);
  late final $PeerRequestsTable peerRequests = $PeerRequestsTable(this);
  late final $ReactionsTable reactions = $ReactionsTable(this);
  late final $GroupsTable groups = $GroupsTable(this);
  late final $GroupMembersTable groupMembers = $GroupMembersTable(this);
  late final $ChatPrefsTable chatPrefs = $ChatPrefsTable(this);
  late final $CallRecordsTable callRecords = $CallRecordsTable(this);
  late final ContactsDao contactsDao = ContactsDao(this as AppDatabase);
  late final MessagesDao messagesDao = MessagesDao(this as AppDatabase);
  late final RequestsDao requestsDao = RequestsDao(this as AppDatabase);
  late final ReactionsDao reactionsDao = ReactionsDao(this as AppDatabase);
  late final GroupsDao groupsDao = GroupsDao(this as AppDatabase);
  late final ChatPrefsDao chatPrefsDao = ChatPrefsDao(this as AppDatabase);
  late final CallsDao callsDao = CallsDao(this as AppDatabase);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    contacts,
    messages,
    peerRequests,
    reactions,
    groups,
    groupMembers,
    chatPrefs,
    callRecords,
  ];
}

typedef $$ContactsTableCreateCompanionBuilder =
    ContactsCompanion Function({
      required String deviceId,
      Value<String?> nickname,
      required String publicKey,
      Value<String> status,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$ContactsTableUpdateCompanionBuilder =
    ContactsCompanion Function({
      Value<String> deviceId,
      Value<String?> nickname,
      Value<String> publicKey,
      Value<String> status,
      Value<int> createdAt,
      Value<int> rowid,
    });

class $$ContactsTableFilterComposer
    extends Composer<_$AppDatabase, $ContactsTable> {
  $$ContactsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nickname => $composableBuilder(
    column: $table.nickname,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publicKey => $composableBuilder(
    column: $table.publicKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ContactsTableOrderingComposer
    extends Composer<_$AppDatabase, $ContactsTable> {
  $$ContactsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nickname => $composableBuilder(
    column: $table.nickname,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publicKey => $composableBuilder(
    column: $table.publicKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ContactsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ContactsTable> {
  $$ContactsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get nickname =>
      $composableBuilder(column: $table.nickname, builder: (column) => column);

  GeneratedColumn<String> get publicKey =>
      $composableBuilder(column: $table.publicKey, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$ContactsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ContactsTable,
          Contact,
          $$ContactsTableFilterComposer,
          $$ContactsTableOrderingComposer,
          $$ContactsTableAnnotationComposer,
          $$ContactsTableCreateCompanionBuilder,
          $$ContactsTableUpdateCompanionBuilder,
          (Contact, BaseReferences<_$AppDatabase, $ContactsTable, Contact>),
          Contact,
          PrefetchHooks Function()
        > {
  $$ContactsTableTableManager(_$AppDatabase db, $ContactsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ContactsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ContactsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ContactsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> deviceId = const Value.absent(),
                Value<String?> nickname = const Value.absent(),
                Value<String> publicKey = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ContactsCompanion(
                deviceId: deviceId,
                nickname: nickname,
                publicKey: publicKey,
                status: status,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String deviceId,
                Value<String?> nickname = const Value.absent(),
                required String publicKey,
                Value<String> status = const Value.absent(),
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => ContactsCompanion.insert(
                deviceId: deviceId,
                nickname: nickname,
                publicKey: publicKey,
                status: status,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ContactsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ContactsTable,
      Contact,
      $$ContactsTableFilterComposer,
      $$ContactsTableOrderingComposer,
      $$ContactsTableAnnotationComposer,
      $$ContactsTableCreateCompanionBuilder,
      $$ContactsTableUpdateCompanionBuilder,
      (Contact, BaseReferences<_$AppDatabase, $ContactsTable, Contact>),
      Contact,
      PrefetchHooks Function()
    >;
typedef $$MessagesTableCreateCompanionBuilder =
    MessagesCompanion Function({
      Value<int> id,
      required String conversationId,
      required String fromId,
      required String ciphertext,
      Value<String?> plaintext,
      required int sentAt,
      Value<bool> delivered,
      Value<bool> read,
      required String messageId,
      Value<bool> isQueued,
      Value<int?> seenAt,
    });
typedef $$MessagesTableUpdateCompanionBuilder =
    MessagesCompanion Function({
      Value<int> id,
      Value<String> conversationId,
      Value<String> fromId,
      Value<String> ciphertext,
      Value<String?> plaintext,
      Value<int> sentAt,
      Value<bool> delivered,
      Value<bool> read,
      Value<String> messageId,
      Value<bool> isQueued,
      Value<int?> seenAt,
    });

class $$MessagesTableFilterComposer
    extends Composer<_$AppDatabase, $MessagesTable> {
  $$MessagesTableFilterComposer({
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

  ColumnFilters<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fromId => $composableBuilder(
    column: $table.fromId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ciphertext => $composableBuilder(
    column: $table.ciphertext,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get plaintext => $composableBuilder(
    column: $table.plaintext,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sentAt => $composableBuilder(
    column: $table.sentAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get delivered => $composableBuilder(
    column: $table.delivered,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get read => $composableBuilder(
    column: $table.read,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isQueued => $composableBuilder(
    column: $table.isQueued,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get seenAt => $composableBuilder(
    column: $table.seenAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MessagesTableOrderingComposer
    extends Composer<_$AppDatabase, $MessagesTable> {
  $$MessagesTableOrderingComposer({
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

  ColumnOrderings<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fromId => $composableBuilder(
    column: $table.fromId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ciphertext => $composableBuilder(
    column: $table.ciphertext,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get plaintext => $composableBuilder(
    column: $table.plaintext,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sentAt => $composableBuilder(
    column: $table.sentAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get delivered => $composableBuilder(
    column: $table.delivered,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get read => $composableBuilder(
    column: $table.read,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isQueued => $composableBuilder(
    column: $table.isQueued,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get seenAt => $composableBuilder(
    column: $table.seenAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MessagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $MessagesTable> {
  $$MessagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fromId =>
      $composableBuilder(column: $table.fromId, builder: (column) => column);

  GeneratedColumn<String> get ciphertext => $composableBuilder(
    column: $table.ciphertext,
    builder: (column) => column,
  );

  GeneratedColumn<String> get plaintext =>
      $composableBuilder(column: $table.plaintext, builder: (column) => column);

  GeneratedColumn<int> get sentAt =>
      $composableBuilder(column: $table.sentAt, builder: (column) => column);

  GeneratedColumn<bool> get delivered =>
      $composableBuilder(column: $table.delivered, builder: (column) => column);

  GeneratedColumn<bool> get read =>
      $composableBuilder(column: $table.read, builder: (column) => column);

  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<bool> get isQueued =>
      $composableBuilder(column: $table.isQueued, builder: (column) => column);

  GeneratedColumn<int> get seenAt =>
      $composableBuilder(column: $table.seenAt, builder: (column) => column);
}

class $$MessagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MessagesTable,
          Message,
          $$MessagesTableFilterComposer,
          $$MessagesTableOrderingComposer,
          $$MessagesTableAnnotationComposer,
          $$MessagesTableCreateCompanionBuilder,
          $$MessagesTableUpdateCompanionBuilder,
          (Message, BaseReferences<_$AppDatabase, $MessagesTable, Message>),
          Message,
          PrefetchHooks Function()
        > {
  $$MessagesTableTableManager(_$AppDatabase db, $MessagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MessagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MessagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MessagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> conversationId = const Value.absent(),
                Value<String> fromId = const Value.absent(),
                Value<String> ciphertext = const Value.absent(),
                Value<String?> plaintext = const Value.absent(),
                Value<int> sentAt = const Value.absent(),
                Value<bool> delivered = const Value.absent(),
                Value<bool> read = const Value.absent(),
                Value<String> messageId = const Value.absent(),
                Value<bool> isQueued = const Value.absent(),
                Value<int?> seenAt = const Value.absent(),
              }) => MessagesCompanion(
                id: id,
                conversationId: conversationId,
                fromId: fromId,
                ciphertext: ciphertext,
                plaintext: plaintext,
                sentAt: sentAt,
                delivered: delivered,
                read: read,
                messageId: messageId,
                isQueued: isQueued,
                seenAt: seenAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String conversationId,
                required String fromId,
                required String ciphertext,
                Value<String?> plaintext = const Value.absent(),
                required int sentAt,
                Value<bool> delivered = const Value.absent(),
                Value<bool> read = const Value.absent(),
                required String messageId,
                Value<bool> isQueued = const Value.absent(),
                Value<int?> seenAt = const Value.absent(),
              }) => MessagesCompanion.insert(
                id: id,
                conversationId: conversationId,
                fromId: fromId,
                ciphertext: ciphertext,
                plaintext: plaintext,
                sentAt: sentAt,
                delivered: delivered,
                read: read,
                messageId: messageId,
                isQueued: isQueued,
                seenAt: seenAt,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MessagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MessagesTable,
      Message,
      $$MessagesTableFilterComposer,
      $$MessagesTableOrderingComposer,
      $$MessagesTableAnnotationComposer,
      $$MessagesTableCreateCompanionBuilder,
      $$MessagesTableUpdateCompanionBuilder,
      (Message, BaseReferences<_$AppDatabase, $MessagesTable, Message>),
      Message,
      PrefetchHooks Function()
    >;
typedef $$PeerRequestsTableCreateCompanionBuilder =
    PeerRequestsCompanion Function({
      required String id,
      required String fromDeviceId,
      required int receivedAt,
      Value<String> status,
      Value<int> rowid,
    });
typedef $$PeerRequestsTableUpdateCompanionBuilder =
    PeerRequestsCompanion Function({
      Value<String> id,
      Value<String> fromDeviceId,
      Value<int> receivedAt,
      Value<String> status,
      Value<int> rowid,
    });

class $$PeerRequestsTableFilterComposer
    extends Composer<_$AppDatabase, $PeerRequestsTable> {
  $$PeerRequestsTableFilterComposer({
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

  ColumnFilters<String> get fromDeviceId => $composableBuilder(
    column: $table.fromDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get receivedAt => $composableBuilder(
    column: $table.receivedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PeerRequestsTableOrderingComposer
    extends Composer<_$AppDatabase, $PeerRequestsTable> {
  $$PeerRequestsTableOrderingComposer({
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

  ColumnOrderings<String> get fromDeviceId => $composableBuilder(
    column: $table.fromDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get receivedAt => $composableBuilder(
    column: $table.receivedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PeerRequestsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PeerRequestsTable> {
  $$PeerRequestsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get fromDeviceId => $composableBuilder(
    column: $table.fromDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get receivedAt => $composableBuilder(
    column: $table.receivedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);
}

class $$PeerRequestsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PeerRequestsTable,
          PeerRequest,
          $$PeerRequestsTableFilterComposer,
          $$PeerRequestsTableOrderingComposer,
          $$PeerRequestsTableAnnotationComposer,
          $$PeerRequestsTableCreateCompanionBuilder,
          $$PeerRequestsTableUpdateCompanionBuilder,
          (
            PeerRequest,
            BaseReferences<_$AppDatabase, $PeerRequestsTable, PeerRequest>,
          ),
          PeerRequest,
          PrefetchHooks Function()
        > {
  $$PeerRequestsTableTableManager(_$AppDatabase db, $PeerRequestsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PeerRequestsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PeerRequestsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PeerRequestsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> fromDeviceId = const Value.absent(),
                Value<int> receivedAt = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PeerRequestsCompanion(
                id: id,
                fromDeviceId: fromDeviceId,
                receivedAt: receivedAt,
                status: status,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String fromDeviceId,
                required int receivedAt,
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PeerRequestsCompanion.insert(
                id: id,
                fromDeviceId: fromDeviceId,
                receivedAt: receivedAt,
                status: status,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PeerRequestsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PeerRequestsTable,
      PeerRequest,
      $$PeerRequestsTableFilterComposer,
      $$PeerRequestsTableOrderingComposer,
      $$PeerRequestsTableAnnotationComposer,
      $$PeerRequestsTableCreateCompanionBuilder,
      $$PeerRequestsTableUpdateCompanionBuilder,
      (
        PeerRequest,
        BaseReferences<_$AppDatabase, $PeerRequestsTable, PeerRequest>,
      ),
      PeerRequest,
      PrefetchHooks Function()
    >;
typedef $$ReactionsTableCreateCompanionBuilder =
    ReactionsCompanion Function({
      required String messageId,
      required String reactorId,
      required String emoji,
      required int at,
      Value<int> rowid,
    });
typedef $$ReactionsTableUpdateCompanionBuilder =
    ReactionsCompanion Function({
      Value<String> messageId,
      Value<String> reactorId,
      Value<String> emoji,
      Value<int> at,
      Value<int> rowid,
    });

class $$ReactionsTableFilterComposer
    extends Composer<_$AppDatabase, $ReactionsTable> {
  $$ReactionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reactorId => $composableBuilder(
    column: $table.reactorId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get emoji => $composableBuilder(
    column: $table.emoji,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReactionsTableOrderingComposer
    extends Composer<_$AppDatabase, $ReactionsTable> {
  $$ReactionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reactorId => $composableBuilder(
    column: $table.reactorId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get emoji => $composableBuilder(
    column: $table.emoji,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReactionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ReactionsTable> {
  $$ReactionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<String> get reactorId =>
      $composableBuilder(column: $table.reactorId, builder: (column) => column);

  GeneratedColumn<String> get emoji =>
      $composableBuilder(column: $table.emoji, builder: (column) => column);

  GeneratedColumn<int> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);
}

class $$ReactionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ReactionsTable,
          Reaction,
          $$ReactionsTableFilterComposer,
          $$ReactionsTableOrderingComposer,
          $$ReactionsTableAnnotationComposer,
          $$ReactionsTableCreateCompanionBuilder,
          $$ReactionsTableUpdateCompanionBuilder,
          (Reaction, BaseReferences<_$AppDatabase, $ReactionsTable, Reaction>),
          Reaction,
          PrefetchHooks Function()
        > {
  $$ReactionsTableTableManager(_$AppDatabase db, $ReactionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReactionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReactionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReactionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> messageId = const Value.absent(),
                Value<String> reactorId = const Value.absent(),
                Value<String> emoji = const Value.absent(),
                Value<int> at = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReactionsCompanion(
                messageId: messageId,
                reactorId: reactorId,
                emoji: emoji,
                at: at,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String messageId,
                required String reactorId,
                required String emoji,
                required int at,
                Value<int> rowid = const Value.absent(),
              }) => ReactionsCompanion.insert(
                messageId: messageId,
                reactorId: reactorId,
                emoji: emoji,
                at: at,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReactionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ReactionsTable,
      Reaction,
      $$ReactionsTableFilterComposer,
      $$ReactionsTableOrderingComposer,
      $$ReactionsTableAnnotationComposer,
      $$ReactionsTableCreateCompanionBuilder,
      $$ReactionsTableUpdateCompanionBuilder,
      (Reaction, BaseReferences<_$AppDatabase, $ReactionsTable, Reaction>),
      Reaction,
      PrefetchHooks Function()
    >;
typedef $$GroupsTableCreateCompanionBuilder =
    GroupsCompanion Function({
      required String id,
      required String name,
      required String ownerId,
      required int createdAt,
      Value<int> version,
      Value<String> status,
      Value<int> rowid,
    });
typedef $$GroupsTableUpdateCompanionBuilder =
    GroupsCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String> ownerId,
      Value<int> createdAt,
      Value<int> version,
      Value<String> status,
      Value<int> rowid,
    });

class $$GroupsTableFilterComposer
    extends Composer<_$AppDatabase, $GroupsTable> {
  $$GroupsTableFilterComposer({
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

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );
}

class $$GroupsTableOrderingComposer
    extends Composer<_$AppDatabase, $GroupsTable> {
  $$GroupsTableOrderingComposer({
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

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerId => $composableBuilder(
    column: $table.ownerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$GroupsTableAnnotationComposer
    extends Composer<_$AppDatabase, $GroupsTable> {
  $$GroupsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get ownerId =>
      $composableBuilder(column: $table.ownerId, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);
}

class $$GroupsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $GroupsTable,
          Group,
          $$GroupsTableFilterComposer,
          $$GroupsTableOrderingComposer,
          $$GroupsTableAnnotationComposer,
          $$GroupsTableCreateCompanionBuilder,
          $$GroupsTableUpdateCompanionBuilder,
          (Group, BaseReferences<_$AppDatabase, $GroupsTable, Group>),
          Group,
          PrefetchHooks Function()
        > {
  $$GroupsTableTableManager(_$AppDatabase db, $GroupsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$GroupsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$GroupsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$GroupsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> ownerId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GroupsCompanion(
                id: id,
                name: name,
                ownerId: ownerId,
                createdAt: createdAt,
                version: version,
                status: status,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String ownerId,
                required int createdAt,
                Value<int> version = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GroupsCompanion.insert(
                id: id,
                name: name,
                ownerId: ownerId,
                createdAt: createdAt,
                version: version,
                status: status,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$GroupsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $GroupsTable,
      Group,
      $$GroupsTableFilterComposer,
      $$GroupsTableOrderingComposer,
      $$GroupsTableAnnotationComposer,
      $$GroupsTableCreateCompanionBuilder,
      $$GroupsTableUpdateCompanionBuilder,
      (Group, BaseReferences<_$AppDatabase, $GroupsTable, Group>),
      Group,
      PrefetchHooks Function()
    >;
typedef $$GroupMembersTableCreateCompanionBuilder =
    GroupMembersCompanion Function({
      required String groupId,
      required String deviceId,
      required String publicKey,
      Value<String?> name,
      Value<int> rowid,
    });
typedef $$GroupMembersTableUpdateCompanionBuilder =
    GroupMembersCompanion Function({
      Value<String> groupId,
      Value<String> deviceId,
      Value<String> publicKey,
      Value<String?> name,
      Value<int> rowid,
    });

class $$GroupMembersTableFilterComposer
    extends Composer<_$AppDatabase, $GroupMembersTable> {
  $$GroupMembersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get groupId => $composableBuilder(
    column: $table.groupId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publicKey => $composableBuilder(
    column: $table.publicKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );
}

class $$GroupMembersTableOrderingComposer
    extends Composer<_$AppDatabase, $GroupMembersTable> {
  $$GroupMembersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get groupId => $composableBuilder(
    column: $table.groupId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publicKey => $composableBuilder(
    column: $table.publicKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$GroupMembersTableAnnotationComposer
    extends Composer<_$AppDatabase, $GroupMembersTable> {
  $$GroupMembersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get groupId =>
      $composableBuilder(column: $table.groupId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get publicKey =>
      $composableBuilder(column: $table.publicKey, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);
}

class $$GroupMembersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $GroupMembersTable,
          GroupMember,
          $$GroupMembersTableFilterComposer,
          $$GroupMembersTableOrderingComposer,
          $$GroupMembersTableAnnotationComposer,
          $$GroupMembersTableCreateCompanionBuilder,
          $$GroupMembersTableUpdateCompanionBuilder,
          (
            GroupMember,
            BaseReferences<_$AppDatabase, $GroupMembersTable, GroupMember>,
          ),
          GroupMember,
          PrefetchHooks Function()
        > {
  $$GroupMembersTableTableManager(_$AppDatabase db, $GroupMembersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$GroupMembersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$GroupMembersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$GroupMembersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> groupId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<String> publicKey = const Value.absent(),
                Value<String?> name = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GroupMembersCompanion(
                groupId: groupId,
                deviceId: deviceId,
                publicKey: publicKey,
                name: name,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String groupId,
                required String deviceId,
                required String publicKey,
                Value<String?> name = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GroupMembersCompanion.insert(
                groupId: groupId,
                deviceId: deviceId,
                publicKey: publicKey,
                name: name,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$GroupMembersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $GroupMembersTable,
      GroupMember,
      $$GroupMembersTableFilterComposer,
      $$GroupMembersTableOrderingComposer,
      $$GroupMembersTableAnnotationComposer,
      $$GroupMembersTableCreateCompanionBuilder,
      $$GroupMembersTableUpdateCompanionBuilder,
      (
        GroupMember,
        BaseReferences<_$AppDatabase, $GroupMembersTable, GroupMember>,
      ),
      GroupMember,
      PrefetchHooks Function()
    >;
typedef $$ChatPrefsTableCreateCompanionBuilder =
    ChatPrefsCompanion Function({
      required String conversationId,
      Value<bool> pinned,
      Value<int?> pinnedAt,
      Value<bool> archived,
      Value<bool> favourite,
      Value<bool> hidden,
      Value<bool> locked,
      Value<bool> alwaysNotify,
      Value<String?> draft,
      Value<int> disappearSecs,
      Value<String?> wallpaper,
      Value<int?> bubbleColor,
      Value<String?> quickEmoji,
      Value<int?> contactColor,
      Value<String?> notes,
      Value<String?> sound,
      Value<String?> vibration,
      Value<String?> ringtone,
      Value<bool> hideLastSeen,
      Value<bool> noReadReceipts,
      Value<int> rowid,
    });
typedef $$ChatPrefsTableUpdateCompanionBuilder =
    ChatPrefsCompanion Function({
      Value<String> conversationId,
      Value<bool> pinned,
      Value<int?> pinnedAt,
      Value<bool> archived,
      Value<bool> favourite,
      Value<bool> hidden,
      Value<bool> locked,
      Value<bool> alwaysNotify,
      Value<String?> draft,
      Value<int> disappearSecs,
      Value<String?> wallpaper,
      Value<int?> bubbleColor,
      Value<String?> quickEmoji,
      Value<int?> contactColor,
      Value<String?> notes,
      Value<String?> sound,
      Value<String?> vibration,
      Value<String?> ringtone,
      Value<bool> hideLastSeen,
      Value<bool> noReadReceipts,
      Value<int> rowid,
    });

class $$ChatPrefsTableFilterComposer
    extends Composer<_$AppDatabase, $ChatPrefsTable> {
  $$ChatPrefsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get pinned => $composableBuilder(
    column: $table.pinned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pinnedAt => $composableBuilder(
    column: $table.pinnedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get archived => $composableBuilder(
    column: $table.archived,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get favourite => $composableBuilder(
    column: $table.favourite,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hidden => $composableBuilder(
    column: $table.hidden,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get locked => $composableBuilder(
    column: $table.locked,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get alwaysNotify => $composableBuilder(
    column: $table.alwaysNotify,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get draft => $composableBuilder(
    column: $table.draft,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get disappearSecs => $composableBuilder(
    column: $table.disappearSecs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get wallpaper => $composableBuilder(
    column: $table.wallpaper,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bubbleColor => $composableBuilder(
    column: $table.bubbleColor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get quickEmoji => $composableBuilder(
    column: $table.quickEmoji,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get contactColor => $composableBuilder(
    column: $table.contactColor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sound => $composableBuilder(
    column: $table.sound,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get vibration => $composableBuilder(
    column: $table.vibration,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ringtone => $composableBuilder(
    column: $table.ringtone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get hideLastSeen => $composableBuilder(
    column: $table.hideLastSeen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get noReadReceipts => $composableBuilder(
    column: $table.noReadReceipts,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ChatPrefsTableOrderingComposer
    extends Composer<_$AppDatabase, $ChatPrefsTable> {
  $$ChatPrefsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get pinned => $composableBuilder(
    column: $table.pinned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pinnedAt => $composableBuilder(
    column: $table.pinnedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get archived => $composableBuilder(
    column: $table.archived,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get favourite => $composableBuilder(
    column: $table.favourite,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hidden => $composableBuilder(
    column: $table.hidden,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get locked => $composableBuilder(
    column: $table.locked,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get alwaysNotify => $composableBuilder(
    column: $table.alwaysNotify,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get draft => $composableBuilder(
    column: $table.draft,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get disappearSecs => $composableBuilder(
    column: $table.disappearSecs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get wallpaper => $composableBuilder(
    column: $table.wallpaper,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bubbleColor => $composableBuilder(
    column: $table.bubbleColor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get quickEmoji => $composableBuilder(
    column: $table.quickEmoji,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get contactColor => $composableBuilder(
    column: $table.contactColor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notes => $composableBuilder(
    column: $table.notes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sound => $composableBuilder(
    column: $table.sound,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get vibration => $composableBuilder(
    column: $table.vibration,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ringtone => $composableBuilder(
    column: $table.ringtone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get hideLastSeen => $composableBuilder(
    column: $table.hideLastSeen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get noReadReceipts => $composableBuilder(
    column: $table.noReadReceipts,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ChatPrefsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ChatPrefsTable> {
  $$ChatPrefsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get pinned =>
      $composableBuilder(column: $table.pinned, builder: (column) => column);

  GeneratedColumn<int> get pinnedAt =>
      $composableBuilder(column: $table.pinnedAt, builder: (column) => column);

  GeneratedColumn<bool> get archived =>
      $composableBuilder(column: $table.archived, builder: (column) => column);

  GeneratedColumn<bool> get favourite =>
      $composableBuilder(column: $table.favourite, builder: (column) => column);

  GeneratedColumn<bool> get hidden =>
      $composableBuilder(column: $table.hidden, builder: (column) => column);

  GeneratedColumn<bool> get locked =>
      $composableBuilder(column: $table.locked, builder: (column) => column);

  GeneratedColumn<bool> get alwaysNotify => $composableBuilder(
    column: $table.alwaysNotify,
    builder: (column) => column,
  );

  GeneratedColumn<String> get draft =>
      $composableBuilder(column: $table.draft, builder: (column) => column);

  GeneratedColumn<int> get disappearSecs => $composableBuilder(
    column: $table.disappearSecs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get wallpaper =>
      $composableBuilder(column: $table.wallpaper, builder: (column) => column);

  GeneratedColumn<int> get bubbleColor => $composableBuilder(
    column: $table.bubbleColor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get quickEmoji => $composableBuilder(
    column: $table.quickEmoji,
    builder: (column) => column,
  );

  GeneratedColumn<int> get contactColor => $composableBuilder(
    column: $table.contactColor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notes =>
      $composableBuilder(column: $table.notes, builder: (column) => column);

  GeneratedColumn<String> get sound =>
      $composableBuilder(column: $table.sound, builder: (column) => column);

  GeneratedColumn<String> get vibration =>
      $composableBuilder(column: $table.vibration, builder: (column) => column);

  GeneratedColumn<String> get ringtone =>
      $composableBuilder(column: $table.ringtone, builder: (column) => column);

  GeneratedColumn<bool> get hideLastSeen => $composableBuilder(
    column: $table.hideLastSeen,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get noReadReceipts => $composableBuilder(
    column: $table.noReadReceipts,
    builder: (column) => column,
  );
}

class $$ChatPrefsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ChatPrefsTable,
          ChatPref,
          $$ChatPrefsTableFilterComposer,
          $$ChatPrefsTableOrderingComposer,
          $$ChatPrefsTableAnnotationComposer,
          $$ChatPrefsTableCreateCompanionBuilder,
          $$ChatPrefsTableUpdateCompanionBuilder,
          (ChatPref, BaseReferences<_$AppDatabase, $ChatPrefsTable, ChatPref>),
          ChatPref,
          PrefetchHooks Function()
        > {
  $$ChatPrefsTableTableManager(_$AppDatabase db, $ChatPrefsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChatPrefsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChatPrefsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChatPrefsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> conversationId = const Value.absent(),
                Value<bool> pinned = const Value.absent(),
                Value<int?> pinnedAt = const Value.absent(),
                Value<bool> archived = const Value.absent(),
                Value<bool> favourite = const Value.absent(),
                Value<bool> hidden = const Value.absent(),
                Value<bool> locked = const Value.absent(),
                Value<bool> alwaysNotify = const Value.absent(),
                Value<String?> draft = const Value.absent(),
                Value<int> disappearSecs = const Value.absent(),
                Value<String?> wallpaper = const Value.absent(),
                Value<int?> bubbleColor = const Value.absent(),
                Value<String?> quickEmoji = const Value.absent(),
                Value<int?> contactColor = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String?> sound = const Value.absent(),
                Value<String?> vibration = const Value.absent(),
                Value<String?> ringtone = const Value.absent(),
                Value<bool> hideLastSeen = const Value.absent(),
                Value<bool> noReadReceipts = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChatPrefsCompanion(
                conversationId: conversationId,
                pinned: pinned,
                pinnedAt: pinnedAt,
                archived: archived,
                favourite: favourite,
                hidden: hidden,
                locked: locked,
                alwaysNotify: alwaysNotify,
                draft: draft,
                disappearSecs: disappearSecs,
                wallpaper: wallpaper,
                bubbleColor: bubbleColor,
                quickEmoji: quickEmoji,
                contactColor: contactColor,
                notes: notes,
                sound: sound,
                vibration: vibration,
                ringtone: ringtone,
                hideLastSeen: hideLastSeen,
                noReadReceipts: noReadReceipts,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String conversationId,
                Value<bool> pinned = const Value.absent(),
                Value<int?> pinnedAt = const Value.absent(),
                Value<bool> archived = const Value.absent(),
                Value<bool> favourite = const Value.absent(),
                Value<bool> hidden = const Value.absent(),
                Value<bool> locked = const Value.absent(),
                Value<bool> alwaysNotify = const Value.absent(),
                Value<String?> draft = const Value.absent(),
                Value<int> disappearSecs = const Value.absent(),
                Value<String?> wallpaper = const Value.absent(),
                Value<int?> bubbleColor = const Value.absent(),
                Value<String?> quickEmoji = const Value.absent(),
                Value<int?> contactColor = const Value.absent(),
                Value<String?> notes = const Value.absent(),
                Value<String?> sound = const Value.absent(),
                Value<String?> vibration = const Value.absent(),
                Value<String?> ringtone = const Value.absent(),
                Value<bool> hideLastSeen = const Value.absent(),
                Value<bool> noReadReceipts = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChatPrefsCompanion.insert(
                conversationId: conversationId,
                pinned: pinned,
                pinnedAt: pinnedAt,
                archived: archived,
                favourite: favourite,
                hidden: hidden,
                locked: locked,
                alwaysNotify: alwaysNotify,
                draft: draft,
                disappearSecs: disappearSecs,
                wallpaper: wallpaper,
                bubbleColor: bubbleColor,
                quickEmoji: quickEmoji,
                contactColor: contactColor,
                notes: notes,
                sound: sound,
                vibration: vibration,
                ringtone: ringtone,
                hideLastSeen: hideLastSeen,
                noReadReceipts: noReadReceipts,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ChatPrefsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ChatPrefsTable,
      ChatPref,
      $$ChatPrefsTableFilterComposer,
      $$ChatPrefsTableOrderingComposer,
      $$ChatPrefsTableAnnotationComposer,
      $$ChatPrefsTableCreateCompanionBuilder,
      $$ChatPrefsTableUpdateCompanionBuilder,
      (ChatPref, BaseReferences<_$AppDatabase, $ChatPrefsTable, ChatPref>),
      ChatPref,
      PrefetchHooks Function()
    >;
typedef $$CallRecordsTableCreateCompanionBuilder =
    CallRecordsCompanion Function({
      required String id,
      required String peerId,
      required bool outgoing,
      required String result,
      Value<int> seconds,
      Value<bool> video,
      required int at,
      Value<int> rowid,
    });
typedef $$CallRecordsTableUpdateCompanionBuilder =
    CallRecordsCompanion Function({
      Value<String> id,
      Value<String> peerId,
      Value<bool> outgoing,
      Value<String> result,
      Value<int> seconds,
      Value<bool> video,
      Value<int> at,
      Value<int> rowid,
    });

class $$CallRecordsTableFilterComposer
    extends Composer<_$AppDatabase, $CallRecordsTable> {
  $$CallRecordsTableFilterComposer({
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

  ColumnFilters<String> get peerId => $composableBuilder(
    column: $table.peerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get outgoing => $composableBuilder(
    column: $table.outgoing,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get result => $composableBuilder(
    column: $table.result,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get seconds => $composableBuilder(
    column: $table.seconds,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get video => $composableBuilder(
    column: $table.video,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CallRecordsTableOrderingComposer
    extends Composer<_$AppDatabase, $CallRecordsTable> {
  $$CallRecordsTableOrderingComposer({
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

  ColumnOrderings<String> get peerId => $composableBuilder(
    column: $table.peerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get outgoing => $composableBuilder(
    column: $table.outgoing,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get result => $composableBuilder(
    column: $table.result,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get seconds => $composableBuilder(
    column: $table.seconds,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get video => $composableBuilder(
    column: $table.video,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CallRecordsTableAnnotationComposer
    extends Composer<_$AppDatabase, $CallRecordsTable> {
  $$CallRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get peerId =>
      $composableBuilder(column: $table.peerId, builder: (column) => column);

  GeneratedColumn<bool> get outgoing =>
      $composableBuilder(column: $table.outgoing, builder: (column) => column);

  GeneratedColumn<String> get result =>
      $composableBuilder(column: $table.result, builder: (column) => column);

  GeneratedColumn<int> get seconds =>
      $composableBuilder(column: $table.seconds, builder: (column) => column);

  GeneratedColumn<bool> get video =>
      $composableBuilder(column: $table.video, builder: (column) => column);

  GeneratedColumn<int> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);
}

class $$CallRecordsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CallRecordsTable,
          CallRecord,
          $$CallRecordsTableFilterComposer,
          $$CallRecordsTableOrderingComposer,
          $$CallRecordsTableAnnotationComposer,
          $$CallRecordsTableCreateCompanionBuilder,
          $$CallRecordsTableUpdateCompanionBuilder,
          (
            CallRecord,
            BaseReferences<_$AppDatabase, $CallRecordsTable, CallRecord>,
          ),
          CallRecord,
          PrefetchHooks Function()
        > {
  $$CallRecordsTableTableManager(_$AppDatabase db, $CallRecordsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CallRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CallRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CallRecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> peerId = const Value.absent(),
                Value<bool> outgoing = const Value.absent(),
                Value<String> result = const Value.absent(),
                Value<int> seconds = const Value.absent(),
                Value<bool> video = const Value.absent(),
                Value<int> at = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CallRecordsCompanion(
                id: id,
                peerId: peerId,
                outgoing: outgoing,
                result: result,
                seconds: seconds,
                video: video,
                at: at,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String peerId,
                required bool outgoing,
                required String result,
                Value<int> seconds = const Value.absent(),
                Value<bool> video = const Value.absent(),
                required int at,
                Value<int> rowid = const Value.absent(),
              }) => CallRecordsCompanion.insert(
                id: id,
                peerId: peerId,
                outgoing: outgoing,
                result: result,
                seconds: seconds,
                video: video,
                at: at,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CallRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CallRecordsTable,
      CallRecord,
      $$CallRecordsTableFilterComposer,
      $$CallRecordsTableOrderingComposer,
      $$CallRecordsTableAnnotationComposer,
      $$CallRecordsTableCreateCompanionBuilder,
      $$CallRecordsTableUpdateCompanionBuilder,
      (
        CallRecord,
        BaseReferences<_$AppDatabase, $CallRecordsTable, CallRecord>,
      ),
      CallRecord,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ContactsTableTableManager get contacts =>
      $$ContactsTableTableManager(_db, _db.contacts);
  $$MessagesTableTableManager get messages =>
      $$MessagesTableTableManager(_db, _db.messages);
  $$PeerRequestsTableTableManager get peerRequests =>
      $$PeerRequestsTableTableManager(_db, _db.peerRequests);
  $$ReactionsTableTableManager get reactions =>
      $$ReactionsTableTableManager(_db, _db.reactions);
  $$GroupsTableTableManager get groups =>
      $$GroupsTableTableManager(_db, _db.groups);
  $$GroupMembersTableTableManager get groupMembers =>
      $$GroupMembersTableTableManager(_db, _db.groupMembers);
  $$ChatPrefsTableTableManager get chatPrefs =>
      $$ChatPrefsTableTableManager(_db, _db.chatPrefs);
  $$CallRecordsTableTableManager get callRecords =>
      $$CallRecordsTableTableManager(_db, _db.callRecords);
}
