import 'package:intl/intl.dart';

/// Fecha/hora local del dispositivo en español (p. ej. "lun 4 ene · 5:00 p. m.").
String formatDateTime(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  try {
    final local = DateTime.parse(iso).toLocal();
    return DateFormat("EEE d MMM · h:mm a", 'es').format(local);
  } catch (_) {
    return iso;
  }
}

String formatTime(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  try {
    return DateFormat('h:mm a', 'es').format(DateTime.parse(iso).toLocal());
  } catch (_) {
    return iso;
  }
}
