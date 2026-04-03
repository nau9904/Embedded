import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

class DashboardBleTarget {
  const DashboardBleTarget({
    required this.device,
    required this.name,
    required this.rssi,
  });

  final BluetoothDevice device;
  final String name;
  final int rssi;
}

class DashboardBleProvisioningConfig {
  const DashboardBleProvisioningConfig({
    required this.wifiSsid,
    required this.wifiPassword,
    required this.mqttHost,
    required this.mqttPort,
    required this.deviceId,
    this.mqttUsername = '',
    this.mqttPassword = '',
  });

  final String wifiSsid;
  final String wifiPassword;
  final String mqttHost;
  final int mqttPort;
  final String deviceId;
  final String mqttUsername;
  final String mqttPassword;

  String toJsonString() {
    return jsonEncode(<String, Object>{
      'wifi_ssid': wifiSsid,
      'wifi_password': wifiPassword,
      'mqtt_host': mqttHost,
      'mqtt_port': mqttPort,
      'mqtt_username': mqttUsername,
      'mqtt_password': mqttPassword,
      'device_id': deviceId,
    });
  }
}

class DashboardBleService {
  static const String serviceUuid = '8d850001-9f6d-4a5a-bc37-33e0a9c30001';
  static const String configCharacteristicUuid =
      '8d850002-9f6d-4a5a-bc37-33e0a9c30001';
  static const String controlCharacteristicUuid =
      '8d850003-9f6d-4a5a-bc37-33e0a9c30001';
  static const String diagnosticsCharacteristicUuid =
      '8d850004-9f6d-4a5a-bc37-33e0a9c30001';
  static const String environmentCharacteristicUuid =
      '8d850005-9f6d-4a5a-bc37-33e0a9c30001';
  static const String ledCharacteristicUuid =
      '8d850006-9f6d-4a5a-bc37-33e0a9c30001';

  Future<bool> ensurePermissions() async {
    if (Platform.isAndroid) {
      final List<Permission> permissions = <Permission>[
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ];
      final Map<Permission, PermissionStatus> statuses =
          await permissions.request();
      return statuses.values.every((PermissionStatus status) {
        return status.isGranted || status.isLimited;
      });
    }
    return true;
  }

  Future<List<DashboardBleTarget>> scan({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final bool allowed = await ensurePermissions();
    if (!allowed) {
      return const <DashboardBleTarget>[];
    }

    final Map<String, DashboardBleTarget> found =
        <String, DashboardBleTarget>{};
    final StreamSubscription<List<ScanResult>> subscription =
        FlutterBluePlus.scanResults.listen((List<ScanResult> results) {
      for (final ScanResult result in results) {
        final String name = result.device.platformName.isNotEmpty
            ? result.device.platformName
            : result.advertisementData.advName;
        found[result.device.remoteId.str] = DashboardBleTarget(
          device: result.device,
          name: name.isEmpty ? 'Unnamed bridge' : name,
          rssi: result.rssi,
        );
      }
    });

    try {
      await FlutterBluePlus.startScan(
        withServices: <Guid>[Guid(serviceUuid)],
        timeout: timeout,
      );
      await Future<void>.delayed(timeout + const Duration(milliseconds: 350));
      await FlutterBluePlus.stopScan();
      final List<DashboardBleTarget> targets = found.values.toList(growable: false)
        ..sort((DashboardBleTarget left, DashboardBleTarget right) {
          return right.rssi.compareTo(left.rssi);
        });
      return targets;
    } finally {
      await subscription.cancel();
    }
  }

  Future<String?> readDiagnostics(DashboardBleTarget target) {
    return _withCharacteristics<String?>(
      target.device,
      (DashboardBleCharacteristics characteristics) async {
        return characteristics.readDiagnostics();
      },
    );
  }

  Future<void> provision(
    DashboardBleTarget target,
    DashboardBleProvisioningConfig config,
  ) {
    return _withCharacteristics<void>(
      target.device,
      (DashboardBleCharacteristics characteristics) async {
        await characteristics.writeConfig(config.toJsonString());
        await characteristics.sendControlAction('apply');
      },
    );
  }

  Future<void> requestReboot(DashboardBleTarget target) {
    return _withCharacteristics<void>(
      target.device,
      (DashboardBleCharacteristics characteristics) async {
        await characteristics.sendControlAction('reboot');
      },
    );
  }

  Future<void> requestFactoryReset(DashboardBleTarget target) {
    return _withCharacteristics<void>(
      target.device,
      (DashboardBleCharacteristics characteristics) async {
        await characteristics.sendControlAction('factory_reset');
      },
    );
  }

  Future<void> setLed(
    DashboardBleTarget target, {
    required bool ledOn,
  }) {
    return _withCharacteristics<void>(
      target.device,
      (DashboardBleCharacteristics characteristics) async {
        await characteristics.setLed(ledOn);
      },
    );
  }

  Future<T> _withCharacteristics<T>(
    BluetoothDevice device,
    Future<T> Function(DashboardBleCharacteristics characteristics) action,
  ) async {
    await device.connect(timeout: const Duration(seconds: 8));
    try {
      final List<BluetoothService> services = await device.discoverServices();
      final DashboardBleCharacteristics characteristics =
          DashboardBleCharacteristics.fromServices(services);
      return await action(characteristics);
    } finally {
      await device.disconnect();
    }
  }
}

class DashboardBleCharacteristics {
  DashboardBleCharacteristics({
    required this.config,
    required this.control,
    required this.diagnostics,
    required this.environment,
    required this.led,
  });

  factory DashboardBleCharacteristics.fromServices(
    List<BluetoothService> services,
  ) {
    final BluetoothService service = services.firstWhere(
      (BluetoothService item) =>
          item.uuid == Guid(DashboardBleService.serviceUuid),
    );
    BluetoothCharacteristic characteristic(String uuid) {
      return service.characteristics.firstWhere(
        (BluetoothCharacteristic item) => item.uuid == Guid(uuid),
      );
    }

    return DashboardBleCharacteristics(
      config: characteristic(DashboardBleService.configCharacteristicUuid),
      control: characteristic(DashboardBleService.controlCharacteristicUuid),
      diagnostics:
          characteristic(DashboardBleService.diagnosticsCharacteristicUuid),
      environment:
          characteristic(DashboardBleService.environmentCharacteristicUuid),
      led: characteristic(DashboardBleService.ledCharacteristicUuid),
    );
  }

  final BluetoothCharacteristic config;
  final BluetoothCharacteristic control;
  final BluetoothCharacteristic diagnostics;
  final BluetoothCharacteristic environment;
  final BluetoothCharacteristic led;

  Future<void> writeConfig(String payload) async {
    await config.write(utf8.encode(payload), withoutResponse: false);
  }

  Future<void> sendControlAction(String action) async {
    final String payload = jsonEncode(<String, String>{'action': action});
    await control.write(utf8.encode(payload), withoutResponse: false);
  }

  Future<String?> readDiagnostics() async {
    final List<int> payload = await diagnostics.read();
    if (payload.isEmpty) {
      return null;
    }
    return utf8.decode(payload);
  }

  Future<void> setLed(bool ledOn) async {
    final String payload = jsonEncode(<String, bool>{'led_on': ledOn});
    await led.write(utf8.encode(payload), withoutResponse: false);
  }
}
