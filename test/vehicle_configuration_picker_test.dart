import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ourlandnew/pages/vehicles/vehicle_configuration_picker.dart';
import 'package:ourlandnew/services/vehicle_type_catalog.dart';

const _types = [
  [3, 'LCV'],
  [7, 'TIPPER'],
];
const _configs = [
  [14, 'LCV - 0.75 Ton - 4 wheels', 3],
  [25, 'TIPPER - 3 Ton - 6 wheels', 7],
  [8, 'TIPPER - 3.7 Ton - 6 wheels', 7],
];

// One client for the whole file: the app's logging client captures the client
// of the first zone it runs in, so per-test mocks would be ignored.
bool _failTypes = false;
final _shared = MockClient((req) async {
  final path = req.url.path;
  if (path.endsWith('/drf_get_vehicle_type_choices/')) {
    if (_failTypes) return http.Response('boom', 500);
    return http.Response(jsonEncode({'vehicle_type_choices': _types}), 200);
  }
  if (path.endsWith('/drf_get_vehicle_configuration_choices/')) {
    final type = req.url.queryParameters['vehicle_type'];
    final rows = [
      for (final c in _configs)
        if (type == null || '${c[2]}' == type) c,
    ];
    return http.Response(
      jsonEncode({'vehicle_configuration_choices': rows}),
      200,
    );
  }
  return http.Response('not found', 404);
});

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'username': 'u', 'password': 'p'});
    VehicleChoicesApi.instance.clearCache();
    _failTypes = false;
  });

  Future<void> pump(WidgetTester tester, Widget picker, MockClient client) =>
      http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: picker)),
          ),
        );
        // Real async gaps (HTTP + SharedPreferences) need runAsync.
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
      }, () => client);

  testWidgets('Edit: preselects the existing configuration and its type', (
    tester,
  ) async {
    VehicleConfigurationChoice? selected;
    await pump(
      tester,
      VehicleConfigurationPicker(
        // Only the configuration id is known: the type is derived from it.
        initialConfigurationId: 25,
        onChanged: (c) => selected = c,
      ),
      _shared,
    );

    expect(find.text('TIPPER'), findsOneWidget);
    expect(find.text('TIPPER - 3 Ton - 6 wheels'), findsOneWidget);
    expect(selected?.id, 25);
  });

  testWidgets('Add: picking a type loads only its configurations', (
    tester,
  ) async {
    VehicleConfigurationChoice? selected;
    final client = _shared;
    await pump(
      tester,
      VehicleConfigurationPicker(onChanged: (c) => selected = c),
      client,
    );
    expect(find.text('Select a vehicle type first'), findsOneWidget);

    await http.runWithClient(() async {
      await tester.tap(find.text('Select vehicle type'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TIPPER').last);
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      await tester.tap(find.text('Select configuration'));
      await tester.pumpAndSettle();
      // Only TIPPER's two configurations are offered, not LCV's.
      expect(find.text('LCV - 0.75 Ton - 4 wheels'), findsNothing);
      await tester.tap(find.text('TIPPER - 3.7 Ton - 6 wheels').last);
      await tester.pumpAndSettle();
    }, () => client);

    expect(selected?.id, 8);
  });

  testWidgets('shows an error with Retry when types fail to load', (
    tester,
  ) async {
    await pump(
      tester,
      VehicleConfigurationPicker(onChanged: (_) {}),
      (() {
        _failTypes = true;
        return _shared;
      })(),
    );
    expect(find.textContaining('Could not load vehicle types'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });
}
