import 'package:drift/drift.dart';

class Photos extends Table {
  TextColumn get id => text()();
  TextColumn get mediaStoreId => text().unique()();
  TextColumn get contentUri => text().withDefault(const Constant(''))();
  TextColumn get relativePath => text().withDefault(const Constant(''))();
  TextColumn get displayName => text()();
  TextColumn get fileHash => text().withDefault(const Constant(''))();
  TextColumn get perceptualHash => text().withDefault(const Constant(''))();
  TextColumn get duplicateGroupId => text().nullable()();
  TextColumn get duplicateKind => text().withDefault(const Constant(''))();
  BoolColumn get duplicateIgnored =>
      boolean().withDefault(const Constant(false))();
  IntColumn get fileSize => integer().withDefault(const Constant(0))();
  IntColumn get dateTaken => integer().nullable()();
  IntColumn get dateModified => integer()();
  IntColumn get width => integer().withDefault(const Constant(0))();
  IntColumn get height => integer().withDefault(const Constant(0))();
  TextColumn get mimeType => text().withDefault(const Constant('image/jpeg'))();
  TextColumn get mediaType => text().withDefault(const Constant('image'))();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  IntColumn get deletedAt => integer().nullable()();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  TextColumn get ocrText => text().withDefault(const Constant(''))();
  BoolColumn get privacyFlag => boolean().withDefault(const Constant(false))();
  TextColumn get privacyHitReason => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  TextColumn get errorMessage => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get negativeHint => text().withDefault(const Constant(''))();
  IntColumn get priority => integer().withDefault(const Constant(100))();
  TextColumn get referenceImagesJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get visualAnchorSummary => text().withDefault(const Constant(''))();
  TextColumn get targetFolder => text().withDefault(const Constant(''))();
  IntColumn get colorValue => integer()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  BoolColumn get pinned => boolean().withDefault(const Constant(false))();
  TextColumn get coverMediaStoreId =>
      text().withDefault(const Constant(''))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Classifications extends Table {
  TextColumn get photoId =>
      text().references(Photos, #id, onDelete: KeyAction.cascade)();
  TextColumn get categoryId => text().references(Categories, #id)();
  RealColumn get confidence => real().withDefault(const Constant(0.0))();
  TextColumn get secondaryCategoryId => text().nullable()();
  TextColumn get suggestedName => text().withDefault(const Constant(''))();
  TextColumn get reason => text().withDefault(const Constant(''))();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  BoolColumn get isManualOverride =>
      boolean().withDefault(const Constant(false))();
  TextColumn get ruleSetHash => text().withDefault(const Constant(''))();
  TextColumn get modelName => text().withDefault(const Constant(''))();
  IntColumn get promptTokens => integer().withDefault(const Constant(0))();
  IntColumn get completionTokens => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {photoId};
}

class MoveLedger extends Table {
  TextColumn get id => text()();
  TextColumn get batchId => text()();
  TextColumn get photoId =>
      text().references(Photos, #id, onDelete: KeyAction.cascade)();
  TextColumn get actionType => text()();
  TextColumn get srcPath => text()();
  TextColumn get dstPath => text()();
  IntColumn get originalMtime => integer()();
  IntColumn get movedAt => integer()();
  IntColumn get revertedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
