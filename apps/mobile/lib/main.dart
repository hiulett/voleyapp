import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/app.dart';
import 'core/auth/auth_controller.dart';
import 'core/db/local_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es', null);

  // Clave aleatoria de 256 bits para SQLCipher, guardada en el Android Keystore (flutter_secure_storage).
  const storage = FlutterSecureStorage();
  var dbKey = await storage.read(key: 'voley_db_key');
  if (dbKey == null) {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    dbKey = base64UrlEncode(bytes);
    await storage.write(key: 'voley_db_key', value: dbKey);
  }

  final database = await LocalDatabase.open(dbKey);
  runApp(
    ProviderScope(
      overrides: [localDbProvider.overrideWithValue(database)],
      child: const VoleyApp(),
    ),
  );
}
