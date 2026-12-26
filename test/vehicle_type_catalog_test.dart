import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ourlandnew/pages/Qr_Scan/bin_data_Model.dart';
import 'package:ourlandnew/services/dash_api.dart';
import 'package:ourlandnew/services/vehicle_type_catalog.dart';

// Shapes copied from the TEST server (ourland-mis.in).
const _typesJson = {
  'vehicle_type_choices': [
    [1, 'AUTO'],
    [3, 'LCV'],
    [7, 'TIPPER'],
  ],
};
const _configsJson = {
  'vehicle_configuration_choices': [
    [14, 'LCV - 0.75 Ton - 4 wheels', 3],
    [25, 'TIPPER - 3 Ton - 6 wheels', 7],
  ],
};

void main() {
  group('choice parsing', () {
    test('vehicle type tuples', () {
      final types = parseVehicleTypeChoices(_typesJson);
      expect(types.map((t) => t.id), [1, 3, 7]);
      expect(types[1].name, 'LCV');
    });

    test('configuration tuples carry their vehicle type id', () {
      final configs = parseVehicleConfigurationChoices(_configsJson);
      expect(configs.first.id, 14);
      expect(configs.first.name, 'LCV - 0.75 Ton - 4 wheels');
      expect(configs.first.vehicleTypeId, 3);
    });

    test('malformed entries are skipped, never thrown', () {
      final types = parseVehicleTypeChoices({
        'vehicle_type_choices': [
          [null, 'X'],
          ['5', 'TMRS'],
          'junk',
          [6],
        ],
      });
      expect(types.map((t) => t.id), [5]);
      expect(parseVehicleConfigurationChoices(null), isEmpty);
    });
  });

  group('reading vehicle JSON', () {
    test('new shape: id + name + configuration', () {
      final json = {
        'vehicle_type': 3,
        'vehicle_type_name': 'LCV',
        'vehicle_configuration': 12,
      };
      expect(vehicleTypeIdOf(json), 3);
      expect(vehicleTypeNameOf(json), 'LCV');
      expect(vehicleConfigurationIdOf(json), 12);
    });

    test('no configuration: everything null', () {
      final json = {
        'vehicle_type': null,
        'vehicle_type_name': null,
        'vehicle_configuration': null,
      };
      expect(vehicleTypeIdOf(json), isNull);
      expect(vehicleTypeNameOf(json), isNull);
      expect(vehicleConfigurationIdOf(json), isNull);
    });

    test('never shows a numeric id as the name', () {
      expect(vehicleTypeNameOf({'vehicle_type': 3}), isNull);
      expect(vehicleTypeNameOf({'vehicle_type': '3'}), isNull);
    });

    test('legacy string vehicle_type still displays (unmigrated server)', () {
      expect(vehicleTypeNameOf({'vehicle_type': 'LCV'}), 'LCV');
      expect(vehicleTypeIdOf({'vehicle_type': 'LCV'}), isNull);
    });
  });

  group('bin collection lifter Vehicle', () {
    test('parses an integer vehicle_type without crashing', () {
      final v = Vehicle.fromJson({
        'id': 5,
        'vehicle_number': 'TN01AB1234',
        'vehicle_type': 7,
        'vehicle_type_name': 'TIPPER',
        'vehicle_configuration': 25,
      });
      expect(v.vehicleType, 7);
      expect(v.vehicleTypeLabel, 'TIPPER');
      expect(v.vehicleConfiguration, 25);
    });

    test('parses a vehicle without a configuration', () {
      final v = Vehicle.fromJson({
        'id': 6,
        'vehicle_number': 'TN01AB9999',
        'vehicle_type': null,
        'vehicle_type_name': null,
        'vehicle_configuration': null,
      });
      expect(v.vehicleType, isNull);
      expect(v.vehicleTypeLabel, 'No configuration');
    });
  });

  group('VehicleChoicesApi', () {
    late List<Uri> calls;

    Future<T> withApi<T>(Future<T> Function(VehicleChoicesApi api) body) {
      calls = [];
      final client = MockClient((req) async {
        calls.add(req.url);
        if (req.url.path.endsWith('/drf_get_vehicle_type_choices/')) {
          return http.Response(jsonEncode(_typesJson), 200);
        }
        if (req.url.path.endsWith('/drf_get_vehicle_configuration_choices/')) {
          final type = req.url.queryParameters['vehicle_type'];
          final all = parseVehicleConfigurationChoices(_configsJson);
          final rows = [
            for (final c in all)
              if (type == null || '${c.vehicleTypeId}' == type)
                [c.id, c.name, c.vehicleTypeId],
          ];
          return http.Response(
            jsonEncode({'vehicle_configuration_choices': rows}),
            200,
          );
        }
        return http.Response('not found', 404);
      });
      final api = VehicleChoicesApi.instance..clearCache();
      return http.runWithClient(() => body(api), () => client);
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'username': 'u',
        'password': 'p',
      });
    });

    test('maps a pivot column name to its id, case-insensitively', () async {
      final filter = await withApi((api) => api.filterForName('Tipper'));
      expect(filter.param, '7');
      expect(filter.onlyWithoutType, isFalse);
    });

    test('All / empty / null omit the param without any request', () async {
      for (final name in ['All', '', null]) {
        final filter = await withApi((api) => api.filterForName(name));
        expect(filter.param, isNull);
        expect(filter.onlyWithoutType, isFalse);
        expect(calls, isEmpty);
      }
    });

    test('Unknown omits the param and keeps only untyped rows', () async {
      final filter = await withApi((api) => api.filterForName('Unknown'));
      expect(filter.param, isNull);
      expect(filter.onlyWithoutType, isTrue);
      final rows = [
        {'id': 1, 'vehicle_type': 3},
        {'id': 2, 'vehicle_type': null},
      ];
      expect(filter.apply(rows, vehicleTypeIdOf).map((r) => r['id']), [2]);
    });

    test('an unknown name throws a readable error', () async {
      await expectLater(
        withApi((api) => api.filterForName('HOVERCRAFT')),
        throwsA(
          isA<DashApiException>().having(
            (e) => e.message,
            'message',
            contains('HOVERCRAFT'),
          ),
        ),
      );
    });

    test('configurations are fetched per vehicle type', () async {
      final configs = await withApi(
        (api) => api.vehicleConfigurations(vehicleTypeId: 3),
      );
      expect(configs.map((c) => c.id), [14]);
      expect(calls.single.queryParameters['vehicle_type'], '3');
    });

    test('vehicle types are cached', () async {
      await withApi((api) async {
        await api.vehicleTypes();
        await api.vehicleTypes();
      });
      expect(calls, hasLength(1));
    });
  });

  group('vehicleSaveErrorMessage', () {
    test('invalid configuration id', () {
      final msg = vehicleSaveErrorMessage(
        400,
        jsonEncode({
          'vehicle_configuration': [
            'Invalid pk "999" - object does not exist.',
          ],
        }),
      );
      expect(
        msg,
        'Vehicle configuration: Invalid pk "999" - object does not exist.',
      );
    });

    test('missing configuration', () {
      final msg = vehicleSaveErrorMessage(
        400,
        jsonEncode({
          'vehicle_configuration': ['This field is required.'],
        }),
      );
      expect(msg, 'Vehicle configuration: This field is required.');
    });

    test('error / message keys and status codes', () {
      expect(
        vehicleSaveErrorMessage(400, '{"error": "Vehicle not found"}'),
        'Vehicle not found',
      );
      expect(
        vehicleSaveErrorMessage(403, ''),
        "You don't have permission to perform this action.",
      );
      expect(
        vehicleSaveErrorMessage(500, '<html>'),
        'Server error. Please try again later.',
      );
      expect(
        vehicleSaveErrorMessage(400, 'not json', fallback: 'Nope'),
        'Nope',
      );
    });
  });
}
