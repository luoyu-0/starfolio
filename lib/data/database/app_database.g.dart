// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $PhotosTable extends Photos with TableInfo<$PhotosTable, Photo> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PhotosTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mediaStoreIdMeta = const VerificationMeta(
    'mediaStoreId',
  );
  @override
  late final GeneratedColumn<String> mediaStoreId = GeneratedColumn<String>(
    'media_store_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _contentUriMeta = const VerificationMeta(
    'contentUri',
  );
  @override
  late final GeneratedColumn<String> contentUri = GeneratedColumn<String>(
    'content_uri',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _relativePathMeta = const VerificationMeta(
    'relativePath',
  );
  @override
  late final GeneratedColumn<String> relativePath = GeneratedColumn<String>(
    'relative_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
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
  static const VerificationMeta _fileHashMeta = const VerificationMeta(
    'fileHash',
  );
  @override
  late final GeneratedColumn<String> fileHash = GeneratedColumn<String>(
    'file_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _perceptualHashMeta = const VerificationMeta(
    'perceptualHash',
  );
  @override
  late final GeneratedColumn<String> perceptualHash = GeneratedColumn<String>(
    'perceptual_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _duplicateGroupIdMeta = const VerificationMeta(
    'duplicateGroupId',
  );
  @override
  late final GeneratedColumn<String> duplicateGroupId = GeneratedColumn<String>(
    'duplicate_group_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _duplicateKindMeta = const VerificationMeta(
    'duplicateKind',
  );
  @override
  late final GeneratedColumn<String> duplicateKind = GeneratedColumn<String>(
    'duplicate_kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _duplicateIgnoredMeta = const VerificationMeta(
    'duplicateIgnored',
  );
  @override
  late final GeneratedColumn<bool> duplicateIgnored = GeneratedColumn<bool>(
    'duplicate_ignored',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("duplicate_ignored" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _fileSizeMeta = const VerificationMeta(
    'fileSize',
  );
  @override
  late final GeneratedColumn<int> fileSize = GeneratedColumn<int>(
    'file_size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _dateTakenMeta = const VerificationMeta(
    'dateTaken',
  );
  @override
  late final GeneratedColumn<int> dateTaken = GeneratedColumn<int>(
    'date_taken',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _dateModifiedMeta = const VerificationMeta(
    'dateModified',
  );
  @override
  late final GeneratedColumn<int> dateModified = GeneratedColumn<int>(
    'date_modified',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _widthMeta = const VerificationMeta('width');
  @override
  late final GeneratedColumn<int> width = GeneratedColumn<int>(
    'width',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _heightMeta = const VerificationMeta('height');
  @override
  late final GeneratedColumn<int> height = GeneratedColumn<int>(
    'height',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta(
    'mimeType',
  );
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('image/jpeg'),
  );
  static const VerificationMeta _mediaTypeMeta = const VerificationMeta(
    'mediaType',
  );
  @override
  late final GeneratedColumn<String> mediaType = GeneratedColumn<String>(
    'media_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('image'),
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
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
  static const VerificationMeta _isFavoriteMeta = const VerificationMeta(
    'isFavorite',
  );
  @override
  late final GeneratedColumn<bool> isFavorite = GeneratedColumn<bool>(
    'is_favorite',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_favorite" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _ocrTextMeta = const VerificationMeta(
    'ocrText',
  );
  @override
  late final GeneratedColumn<String> ocrText = GeneratedColumn<String>(
    'ocr_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _privacyFlagMeta = const VerificationMeta(
    'privacyFlag',
  );
  @override
  late final GeneratedColumn<bool> privacyFlag = GeneratedColumn<bool>(
    'privacy_flag',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("privacy_flag" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _privacyHitReasonMeta = const VerificationMeta(
    'privacyHitReason',
  );
  @override
  late final GeneratedColumn<String> privacyHitReason = GeneratedColumn<String>(
    'privacy_hit_reason',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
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
  static const VerificationMeta _errorMessageMeta = const VerificationMeta(
    'errorMessage',
  );
  @override
  late final GeneratedColumn<String> errorMessage = GeneratedColumn<String>(
    'error_message',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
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
    mediaStoreId,
    contentUri,
    relativePath,
    displayName,
    fileHash,
    perceptualHash,
    duplicateGroupId,
    duplicateKind,
    duplicateIgnored,
    fileSize,
    dateTaken,
    dateModified,
    width,
    height,
    mimeType,
    mediaType,
    durationMs,
    deletedAt,
    isFavorite,
    ocrText,
    privacyFlag,
    privacyHitReason,
    status,
    errorMessage,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'photos';
  @override
  VerificationContext validateIntegrity(
    Insertable<Photo> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('media_store_id')) {
      context.handle(
        _mediaStoreIdMeta,
        mediaStoreId.isAcceptableOrUnknown(
          data['media_store_id']!,
          _mediaStoreIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_mediaStoreIdMeta);
    }
    if (data.containsKey('content_uri')) {
      context.handle(
        _contentUriMeta,
        contentUri.isAcceptableOrUnknown(data['content_uri']!, _contentUriMeta),
      );
    }
    if (data.containsKey('relative_path')) {
      context.handle(
        _relativePathMeta,
        relativePath.isAcceptableOrUnknown(
          data['relative_path']!,
          _relativePathMeta,
        ),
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
    if (data.containsKey('file_hash')) {
      context.handle(
        _fileHashMeta,
        fileHash.isAcceptableOrUnknown(data['file_hash']!, _fileHashMeta),
      );
    }
    if (data.containsKey('perceptual_hash')) {
      context.handle(
        _perceptualHashMeta,
        perceptualHash.isAcceptableOrUnknown(
          data['perceptual_hash']!,
          _perceptualHashMeta,
        ),
      );
    }
    if (data.containsKey('duplicate_group_id')) {
      context.handle(
        _duplicateGroupIdMeta,
        duplicateGroupId.isAcceptableOrUnknown(
          data['duplicate_group_id']!,
          _duplicateGroupIdMeta,
        ),
      );
    }
    if (data.containsKey('duplicate_kind')) {
      context.handle(
        _duplicateKindMeta,
        duplicateKind.isAcceptableOrUnknown(
          data['duplicate_kind']!,
          _duplicateKindMeta,
        ),
      );
    }
    if (data.containsKey('duplicate_ignored')) {
      context.handle(
        _duplicateIgnoredMeta,
        duplicateIgnored.isAcceptableOrUnknown(
          data['duplicate_ignored']!,
          _duplicateIgnoredMeta,
        ),
      );
    }
    if (data.containsKey('file_size')) {
      context.handle(
        _fileSizeMeta,
        fileSize.isAcceptableOrUnknown(data['file_size']!, _fileSizeMeta),
      );
    }
    if (data.containsKey('date_taken')) {
      context.handle(
        _dateTakenMeta,
        dateTaken.isAcceptableOrUnknown(data['date_taken']!, _dateTakenMeta),
      );
    }
    if (data.containsKey('date_modified')) {
      context.handle(
        _dateModifiedMeta,
        dateModified.isAcceptableOrUnknown(
          data['date_modified']!,
          _dateModifiedMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_dateModifiedMeta);
    }
    if (data.containsKey('width')) {
      context.handle(
        _widthMeta,
        width.isAcceptableOrUnknown(data['width']!, _widthMeta),
      );
    }
    if (data.containsKey('height')) {
      context.handle(
        _heightMeta,
        height.isAcceptableOrUnknown(data['height']!, _heightMeta),
      );
    }
    if (data.containsKey('mime_type')) {
      context.handle(
        _mimeTypeMeta,
        mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta),
      );
    }
    if (data.containsKey('media_type')) {
      context.handle(
        _mediaTypeMeta,
        mediaType.isAcceptableOrUnknown(data['media_type']!, _mediaTypeMeta),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('is_favorite')) {
      context.handle(
        _isFavoriteMeta,
        isFavorite.isAcceptableOrUnknown(data['is_favorite']!, _isFavoriteMeta),
      );
    }
    if (data.containsKey('ocr_text')) {
      context.handle(
        _ocrTextMeta,
        ocrText.isAcceptableOrUnknown(data['ocr_text']!, _ocrTextMeta),
      );
    }
    if (data.containsKey('privacy_flag')) {
      context.handle(
        _privacyFlagMeta,
        privacyFlag.isAcceptableOrUnknown(
          data['privacy_flag']!,
          _privacyFlagMeta,
        ),
      );
    }
    if (data.containsKey('privacy_hit_reason')) {
      context.handle(
        _privacyHitReasonMeta,
        privacyHitReason.isAcceptableOrUnknown(
          data['privacy_hit_reason']!,
          _privacyHitReasonMeta,
        ),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('error_message')) {
      context.handle(
        _errorMessageMeta,
        errorMessage.isAcceptableOrUnknown(
          data['error_message']!,
          _errorMessageMeta,
        ),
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
  Photo map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Photo(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      mediaStoreId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}media_store_id'],
      )!,
      contentUri: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_uri'],
      )!,
      relativePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}relative_path'],
      )!,
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      fileHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_hash'],
      )!,
      perceptualHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}perceptual_hash'],
      )!,
      duplicateGroupId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}duplicate_group_id'],
      ),
      duplicateKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}duplicate_kind'],
      )!,
      duplicateIgnored: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}duplicate_ignored'],
      )!,
      fileSize: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_size'],
      )!,
      dateTaken: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_taken'],
      ),
      dateModified: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}date_modified'],
      )!,
      width: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}width'],
      )!,
      height: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}height'],
      )!,
      mimeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime_type'],
      )!,
      mediaType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}media_type'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
      isFavorite: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_favorite'],
      )!,
      ocrText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ocr_text'],
      )!,
      privacyFlag: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}privacy_flag'],
      )!,
      privacyHitReason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}privacy_hit_reason'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      errorMessage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_message'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PhotosTable createAlias(String alias) {
    return $PhotosTable(attachedDatabase, alias);
  }
}

