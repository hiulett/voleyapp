import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Estado de red del dispositivo: `true` si hay alguna interfaz con internet
/// (wifi, datos móviles, ethernet). Sirve para mostrar la opción manual de sincronizar
/// SOLO cuando no hay conexión; con internet la app guarda y sincroniza sola.
class ConnectivityController extends StateNotifier<bool> {
  ConnectivityController({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity(),
      super(true) {
    _init();
  }

  final Connectivity _connectivity;
  StreamSubscription<List<ConnectivityResult>>? _sub;

  Future<void> _init() async {
    try {
      state = _hasNetwork(await _connectivity.checkConnectivity());
    } catch (_) {
      // Si el plugin falla, seguimos asumiendo que hay red; la sincronización lo confirmará.
    }
    _sub = _connectivity.onConnectivityChanged.listen((results) {
      if (!mounted) return;
      state = _hasNetwork(results);
    }, onError: (_) {});
  }

  static bool _hasNetwork(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

final connectivityProvider =
    StateNotifierProvider<ConnectivityController, bool>(
      (ref) => ConnectivityController(),
    );
