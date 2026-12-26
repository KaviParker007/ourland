// ─── Vehicle type / configuration catalog ─────────────────────────────────────
//
// `vehicle_type` is no longer a free-text string. The backend now models it as
//
//   Vehicle.vehicle_configuration ──FK──▶ VehicleConfiguration
//                                           └─FK──▶ VehicleType
//
// so:
//   • create / edit send `vehicle_configuration` (int id), never `vehicle_type`;
//   • responses carry `vehicle_type` (int id or null), `vehicle_type_name`
//     (string or null) and `vehicle_configuration` (int id or null);
//   • list filters take the VehicleType *id* in `vehicle_type`;
//   • pivot dashboards still key their columns by VehicleType *name*, with
//     vehicles that have no configuration grouped under "Unknown".
//
// This file is the single place that knows those rules: it loads the two choice
// APIs, maps a pivot column name to its id, and reads display names out of any
// vehicle / shift JSON.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:ourlandnew/services/dash_api.dart';

// ─── Endpoints ────────────────────────────────────────────────────────────────

class VehicleChoiceEndpoints {
  const VehicleChoiceEndpoints._();

  static const String typeChoices = 'drf_get_vehicle_type_choices/';
  static const String configurationChoices =
      'drf_get_vehicle_configuration_choices/';
}

/// Pivot column the backend uses for vehicles without a configuration. It has
/// no VehicleType id, so it can never be sent as a `vehicle_type` filter.
const String kUnknownVehicleType = 'Unknown';

bool isUnknownVehicleType(String? name) =>
    name != null &&
    name.trim().toLowerCase() == kUnknownVehicleType.toLowerCase();

/// True when [name] means "no type filter" (empty or `All`).
bool isAllVehicleTypes(String? name) {
  final v = name?.trim() ?? '';
  return v.isEmpty || v.toLowerCase() == 'all';
}

// ─── Models ───────────────────────────────────────────────────────────────────

@immutable
class VehicleTypeChoice {
  final int id;
  final String name;

  const VehicleTypeChoice({required this.id, required this.name});

  @override
  bool operator ==(Object other) =>
      other is VehicleTypeChoice && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => name;
}

@immutable
class VehicleConfigurationChoice {
  final int id;
  final String name;

  /// VehicleType id this configuration belongs to.
  final int? vehicleTypeId;

  const VehicleConfigurationChoice({
    required this.id,
    required this.name,
    this.vehicleTypeId,
  });

  @override
  bool operator ==(Object other) =>
      other is VehicleConfigurationChoice && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => name;
}

// ─── Parsing (tolerant: tuples or objects) ────────────────────────────────────

int? _asIntOrNull(Object? v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString().trim());
}

