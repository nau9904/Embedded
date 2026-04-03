import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_home_dashboard/dashboard/dashboard_transport.dart';
import 'package:smart_home_dashboard/dashboard/dashboard_transport_preferences.dart';
import 'package:smart_home_dashboard/main.dart';

void main() {
  test('saved transport config overrides build-time defaults', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      DashboardTransportPreferences.brokerHostKey: '192.168.45.26',
      DashboardTransportPreferences.brokerPortKey: 1884,
      DashboardTransportPreferences.deviceIdKey: 'esp32-ble-01',
      DashboardTransportPreferences.httpHostKey: '192.168.45.120',
    });

    final DashboardTransportPreferences store =
        DashboardTransportPreferences();
    final DashboardPreferenceState state = await store.loadState(
      const DashboardTransportConfig(
        brokerHost: '127.0.0.1',
        brokerPort: 1883,
        deviceId: 'esp32-lab-01',
        httpHost: '',
      ),
    );

    expect(state.activeConfig.brokerHost, '192.168.45.26');
    expect(state.activeConfig.brokerPort, 1884);
    expect(state.activeConfig.deviceId, 'esp32-ble-01');
    expect(state.activeConfig.httpHost, '192.168.45.120');
  });

  testWidgets('dashboard renders new diagnostics and bluetooth cards',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SmartHomeDashboardApp());
    await tester.pump(const Duration(milliseconds: 850));

    expect(find.text('Smart Home Mini'), findsOneWidget);
    expect(find.text('Environment'), findsOneWidget);
    expect(find.text('Diagnostics'), findsOneWidget);
    expect(find.text('Transport & Profiles'), findsOneWidget);
    expect(find.text('Bluetooth Bridge'), findsOneWidget);
    expect(find.text('Turn LED On'), findsOneWidget);
    expect(find.text('Turn LED Off'), findsOneWidget);

    await tester.tap(find.text('Reconnect Broker'));
    await tester.pump();

    expect(
      find.text('No broker is configured for this app instance.'),
      findsOneWidget,
    );
  });

  testWidgets('runtime transport controls stay available for a live transport',
      (WidgetTester tester) async {
    final _FakeDashboardTransportPreferences store =
        _FakeDashboardTransportPreferences();
    final List<_FakeDashboardTransport> transports =
        <_FakeDashboardTransport>[];

    DashboardTransport buildTransport(DashboardTransportConfig config) {
      final _FakeDashboardTransport transport =
          _FakeDashboardTransport(config: config);
      transports.add(transport);
      return transport;
    }

    await tester.pumpWidget(
      SmartHomeDashboardApp(
        initialTransportConfig: const DashboardTransportConfig(
          brokerHost: '192.168.45.186',
          brokerPort: 1883,
          deviceId: 'esp32-lab-01',
          httpHost: '192.168.45.50',
        ),
        transportBuilder: buildTransport,
        configStore: store,
      ),
    );
    await tester.pump(const Duration(milliseconds: 850));
    await tester.pump();

    expect(transports.length, 1);
    expect(find.text('Transport & Profiles'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('runtime-broker-host-field')),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    final TextField brokerHostField = tester.widget<TextField>(
      find.byKey(const Key('runtime-broker-host-field')),
    );
    expect(brokerHostField.controller!.text, '192.168.45.186');

    final FilledButton applyButton = tester.widget<FilledButton>(
      find.byKey(const Key('apply-runtime-broker-host-button')),
    );
    expect(applyButton.onPressed, isNotNull);
    expect(store.savedConfig, isNull);
  });
}

class _FakeDashboardTransport implements DashboardTransport {
  _FakeDashboardTransport({
    required this.config,
  });

  @override
  final DashboardTransportConfig config;

  final StreamController<DashboardTransportEvent> _events =
      StreamController<DashboardTransportEvent>.broadcast();

  @override
  Stream<DashboardTransportEvent> get events => _events.stream;

  @override
  Future<void> connect() async {
    final DateTime receivedAt = DateTime(2026, 4, 4, 12, 0, 0);
    _events.add(
      DashboardStatusEvent(
        DashboardTransportStatus(
          mode: DashboardTransportMode.live,
          config: config,
          detail: 'Connected to ${config.brokerHost}:${config.brokerPort}',
          connectLatencyMs: 12,
        ),
      ),
    );
    _events.add(
      DashboardOnlineStatusEvent(
        DashboardOnlineStatus(
          online: true,
          uptimeMs: 1200,
          receivedAt: receivedAt,
        ),
      ),
    );
    _events.add(
      DashboardDiagnosticsEvent(
        DashboardDeviceDiagnostics(
          deviceId: config.deviceId,
          firmwareVersion: 'phase1-lab-bridge',
          buildTime: 'Apr 04 2026 12:00:00',
          wifiConnected: true,
          mqttConnected: true,
          httpReady: true,
          configModeActive: false,
          ledOn: false,
          buttonPressed: false,
          sensorReady: true,
          sensorMode: 'dht11',
          sensorStatus: 'ok',
          sensorErrorCount: 0,
          sampleCount: 1,
          brokerHost: config.brokerHost,
          brokerPort: config.brokerPort,
          freeHeap: 123456,
          ip: '192.168.45.120',
          wifiRssi: -55,
          uptimeMs: 1200,
          lastGoodSampleMs: 900,
          temperatureC: 24.1,
          humidityPct: 44.5,
          environmentSource: 'dht11',
          simulated: false,
          receivedAt: receivedAt,
        ),
      ),
    );
    _events.add(
      DashboardEnvironmentEvent(
        DashboardEnvironmentTelemetry(
          temperatureC: 24.1,
          humidityPct: 44.5,
          source: 'dht11',
          simulated: false,
          uptimeMs: 1200,
          receivedAt: receivedAt,
        ),
      ),
    );
    _events.add(
      DashboardLedStateEvent(
        DashboardLedState(
          ledOn: false,
          source: 'device',
          uptimeMs: 1200,
          receivedAt: receivedAt,
        ),
      ),
    );
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<bool> publishLedCommand({required bool ledOn}) async => true;
}

class _FakeDashboardTransportPreferences
    extends DashboardTransportPreferences {
  DashboardTransportConfig? savedConfig;

  @override
  Future<void> saveCurrentConfig(
    DashboardTransportConfig config, {
    String? selectedProfileId,
  }) async {
    savedConfig = config;
  }
}
