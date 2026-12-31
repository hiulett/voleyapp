import 'package:flutter/widgets.dart';

abstract final class AppConfig {
  static const appName = 'VoleyApp';

  /// URL base del API. Se inyecta con `--dart-define=API_BASE_URL=https://api.ejemplo.com`.
  /// Por defecto apunta al loopback del equipo anfitrión visto desde el emulador de Android.
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:5080',
  );

  static const locale = Locale('es', 'PA');
}
