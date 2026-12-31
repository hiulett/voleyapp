import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Guarda un archivo exportado (XLSX/PDF) en la carpeta temporal de la app y lo abre con el visor del sistema.
Future<String> saveAndOpenExport(List<int> bytes, String fileName) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  await OpenFilex.open(file.path);
  return file.path;
}

String fileSlug(String value) {
  final buffer = StringBuffer();
  for (final rune in value.trim().toLowerCase().runes) {
    final ch = String.fromCharCode(rune);
    buffer.write(RegExp(r'[a-z0-9]').hasMatch(ch) ? ch : '-');
  }

  return buffer
      .toString()
      .replaceAll(RegExp('-+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
}
