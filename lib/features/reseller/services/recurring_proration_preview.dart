/// Calendar-only preview of the Phase 9C.1 backend rules.
/// UTC dates are used as civil dates, not instants in the user's time zone.
class RecurringProrationPreview {
  const RecurringProrationPreview({
    required this.start, required this.end, required this.effective,
    required this.oldPriceCents, required this.newPriceCents,
  });

  final DateTime start, end, effective;
  final int oldPriceCents, newPriceCents;
  static const maxPriceCents = 1000000000000;
  static const maxPeriodIndex = 1200;
  static const _cycleMonths = {
    'MONTHLY': 1, 'QUARTERLY': 3, 'SEMI_ANNUAL': 6, 'ANNUAL': 12,
  };

  static DateTime? parseDate(dynamic raw) {
    final s = raw?.toString() ?? '';
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return null;
    final d = DateTime.tryParse(s);
    if (d == null) return null;
    final utc = DateTime.utc(d.year, d.month, d.day);
    return iso(utc) == s ? utc : null;
  }

  static String iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static int? price(dynamic raw) {
    final n = int.tryParse(raw?.toString() ?? '');
    return n != null && n > 0 && n <= maxPriceCents ? n : null;
  }

  static DateTime? boundary(Map<String, dynamic> mapping, int index) {
    final anchor = parseDate(mapping['firstPeriodStart']);
    final months = _cycleMonths[mapping['cycle']];
    if (anchor == null || months == null || index < 0 || index > maxPeriodIndex + 1) return null;
    final first = DateTime.utc(anchor.year, anchor.month + months * index, 1);
    final lastDay = DateTime.utc(first.year, first.month + 1, 0).day;
    return DateTime.utc(first.year, first.month, anchor.day > lastDay ? lastDay : anchor.day);
  }

  /// Most recent approved amendment strictly before this period (not a pending quote).
  static int? previousPrice(Map<String, dynamic> mapping,
      List<Map<String, dynamic>> history, int revision, int period) {
    var previous = price(mapping['priceCents']);
    if (previous == null || int.tryParse(mapping['revisionId'].toString()) != revision) return null;
    var latest = -1;
    final seen = <int>{};
    for (final row in history) {
      final rowRevision = int.tryParse(row['revisionId'].toString());
      if (rowRevision == null) return null;
      if (rowRevision != revision || row['status'] != 'APPROVED') continue;
      final index = int.tryParse(row['periodIndex'].toString());
      final value = price(row['priceCents']);
      if (index == null || index < 0 || index > maxPeriodIndex || value == null || !seen.add(index)) return null;
      final start = boundary(mapping, index), next = boundary(mapping, index + 1);
      final effective = parseDate(row['effectiveFrom']);
      if (start == null || next == null || effective == null ||
          effective.isBefore(start) || !effective.isBefore(next)) return null;
      if (index < period && index > latest) {
        latest = index;
        previous = value;
      }
    }
    return previous;
  }

  static RecurringProrationPreview? calculate({
    required Map<String, dynamic> mapping, required List<Map<String, dynamic>> history,
    required int revision, required int period, required DateTime effective,
    required int newPriceCents,
  }) {
    if (period < 0 || period > maxPeriodIndex || price(newPriceCents) == null) return null;
    final start = boundary(mapping, period), next = boundary(mapping, period + 1);
    final old = previousPrice(mapping, history, revision, period);
    if (start == null || next == null || old == null || effective.isBefore(start) || !effective.isBefore(next)) return null;
    return RecurringProrationPreview(start: start, end: next.subtract(const Duration(days: 1)),
        effective: effective, oldPriceCents: old, newPriceCents: newPriceCents);
  }

  int get totalDays => end.difference(start).inDays + 1;
  int get oldDays => effective.difference(start).inDays;
  int get newDays => totalDays - oldDays;
  // All supported prices and spans fit within JS safe integers; BigInt also
  // guarantees exact HALF_UP rounding if compiled for Flutter web.
  int get netCents {
    final weighted = BigInt.from(oldPriceCents) * BigInt.from(oldDays) +
        BigInt.from(newPriceCents) * BigInt.from(newDays);
    final days = BigInt.from(totalDays);
    return ((weighted * BigInt.from(2) + days) ~/ (days * BigInt.from(2))).toInt();
  }
}
