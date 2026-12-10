/// Import timestamps from the API represent instants and include an offset.
String payrollImportBeijingTime(Object? value) {
  if (value == null) return '—';
  final raw = value.toString().trim();
  if (raw.isEmpty) return '—';
  if (!RegExp(r'(Z|[+-]\d{2}:?\d{2})$', caseSensitive: false).hasMatch(raw)) {
    return raw;
  }
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return raw;
  final time = parsed.toUtc().add(const Duration(hours: 8));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year.toString().padLeft(4, '0')}-${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}
