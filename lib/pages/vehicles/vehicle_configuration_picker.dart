// Vehicle Type → Vehicle Configuration dependent dropdowns, shared by the Add
// and Edit Vehicle screens. Both lists come from the backend
// (drf_get_vehicle_type_choices / drf_get_vehicle_configuration_choices);
// nothing is hardcoded. The screen only receives the selected configuration,
// because `vehicle_configuration` is the one field that is sent.

import 'package:flutter/material.dart';

import 'package:ourlandnew/components/label.dart';
import 'package:ourlandnew/services/vehicle_type_catalog.dart';

class VehicleConfigurationPicker extends StatefulWidget {
  /// Preselected VehicleType id (Edit screen), if known.
  final int? initialTypeId;

  /// Preselected VehicleConfiguration id (Edit screen), if any.
  final int? initialConfigurationId;

  /// Whether the labels show the required `*`.
  final bool required;

  /// Called with the selected configuration, or null when it is cleared.
  final ValueChanged<VehicleConfigurationChoice?> onChanged;

  const VehicleConfigurationPicker({
    super.key,
    this.initialTypeId,
    this.initialConfigurationId,
    this.required = true,
    required this.onChanged,
  });

  @override
  State<VehicleConfigurationPicker> createState() =>
      _VehicleConfigurationPickerState();
}

class _VehicleConfigurationPickerState
    extends State<VehicleConfigurationPicker> {
  final _api = VehicleChoicesApi.instance;

  List<VehicleTypeChoice> _types = const [];
  bool _typesLoading = true;
  String? _typesError;

  List<VehicleConfigurationChoice> _configs = const [];
  bool _configsLoading = false;
  String? _configsError;

  int? _typeId;
  int? _configId;

  /// Guards against a slow response for a previously selected type.
  int _configRequest = 0;

  @override
  void initState() {
    super.initState();
    _typeId = widget.initialTypeId;
    _configId = widget.initialConfigurationId;
    _loadTypes();
  }

  Future<void> _loadTypes() async {
    setState(() {
      _typesLoading = true;
      _typesError = null;
    });
    try {
      final types = await _api.vehicleTypes();
      // Edit screen with a configuration but no type id: derive the type.
      if (_typeId == null && _configId != null) {
        final all = await _api.vehicleConfigurations();
        _typeId = all
            .where((c) => c.id == _configId)
            .map((c) => c.vehicleTypeId)
            .firstOrNull;
      }
      if (!mounted) return;
      setState(() {
        _types = types;
        _typesLoading = false;
        if (_typeId != null && !types.any((t) => t.id == _typeId)) {
          _typeId = null;
        }
      });
      if (_typeId != null) await _loadConfigs(_typeId!, keepSelection: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _typesLoading = false;
        _typesError = e.toString();
      });
    }
  }

  Future<void> _loadConfigs(int typeId, {bool keepSelection = false}) async {
    final request = ++_configRequest;
    setState(() {
      _configsLoading = true;
      _configsError = null;
      _configs = const [];
      if (!keepSelection) _configId = null;
    });
    if (!keepSelection) widget.onChanged(null);
    try {
      final configs = await _api.vehicleConfigurations(vehicleTypeId: typeId);
      if (!mounted || request != _configRequest) return;
      final selected = configs.where((c) => c.id == _configId).firstOrNull;
      setState(() {
        _configs = configs;
        _configsLoading = false;
        if (selected == null) _configId = null;
      });
      widget.onChanged(selected);
    } catch (e) {
      if (!mounted || request != _configRequest) return;
      setState(() {
        _configsLoading = false;
        _configsError = e.toString();
      });
    }
  }

  void _onTypeChanged(int? typeId) {
    if (typeId == null || typeId == _typeId) return;
    setState(() => _typeId = typeId);
    _loadConfigs(typeId);
  }

  void _onConfigChanged(int? configId) {
    setState(() => _configId = configId);
    widget.onChanged(_configs.where((c) => c.id == configId).firstOrNull);
  }

  InputDecoration _decoration(String? hint) => InputDecoration(
    hintText: hint,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
  );

  Widget _status(String text, {VoidCallback? onRetry, bool error = false}) {
    final color = error
        ? Theme.of(context).colorScheme.error
        : Colors.grey.shade600;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: TextStyle(color: color, fontSize: 12)),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _loading() => const Padding(
    padding: EdgeInsets.symmetric(vertical: 12),
    child: Center(
      child: SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final star = widget.required ? '*' : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // VEHICLE TYPE
        LabelText(text: 'Vehicle Type$star'),
        const SizedBox(height: 5),
        if (_typesLoading)
          _loading()
        else if (_typesError != null)
          _status(
            'Could not load vehicle types. $_typesError',
            onRetry: _loadTypes,
            error: true,
          )
        else if (_types.isEmpty)
          _status('No vehicle types available.', onRetry: _loadTypes)
        else
          DropdownButtonFormField<int>(
            key: ValueKey('vehicle-type-$_typeId'),
            initialValue: _typeId,
            isExpanded: true,
            decoration: _decoration('Select vehicle type'),
            items: [
              for (final t in _types)
                DropdownMenuItem<int>(value: t.id, child: Text(t.name)),
            ],
            onChanged: _onTypeChanged,
          ),
        const SizedBox(height: 10),

        // VEHICLE CONFIGURATION
        LabelText(text: 'Vehicle Configuration$star'),
        const SizedBox(height: 5),
        if (_typeId == null)
          DropdownButtonFormField<int>(
            key: const ValueKey('vehicle-config-disabled'),
            isExpanded: true,
            decoration: _decoration('Select a vehicle type first'),
            items: const [],
            onChanged: null,
          )
        else if (_configsLoading)
          _loading()
        else if (_configsError != null)
          _status(
            'Could not load configurations. $_configsError',
            onRetry: () => _loadConfigs(_typeId!, keepSelection: true),
            error: true,
          )
        else if (_configs.isEmpty)
          _status('No configurations for this vehicle type.')
        else
          DropdownButtonFormField<int>(
            key: ValueKey('vehicle-config-$_typeId-$_configId'),
            initialValue: _configId,
            isExpanded: true,
            decoration: _decoration('Select configuration'),
            items: [
              for (final c in _configs)
                DropdownMenuItem<int>(
                  value: c.id,
                  child: Text(c.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _onConfigChanged,
          ),
      ],
    );
  }
}
