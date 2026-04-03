import 'package:flutter/material.dart';

import 'dashboard/dashboard_screen.dart';
import 'dashboard/dashboard_transport.dart';
import 'dashboard/dashboard_transport_preferences.dart';
import 'dashboard/mqtt_dashboard_transport.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final DashboardTransportConfig buildDefaults =
      DashboardTransportConfig.fromEnvironment();
  final DashboardTransportPreferences configStore =
      DashboardTransportPreferences();
  final DashboardTransportConfig transportConfig =
      await configStore.load(buildDefaults);

  runApp(
    SmartHomeDashboardApp(
      initialTransportConfig: transportConfig,
      transportBuilder: (DashboardTransportConfig config) =>
          MqttDashboardTransport(config: config),
      configStore: configStore,
    ),
  );
}

class SmartHomeDashboardApp extends StatelessWidget {
  const SmartHomeDashboardApp({
    super.key,
    this.transport,
    this.initialTransportConfig,
    this.transportBuilder,
    this.configStore,
  });

  final DashboardTransport? transport;
  final DashboardTransportConfig? initialTransportConfig;
  final DashboardTransportBuilder? transportBuilder;
  final DashboardTransportPreferences? configStore;

  @override
  Widget build(BuildContext context) {
    const canvas = Color(0xFFF4EDE3);
    const foreground = Color(0xFF182126);
    const accent = Color(0xFFC86B32);

    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.light,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart Home Mini Dashboard',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: canvas,
        textTheme: ThemeData.light().textTheme.apply(
              bodyColor: foreground,
              displayColor: foreground,
            ),
      ),
      home: DashboardScreen(
        transport: transport,
        initialTransportConfig: initialTransportConfig,
        transportBuilder: transportBuilder,
        configStore: configStore,
      ),
    );
  }
}