String? _asNonEmpty(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

List _listUnder(Object? decoded, String key) {
  if (decoded is Map && decoded[key] is List) return decoded[key] as List;
  if (decoded is List) return decoded;
  return const [];
}

/// Parses `{"vehicle_type_choices": [[3, "LCV"], …]}`.
List<VehicleTypeChoice> parseVehicleTypeChoices(Object? decoded) {
  final out = <VehicleTypeChoice>[];
  for (final raw in _listUnder(decoded, 'vehicle_type_choices')) {
    int? id;
    String? name;
    if (raw is List && raw.length >= 2) {
      id = _asIntOrNull(raw[0]);
      name = _asNonEmpty(raw[1]);
    } else if (raw is Map) {
      id = _asIntOrNull(raw['id']);
      name = _asNonEmpty(raw['name'] ?? raw['vehicle_type_name']);
    }
    if (id != null && name != null) {
      out.add(VehicleTypeChoice(id: id, name: name));
    }
  }
  return out;
}

/// Parses `{"vehicle_configuration_choices": [[12, "Tipper - 16 Ton", 3], …]}`.
List<VehicleConfigurationChoice> parseVehicleConfigurationChoices(
  Object? decoded,
) {
  final out = <VehicleConfigurationChoice>[];
  for (final raw in _listUnder(decoded, 'vehicle_configuration_choices')) {
    int? id;
    String? name;
    int? typeId;
    if (raw is List && raw.length >= 2) {
      id = _asIntOrNull(raw[0]);
      name = _asNonEmpty(raw[1]);
      typeId = raw.length > 2 ? _asIntOrNull(raw[2]) : null;
    } else if (raw is Map) {
      id = _asIntOrNull(raw['id']);
      name = _asNonEmpty(raw['name']);
      typeId = _asIntOrNull(raw['vehicle_type']);
    }
    if (id != null && name != null) {
      out.add(
        VehicleConfigurationChoice(id: id, name: name, vehicleTypeId: typeId),
      );
    }
  }
  return out;
}

// ─── Reading vehicle / shift JSON ─────────────────────────────────────────────

/// VehicleType id from a response (`vehicle_type` is now an int or null).
int? vehicleTypeIdOf(Map json) => _asIntOrNull(json['vehicle_type']);

/// VehicleConfiguration id from a response.
int? vehicleConfigurationIdOf(Map json) =>
    _asIntOrNull(json['vehicle_configuration']);

/// The type name to *display*: `vehicle_type_name`. Falls back to a legacy
/// string `vehicle_type` (the live server until it is migrated), but never to
/// a bare numeric id. Null when the vehicle has no configuration.
String? vehicleTypeNameOf(Map json) {
  final name = _asNonEmpty(json['vehicle_type_name']);
  if (name != null) return name;
  final legacy = _asNonEmpty(json['vehicle_type']);
  if (legacy != null && int.tryParse(legacy) == null) return legacy;
  return null;
}

// ─── API ──────────────────────────────────────────────────────────────────────

/// Raised when a pivot column name has no matching VehicleType.
class VehicleTypeLookupException extends DashApiException {
  VehicleTypeLookupException(String name)
    : super(
        'Vehicle type "$name" was not found. Pull to refresh and try '
        'again.',
      );
}

/// How a selected type name goes on the wire.
@immutable
class VehicleTypeFilter {
  /// Value for the `vehicle_type` query param, or null to omit it.
  final String? param;

  /// True for the "Unknown" bucket: the API cannot filter it, so callers fetch
  /// every type and keep only rows whose `vehicle_type` is null.
  final bool onlyWithoutType;

  const VehicleTypeFilter._(this.param, this.onlyWithoutType);

  static const VehicleTypeFilter all = VehicleTypeFilter._(null, false);
  static const VehicleTypeFilter unknown = VehicleTypeFilter._(null, true);
  factory VehicleTypeFilter.id(int id) => VehicleTypeFilter._('$id', false);

  /// Keeps only rows without a type when [onlyWithoutType]; otherwise all rows.
  List<T> apply<T>(List<T> rows, int? Function(T row) typeIdOf) =>
      onlyWithoutType ? rows.where((r) => typeIdOf(r) == null).toList() : rows;
}

class VehicleChoicesApi extends DashApiClient {
  VehicleChoicesApi._();
  static final VehicleChoicesApi instance = VehicleChoicesApi._();

  @override
  String get logTag => 'VEHICLE CHOICES API';

  Future<List<VehicleTypeChoice>>? _types;
  final Map<int?, Future<List<VehicleConfigurationChoice>>> _configs = {};

  /// Drops cached choices (pull-to-refresh, tests).
  void clearCache() {
    _types = null;
    _configs.clear();
  }

  Future<Object?> _getJson(String path, Map<String, String?> params) async {
    try {
      // The choice endpoints are public, but send credentials when present so
      // a backend that later restricts them keeps working.
      Map<String, String> headers;
      try {
        headers = await authHeaders();
      } on DashApiException {
        headers = const {'Content-Type': 'application/json'};
      }
      final uri = buildApiUri(baseUrl, path, cleanParams(params));
      final resp = await loggedGet(uri, headers);
      if (resp.statusCode != 200) throw fromResponse(resp);
      return resp.body.isEmpty ? null : jsonDecode(resp.body);
    } catch (e) {
      mapError(e);
    }
  }

  /// All VehicleTypes. Cached; a failed load is not cached.
  Future<List<VehicleTypeChoice>> vehicleTypes() {
    return _types ??= _getJson(VehicleChoiceEndpoints.typeChoices, const {})
        .then(parseVehicleTypeChoices)
        .catchError((Object e) {
          _types = null;
          throw e;
        });
  }

  /// VehicleConfigurations, optionally only those of [vehicleTypeId].
  /// Cached per type; a failed load is not cached.
  Future<List<VehicleConfigurationChoice>> vehicleConfigurations({
    int? vehicleTypeId,
  }) {
    return _configs[vehicleTypeId] ??=
        _getJson(VehicleChoiceEndpoints.configurationChoices, {
          'vehicle_type': vehicleTypeId?.toString(),
        }).then(parseVehicleConfigurationChoices).catchError((Object e) {
          _configs.remove(vehicleTypeId);
          throw e;
        });
  }

  /// VehicleType id for a pivot column [name] (case-insensitive), or null.
  Future<int?> typeIdForName(String name) async {
    final wanted = name.trim().toLowerCase();
    for (final t in await vehicleTypes()) {
      if (t.name.trim().toLowerCase() == wanted) return t.id;
    }
    return null;
  }

  /// Turns a selected type *name* into the `vehicle_type` filter:
  /// All/empty → omitted, Unknown → omitted + client-side null filter,
  /// otherwise the VehicleType id. Throws [VehicleTypeLookupException] when the
  /// name is not a known type.
  Future<VehicleTypeFilter> filterForName(String? name) async {
    if (isAllVehicleTypes(name)) return VehicleTypeFilter.all;
    if (isUnknownVehicleType(name)) return VehicleTypeFilter.unknown;
    final id = await typeIdForName(name!);
    if (id == null) {
      // The name may be newer than our cache — reload once before giving up.
      _types = null;
      final retry = await typeIdForName(name);
      if (retry == null) throw VehicleTypeLookupException(name);
      return VehicleTypeFilter.id(retry);
    }
    return VehicleTypeFilter.id(id);
  }
}

// ─── Add / edit vehicle error messages ────────────────────────────────────────

const Map<String, String> _kVehicleFieldLabels = {
  'vehicle_configuration': 'Vehicle configuration',
  'vehicle_number': 'Vehicle number',
  'vehicle_id': 'Vehicle',
  'possession': 'Possession',
  'current_km': 'Current KM',
  'load_estimation': 'Load estimation',
  'zone': 'Zone',
  'workshop': 'Workshop',
  'supervisor': 'Supervisor',
};

String _fieldLabel(String key) =>
    _kVehicleFieldLabels[key] ??
    key
        .split('_')
        .where((p) => p.isNotEmpty)
        .map((p) => p[0].toUpperCase() + p.substring(1))
        .join(' ');

/// Readable message for a failed `drf-add-vehicle/` or `drf-edit-vehicle/`.
/// Serializer errors such as `{"vehicle_configuration": ["Invalid pk \"99\"…"]}`
/// become "Vehicle configuration: Invalid pk "99"…".
String vehicleSaveErrorMessage(
  int statusCode,
  String body, {
  String fallback = 'Unable to save vehicle.',
}) {
  if (statusCode == 401) {
    return 'Your session has expired. Please log in again.';
  }
  if (statusCode == 403) {
    return "You don't have permission to perform this action.";
  }
  if (statusCode >= 500) return 'Server error. Please try again later.';

  Object? decoded;
  try {
    decoded = body.isEmpty ? null : jsonDecode(body);
  } catch (_) {
    decoded = null;
  }

  if (decoded is Map) {
    for (final key in const ['error', 'errors', 'message', 'detail']) {
      final v = decoded[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      if (v is Map || v is List) {
        final nested = v is Map ? v : {'': v};
        final text = _fieldErrors(nested);
        if (text.isNotEmpty) return text;
      }
    }
    final text = _fieldErrors(decoded);
    if (text.isNotEmpty) return text;
  } else if (decoded is List) {
    final text = _flattenErrors(decoded);
    if (text.isNotEmpty) return text;
  } else if (decoded is String && decoded.trim().isNotEmpty) {
    return decoded.trim();
  }
  return fallback;
}

String _flattenErrors(Object? v) {
  if (v is List) {
    return v.map(_flattenErrors).where((s) => s.isNotEmpty).join(' ');
  }
  if (v is Map) {
    return v.values.map(_flattenErrors).where((s) => s.isNotEmpty).join(' ');
  }
  return v?.toString().trim() ?? '';
}

String _fieldErrors(Map errors) {
  final lines = <String>[];
  errors.forEach((key, value) {
    final text = _flattenErrors(value);
    if (text.isEmpty) return;
    final k = key.toString();
    if (k.isEmpty || k == 'non_field_errors') {
      lines.add(text);
    } else {
      lines.add('${_fieldLabel(k)}: $text');
    }
  });
  return lines.join('\n');
}