class Photo extends DataClass implements Insertable<Photo> {
  final String id;
  final String mediaStoreId;
  final String contentUri;
  final String relativePath;
  final String displayName;
  final String fileHash;
  final String perceptualHash;
  final String? duplicateGroupId;
  final String duplicateKind;
  final bool duplicateIgnored;
  final int fileSize;
  final int? dateTaken;
  final int dateModified;
  final int width;
  final int height;
  final String mimeType;
  final String mediaType;
  final int durationMs;
  final int? deletedAt;
  final bool isFavorite;
  final String ocrText;
  final bool privacyFlag;
  final String privacyHitReason;
  final String status;
  final String? errorMessage;
  final int updatedAt;
  const Photo({
    required this.id,
    required this.mediaStoreId,
    required this.contentUri,
    required this.relativePath,
    required this.displayName,
    required this.fileHash,
    required this.perceptualHash,
    this.duplicateGroupId,
    required this.duplicateKind,
    required this.duplicateIgnored,
    required this.fileSize,
    this.dateTaken,
    required this.dateModified,
    required this.width,
    required this.height,
    required this.mimeType,
    required this.mediaType,
    required this.durationMs,
    this.deletedAt,
    required this.isFavorite,
    required this.ocrText,
    required this.privacyFlag,
    required this.privacyHitReason,
    required this.status,
    this.errorMessage,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['media_store_id'] = Variable<String>(mediaStoreId);
    map['content_uri'] = Variable<String>(contentUri);
    map['relative_path'] = Variable<String>(relativePath);
    map['display_name'] = Variable<String>(displayName);
    map['file_hash'] = Variable<String>(fileHash);
    map['perceptual_hash'] = Variable<String>(perceptualHash);
    if (!nullToAbsent || duplicateGroupId != null) {
      map['duplicate_group_id'] = Variable<String>(duplicateGroupId);
    }
    map['duplicate_kind'] = Variable<String>(duplicateKind);
    map['duplicate_ignored'] = Variable<bool>(duplicateIgnored);
    map['file_size'] = Variable<int>(fileSize);
    if (!nullToAbsent || dateTaken != null) {
      map['date_taken'] = Variable<int>(dateTaken);
    }
    map['date_modified'] = Variable<int>(dateModified);
    map['width'] = Variable<int>(width);
    map['height'] = Variable<int>(height);
    map['mime_type'] = Variable<String>(mimeType);
    map['media_type'] = Variable<String>(mediaType);
    map['duration_ms'] = Variable<int>(durationMs);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    map['is_favorite'] = Variable<bool>(isFavorite);
    map['ocr_text'] = Variable<String>(ocrText);
    map['privacy_flag'] = Variable<bool>(privacyFlag);
    map['privacy_hit_reason'] = Variable<String>(privacyHitReason);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || errorMessage != null) {
      map['error_message'] = Variable<String>(errorMessage);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  PhotosCompanion toCompanion(bool nullToAbsent) {
    return PhotosCompanion(
      id: Value(id),
      mediaStoreId: Value(mediaStoreId),
      contentUri: Value(contentUri),
      relativePath: Value(relativePath),
      displayName: Value(displayName),
      fileHash: Value(fileHash),
      perceptualHash: Value(perceptualHash),
      duplicateGroupId: duplicateGroupId == null && nullToAbsent
          ? const Value.absent()
          : Value(duplicateGroupId),
      duplicateKind: Value(duplicateKind),
      duplicateIgnored: Value(duplicateIgnored),
      fileSize: Value(fileSize),
      dateTaken: dateTaken == null && nullToAbsent
          ? const Value.absent()
          : Value(dateTaken),
      dateModified: Value(dateModified),
      width: Value(width),
      height: Value(height),
      mimeType: Value(mimeType),
      mediaType: Value(mediaType),
      durationMs: Value(durationMs),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      isFavorite: Value(isFavorite),
      ocrText: Value(ocrText),
      privacyFlag: Value(privacyFlag),
      privacyHitReason: Value(privacyHitReason),
      status: Value(status),
      errorMessage: errorMessage == null && nullToAbsent
          ? const Value.absent()
          : Value(errorMessage),
      updatedAt: Value(updatedAt),
    );
  }

  factory Photo.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Photo(
      id: serializer.fromJson<String>(json['id']),
      mediaStoreId: serializer.fromJson<String>(json['mediaStoreId']),
      contentUri: serializer.fromJson<String>(json['contentUri']),
      relativePath: serializer.fromJson<String>(json['relativePath']),
      displayName: serializer.fromJson<String>(json['displayName']),
      fileHash: serializer.fromJson<String>(json['fileHash']),
      perceptualHash: serializer.fromJson<String>(json['perceptualHash']),
      duplicateGroupId: serializer.fromJson<String?>(json['duplicateGroupId']),
      duplicateKind: serializer.fromJson<String>(json['duplicateKind']),
      duplicateIgnored: serializer.fromJson<bool>(json['duplicateIgnored']),
      fileSize: serializer.fromJson<int>(json['fileSize']),
      dateTaken: serializer.fromJson<int?>(json['dateTaken']),
      dateModified: serializer.fromJson<int>(json['dateModified']),
      width: serializer.fromJson<int>(json['width']),
      height: serializer.fromJson<int>(json['height']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      mediaType: serializer.fromJson<String>(json['mediaType']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
      isFavorite: serializer.fromJson<bool>(json['isFavorite']),
      ocrText: serializer.fromJson<String>(json['ocrText']),
      privacyFlag: serializer.fromJson<bool>(json['privacyFlag']),
      privacyHitReason: serializer.fromJson<String>(json['privacyHitReason']),
      status: serializer.fromJson<String>(json['status']),
      errorMessage: serializer.fromJson<String?>(json['errorMessage']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'mediaStoreId': serializer.toJson<String>(mediaStoreId),
      'contentUri': serializer.toJson<String>(contentUri),
      'relativePath': serializer.toJson<String>(relativePath),
      'displayName': serializer.toJson<String>(displayName),
      'fileHash': serializer.toJson<String>(fileHash),
      'perceptualHash': serializer.toJson<String>(perceptualHash),
      'duplicateGroupId': serializer.toJson<String?>(duplicateGroupId),
      'duplicateKind': serializer.toJson<String>(duplicateKind),
      'duplicateIgnored': serializer.toJson<bool>(duplicateIgnored),
      'fileSize': serializer.toJson<int>(fileSize),
      'dateTaken': serializer.toJson<int?>(dateTaken),
      'dateModified': serializer.toJson<int>(dateModified),
      'width': serializer.toJson<int>(width),
      'height': serializer.toJson<int>(height),
      'mimeType': serializer.toJson<String>(mimeType),
      'mediaType': serializer.toJson<String>(mediaType),
      'durationMs': serializer.toJson<int>(durationMs),
      'deletedAt': serializer.toJson<int?>(deletedAt),
      'isFavorite': serializer.toJson<bool>(isFavorite),
      'ocrText': serializer.toJson<String>(ocrText),
      'privacyFlag': serializer.toJson<bool>(privacyFlag),
      'privacyHitReason': serializer.toJson<String>(privacyHitReason),
      'status': serializer.toJson<String>(status),
      'errorMessage': serializer.toJson<String?>(errorMessage),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Photo copyWith({
    String? id,
    String? mediaStoreId,
    String? contentUri,
    String? relativePath,
    String? displayName,
    String? fileHash,
    String? perceptualHash,
    Value<String?> duplicateGroupId = const Value.absent(),
    String? duplicateKind,
    bool? duplicateIgnored,
    int? fileSize,
    Value<int?> dateTaken = const Value.absent(),
    int? dateModified,
    int? width,
    int? height,
    String? mimeType,
    String? mediaType,
    int? durationMs,
    Value<int?> deletedAt = const Value.absent(),
    bool? isFavorite,
    String? ocrText,
    bool? privacyFlag,
    String? privacyHitReason,
    String? status,
    Value<String?> errorMessage = const Value.absent(),
    int? updatedAt,
  }) => Photo(
    id: id ?? this.id,
    mediaStoreId: mediaStoreId ?? this.mediaStoreId,
    contentUri: contentUri ?? this.contentUri,
    relativePath: relativePath ?? this.relativePath,
    displayName: displayName ?? this.displayName,
    fileHash: fileHash ?? this.fileHash,
    perceptualHash: perceptualHash ?? this.perceptualHash,
    duplicateGroupId: duplicateGroupId.present
        ? duplicateGroupId.value
        : this.duplicateGroupId,
    duplicateKind: duplicateKind ?? this.duplicateKind,
    duplicateIgnored: duplicateIgnored ?? this.duplicateIgnored,
    fileSize: fileSize ?? this.fileSize,
    dateTaken: dateTaken.present ? dateTaken.value : this.dateTaken,
    dateModified: dateModified ?? this.dateModified,
    width: width ?? this.width,
    height: height ?? this.height,
    mimeType: mimeType ?? this.mimeType,
    mediaType: mediaType ?? this.mediaType,
    durationMs: durationMs ?? this.durationMs,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    isFavorite: isFavorite ?? this.isFavorite,
    ocrText: ocrText ?? this.ocrText,
    privacyFlag: privacyFlag ?? this.privacyFlag,
    privacyHitReason: privacyHitReason ?? this.privacyHitReason,
    status: status ?? this.status,
    errorMessage: errorMessage.present ? errorMessage.value : this.errorMessage,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Photo copyWithCompanion(PhotosCompanion data) {
    return Photo(
      id: data.id.present ? data.id.value : this.id,
      mediaStoreId: data.mediaStoreId.present
          ? data.mediaStoreId.value
          : this.mediaStoreId,
      contentUri: data.contentUri.present
          ? data.contentUri.value
          : this.contentUri,
      relativePath: data.relativePath.present
          ? data.relativePath.value
          : this.relativePath,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      fileHash: data.fileHash.present ? data.fileHash.value : this.fileHash,
      perceptualHash: data.perceptualHash.present
          ? data.perceptualHash.value
          : this.perceptualHash,
      duplicateGroupId: data.duplicateGroupId.present
          ? data.duplicateGroupId.value
          : this.duplicateGroupId,
      duplicateKind: data.duplicateKind.present
          ? data.duplicateKind.value
          : this.duplicateKind,
      duplicateIgnored: data.duplicateIgnored.present
          ? data.duplicateIgnored.value
          : this.duplicateIgnored,
      fileSize: data.fileSize.present ? data.fileSize.value : this.fileSize,
      dateTaken: data.dateTaken.present ? data.dateTaken.value : this.dateTaken,
      dateModified: data.dateModified.present
          ? data.dateModified.value
          : this.dateModified,
      width: data.width.present ? data.width.value : this.width,
      height: data.height.present ? data.height.value : this.height,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      mediaType: data.mediaType.present ? data.mediaType.value : this.mediaType,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      isFavorite: data.isFavorite.present
          ? data.isFavorite.value
          : this.isFavorite,
      ocrText: data.ocrText.present ? data.ocrText.value : this.ocrText,
      privacyFlag: data.privacyFlag.present
          ? data.privacyFlag.value
          : this.privacyFlag,
      privacyHitReason: data.privacyHitReason.present
          ? data.privacyHitReason.value
          : this.privacyHitReason,
      status: data.status.present ? data.status.value : this.status,
      errorMessage: data.errorMessage.present
          ? data.errorMessage.value
          : this.errorMessage,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Photo(')
          ..write('id: $id, ')
          ..write('mediaStoreId: $mediaStoreId, ')
          ..write('contentUri: $contentUri, ')
          ..write('relativePath: $relativePath, ')
          ..write('displayName: $displayName, ')
          ..write('fileHash: $fileHash, ')
          ..write('perceptualHash: $perceptualHash, ')
          ..write('duplicateGroupId: $duplicateGroupId, ')
          ..write('duplicateKind: $duplicateKind, ')
          ..write('duplicateIgnored: $duplicateIgnored, ')
          ..write('fileSize: $fileSize, ')
          ..write('dateTaken: $dateTaken, ')
          ..write('dateModified: $dateModified, ')
          ..write('width: $width, ')
          ..write('height: $height, ')
          ..write('mimeType: $mimeType, ')
          ..write('mediaType: $mediaType, ')
          ..write('durationMs: $durationMs, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('isFavorite: $isFavorite, ')
          ..write('ocrText: $ocrText, ')
          ..write('privacyFlag: $privacyFlag, ')
          ..write('privacyHitReason: $privacyHitReason, ')
          ..write('status: $status, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    mediaStoreId,
    contentUri,
    relativePath,
    displayName,
    fileHash,
    perceptualHash,
    duplicateGroupId,
    duplicateKind,
    duplicateIgnored,
    fileSize,
    dateTaken,
    dateModified,
    width,
    height,
    mimeType,
    mediaType,
    durationMs,
    deletedAt,
    isFavorite,
    ocrText,
    privacyFlag,
    privacyHitReason,
    status,
    errorMessage,
    updatedAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Photo &&
          other.id == this.id &&
          other.mediaStoreId == this.mediaStoreId &&
          other.contentUri == this.contentUri &&
          other.relativePath == this.relativePath &&
          other.displayName == this.displayName &&
          other.fileHash == this.fileHash &&
          other.perceptualHash == this.perceptualHash &&
          other.duplicateGroupId == this.duplicateGroupId &&
          other.duplicateKind == this.duplicateKind &&
          other.duplicateIgnored == this.duplicateIgnored &&
          other.fileSize == this.fileSize &&
          other.dateTaken == this.dateTaken &&
          other.dateModified == this.dateModified &&
          other.width == this.width &&
          other.height == this.height &&
          other.mimeType == this.mimeType &&
          other.mediaType == this.mediaType &&
          other.durationMs == this.durationMs &&
          other.deletedAt == this.deletedAt &&
          other.isFavorite == this.isFavorite &&
          other.ocrText == this.ocrText &&
          other.privacyFlag == this.privacyFlag &&
          other.privacyHitReason == this.privacyHitReason &&
          other.status == this.status &&
          other.errorMessage == this.errorMessage &&
          other.updatedAt == this.updatedAt);
}

class PhotosCompanion extends UpdateCompanion<Photo> {
  final Value<String> id;
  final Value<String> mediaStoreId;
  final Value<String> contentUri;
  final Value<String> relativePath;
  final Value<String> displayName;
  final Value<String> fileHash;
  final Value<String> perceptualHash;
  final Value<String?> duplicateGroupId;
  final Value<String> duplicateKind;
  final Value<bool> duplicateIgnored;
  final Value<int> fileSize;
  final Value<int?> dateTaken;
  final Value<int> dateModified;
  final Value<int> width;
  final Value<int> height;
  final Value<String> mimeType;
  final Value<String> mediaType;
  final Value<int> durationMs;
  final Value<int?> deletedAt;
  final Value<bool> isFavorite;
  final Value<String> ocrText;
  final Value<bool> privacyFlag;
  final Value<String> privacyHitReason;
  final Value<String> status;
  final Value<String?> errorMessage;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const PhotosCompanion({
    this.id = const Value.absent(),
    this.mediaStoreId = const Value.absent(),
    this.contentUri = const Value.absent(),
    this.relativePath = const Value.absent(),
    this.displayName = const Value.absent(),
    this.fileHash = const Value.absent(),
    this.perceptualHash = const Value.absent(),
    this.duplicateGroupId = const Value.absent(),
    this.duplicateKind = const Value.absent(),
    this.duplicateIgnored = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.dateTaken = const Value.absent(),
    this.dateModified = const Value.absent(),
    this.width = const Value.absent(),
    this.height = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.mediaType = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.isFavorite = const Value.absent(),
    this.ocrText = const Value.absent(),
    this.privacyFlag = const Value.absent(),
    this.privacyHitReason = const Value.absent(),
    this.status = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PhotosCompanion.insert({
    required String id,
    required String mediaStoreId,
    this.contentUri = const Value.absent(),
    this.relativePath = const Value.absent(),
    required String displayName,
    this.fileHash = const Value.absent(),
    this.perceptualHash = const Value.absent(),
    this.duplicateGroupId = const Value.absent(),
    this.duplicateKind = const Value.absent(),
    this.duplicateIgnored = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.dateTaken = const Value.absent(),
    required int dateModified,
    this.width = const Value.absent(),
    this.height = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.mediaType = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.isFavorite = const Value.absent(),
    this.ocrText = const Value.absent(),
    this.privacyFlag = const Value.absent(),
    this.privacyHitReason = const Value.absent(),
    this.status = const Value.absent(),
    this.errorMessage = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       mediaStoreId = Value(mediaStoreId),
       displayName = Value(displayName),
       dateModified = Value(dateModified),
       updatedAt = Value(updatedAt);
  static Insertable<Photo> custom({
    Expression<String>? id,
    Expression<String>? mediaStoreId,
    Expression<String>? contentUri,
    Expression<String>? relativePath,
    Expression<String>? displayName,
    Expression<String>? fileHash,
    Expression<String>? perceptualHash,
    Expression<String>? duplicateGroupId,
    Expression<String>? duplicateKind,
    Expression<bool>? duplicateIgnored,
    Expression<int>? fileSize,
    Expression<int>? dateTaken,
    Expression<int>? dateModified,
    Expression<int>? width,
    Expression<int>? height,
    Expression<String>? mimeType,
    Expression<String>? mediaType,
    Expression<int>? durationMs,
    Expression<int>? deletedAt,
    Expression<bool>? isFavorite,
    Expression<String>? ocrText,
    Expression<bool>? privacyFlag,
    Expression<String>? privacyHitReason,
    Expression<String>? status,
    Expression<String>? errorMessage,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (mediaStoreId != null) 'media_store_id': mediaStoreId,
      if (contentUri != null) 'content_uri': contentUri,
      if (relativePath != null) 'relative_path': relativePath,
      if (displayName != null) 'display_name': displayName,
      if (fileHash != null) 'file_hash': fileHash,
      if (perceptualHash != null) 'perceptual_hash': perceptualHash,
      if (duplicateGroupId != null) 'duplicate_group_id': duplicateGroupId,
      if (duplicateKind != null) 'duplicate_kind': duplicateKind,
      if (duplicateIgnored != null) 'duplicate_ignored': duplicateIgnored,
      if (fileSize != null) 'file_size': fileSize,
      if (dateTaken != null) 'date_taken': dateTaken,
      if (dateModified != null) 'date_modified': dateModified,
      if (width != null) 'width': width,
      if (height != null) 'height': height,
      if (mimeType != null) 'mime_type': mimeType,
      if (mediaType != null) 'media_type': mediaType,
      if (durationMs != null) 'duration_ms': durationMs,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (isFavorite != null) 'is_favorite': isFavorite,
      if (ocrText != null) 'ocr_text': ocrText,
      if (privacyFlag != null) 'privacy_flag': privacyFlag,
      if (privacyHitReason != null) 'privacy_hit_reason': privacyHitReason,
      if (status != null) 'status': status,
      if (errorMessage != null) 'error_message': errorMessage,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PhotosCompanion copyWith({
    Value<String>? id,
    Value<String>? mediaStoreId,
    Value<String>? contentUri,
    Value<String>? relativePath,
    Value<String>? displayName,
    Value<String>? fileHash,
    Value<String>? perceptualHash,
    Value<String?>? duplicateGroupId,
    Value<String>? duplicateKind,
    Value<bool>? duplicateIgnored,
    Value<int>? fileSize,
    Value<int?>? dateTaken,
    Value<int>? dateModified,
    Value<int>? width,
    Value<int>? height,
    Value<String>? mimeType,
    Value<String>? mediaType,
    Value<int>? durationMs,
    Value<int?>? deletedAt,
    Value<bool>? isFavorite,
    Value<String>? ocrText,
    Value<bool>? privacyFlag,
    Value<String>? privacyHitReason,
    Value<String>? status,
    Value<String?>? errorMessage,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return PhotosCompanion(
      id: id ?? this.id,
      mediaStoreId: mediaStoreId ?? this.mediaStoreId,
      contentUri: contentUri ?? this.contentUri,
      relativePath: relativePath ?? this.relativePath,
      displayName: displayName ?? this.displayName,
      fileHash: fileHash ?? this.fileHash,
      perceptualHash: perceptualHash ?? this.perceptualHash,
      duplicateGroupId: duplicateGroupId ?? this.duplicateGroupId,
      duplicateKind: duplicateKind ?? this.duplicateKind,
      duplicateIgnored: duplicateIgnored ?? this.duplicateIgnored,
      fileSize: fileSize ?? this.fileSize,
      dateTaken: dateTaken ?? this.dateTaken,
      dateModified: dateModified ?? this.dateModified,
      width: width ?? this.width,
      height: height ?? this.height,
      mimeType: mimeType ?? this.mimeType,
      mediaType: mediaType ?? this.mediaType,
      durationMs: durationMs ?? this.durationMs,
      deletedAt: deletedAt ?? this.deletedAt,
      isFavorite: isFavorite ?? this.isFavorite,
      ocrText: ocrText ?? this.ocrText,
      privacyFlag: privacyFlag ?? this.privacyFlag,
      privacyHitReason: privacyHitReason ?? this.privacyHitReason,
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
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
    if (mediaStoreId.present) {
      map['media_store_id'] = Variable<String>(mediaStoreId.value);
    }
    if (contentUri.present) {
      map['content_uri'] = Variable<String>(contentUri.value);
    }
    if (relativePath.present) {
      map['relative_path'] = Variable<String>(relativePath.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (fileHash.present) {
      map['file_hash'] = Variable<String>(fileHash.value);
    }
    if (perceptualHash.present) {
      map['perceptual_hash'] = Variable<String>(perceptualHash.value);
    }
    if (duplicateGroupId.present) {
      map['duplicate_group_id'] = Variable<String>(duplicateGroupId.value);
    }
    if (duplicateKind.present) {
      map['duplicate_kind'] = Variable<String>(duplicateKind.value);
    }
    if (duplicateIgnored.present) {
      map['duplicate_ignored'] = Variable<bool>(duplicateIgnored.value);
    }
    if (fileSize.present) {
      map['file_size'] = Variable<int>(fileSize.value);
    }
    if (dateTaken.present) {
      map['date_taken'] = Variable<int>(dateTaken.value);
    }
    if (dateModified.present) {
      map['date_modified'] = Variable<int>(dateModified.value);
    }
    if (width.present) {
      map['width'] = Variable<int>(width.value);
    }
    if (height.present) {
      map['height'] = Variable<int>(height.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (mediaType.present) {
      map['media_type'] = Variable<String>(mediaType.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    if (isFavorite.present) {
      map['is_favorite'] = Variable<bool>(isFavorite.value);
    }
    if (ocrText.present) {
      map['ocr_text'] = Variable<String>(ocrText.value);
    }
    if (privacyFlag.present) {
      map['privacy_flag'] = Variable<bool>(privacyFlag.value);
    }
    if (privacyHitReason.present) {
      map['privacy_hit_reason'] = Variable<String>(privacyHitReason.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (errorMessage.present) {
      map['error_message'] = Variable<String>(errorMessage.value);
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
    return (StringBuffer('PhotosCompanion(')
          ..write('id: $id, ')
          ..write('mediaStoreId: $mediaStoreId, ')
          ..write('contentUri: $contentUri, ')
          ..write('relativePath: $relativePath, ')
          ..write('displayName: $displayName, ')
          ..write('fileHash: $fileHash, ')
          ..write('perceptualHash: $perceptualHash, ')
          ..write('duplicateGroupId: $duplicateGroupId, ')
          ..write('duplicateKind: $duplicateKind, ')
          ..write('duplicateIgnored: $duplicateIgnored, ')
          ..write('fileSize: $fileSize, ')
          ..write('dateTaken: $dateTaken, ')
          ..write('dateModified: $dateModified, ')
          ..write('width: $width, ')
          ..write('height: $height, ')
          ..write('mimeType: $mimeType, ')
          ..write('mediaType: $mediaType, ')
          ..write('durationMs: $durationMs, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('isFavorite: $isFavorite, ')
          ..write('ocrText: $ocrText, ')
          ..write('privacyFlag: $privacyFlag, ')
          ..write('privacyHitReason: $privacyHitReason, ')
          ..write('status: $status, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CategoriesTable extends Categories
    with TableInfo<$CategoriesTable, Category> {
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
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _negativeHintMeta = const VerificationMeta(
    'negativeHint',
  );
  @override
  late final GeneratedColumn<String> negativeHint = GeneratedColumn<String>(
    'negative_hint',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _priorityMeta = const VerificationMeta(
    'priority',
  );
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
    'priority',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(100),
  );
  static const VerificationMeta _referenceImagesJsonMeta =
      const VerificationMeta('referenceImagesJson');
  @override
  late final GeneratedColumn<String> referenceImagesJson =
      GeneratedColumn<String>(
        'reference_images_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant('[]'),
      );
  static const VerificationMeta _visualAnchorSummaryMeta =
      const VerificationMeta('visualAnchorSummary');
  @override
  late final GeneratedColumn<String> visualAnchorSummary =
      GeneratedColumn<String>(
        'visual_anchor_summary',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant(''),
      );
  static const VerificationMeta _targetFolderMeta = const VerificationMeta(
    'targetFolder',
  );
  @override
  late final GeneratedColumn<String> targetFolder = GeneratedColumn<String>(
    'target_folder',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _colorValueMeta = const VerificationMeta(
    'colorValue',
  );
  @override
  late final GeneratedColumn<int> colorValue = GeneratedColumn<int>(
    'color_value',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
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
  static const VerificationMeta _coverMediaStoreIdMeta = const VerificationMeta(
    'coverMediaStoreId',
  );
  @override
  late final GeneratedColumn<String> coverMediaStoreId =
      GeneratedColumn<String>(
        'cover_media_store_id',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant(''),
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
    name,
    description,
    negativeHint,
    priority,
    referenceImagesJson,
    visualAnchorSummary,
    targetFolder,
    colorValue,
    enabled,
    isSystem,
    pinned,
    coverMediaStoreId,
    sortOrder,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'categories';
  @override
  VerificationContext validateIntegrity(
    Insertable<Category> instance, {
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
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('negative_hint')) {
      context.handle(
        _negativeHintMeta,
        negativeHint.isAcceptableOrUnknown(
          data['negative_hint']!,
          _negativeHintMeta,
        ),
      );
    }
    if (data.containsKey('priority')) {
      context.handle(
        _priorityMeta,
        priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta),
      );
    }
    if (data.containsKey('reference_images_json')) {
      context.handle(
        _referenceImagesJsonMeta,
        referenceImagesJson.isAcceptableOrUnknown(
          data['reference_images_json']!,
          _referenceImagesJsonMeta,
        ),
      );
    }
    if (data.containsKey('visual_anchor_summary')) {
      context.handle(
        _visualAnchorSummaryMeta,
        visualAnchorSummary.isAcceptableOrUnknown(
          data['visual_anchor_summary']!,
          _visualAnchorSummaryMeta,
        ),
      );
    }
    if (data.containsKey('target_folder')) {
      context.handle(
        _targetFolderMeta,
        targetFolder.isAcceptableOrUnknown(
          data['target_folder']!,
          _targetFolderMeta,
        ),
      );
    }
    if (data.containsKey('color_value')) {
      context.handle(
        _colorValueMeta,
        colorValue.isAcceptableOrUnknown(data['color_value']!, _colorValueMeta),
      );
    } else if (isInserting) {
      context.missing(_colorValueMeta);
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('is_system')) {
      context.handle(
        _isSystemMeta,
        isSystem.isAcceptableOrUnknown(data['is_system']!, _isSystemMeta),
      );
    }
    if (data.containsKey('pinned')) {
      context.handle(
        _pinnedMeta,
        pinned.isAcceptableOrUnknown(data['pinned']!, _pinnedMeta),
      );
    }
    if (data.containsKey('cover_media_store_id')) {
      context.handle(
        _coverMediaStoreIdMeta,
        coverMediaStoreId.isAcceptableOrUnknown(
          data['cover_media_store_id']!,
          _coverMediaStoreIdMeta,
        ),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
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
  Category map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Category(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      negativeHint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}negative_hint'],
      )!,
      priority: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}priority'],
      )!,
      referenceImagesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reference_images_json'],
      )!,
      visualAnchorSummary: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}visual_anchor_summary'],
      )!,
      targetFolder: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_folder'],
      )!,
      colorValue: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}color_value'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      isSystem: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_system'],
      )!,
      pinned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}pinned'],
      )!,
      coverMediaStoreId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_media_store_id'],
      )!,
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $CategoriesTable createAlias(String alias) {
    return $CategoriesTable(attachedDatabase, alias);
  }
}

class Category extends DataClass implements Insertable<Category> {
  final String id;
  final String name;
  final String description;
  final String negativeHint;
  final int priority;
  final String referenceImagesJson;
  final String visualAnchorSummary;
  final String targetFolder;
  final int colorValue;
  final bool enabled;
  final bool isSystem;
  final bool pinned;
  final String coverMediaStoreId;
  final int sortOrder;
  final int updatedAt;
  const Category({
    required this.id,
    required this.name,
    required this.description,
    required this.negativeHint,
    required this.priority,
    required this.referenceImagesJson,
    required this.visualAnchorSummary,
    required this.targetFolder,
    required this.colorValue,
    required this.enabled,
    required this.isSystem,
    required this.pinned,
    required this.coverMediaStoreId,
    required this.sortOrder,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['description'] = Variable<String>(description);
    map['negative_hint'] = Variable<String>(negativeHint);
    map['priority'] = Variable<int>(priority);
    map['reference_images_json'] = Variable<String>(referenceImagesJson);
    map['visual_anchor_summary'] = Variable<String>(visualAnchorSummary);
    map['target_folder'] = Variable<String>(targetFolder);
    map['color_value'] = Variable<int>(colorValue);
    map['enabled'] = Variable<bool>(enabled);
    map['is_system'] = Variable<bool>(isSystem);
    map['pinned'] = Variable<bool>(pinned);
    map['cover_media_store_id'] = Variable<String>(coverMediaStoreId);
    map['sort_order'] = Variable<int>(sortOrder);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  CategoriesCompanion toCompanion(bool nullToAbsent) {
    return CategoriesCompanion(
      id: Value(id),
      name: Value(name),
      description: Value(description),
      negativeHint: Value(negativeHint),
      priority: Value(priority),
      referenceImagesJson: Value(referenceImagesJson),
      visualAnchorSummary: Value(visualAnchorSummary),
      targetFolder: Value(targetFolder),
      colorValue: Value(colorValue),
      enabled: Value(enabled),
      isSystem: Value(isSystem),
      pinned: Value(pinned),
      coverMediaStoreId: Value(coverMediaStoreId),
      sortOrder: Value(sortOrder),
      updatedAt: Value(updatedAt),
    );
  }

  factory Category.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Category(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      description: serializer.fromJson<String>(json['description']),
      negativeHint: serializer.fromJson<String>(json['negativeHint']),
      priority: serializer.fromJson<int>(json['priority']),
      referenceImagesJson: serializer.fromJson<String>(
        json['referenceImagesJson'],
      ),
      visualAnchorSummary: serializer.fromJson<String>(
        json['visualAnchorSummary'],
      ),
      targetFolder: serializer.fromJson<String>(json['targetFolder']),
      colorValue: serializer.fromJson<int>(json['colorValue']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      isSystem: serializer.fromJson<bool>(json['isSystem']),
      pinned: serializer.fromJson<bool>(json['pinned']),
      coverMediaStoreId: serializer.fromJson<String>(json['coverMediaStoreId']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'description': serializer.toJson<String>(description),
      'negativeHint': serializer.toJson<String>(negativeHint),
      'priority': serializer.toJson<int>(priority),
      'referenceImagesJson': serializer.toJson<String>(referenceImagesJson),
      'visualAnchorSummary': serializer.toJson<String>(visualAnchorSummary),
      'targetFolder': serializer.toJson<String>(targetFolder),
      'colorValue': serializer.toJson<int>(colorValue),
      'enabled': serializer.toJson<bool>(enabled),
      'isSystem': serializer.toJson<bool>(isSystem),
      'pinned': serializer.toJson<bool>(pinned),
      'coverMediaStoreId': serializer.toJson<String>(coverMediaStoreId),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Category copyWith({
    String? id,
    String? name,
    String? description,
    String? negativeHint,
    int? priority,
    String? referenceImagesJson,
    String? visualAnchorSummary,
    String? targetFolder,
    int? colorValue,
    bool? enabled,
    bool? isSystem,
    bool? pinned,
    String? coverMediaStoreId,
    int? sortOrder,
    int? updatedAt,
  }) => Category(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    negativeHint: negativeHint ?? this.negativeHint,
    priority: priority ?? this.priority,
    referenceImagesJson: referenceImagesJson ?? this.referenceImagesJson,
    visualAnchorSummary: visualAnchorSummary ?? this.visualAnchorSummary,
    targetFolder: targetFolder ?? this.targetFolder,
    colorValue: colorValue ?? this.colorValue,
    enabled: enabled ?? this.enabled,
    isSystem: isSystem ?? this.isSystem,
    pinned: pinned ?? this.pinned,
    coverMediaStoreId: coverMediaStoreId ?? this.coverMediaStoreId,
    sortOrder: sortOrder ?? this.sortOrder,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Category copyWithCompanion(CategoriesCompanion data) {
    return Category(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      description: data.description.present
          ? data.description.value
          : this.description,
      negativeHint: data.negativeHint.present
          ? data.negativeHint.value
          : this.negativeHint,
      priority: data.priority.present ? data.priority.value : this.priority,
      referenceImagesJson: data.referenceImagesJson.present
          ? data.referenceImagesJson.value
          : this.referenceImagesJson,
      visualAnchorSummary: data.visualAnchorSummary.present
          ? data.visualAnchorSummary.value
          : this.visualAnchorSummary,
      targetFolder: data.targetFolder.present
          ? data.targetFolder.value
          : this.targetFolder,
      colorValue: data.colorValue.present
          ? data.colorValue.value
          : this.colorValue,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      isSystem: data.isSystem.present ? data.isSystem.value : this.isSystem,
      pinned: data.pinned.present ? data.pinned.value : this.pinned,
      coverMediaStoreId: data.coverMediaStoreId.present
          ? data.coverMediaStoreId.value
          : this.coverMediaStoreId,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Category(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('negativeHint: $negativeHint, ')
          ..write('priority: $priority, ')
          ..write('referenceImagesJson: $referenceImagesJson, ')
          ..write('visualAnchorSummary: $visualAnchorSummary, ')
          ..write('targetFolder: $targetFolder, ')
          ..write('colorValue: $colorValue, ')
          ..write('enabled: $enabled, ')
          ..write('isSystem: $isSystem, ')
          ..write('pinned: $pinned, ')
          ..write('coverMediaStoreId: $coverMediaStoreId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    negativeHint,
    priority,
    referenceImagesJson,
    visualAnchorSummary,
    targetFolder,
    colorValue,
    enabled,
    isSystem,
    pinned,
    coverMediaStoreId,
    sortOrder,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Category &&
          other.id == this.id &&
          other.name == this.name &&
          other.description == this.description &&
          other.negativeHint == this.negativeHint &&
          other.priority == this.priority &&
          other.referenceImagesJson == this.referenceImagesJson &&
          other.visualAnchorSummary == this.visualAnchorSummary &&
          other.targetFolder == this.targetFolder &&
          other.colorValue == this.colorValue &&
          other.enabled == this.enabled &&
          other.isSystem == this.isSystem &&
          other.pinned == this.pinned &&
          other.coverMediaStoreId == this.coverMediaStoreId &&
          other.sortOrder == this.sortOrder &&
          other.updatedAt == this.updatedAt);
}

class CategoriesCompanion extends UpdateCompanion<Category> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> description;
  final Value<String> negativeHint;
  final Value<int> priority;
  final Value<String> referenceImagesJson;
  final Value<String> visualAnchorSummary;
  final Value<String> targetFolder;
  final Value<int> colorValue;
  final Value<bool> enabled;
  final Value<bool> isSystem;
  final Value<bool> pinned;
  final Value<String> coverMediaStoreId;
  final Value<int> sortOrder;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const CategoriesCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.description = const Value.absent(),
    this.negativeHint = const Value.absent(),
    this.priority = const Value.absent(),
    this.referenceImagesJson = const Value.absent(),
    this.visualAnchorSummary = const Value.absent(),
    this.targetFolder = const Value.absent(),
    this.colorValue = const Value.absent(),
    this.enabled = const Value.absent(),
    this.isSystem = const Value.absent(),
    this.pinned = const Value.absent(),
    this.coverMediaStoreId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CategoriesCompanion.insert({
    required String id,
    required String name,
    this.description = const Value.absent(),
    this.negativeHint = const Value.absent(),
    this.priority = const Value.absent(),
    this.referenceImagesJson = const Value.absent(),
    this.visualAnchorSummary = const Value.absent(),
    this.targetFolder = const Value.absent(),
    required int colorValue,
    this.enabled = const Value.absent(),
    this.isSystem = const Value.absent(),
    this.pinned = const Value.absent(),
    this.coverMediaStoreId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       colorValue = Value(colorValue),
       updatedAt = Value(updatedAt);
  static Insertable<Category> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? description,
    Expression<String>? negativeHint,
    Expression<int>? priority,
    Expression<String>? referenceImagesJson,
    Expression<String>? visualAnchorSummary,
    Expression<String>? targetFolder,
    Expression<int>? colorValue,
    Expression<bool>? enabled,
    Expression<bool>? isSystem,
    Expression<bool>? pinned,
    Expression<String>? coverMediaStoreId,
    Expression<int>? sortOrder,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (negativeHint != null) 'negative_hint': negativeHint,
      if (priority != null) 'priority': priority,
      if (referenceImagesJson != null)
        'reference_images_json': referenceImagesJson,
      if (visualAnchorSummary != null)
        'visual_anchor_summary': visualAnchorSummary,
      if (targetFolder != null) 'target_folder': targetFolder,
      if (colorValue != null) 'color_value': colorValue,
      if (enabled != null) 'enabled': enabled,
      if (isSystem != null) 'is_system': isSystem,
      if (pinned != null) 'pinned': pinned,
      if (coverMediaStoreId != null) 'cover_media_store_id': coverMediaStoreId,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CategoriesCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? description,
    Value<String>? negativeHint,
    Value<int>? priority,
    Value<String>? referenceImagesJson,
    Value<String>? visualAnchorSummary,
    Value<String>? targetFolder,
    Value<int>? colorValue,
    Value<bool>? enabled,
    Value<bool>? isSystem,
    Value<bool>? pinned,
    Value<String>? coverMediaStoreId,
    Value<int>? sortOrder,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return CategoriesCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      negativeHint: negativeHint ?? this.negativeHint,
      priority: priority ?? this.priority,
      referenceImagesJson: referenceImagesJson ?? this.referenceImagesJson,
      visualAnchorSummary: visualAnchorSummary ?? this.visualAnchorSummary,
      targetFolder: targetFolder ?? this.targetFolder,
      colorValue: colorValue ?? this.colorValue,
      enabled: enabled ?? this.enabled,
      isSystem: isSystem ?? this.isSystem,
      pinned: pinned ?? this.pinned,
      coverMediaStoreId: coverMediaStoreId ?? this.coverMediaStoreId,
      sortOrder: sortOrder ?? this.sortOrder,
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
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (negativeHint.present) {
      map['negative_hint'] = Variable<String>(negativeHint.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (referenceImagesJson.present) {
      map['reference_images_json'] = Variable<String>(
        referenceImagesJson.value,
      );
    }
    if (visualAnchorSummary.present) {
      map['visual_anchor_summary'] = Variable<String>(
        visualAnchorSummary.value,
      );
    }
    if (targetFolder.present) {
      map['target_folder'] = Variable<String>(targetFolder.value);
    }
    if (colorValue.present) {
      map['color_value'] = Variable<int>(colorValue.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (isSystem.present) {
      map['is_system'] = Variable<bool>(isSystem.value);
    }
    if (pinned.present) {
      map['pinned'] = Variable<bool>(pinned.value);
    }
    if (coverMediaStoreId.present) {
      map['cover_media_store_id'] = Variable<String>(coverMediaStoreId.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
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
    return (StringBuffer('CategoriesCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('negativeHint: $negativeHint, ')
          ..write('priority: $priority, ')
          ..write('referenceImagesJson: $referenceImagesJson, ')
          ..write('visualAnchorSummary: $visualAnchorSummary, ')
          ..write('targetFolder: $targetFolder, ')
          ..write('colorValue: $colorValue, ')
          ..write('enabled: $enabled, ')
          ..write('isSystem: $isSystem, ')
          ..write('pinned: $pinned, ')
          ..write('coverMediaStoreId: $coverMediaStoreId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ClassificationsTable extends Classifications
    with TableInfo<$ClassificationsTable, Classification> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ClassificationsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _photoIdMeta = const VerificationMeta(
    'photoId',
  );
  @override
  late final GeneratedColumn<String> photoId = GeneratedColumn<String>(
    'photo_id',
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
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _confidenceMeta = const VerificationMeta(
    'confidence',
  );
  @override
  late final GeneratedColumn<double> confidence = GeneratedColumn<double>(
    'confidence',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0.0),
  );
  static const VerificationMeta _secondaryCategoryIdMeta =
      const VerificationMeta('secondaryCategoryId');
  @override
  late final GeneratedColumn<String> secondaryCategoryId =
      GeneratedColumn<String>(
        'secondary_category_id',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _suggestedNameMeta = const VerificationMeta(
    'suggestedName',
  );
  @override
  late final GeneratedColumn<String> suggestedName = GeneratedColumn<String>(
    'suggested_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _reasonMeta = const VerificationMeta('reason');
  @override
  late final GeneratedColumn<String> reason = GeneratedColumn<String>(
    'reason',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _tagsJsonMeta = const VerificationMeta(
    'tagsJson',
  );
  @override
  late final GeneratedColumn<String> tagsJson = GeneratedColumn<String>(
    'tags_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _isManualOverrideMeta = const VerificationMeta(
    'isManualOverride',
  );
  @override
  late final GeneratedColumn<bool> isManualOverride = GeneratedColumn<bool>(
    'is_manual_override',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_manual_override" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _ruleSetHashMeta = const VerificationMeta(
    'ruleSetHash',
  );
  @override
  late final GeneratedColumn<String> ruleSetHash = GeneratedColumn<String>(
    'rule_set_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _modelNameMeta = const VerificationMeta(
    'modelName',
  );
  @override
  late final GeneratedColumn<String> modelName = GeneratedColumn<String>(
    'model_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _promptTokensMeta = const VerificationMeta(
    'promptTokens',
  );
  @override
  late final GeneratedColumn<int> promptTokens = GeneratedColumn<int>(
    'prompt_tokens',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _completionTokensMeta = const VerificationMeta(
    'completionTokens',
  );
  @override
  late final GeneratedColumn<int> completionTokens = GeneratedColumn<int>(
    'completion_tokens',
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
    photoId,
    categoryId,
    confidence,
    secondaryCategoryId,
    suggestedName,
    reason,
    tagsJson,
    isManualOverride,
    ruleSetHash,
    modelName,
    promptTokens,
    completionTokens,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'classifications';
  @override
  VerificationContext validateIntegrity(
    Insertable<Classification> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('photo_id')) {
      context.handle(
        _photoIdMeta,
        photoId.isAcceptableOrUnknown(data['photo_id']!, _photoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_photoIdMeta);
    }
    if (data.containsKey('category_id')) {
      context.handle(
        _categoryIdMeta,
        categoryId.isAcceptableOrUnknown(data['category_id']!, _categoryIdMeta),
      );
    } else if (isInserting) {
      context.missing(_categoryIdMeta);
    }
    if (data.containsKey('confidence')) {
      context.handle(
        _confidenceMeta,
        confidence.isAcceptableOrUnknown(data['confidence']!, _confidenceMeta),
      );
    }
    if (data.containsKey('secondary_category_id')) {
      context.handle(
        _secondaryCategoryIdMeta,
        secondaryCategoryId.isAcceptableOrUnknown(
          data['secondary_category_id']!,
          _secondaryCategoryIdMeta,
        ),
      );
    }
    if (data.containsKey('suggested_name')) {
      context.handle(
        _suggestedNameMeta,
        suggestedName.isAcceptableOrUnknown(
          data['suggested_name']!,
          _suggestedNameMeta,
        ),
      );
    }
    if (data.containsKey('reason')) {
      context.handle(
        _reasonMeta,
        reason.isAcceptableOrUnknown(data['reason']!, _reasonMeta),
      );
    }
    if (data.containsKey('tags_json')) {
      context.handle(
        _tagsJsonMeta,
        tagsJson.isAcceptableOrUnknown(data['tags_json']!, _tagsJsonMeta),
      );
    }
    if (data.containsKey('is_manual_override')) {
      context.handle(
        _isManualOverrideMeta,
        isManualOverride.isAcceptableOrUnknown(
          data['is_manual_override']!,
          _isManualOverrideMeta,
        ),
      );
    }
    if (data.containsKey('rule_set_hash')) {
      context.handle(
        _ruleSetHashMeta,
        ruleSetHash.isAcceptableOrUnknown(
          data['rule_set_hash']!,
          _ruleSetHashMeta,
        ),
      );
    }
    if (data.containsKey('model_name')) {
      context.handle(
        _modelNameMeta,
        modelName.isAcceptableOrUnknown(data['model_name']!, _modelNameMeta),
      );
    }
    if (data.containsKey('prompt_tokens')) {
      context.handle(
        _promptTokensMeta,
        promptTokens.isAcceptableOrUnknown(
          data['prompt_tokens']!,
          _promptTokensMeta,
        ),
      );
    }
    if (data.containsKey('completion_tokens')) {
      context.handle(
        _completionTokensMeta,
        completionTokens.isAcceptableOrUnknown(
          data['completion_tokens']!,
          _completionTokensMeta,
        ),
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
  Set<GeneratedColumn> get $primaryKey => {photoId};
  @override
  Classification map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Classification(
      photoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}photo_id'],
      )!,
      categoryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category_id'],
      )!,
      confidence: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}confidence'],
      )!,
      secondaryCategoryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}secondary_category_id'],
      ),
      suggestedName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}suggested_name'],
      )!,
      reason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason'],
      )!,
      tagsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tags_json'],
      )!,
      isManualOverride: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_manual_override'],
      )!,
      ruleSetHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}rule_set_hash'],
      )!,
      modelName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model_name'],
      )!,
      promptTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}prompt_tokens'],
      )!,
      completionTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}completion_tokens'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ClassificationsTable createAlias(String alias) {
    return $ClassificationsTable(attachedDatabase, alias);
  }
}

class Classification extends DataClass implements Insertable<Classification> {
  final String photoId;
  final String categoryId;
  final double confidence;
  final String? secondaryCategoryId;
  final String suggestedName;
  final String reason;
  final String tagsJson;
  final bool isManualOverride;
  final String ruleSetHash;
  final String modelName;
  final int promptTokens;
  final int completionTokens;
  final int updatedAt;
  const Classification({
    required this.photoId,
    required this.categoryId,
    required this.confidence,
    this.secondaryCategoryId,
    required this.suggestedName,
    required this.reason,
    required this.tagsJson,
    required this.isManualOverride,
    required this.ruleSetHash,
    required this.modelName,
    required this.promptTokens,
    required this.completionTokens,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['photo_id'] = Variable<String>(photoId);
    map['category_id'] = Variable<String>(categoryId);
    map['confidence'] = Variable<double>(confidence);
    if (!nullToAbsent || secondaryCategoryId != null) {
      map['secondary_category_id'] = Variable<String>(secondaryCategoryId);
    }
    map['suggested_name'] = Variable<String>(suggestedName);
    map['reason'] = Variable<String>(reason);
    map['tags_json'] = Variable<String>(tagsJson);
    map['is_manual_override'] = Variable<bool>(isManualOverride);
    map['rule_set_hash'] = Variable<String>(ruleSetHash);
    map['model_name'] = Variable<String>(modelName);
    map['prompt_tokens'] = Variable<int>(promptTokens);
    map['completion_tokens'] = Variable<int>(completionTokens);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  ClassificationsCompanion toCompanion(bool nullToAbsent) {
    return ClassificationsCompanion(
      photoId: Value(photoId),
      categoryId: Value(categoryId),
      confidence: Value(confidence),
      secondaryCategoryId: secondaryCategoryId == null && nullToAbsent
          ? const Value.absent()
          : Value(secondaryCategoryId),
      suggestedName: Value(suggestedName),
      reason: Value(reason),
      tagsJson: Value(tagsJson),
      isManualOverride: Value(isManualOverride),
      ruleSetHash: Value(ruleSetHash),
      modelName: Value(modelName),
      promptTokens: Value(promptTokens),
      completionTokens: Value(completionTokens),
      updatedAt: Value(updatedAt),
    );
  }

  factory Classification.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Classification(
      photoId: serializer.fromJson<String>(json['photoId']),
      categoryId: serializer.fromJson<String>(json['categoryId']),
      confidence: serializer.fromJson<double>(json['confidence']),
      secondaryCategoryId: serializer.fromJson<String?>(
        json['secondaryCategoryId'],
      ),
      suggestedName: serializer.fromJson<String>(json['suggestedName']),
      reason: serializer.fromJson<String>(json['reason']),
      tagsJson: serializer.fromJson<String>(json['tagsJson']),
      isManualOverride: serializer.fromJson<bool>(json['isManualOverride']),
      ruleSetHash: serializer.fromJson<String>(json['ruleSetHash']),
      modelName: serializer.fromJson<String>(json['modelName']),
      promptTokens: serializer.fromJson<int>(json['promptTokens']),
      completionTokens: serializer.fromJson<int>(json['completionTokens']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'photoId': serializer.toJson<String>(photoId),
      'categoryId': serializer.toJson<String>(categoryId),
      'confidence': serializer.toJson<double>(confidence),
      'secondaryCategoryId': serializer.toJson<String?>(secondaryCategoryId),
      'suggestedName': serializer.toJson<String>(suggestedName),
      'reason': serializer.toJson<String>(reason),
      'tagsJson': serializer.toJson<String>(tagsJson),
      'isManualOverride': serializer.toJson<bool>(isManualOverride),
      'ruleSetHash': serializer.toJson<String>(ruleSetHash),
      'modelName': serializer.toJson<String>(modelName),
      'promptTokens': serializer.toJson<int>(promptTokens),
      'completionTokens': serializer.toJson<int>(completionTokens),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Classification copyWith({
    String? photoId,
    String? categoryId,
    double? confidence,
    Value<String?> secondaryCategoryId = const Value.absent(),
    String? suggestedName,
    String? reason,
    String? tagsJson,
    bool? isManualOverride,
    String? ruleSetHash,
    String? modelName,
    int? promptTokens,
    int? completionTokens,
    int? updatedAt,
  }) => Classification(
    photoId: photoId ?? this.photoId,
    categoryId: categoryId ?? this.categoryId,
    confidence: confidence ?? this.confidence,
    secondaryCategoryId: secondaryCategoryId.present
        ? secondaryCategoryId.value
        : this.secondaryCategoryId,
    suggestedName: suggestedName ?? this.suggestedName,
    reason: reason ?? this.reason,
    tagsJson: tagsJson ?? this.tagsJson,
    isManualOverride: isManualOverride ?? this.isManualOverride,
    ruleSetHash: ruleSetHash ?? this.ruleSetHash,
    modelName: modelName ?? this.modelName,
    promptTokens: promptTokens ?? this.promptTokens,
    completionTokens: completionTokens ?? this.completionTokens,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Classification copyWithCompanion(ClassificationsCompanion data) {
    return Classification(
      photoId: data.photoId.present ? data.photoId.value : this.photoId,
      categoryId: data.categoryId.present
          ? data.categoryId.value
          : this.categoryId,
      confidence: data.confidence.present
          ? data.confidence.value
          : this.confidence,
      secondaryCategoryId: data.secondaryCategoryId.present
          ? data.secondaryCategoryId.value
          : this.secondaryCategoryId,
      suggestedName: data.suggestedName.present
          ? data.suggestedName.value
          : this.suggestedName,
      reason: data.reason.present ? data.reason.value : this.reason,
      tagsJson: data.tagsJson.present ? data.tagsJson.value : this.tagsJson,
      isManualOverride: data.isManualOverride.present
          ? data.isManualOverride.value
          : this.isManualOverride,
      ruleSetHash: data.ruleSetHash.present
          ? data.ruleSetHash.value
          : this.ruleSetHash,
      modelName: data.modelName.present ? data.modelName.value : this.modelName,
      promptTokens: data.promptTokens.present
          ? data.promptTokens.value
          : this.promptTokens,
      completionTokens: data.completionTokens.present
          ? data.completionTokens.value
          : this.completionTokens,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Classification(')
          ..write('photoId: $photoId, ')
          ..write('categoryId: $categoryId, ')
          ..write('confidence: $confidence, ')
          ..write('secondaryCategoryId: $secondaryCategoryId, ')
          ..write('suggestedName: $suggestedName, ')
          ..write('reason: $reason, ')
          ..write('tagsJson: $tagsJson, ')
          ..write('isManualOverride: $isManualOverride, ')
          ..write('ruleSetHash: $ruleSetHash, ')
          ..write('modelName: $modelName, ')
          ..write('promptTokens: $promptTokens, ')
          ..write('completionTokens: $completionTokens, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    photoId,
    categoryId,
    confidence,
    secondaryCategoryId,
    suggestedName,
    reason,
    tagsJson,
    isManualOverride,
    ruleSetHash,
    modelName,
    promptTokens,
    completionTokens,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Classification &&
          other.photoId == this.photoId &&
          other.categoryId == this.categoryId &&
          other.confidence == this.confidence &&
          other.secondaryCategoryId == this.secondaryCategoryId &&
          other.suggestedName == this.suggestedName &&
          other.reason == this.reason &&
          other.tagsJson == this.tagsJson &&
          other.isManualOverride == this.isManualOverride &&
          other.ruleSetHash == this.ruleSetHash &&
          other.modelName == this.modelName &&
          other.promptTokens == this.promptTokens &&
          other.completionTokens == this.completionTokens &&
          other.updatedAt == this.updatedAt);
}

class ClassificationsCompanion extends UpdateCompanion<Classification> {
  final Value<String> photoId;
  final Value<String> categoryId;
  final Value<double> confidence;
  final Value<String?> secondaryCategoryId;
  final Value<String> suggestedName;
  final Value<String> reason;
  final Value<String> tagsJson;
  final Value<bool> isManualOverride;
  final Value<String> ruleSetHash;
  final Value<String> modelName;
  final Value<int> promptTokens;
  final Value<int> completionTokens;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const ClassificationsCompanion({
    this.photoId = const Value.absent(),
    this.categoryId = const Value.absent(),
    this.confidence = const Value.absent(),
    this.secondaryCategoryId = const Value.absent(),
    this.suggestedName = const Value.absent(),
    this.reason = const Value.absent(),
    this.tagsJson = const Value.absent(),
    this.isManualOverride = const Value.absent(),
    this.ruleSetHash = const Value.absent(),
    this.modelName = const Value.absent(),
    this.promptTokens = const Value.absent(),
    this.completionTokens = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ClassificationsCompanion.insert({
    required String photoId,
    required String categoryId,
    this.confidence = const Value.absent(),
    this.secondaryCategoryId = const Value.absent(),
    this.suggestedName = const Value.absent(),
    this.reason = const Value.absent(),
    this.tagsJson = const Value.absent(),
    this.isManualOverride = const Value.absent(),
    this.ruleSetHash = const Value.absent(),
    this.modelName = const Value.absent(),
    this.promptTokens = const Value.absent(),
    this.completionTokens = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : photoId = Value(photoId),
       categoryId = Value(categoryId),
       updatedAt = Value(updatedAt);
  static Insertable<Classification> custom({
    Expression<String>? photoId,
    Expression<String>? categoryId,
    Expression<double>? confidence,
    Expression<String>? secondaryCategoryId,
    Expression<String>? suggestedName,
    Expression<String>? reason,
    Expression<String>? tagsJson,
    Expression<bool>? isManualOverride,
    Expression<String>? ruleSetHash,
    Expression<String>? modelName,
    Expression<int>? promptTokens,
    Expression<int>? completionTokens,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (photoId != null) 'photo_id': photoId,
      if (categoryId != null) 'category_id': categoryId,
      if (confidence != null) 'confidence': confidence,
      if (secondaryCategoryId != null)
        'secondary_category_id': secondaryCategoryId,
      if (suggestedName != null) 'suggested_name': suggestedName,
      if (reason != null) 'reason': reason,
      if (tagsJson != null) 'tags_json': tagsJson,
      if (isManualOverride != null) 'is_manual_override': isManualOverride,
      if (ruleSetHash != null) 'rule_set_hash': ruleSetHash,
      if (modelName != null) 'model_name': modelName,
      if (promptTokens != null) 'prompt_tokens': promptTokens,
      if (completionTokens != null) 'completion_tokens': completionTokens,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ClassificationsCompanion copyWith({
    Value<String>? photoId,
    Value<String>? categoryId,
    Value<double>? confidence,
    Value<String?>? secondaryCategoryId,
    Value<String>? suggestedName,
    Value<String>? reason,
    Value<String>? tagsJson,
    Value<bool>? isManualOverride,
    Value<String>? ruleSetHash,
    Value<String>? modelName,
    Value<int>? promptTokens,
    Value<int>? completionTokens,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return ClassificationsCompanion(
      photoId: photoId ?? this.photoId,
      categoryId: categoryId ?? this.categoryId,
      confidence: confidence ?? this.confidence,
      secondaryCategoryId: secondaryCategoryId ?? this.secondaryCategoryId,
      suggestedName: suggestedName ?? this.suggestedName,
      reason: reason ?? this.reason,
      tagsJson: tagsJson ?? this.tagsJson,
      isManualOverride: isManualOverride ?? this.isManualOverride,
      ruleSetHash: ruleSetHash ?? this.ruleSetHash,
      modelName: modelName ?? this.modelName,
      promptTokens: promptTokens ?? this.promptTokens,
      completionTokens: completionTokens ?? this.completionTokens,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (photoId.present) {
      map['photo_id'] = Variable<String>(photoId.value);
    }
    if (categoryId.present) {
      map['category_id'] = Variable<String>(categoryId.value);
    }
    if (confidence.present) {
      map['confidence'] = Variable<double>(confidence.value);
    }
    if (secondaryCategoryId.present) {
      map['secondary_category_id'] = Variable<String>(
        secondaryCategoryId.value,
      );
    }
    if (suggestedName.present) {
      map['suggested_name'] = Variable<String>(suggestedName.value);
    }
    if (reason.present) {
      map['reason'] = Variable<String>(reason.value);
    }
    if (tagsJson.present) {
      map['tags_json'] = Variable<String>(tagsJson.value);
    }
    if (isManualOverride.present) {
      map['is_manual_override'] = Variable<bool>(isManualOverride.value);
    }
    if (ruleSetHash.present) {
      map['rule_set_hash'] = Variable<String>(ruleSetHash.value);
    }
    if (modelName.present) {
      map['model_name'] = Variable<String>(modelName.value);
    }
    if (promptTokens.present) {
      map['prompt_tokens'] = Variable<int>(promptTokens.value);
    }
    if (completionTokens.present) {
      map['completion_tokens'] = Variable<int>(completionTokens.value);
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
    return (StringBuffer('ClassificationsCompanion(')
          ..write('photoId: $photoId, ')
          ..write('categoryId: $categoryId, ')
          ..write('confidence: $confidence, ')
          ..write('secondaryCategoryId: $secondaryCategoryId, ')
          ..write('suggestedName: $suggestedName, ')
          ..write('reason: $reason, ')
          ..write('tagsJson: $tagsJson, ')
          ..write('isManualOverride: $isManualOverride, ')
          ..write('ruleSetHash: $ruleSetHash, ')
          ..write('modelName: $modelName, ')
          ..write('promptTokens: $promptTokens, ')
          ..write('completionTokens: $completionTokens, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MoveLedgerTable extends MoveLedger
    with TableInfo<$MoveLedgerTable, MoveLedgerData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MoveLedgerTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _batchIdMeta = const VerificationMeta(
    'batchId',
  );
  @override
  late final GeneratedColumn<String> batchId = GeneratedColumn<String>(
    'batch_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _photoIdMeta = const VerificationMeta(
    'photoId',
  );
  @override
  late final GeneratedColumn<String> photoId = GeneratedColumn<String>(
    'photo_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actionTypeMeta = const VerificationMeta(
    'actionType',
  );
  @override
  late final GeneratedColumn<String> actionType = GeneratedColumn<String>(
    'action_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _srcPathMeta = const VerificationMeta(
    'srcPath',
  );
  @override
  late final GeneratedColumn<String> srcPath = GeneratedColumn<String>(
    'src_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dstPathMeta = const VerificationMeta(
    'dstPath',
  );
  @override
  late final GeneratedColumn<String> dstPath = GeneratedColumn<String>(
    'dst_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _originalMtimeMeta = const VerificationMeta(
    'originalMtime',
  );
  @override
  late final GeneratedColumn<int> originalMtime = GeneratedColumn<int>(
    'original_mtime',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _movedAtMeta = const VerificationMeta(
    'movedAt',
  );
  @override
  late final GeneratedColumn<int> movedAt = GeneratedColumn<int>(
    'moved_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revertedAtMeta = const VerificationMeta(
    'revertedAt',
  );
  @override
  late final GeneratedColumn<int> revertedAt = GeneratedColumn<int>(
    'reverted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    batchId,
    photoId,
    actionType,
    srcPath,
    dstPath,
    originalMtime,
    movedAt,
    revertedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'move_ledger';
  @override
  VerificationContext validateIntegrity(
    Insertable<MoveLedgerData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('batch_id')) {
      context.handle(
        _batchIdMeta,
        batchId.isAcceptableOrUnknown(data['batch_id']!, _batchIdMeta),
      );
    } else if (isInserting) {
      context.missing(_batchIdMeta);
    }
    if (data.containsKey('photo_id')) {
      context.handle(
        _photoIdMeta,
        photoId.isAcceptableOrUnknown(data['photo_id']!, _photoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_photoIdMeta);
    }
    if (data.containsKey('action_type')) {
      context.handle(
        _actionTypeMeta,
        actionType.isAcceptableOrUnknown(data['action_type']!, _actionTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_actionTypeMeta);
    }
    if (data.containsKey('src_path')) {
      context.handle(
        _srcPathMeta,
        srcPath.isAcceptableOrUnknown(data['src_path']!, _srcPathMeta),
      );
    } else if (isInserting) {
      context.missing(_srcPathMeta);
    }
    if (data.containsKey('dst_path')) {
      context.handle(
        _dstPathMeta,
        dstPath.isAcceptableOrUnknown(data['dst_path']!, _dstPathMeta),
      );
    } else if (isInserting) {
      context.missing(_dstPathMeta);
    }
    if (data.containsKey('original_mtime')) {
      context.handle(
        _originalMtimeMeta,
        originalMtime.isAcceptableOrUnknown(
          data['original_mtime']!,
          _originalMtimeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_originalMtimeMeta);
    }
    if (data.containsKey('moved_at')) {
      context.handle(
        _movedAtMeta,
        movedAt.isAcceptableOrUnknown(data['moved_at']!, _movedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_movedAtMeta);
    }
    if (data.containsKey('reverted_at')) {
      context.handle(
        _revertedAtMeta,
        revertedAt.isAcceptableOrUnknown(data['reverted_at']!, _revertedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  MoveLedgerData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MoveLedgerData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      batchId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}batch_id'],
      )!,
      photoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}photo_id'],
      )!,
      actionType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}action_type'],
      )!,
      srcPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}src_path'],
      )!,
      dstPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}dst_path'],
      )!,
      originalMtime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}original_mtime'],
      )!,
      movedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}moved_at'],
      )!,
      revertedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}reverted_at'],
      ),
    );
  }

  @override
  $MoveLedgerTable createAlias(String alias) {
    return $MoveLedgerTable(attachedDatabase, alias);
  }
}

class MoveLedgerData extends DataClass implements Insertable<MoveLedgerData> {
  final String id;
  final String batchId;
  final String photoId;
  final String actionType;
  final String srcPath;
  final String dstPath;
  final int originalMtime;
  final int movedAt;
  final int? revertedAt;
  const MoveLedgerData({
    required this.id,
    required this.batchId,
    required this.photoId,
    required this.actionType,
    required this.srcPath,
    required this.dstPath,
    required this.originalMtime,
    required this.movedAt,
    this.revertedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['batch_id'] = Variable<String>(batchId);
    map['photo_id'] = Variable<String>(photoId);
    map['action_type'] = Variable<String>(actionType);
    map['src_path'] = Variable<String>(srcPath);
    map['dst_path'] = Variable<String>(dstPath);
    map['original_mtime'] = Variable<int>(originalMtime);
    map['moved_at'] = Variable<int>(movedAt);
    if (!nullToAbsent || revertedAt != null) {
      map['reverted_at'] = Variable<int>(revertedAt);
    }
    return map;
  }

  MoveLedgerCompanion toCompanion(bool nullToAbsent) {
    return MoveLedgerCompanion(
      id: Value(id),
      batchId: Value(batchId),
      photoId: Value(photoId),
      actionType: Value(actionType),
      srcPath: Value(srcPath),
      dstPath: Value(dstPath),
      originalMtime: Value(originalMtime),
      movedAt: Value(movedAt),
      revertedAt: revertedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(revertedAt),
    );
  }

  factory MoveLedgerData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MoveLedgerData(
      id: serializer.fromJson<String>(json['id']),
      batchId: serializer.fromJson<String>(json['batchId']),
      photoId: serializer.fromJson<String>(json['photoId']),
      actionType: serializer.fromJson<String>(json['actionType']),
      srcPath: serializer.fromJson<String>(json['srcPath']),
      dstPath: serializer.fromJson<String>(json['dstPath']),
      originalMtime: serializer.fromJson<int>(json['originalMtime']),
      movedAt: serializer.fromJson<int>(json['movedAt']),
      revertedAt: serializer.fromJson<int?>(json['revertedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'batchId': serializer.toJson<String>(batchId),
      'photoId': serializer.toJson<String>(photoId),
      'actionType': serializer.toJson<String>(actionType),
      'srcPath': serializer.toJson<String>(srcPath),
      'dstPath': serializer.toJson<String>(dstPath),
      'originalMtime': serializer.toJson<int>(originalMtime),
      'movedAt': serializer.toJson<int>(movedAt),
      'revertedAt': serializer.toJson<int?>(revertedAt),
    };
  }

  MoveLedgerData copyWith({
    String? id,
    String? batchId,
    String? photoId,
    String? actionType,
    String? srcPath,
    String? dstPath,
    int? originalMtime,
    int? movedAt,
    Value<int?> revertedAt = const Value.absent(),
  }) => MoveLedgerData(
    id: id ?? this.id,
    batchId: batchId ?? this.batchId,
    photoId: photoId ?? this.photoId,
    actionType: actionType ?? this.actionType,
    srcPath: srcPath ?? this.srcPath,
    dstPath: dstPath ?? this.dstPath,
    originalMtime: originalMtime ?? this.originalMtime,
    movedAt: movedAt ?? this.movedAt,
    revertedAt: revertedAt.present ? revertedAt.value : this.revertedAt,
  );
  MoveLedgerData copyWithCompanion(MoveLedgerCompanion data) {
    return MoveLedgerData(
      id: data.id.present ? data.id.value : this.id,
      batchId: data.batchId.present ? data.batchId.value : this.batchId,
      photoId: data.photoId.present ? data.photoId.value : this.photoId,
      actionType: data.actionType.present
          ? data.actionType.value
          : this.actionType,
      srcPath: data.srcPath.present ? data.srcPath.value : this.srcPath,
      dstPath: data.dstPath.present ? data.dstPath.value : this.dstPath,
      originalMtime: data.originalMtime.present
          ? data.originalMtime.value
          : this.originalMtime,
      movedAt: data.movedAt.present ? data.movedAt.value : this.movedAt,
      revertedAt: data.revertedAt.present
          ? data.revertedAt.value
          : this.revertedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MoveLedgerData(')
          ..write('id: $id, ')
          ..write('batchId: $batchId, ')
          ..write('photoId: $photoId, ')
          ..write('actionType: $actionType, ')
          ..write('srcPath: $srcPath, ')
          ..write('dstPath: $dstPath, ')
          ..write('originalMtime: $originalMtime, ')
          ..write('movedAt: $movedAt, ')
          ..write('revertedAt: $revertedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    batchId,
    photoId,
    actionType,
    srcPath,
    dstPath,
    originalMtime,
    movedAt,
    revertedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MoveLedgerData &&
          other.id == this.id &&
          other.batchId == this.batchId &&
          other.photoId == this.photoId &&
          other.actionType == this.actionType &&
          other.srcPath == this.srcPath &&
          other.dstPath == this.dstPath &&
          other.originalMtime == this.originalMtime &&
          other.movedAt == this.movedAt &&
          other.revertedAt == this.revertedAt);
}

class MoveLedgerCompanion extends UpdateCompanion<MoveLedgerData> {
  final Value<String> id;
  final Value<String> batchId;
  final Value<String> photoId;
  final Value<String> actionType;
  final Value<String> srcPath;
  final Value<String> dstPath;
  final Value<int> originalMtime;
  final Value<int> movedAt;
  final Value<int?> revertedAt;
  final Value<int> rowid;
  const MoveLedgerCompanion({
    this.id = const Value.absent(),
    this.batchId = const Value.absent(),
    this.photoId = const Value.absent(),
    this.actionType = const Value.absent(),
    this.srcPath = const Value.absent(),
    this.dstPath = const Value.absent(),
    this.originalMtime = const Value.absent(),
    this.movedAt = const Value.absent(),
    this.revertedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MoveLedgerCompanion.insert({
    required String id,
    required String batchId,
    required String photoId,
    required String actionType,
    required String srcPath,
    required String dstPath,
    required int originalMtime,
    required int movedAt,
    this.revertedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       batchId = Value(batchId),
       photoId = Value(photoId),
       actionType = Value(actionType),
       srcPath = Value(srcPath),
       dstPath = Value(dstPath),
       originalMtime = Value(originalMtime),
       movedAt = Value(movedAt);
  static Insertable<MoveLedgerData> custom({
    Expression<String>? id,
    Expression<String>? batchId,
    Expression<String>? photoId,
    Expression<String>? actionType,
    Expression<String>? srcPath,
    Expression<String>? dstPath,
    Expression<int>? originalMtime,
    Expression<int>? movedAt,
    Expression<int>? revertedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (batchId != null) 'batch_id': batchId,
      if (photoId != null) 'photo_id': photoId,
      if (actionType != null) 'action_type': actionType,
      if (srcPath != null) 'src_path': srcPath,
      if (dstPath != null) 'dst_path': dstPath,
      if (originalMtime != null) 'original_mtime': originalMtime,
      if (movedAt != null) 'moved_at': movedAt,
      if (revertedAt != null) 'reverted_at': revertedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MoveLedgerCompanion copyWith({
    Value<String>? id,
    Value<String>? batchId,
    Value<String>? photoId,
    Value<String>? actionType,
    Value<String>? srcPath,
    Value<String>? dstPath,
    Value<int>? originalMtime,
    Value<int>? movedAt,
    Value<int?>? revertedAt,
    Value<int>? rowid,
  }) {
    return MoveLedgerCompanion(
      id: id ?? this.id,
      batchId: batchId ?? this.batchId,
      photoId: photoId ?? this.photoId,
      actionType: actionType ?? this.actionType,
      srcPath: srcPath ?? this.srcPath,
      dstPath: dstPath ?? this.dstPath,
      originalMtime: originalMtime ?? this.originalMtime,
      movedAt: movedAt ?? this.movedAt,
      revertedAt: revertedAt ?? this.revertedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (batchId.present) {
      map['batch_id'] = Variable<String>(batchId.value);
    }
    if (photoId.present) {
      map['photo_id'] = Variable<String>(photoId.value);
    }
    if (actionType.present) {
      map['action_type'] = Variable<String>(actionType.value);
    }
    if (srcPath.present) {
      map['src_path'] = Variable<String>(srcPath.value);
    }
    if (dstPath.present) {
      map['dst_path'] = Variable<String>(dstPath.value);
    }
    if (originalMtime.present) {
      map['original_mtime'] = Variable<int>(originalMtime.value);
    }
    if (movedAt.present) {
      map['moved_at'] = Variable<int>(movedAt.value);
    }
    if (revertedAt.present) {
      map['reverted_at'] = Variable<int>(revertedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MoveLedgerCompanion(')
          ..write('id: $id, ')
          ..write('batchId: $batchId, ')
          ..write('photoId: $photoId, ')
          ..write('actionType: $actionType, ')
          ..write('srcPath: $srcPath, ')
          ..write('dstPath: $dstPath, ')
          ..write('originalMtime: $originalMtime, ')
          ..write('movedAt: $movedAt, ')
          ..write('revertedAt: $revertedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $PhotosTable photos = $PhotosTable(this);
  late final $CategoriesTable categories = $CategoriesTable(this);
  late final $ClassificationsTable classifications = $ClassificationsTable(
    this,
  );
  late final $MoveLedgerTable moveLedger = $MoveLedgerTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    photos,
    categories,
    classifications,
    moveLedger,
  ];
}

typedef $$PhotosTableCreateCompanionBuilder =
    PhotosCompanion Function({
      required String id,
      required String mediaStoreId,
      Value<String> contentUri,
      Value<String> relativePath,
      required String displayName,
      Value<String> fileHash,
      Value<String> perceptualHash,
      Value<String?> duplicateGroupId,
      Value<String> duplicateKind,
      Value<bool> duplicateIgnored,
      Value<int> fileSize,
      Value<int?> dateTaken,
      required int dateModified,
      Value<int> width,
      Value<int> height,
      Value<String> mimeType,
      Value<String> mediaType,
      Value<int> durationMs,
      Value<int?> deletedAt,
      Value<bool> isFavorite,
      Value<String> ocrText,
      Value<bool> privacyFlag,
      Value<String> privacyHitReason,
      Value<String> status,
      Value<String?> errorMessage,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$PhotosTableUpdateCompanionBuilder =
    PhotosCompanion Function({
      Value<String> id,
      Value<String> mediaStoreId,
      Value<String> contentUri,
      Value<String> relativePath,
      Value<String> displayName,
      Value<String> fileHash,
      Value<String> perceptualHash,
      Value<String?> duplicateGroupId,
      Value<String> duplicateKind,
      Value<bool> duplicateIgnored,
      Value<int> fileSize,
      Value<int?> dateTaken,
      Value<int> dateModified,
      Value<int> width,
      Value<int> height,
      Value<String> mimeType,
      Value<String> mediaType,
      Value<int> durationMs,
      Value<int?> deletedAt,
      Value<bool> isFavorite,
      Value<String> ocrText,
      Value<bool> privacyFlag,
      Value<String> privacyHitReason,
      Value<String> status,
      Value<String?> errorMessage,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$PhotosTableFilterComposer
    extends Composer<_$AppDatabase, $PhotosTable> {
  $$PhotosTableFilterComposer({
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

  ColumnFilters<String> get mediaStoreId => $composableBuilder(
    column: $table.mediaStoreId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contentUri => $composableBuilder(
    column: $table.contentUri,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileHash => $composableBuilder(
    column: $table.fileHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get perceptualHash => $composableBuilder(
    column: $table.perceptualHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get duplicateGroupId => $composableBuilder(
    column: $table.duplicateGroupId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get duplicateKind => $composableBuilder(
    column: $table.duplicateKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get duplicateIgnored => $composableBuilder(
    column: $table.duplicateIgnored,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateTaken => $composableBuilder(
    column: $table.dateTaken,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dateModified => $composableBuilder(
    column: $table.dateModified,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get height => $composableBuilder(
    column: $table.height,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mediaType => $composableBuilder(
    column: $table.mediaType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isFavorite => $composableBuilder(
    column: $table.isFavorite,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ocrText => $composableBuilder(
    column: $table.ocrText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get privacyFlag => $composableBuilder(
    column: $table.privacyFlag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get privacyHitReason => $composableBuilder(
    column: $table.privacyHitReason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PhotosTableOrderingComposer
    extends Composer<_$AppDatabase, $PhotosTable> {
  $$PhotosTableOrderingComposer({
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

  ColumnOrderings<String> get mediaStoreId => $composableBuilder(
    column: $table.mediaStoreId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contentUri => $composableBuilder(
    column: $table.contentUri,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileHash => $composableBuilder(
    column: $table.fileHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get perceptualHash => $composableBuilder(
    column: $table.perceptualHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get duplicateGroupId => $composableBuilder(
    column: $table.duplicateGroupId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get duplicateKind => $composableBuilder(
    column: $table.duplicateKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get duplicateIgnored => $composableBuilder(
    column: $table.duplicateIgnored,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateTaken => $composableBuilder(
    column: $table.dateTaken,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dateModified => $composableBuilder(
    column: $table.dateModified,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get height => $composableBuilder(
    column: $table.height,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mediaType => $composableBuilder(
    column: $table.mediaType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isFavorite => $composableBuilder(
    column: $table.isFavorite,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ocrText => $composableBuilder(
    column: $table.ocrText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get privacyFlag => $composableBuilder(
    column: $table.privacyFlag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get privacyHitReason => $composableBuilder(
    column: $table.privacyHitReason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PhotosTableAnnotationComposer
    extends Composer<_$AppDatabase, $PhotosTable> {
  $$PhotosTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get mediaStoreId => $composableBuilder(
    column: $table.mediaStoreId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get contentUri => $composableBuilder(
    column: $table.contentUri,
    builder: (column) => column,
  );

  GeneratedColumn<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fileHash =>
      $composableBuilder(column: $table.fileHash, builder: (column) => column);

  GeneratedColumn<String> get perceptualHash => $composableBuilder(
    column: $table.perceptualHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get duplicateGroupId => $composableBuilder(
    column: $table.duplicateGroupId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get duplicateKind => $composableBuilder(
    column: $table.duplicateKind,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get duplicateIgnored => $composableBuilder(
    column: $table.duplicateIgnored,
    builder: (column) => column,
  );

  GeneratedColumn<int> get fileSize =>
      $composableBuilder(column: $table.fileSize, builder: (column) => column);

  GeneratedColumn<int> get dateTaken =>
      $composableBuilder(column: $table.dateTaken, builder: (column) => column);

  GeneratedColumn<int> get dateModified => $composableBuilder(
    column: $table.dateModified,
    builder: (column) => column,
  );

  GeneratedColumn<int> get width =>
      $composableBuilder(column: $table.width, builder: (column) => column);

  GeneratedColumn<int> get height =>
      $composableBuilder(column: $table.height, builder: (column) => column);

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<String> get mediaType =>
      $composableBuilder(column: $table.mediaType, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<bool> get isFavorite => $composableBuilder(
    column: $table.isFavorite,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ocrText =>
      $composableBuilder(column: $table.ocrText, builder: (column) => column);

  GeneratedColumn<bool> get privacyFlag => $composableBuilder(
    column: $table.privacyFlag,
    builder: (column) => column,
  );

  GeneratedColumn<String> get privacyHitReason => $composableBuilder(
    column: $table.privacyHitReason,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$PhotosTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PhotosTable,
          Photo,
          $$PhotosTableFilterComposer,
          $$PhotosTableOrderingComposer,
          $$PhotosTableAnnotationComposer,
          $$PhotosTableCreateCompanionBuilder,
          $$PhotosTableUpdateCompanionBuilder,
          (Photo, BaseReferences<_$AppDatabase, $PhotosTable, Photo>),
          Photo,
          PrefetchHooks Function()
        > {
  $$PhotosTableTableManager(_$AppDatabase db, $PhotosTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PhotosTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PhotosTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PhotosTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> mediaStoreId = const Value.absent(),
                Value<String> contentUri = const Value.absent(),
                Value<String> relativePath = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<String> fileHash = const Value.absent(),
                Value<String> perceptualHash = const Value.absent(),
                Value<String?> duplicateGroupId = const Value.absent(),
                Value<String> duplicateKind = const Value.absent(),
                Value<bool> duplicateIgnored = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                Value<int?> dateTaken = const Value.absent(),
                Value<int> dateModified = const Value.absent(),
                Value<int> width = const Value.absent(),
                Value<int> height = const Value.absent(),
                Value<String> mimeType = const Value.absent(),
                Value<String> mediaType = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<bool> isFavorite = const Value.absent(),
                Value<String> ocrText = const Value.absent(),
                Value<bool> privacyFlag = const Value.absent(),
                Value<String> privacyHitReason = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PhotosCompanion(
                id: id,
                mediaStoreId: mediaStoreId,
                contentUri: contentUri,
                relativePath: relativePath,
                displayName: displayName,
                fileHash: fileHash,
                perceptualHash: perceptualHash,
                duplicateGroupId: duplicateGroupId,
                duplicateKind: duplicateKind,
                duplicateIgnored: duplicateIgnored,
                fileSize: fileSize,
                dateTaken: dateTaken,
                dateModified: dateModified,
                width: width,
                height: height,
                mimeType: mimeType,
                mediaType: mediaType,
                durationMs: durationMs,
                deletedAt: deletedAt,
                isFavorite: isFavorite,
                ocrText: ocrText,
                privacyFlag: privacyFlag,
                privacyHitReason: privacyHitReason,
                status: status,
                errorMessage: errorMessage,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String mediaStoreId,
                Value<String> contentUri = const Value.absent(),
                Value<String> relativePath = const Value.absent(),
                required String displayName,
                Value<String> fileHash = const Value.absent(),
                Value<String> perceptualHash = const Value.absent(),
                Value<String?> duplicateGroupId = const Value.absent(),
                Value<String> duplicateKind = const Value.absent(),
                Value<bool> duplicateIgnored = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                Value<int?> dateTaken = const Value.absent(),
                required int dateModified,
                Value<int> width = const Value.absent(),
                Value<int> height = const Value.absent(),
                Value<String> mimeType = const Value.absent(),
                Value<String> mediaType = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
                Value<bool> isFavorite = const Value.absent(),
                Value<String> ocrText = const Value.absent(),
                Value<bool> privacyFlag = const Value.absent(),
                Value<String> privacyHitReason = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => PhotosCompanion.insert(
                id: id,
                mediaStoreId: mediaStoreId,
                contentUri: contentUri,
                relativePath: relativePath,
                displayName: displayName,
                fileHash: fileHash,
                perceptualHash: perceptualHash,
                duplicateGroupId: duplicateGroupId,
                duplicateKind: duplicateKind,
                duplicateIgnored: duplicateIgnored,
                fileSize: fileSize,
                dateTaken: dateTaken,
                dateModified: dateModified,
                width: width,
                height: height,
                mimeType: mimeType,
                mediaType: mediaType,
                durationMs: durationMs,
                deletedAt: deletedAt,
                isFavorite: isFavorite,
                ocrText: ocrText,
                privacyFlag: privacyFlag,
                privacyHitReason: privacyHitReason,
                status: status,
                errorMessage: errorMessage,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PhotosTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PhotosTable,
      Photo,
      $$PhotosTableFilterComposer,
      $$PhotosTableOrderingComposer,
      $$PhotosTableAnnotationComposer,
      $$PhotosTableCreateCompanionBuilder,
      $$PhotosTableUpdateCompanionBuilder,
      (Photo, BaseReferences<_$AppDatabase, $PhotosTable, Photo>),
      Photo,
      PrefetchHooks Function()
    >;
typedef $$CategoriesTableCreateCompanionBuilder =
    CategoriesCompanion Function({
      required String id,
      required String name,
      Value<String> description,
      Value<String> negativeHint,
      Value<int> priority,
      Value<String> referenceImagesJson,
      Value<String> visualAnchorSummary,
      Value<String> targetFolder,
      required int colorValue,
      Value<bool> enabled,
      Value<bool> isSystem,
      Value<bool> pinned,
      Value<String> coverMediaStoreId,
      Value<int> sortOrder,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$CategoriesTableUpdateCompanionBuilder =
    CategoriesCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String> description,
      Value<String> negativeHint,
      Value<int> priority,
      Value<String> referenceImagesJson,
      Value<String> visualAnchorSummary,
      Value<String> targetFolder,
      Value<int> colorValue,
      Value<bool> enabled,
      Value<bool> isSystem,
      Value<bool> pinned,
      Value<String> coverMediaStoreId,
      Value<int> sortOrder,
      Value<int> updatedAt,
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

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get negativeHint => $composableBuilder(
    column: $table.negativeHint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get referenceImagesJson => $composableBuilder(
    column: $table.referenceImagesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get visualAnchorSummary => $composableBuilder(
    column: $table.visualAnchorSummary,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetFolder => $composableBuilder(
    column: $table.targetFolder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get colorValue => $composableBuilder(
    column: $table.colorValue,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isSystem => $composableBuilder(
    column: $table.isSystem,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get pinned => $composableBuilder(
    column: $table.pinned,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverMediaStoreId => $composableBuilder(
    column: $table.coverMediaStoreId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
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

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get negativeHint => $composableBuilder(
    column: $table.negativeHint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get referenceImagesJson => $composableBuilder(
    column: $table.referenceImagesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get visualAnchorSummary => $composableBuilder(
    column: $table.visualAnchorSummary,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetFolder => $composableBuilder(
    column: $table.targetFolder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get colorValue => $composableBuilder(
    column: $table.colorValue,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isSystem => $composableBuilder(
    column: $table.isSystem,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get pinned => $composableBuilder(
    column: $table.pinned,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverMediaStoreId => $composableBuilder(
    column: $table.coverMediaStoreId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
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

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get negativeHint => $composableBuilder(
    column: $table.negativeHint,
    builder: (column) => column,
  );

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<String> get referenceImagesJson => $composableBuilder(
    column: $table.referenceImagesJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get visualAnchorSummary => $composableBuilder(
    column: $table.visualAnchorSummary,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetFolder => $composableBuilder(
    column: $table.targetFolder,
    builder: (column) => column,
  );

  GeneratedColumn<int> get colorValue => $composableBuilder(
    column: $table.colorValue,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<bool> get isSystem =>
      $composableBuilder(column: $table.isSystem, builder: (column) => column);

  GeneratedColumn<bool> get pinned =>
      $composableBuilder(column: $table.pinned, builder: (column) => column);

  GeneratedColumn<String> get coverMediaStoreId => $composableBuilder(
    column: $table.coverMediaStoreId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$CategoriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CategoriesTable,
          Category,
          $$CategoriesTableFilterComposer,
          $$CategoriesTableOrderingComposer,
          $$CategoriesTableAnnotationComposer,
          $$CategoriesTableCreateCompanionBuilder,
          $$CategoriesTableUpdateCompanionBuilder,
          (Category, BaseReferences<_$AppDatabase, $CategoriesTable, Category>),
          Category,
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
                Value<String> name = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String> negativeHint = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<String> referenceImagesJson = const Value.absent(),
                Value<String> visualAnchorSummary = const Value.absent(),
                Value<String> targetFolder = const Value.absent(),
                Value<int> colorValue = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<bool> isSystem = const Value.absent(),
                Value<bool> pinned = const Value.absent(),
                Value<String> coverMediaStoreId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CategoriesCompanion(
                id: id,
                name: name,
                description: description,
                negativeHint: negativeHint,
                priority: priority,
                referenceImagesJson: referenceImagesJson,
                visualAnchorSummary: visualAnchorSummary,
                targetFolder: targetFolder,
                colorValue: colorValue,
                enabled: enabled,
                isSystem: isSystem,
                pinned: pinned,
                coverMediaStoreId: coverMediaStoreId,
                sortOrder: sortOrder,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                Value<String> description = const Value.absent(),
                Value<String> negativeHint = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<String> referenceImagesJson = const Value.absent(),
                Value<String> visualAnchorSummary = const Value.absent(),
                Value<String> targetFolder = const Value.absent(),
                required int colorValue,
                Value<bool> enabled = const Value.absent(),
                Value<bool> isSystem = const Value.absent(),
                Value<bool> pinned = const Value.absent(),
                Value<String> coverMediaStoreId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => CategoriesCompanion.insert(
                id: id,
                name: name,
                description: description,
                negativeHint: negativeHint,
                priority: priority,
                referenceImagesJson: referenceImagesJson,
                visualAnchorSummary: visualAnchorSummary,
                targetFolder: targetFolder,
                colorValue: colorValue,
                enabled: enabled,
                isSystem: isSystem,
                pinned: pinned,
                coverMediaStoreId: coverMediaStoreId,
                sortOrder: sortOrder,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CategoriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CategoriesTable,
      Category,
      $$CategoriesTableFilterComposer,
      $$CategoriesTableOrderingComposer,
      $$CategoriesTableAnnotationComposer,
      $$CategoriesTableCreateCompanionBuilder,
      $$CategoriesTableUpdateCompanionBuilder,
      (Category, BaseReferences<_$AppDatabase, $CategoriesTable, Category>),
      Category,
      PrefetchHooks Function()
    >;
typedef $$ClassificationsTableCreateCompanionBuilder =
    ClassificationsCompanion Function({
      required String photoId,
      required String categoryId,
      Value<double> confidence,
      Value<String?> secondaryCategoryId,
      Value<String> suggestedName,
      Value<String> reason,
      Value<String> tagsJson,
      Value<bool> isManualOverride,
      Value<String> ruleSetHash,
      Value<String> modelName,
      Value<int> promptTokens,
      Value<int> completionTokens,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$ClassificationsTableUpdateCompanionBuilder =
    ClassificationsCompanion Function({
      Value<String> photoId,
      Value<String> categoryId,
      Value<double> confidence,
      Value<String?> secondaryCategoryId,
      Value<String> suggestedName,
      Value<String> reason,
      Value<String> tagsJson,
      Value<bool> isManualOverride,
      Value<String> ruleSetHash,
      Value<String> modelName,
      Value<int> promptTokens,
      Value<int> completionTokens,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$ClassificationsTableFilterComposer
    extends Composer<_$AppDatabase, $ClassificationsTable> {
  $$ClassificationsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get photoId => $composableBuilder(
    column: $table.photoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get secondaryCategoryId => $composableBuilder(
    column: $table.secondaryCategoryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get suggestedName => $composableBuilder(
    column: $table.suggestedName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tagsJson => $composableBuilder(
    column: $table.tagsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isManualOverride => $composableBuilder(
    column: $table.isManualOverride,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ruleSetHash => $composableBuilder(
    column: $table.ruleSetHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get modelName => $composableBuilder(
    column: $table.modelName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get promptTokens => $composableBuilder(
    column: $table.promptTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get completionTokens => $composableBuilder(
    column: $table.completionTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ClassificationsTableOrderingComposer
    extends Composer<_$AppDatabase, $ClassificationsTable> {
  $$ClassificationsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get photoId => $composableBuilder(
    column: $table.photoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get secondaryCategoryId => $composableBuilder(
    column: $table.secondaryCategoryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get suggestedName => $composableBuilder(
    column: $table.suggestedName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tagsJson => $composableBuilder(
    column: $table.tagsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isManualOverride => $composableBuilder(
    column: $table.isManualOverride,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ruleSetHash => $composableBuilder(
    column: $table.ruleSetHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get modelName => $composableBuilder(
    column: $table.modelName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get promptTokens => $composableBuilder(
    column: $table.promptTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get completionTokens => $composableBuilder(
    column: $table.completionTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ClassificationsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ClassificationsTable> {
  $$ClassificationsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get photoId =>
      $composableBuilder(column: $table.photoId, builder: (column) => column);

  GeneratedColumn<String> get categoryId => $composableBuilder(
    column: $table.categoryId,
    builder: (column) => column,
  );

  GeneratedColumn<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => column,
  );

  GeneratedColumn<String> get secondaryCategoryId => $composableBuilder(
    column: $table.secondaryCategoryId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get suggestedName => $composableBuilder(
    column: $table.suggestedName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reason =>
      $composableBuilder(column: $table.reason, builder: (column) => column);

  GeneratedColumn<String> get tagsJson =>
      $composableBuilder(column: $table.tagsJson, builder: (column) => column);

  GeneratedColumn<bool> get isManualOverride => $composableBuilder(
    column: $table.isManualOverride,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ruleSetHash => $composableBuilder(
    column: $table.ruleSetHash,
    builder: (column) => column,
  );

  GeneratedColumn<String> get modelName =>
      $composableBuilder(column: $table.modelName, builder: (column) => column);

  GeneratedColumn<int> get promptTokens => $composableBuilder(
    column: $table.promptTokens,
    builder: (column) => column,
  );

  GeneratedColumn<int> get completionTokens => $composableBuilder(
    column: $table.completionTokens,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$ClassificationsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ClassificationsTable,
          Classification,
          $$ClassificationsTableFilterComposer,
          $$ClassificationsTableOrderingComposer,
          $$ClassificationsTableAnnotationComposer,
          $$ClassificationsTableCreateCompanionBuilder,
          $$ClassificationsTableUpdateCompanionBuilder,
          (
            Classification,
            BaseReferences<
              _$AppDatabase,
              $ClassificationsTable,
              Classification
            >,
          ),
          Classification,
          PrefetchHooks Function()
        > {
  $$ClassificationsTableTableManager(
    _$AppDatabase db,
    $ClassificationsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ClassificationsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ClassificationsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ClassificationsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> photoId = const Value.absent(),
                Value<String> categoryId = const Value.absent(),
                Value<double> confidence = const Value.absent(),
                Value<String?> secondaryCategoryId = const Value.absent(),
                Value<String> suggestedName = const Value.absent(),
                Value<String> reason = const Value.absent(),
                Value<String> tagsJson = const Value.absent(),
                Value<bool> isManualOverride = const Value.absent(),
                Value<String> ruleSetHash = const Value.absent(),
                Value<String> modelName = const Value.absent(),
                Value<int> promptTokens = const Value.absent(),
                Value<int> completionTokens = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ClassificationsCompanion(
                photoId: photoId,
                categoryId: categoryId,
                confidence: confidence,
                secondaryCategoryId: secondaryCategoryId,
                suggestedName: suggestedName,
                reason: reason,
                tagsJson: tagsJson,
                isManualOverride: isManualOverride,
                ruleSetHash: ruleSetHash,
                modelName: modelName,
                promptTokens: promptTokens,
                completionTokens: completionTokens,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String photoId,
                required String categoryId,
                Value<double> confidence = const Value.absent(),
                Value<String?> secondaryCategoryId = const Value.absent(),
                Value<String> suggestedName = const Value.absent(),
                Value<String> reason = const Value.absent(),
                Value<String> tagsJson = const Value.absent(),
                Value<bool> isManualOverride = const Value.absent(),
                Value<String> ruleSetHash = const Value.absent(),
                Value<String> modelName = const Value.absent(),
                Value<int> promptTokens = const Value.absent(),
                Value<int> completionTokens = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => ClassificationsCompanion.insert(
                photoId: photoId,
                categoryId: categoryId,
                confidence: confidence,
                secondaryCategoryId: secondaryCategoryId,
                suggestedName: suggestedName,
                reason: reason,
                tagsJson: tagsJson,
                isManualOverride: isManualOverride,
                ruleSetHash: ruleSetHash,
                modelName: modelName,
                promptTokens: promptTokens,
                completionTokens: completionTokens,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ClassificationsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ClassificationsTable,
      Classification,
      $$ClassificationsTableFilterComposer,
      $$ClassificationsTableOrderingComposer,
      $$ClassificationsTableAnnotationComposer,
      $$ClassificationsTableCreateCompanionBuilder,
      $$ClassificationsTableUpdateCompanionBuilder,
      (
        Classification,
        BaseReferences<_$AppDatabase, $ClassificationsTable, Classification>,
      ),
      Classification,
      PrefetchHooks Function()
    >;
typedef $$MoveLedgerTableCreateCompanionBuilder =
    MoveLedgerCompanion Function({
      required String id,
      required String batchId,
      required String photoId,
      required String actionType,
      required String srcPath,
      required String dstPath,
      required int originalMtime,
      required int movedAt,
      Value<int?> revertedAt,
      Value<int> rowid,
    });
typedef $$MoveLedgerTableUpdateCompanionBuilder =
    MoveLedgerCompanion Function({
      Value<String> id,
      Value<String> batchId,
      Value<String> photoId,
      Value<String> actionType,
      Value<String> srcPath,
      Value<String> dstPath,
      Value<int> originalMtime,
      Value<int> movedAt,
      Value<int?> revertedAt,
      Value<int> rowid,
    });

class $$MoveLedgerTableFilterComposer
    extends Composer<_$AppDatabase, $MoveLedgerTable> {
  $$MoveLedgerTableFilterComposer({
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

  ColumnFilters<String> get batchId => $composableBuilder(
    column: $table.batchId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get photoId => $composableBuilder(
    column: $table.photoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get actionType => $composableBuilder(
    column: $table.actionType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get srcPath => $composableBuilder(
    column: $table.srcPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dstPath => $composableBuilder(
    column: $table.dstPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get originalMtime => $composableBuilder(
    column: $table.originalMtime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get movedAt => $composableBuilder(
    column: $table.movedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revertedAt => $composableBuilder(
    column: $table.revertedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MoveLedgerTableOrderingComposer
    extends Composer<_$AppDatabase, $MoveLedgerTable> {
  $$MoveLedgerTableOrderingComposer({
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

  ColumnOrderings<String> get batchId => $composableBuilder(
    column: $table.batchId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get photoId => $composableBuilder(
    column: $table.photoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get actionType => $composableBuilder(
    column: $table.actionType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get srcPath => $composableBuilder(
    column: $table.srcPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dstPath => $composableBuilder(
    column: $table.dstPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get originalMtime => $composableBuilder(
    column: $table.originalMtime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get movedAt => $composableBuilder(
    column: $table.movedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revertedAt => $composableBuilder(
    column: $table.revertedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MoveLedgerTableAnnotationComposer
    extends Composer<_$AppDatabase, $MoveLedgerTable> {
  $$MoveLedgerTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get batchId =>
      $composableBuilder(column: $table.batchId, builder: (column) => column);

  GeneratedColumn<String> get photoId =>
      $composableBuilder(column: $table.photoId, builder: (column) => column);

  GeneratedColumn<String> get actionType => $composableBuilder(
    column: $table.actionType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get srcPath =>
      $composableBuilder(column: $table.srcPath, builder: (column) => column);

  GeneratedColumn<String> get dstPath =>
      $composableBuilder(column: $table.dstPath, builder: (column) => column);

  GeneratedColumn<int> get originalMtime => $composableBuilder(
    column: $table.originalMtime,
    builder: (column) => column,
  );

  GeneratedColumn<int> get movedAt =>
      $composableBuilder(column: $table.movedAt, builder: (column) => column);

  GeneratedColumn<int> get revertedAt => $composableBuilder(
    column: $table.revertedAt,
    builder: (column) => column,
  );
}

class $$MoveLedgerTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MoveLedgerTable,
          MoveLedgerData,
          $$MoveLedgerTableFilterComposer,
          $$MoveLedgerTableOrderingComposer,
          $$MoveLedgerTableAnnotationComposer,
          $$MoveLedgerTableCreateCompanionBuilder,
          $$MoveLedgerTableUpdateCompanionBuilder,
          (
            MoveLedgerData,
            BaseReferences<_$AppDatabase, $MoveLedgerTable, MoveLedgerData>,
          ),
          MoveLedgerData,
          PrefetchHooks Function()
        > {
  $$MoveLedgerTableTableManager(_$AppDatabase db, $MoveLedgerTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MoveLedgerTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MoveLedgerTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MoveLedgerTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> batchId = const Value.absent(),
                Value<String> photoId = const Value.absent(),
                Value<String> actionType = const Value.absent(),
                Value<String> srcPath = const Value.absent(),
                Value<String> dstPath = const Value.absent(),
                Value<int> originalMtime = const Value.absent(),
                Value<int> movedAt = const Value.absent(),
                Value<int?> revertedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MoveLedgerCompanion(
                id: id,
                batchId: batchId,
                photoId: photoId,
                actionType: actionType,
                srcPath: srcPath,
                dstPath: dstPath,
                originalMtime: originalMtime,
                movedAt: movedAt,
                revertedAt: revertedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String batchId,
                required String photoId,
                required String actionType,
                required String srcPath,
                required String dstPath,
                required int originalMtime,
                required int movedAt,
                Value<int?> revertedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MoveLedgerCompanion.insert(
                id: id,
                batchId: batchId,
                photoId: photoId,
                actionType: actionType,
                srcPath: srcPath,
                dstPath: dstPath,
                originalMtime: originalMtime,
                movedAt: movedAt,
                revertedAt: revertedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MoveLedgerTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MoveLedgerTable,
      MoveLedgerData,
      $$MoveLedgerTableFilterComposer,
      $$MoveLedgerTableOrderingComposer,
      $$MoveLedgerTableAnnotationComposer,
      $$MoveLedgerTableCreateCompanionBuilder,
      $$MoveLedgerTableUpdateCompanionBuilder,
      (
        MoveLedgerData,
        BaseReferences<_$AppDatabase, $MoveLedgerTable, MoveLedgerData>,
      ),
      MoveLedgerData,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$PhotosTableTableManager get photos =>
      $$PhotosTableTableManager(_db, _db.photos);
  $$CategoriesTableTableManager get categories =>
      $$CategoriesTableTableManager(_db, _db.categories);
  $$ClassificationsTableTableManager get classifications =>
      $$ClassificationsTableTableManager(_db, _db.classifications);
  $$MoveLedgerTableTableManager get moveLedger =>
      $$MoveLedgerTableTableManager(_db, _db.moveLedger);
}
