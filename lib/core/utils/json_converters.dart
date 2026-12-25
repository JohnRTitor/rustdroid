import 'package:json_annotation/json_annotation.dart';

/// Reads a trimmed, non-empty string of a JSON value.
///
/// A missing value, a value that is not a string and a blank string all yield
/// `null`. It is the shared form of the `_readString` helper the models used to
/// duplicate.
class TolerantStringConverter extends JsonConverter<String?, Object?> {
  /// Creates the converter.
  const TolerantStringConverter();

  /// Reads [json] without an instance, for `@JsonKey(fromJson:)` annotations.
  static String? read(Object? json) {
    if (json is! String) return null;
    final trimmed = json.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  String? fromJson(Object? json) => read(json);

  @override
  Object? toJson(String? object) => object;
}

/// Reads an integer of a JSON value, tolerating numeric strings and doubles.
///
/// A missing or malformed value yields `null`. It is the shared form of the
/// `_readInt` helper the models used to duplicate.
class TolerantIntConverter extends JsonConverter<int?, Object?> {
  /// Creates the converter.
  const TolerantIntConverter();

  /// Reads [json] without an instance, for `@JsonKey(fromJson:)` annotations.
  static int? read(Object? json) {
    if (json is int) return json;
    if (json is double) return json.toInt();
    if (json is String) return int.tryParse(json.trim());
    return null;
  }

  @override
  int? fromJson(Object? json) => read(json);

  @override
  Object? toJson(int? object) => object;
}

/// Reads a date of a JSON value, returning `null` when it cannot be parsed.
///
/// Only an ISO-8601 string is accepted, an invalid date yields `null`. It is
/// the shared form of the `_readDateTime` helper the models used to duplicate.
class TolerantDateTimeConverter extends JsonConverter<DateTime?, Object?> {
  /// Creates the converter.
  const TolerantDateTimeConverter();

  /// Reads [json] without an instance, for `@JsonKey(fromJson:)` annotations.
  static DateTime? read(Object? json) {
    if (json is! String) return null;
    return DateTime.tryParse(json.trim());
  }

  @override
  DateTime? fromJson(Object? json) => read(json);

  @override
  Object? toJson(DateTime? object) => object?.toIso8601String();
}

/// Reads a list of strings, ignoring the entries that are not strings.
///
/// A missing or malformed list yields an empty list, the strings are trimmed
/// and blank entries are dropped. The result is unmodifiable.
class StringListConverter extends JsonConverter<List<String>, Object?> {
  /// Creates the converter.
  const StringListConverter();

  /// Reads [json] without an instance, for `@JsonKey(fromJson:)` annotations.
  static List<String> read(Object? json) {
    if (json is! List) return const <String>[];
    final values = <String>[];
    for (final entry in json) {
      if (entry is! String) continue;
      final trimmed = entry.trim();
      if (trimmed.isEmpty) continue;
      values.add(trimmed);
    }
    return List<String>.unmodifiable(values);
  }

  @override
  List<String> fromJson(Object? json) => read(json);

  @override
  Object? toJson(List<String> object) => object;
}

/// Reads a SHA-256 digest, accepting both `sha256:<hex>` and `<hex>`.
///
/// The algorithm prefix of a `sha256:<hex>` value is stripped, the digest
/// itself is returned unchanged.
///
/// Only a well formed digest is accepted: the value must consist of exactly
/// 64 hexadecimal characters. A malformed digest is treated like a missing
/// one, so the app refuses to install a component instead of handing a bogus
/// digest to the native installer.
class Sha256DigestConverter extends JsonConverter<String?, Object?> {
  /// Creates the converter.
  const Sha256DigestConverter();

  /// Reads [json] without an instance, for `@JsonKey(fromJson:)` annotations.
  static String? read(Object? json) {
    final raw = TolerantStringConverter.read(json);
    if (raw == null) return null;
    final separator = raw.indexOf(':');
    if (separator < 0) {
      return _isSha256Hex(raw) ? raw : null;
    }
    final algorithm = raw.substring(0, separator).toLowerCase();
    if (algorithm != 'sha256') return null;
    final digest = raw.substring(separator + 1).trim();
    return _isSha256Hex(digest) ? digest : null;
  }

  @override
  String? fromJson(Object? json) => read(json);

  @override
  Object? toJson(String? object) => object;
}

/// Reads a JSON number as an `int`, keeping the `num` coercion of the models.
///
/// A value that is not a number throws, exactly like the `as num?` cast it
/// replaces. A missing value yields `null`.
class NumToIntConverter extends JsonConverter<int?, Object?> {
  /// Creates the converter.
  const NumToIntConverter();

  /// Reads [json] without an instance, for `@JsonKey(fromJson:)` annotations.
  static int? read(Object? json) => (json as num?)?.toInt();

  @override
  int? fromJson(Object? json) => read(json);

  @override
  Object? toJson(int? object) => object;
}

/// Reads a JSON integer without any coercion.
///
/// A value that is not an `int` throws, exactly like the `as int?` cast it
/// replaces. A missing value yields `null`.
class StrictIntConverter extends JsonConverter<int?, Object?> {
  /// Creates the converter.
  const StrictIntConverter();

  /// Reads [json] without an instance, for `@JsonKey(fromJson:)` annotations.
  static int? read(Object? json) => json as int?;

  @override
  int? fromJson(Object? json) => read(json);

  @override
  Object? toJson(int? object) => object;
}

/// Tells whether [value] is a hexadecimal SHA-256 digest.
///
/// A SHA-256 digest is 64 hexadecimal characters long. The comparison is case
/// insensitive, the digest keeps the case it was published with.
bool _isSha256Hex(String value) {
  return RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(value);
}
