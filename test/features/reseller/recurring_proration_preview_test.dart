import 'package:flutter_test/flutter_test.dart';
import 'package:mawa_erp/features/reseller/services/recurring_proration_preview.dart';

void main() {
  Map<String, dynamic> terms({String anchor = '2027-01-01', String cycle = 'MONTHLY'}) =>
      {'revisionId': 7, 'priceCents': 250000, 'firstPeriodStart': anchor, 'cycle': cycle};
  RecurringProrationPreview? quote(String date, {int period = 0, int price = 300000,
      List<Map<String, dynamic>> history = const [], Map<String, dynamic>? mapping}) =>
    RecurringProrationPreview.calculate(mapping: mapping ?? terms(), history: history,
      revision: 7, period: period, effective: RecurringProrationPreview.parseDate(date)!,
      newPriceCents: price);

  test('January example and exact boundary', () {
    final q = quote('2027-01-16')!;
    expect([q.oldDays, q.newDays, q.totalDays, q.netCents], [15, 16, 31, 275806]);
    expect(quote('2027-01-01')!.netCents, 300000);
    expect(quote('2027-01-31')!.newDays, 1);
    expect(quote('2027-02-01'), isNull);
  });
  test('anchors clamp independently and restore original day', () {
    final m = terms(anchor: '2028-01-31');
    expect(RecurringProrationPreview.iso(RecurringProrationPreview.boundary(m, 1)!), '2028-02-29');
    expect(RecurringProrationPreview.iso(RecurringProrationPreview.boundary(m, 2)!), '2028-03-31');
    expect(quote('2028-03-01', mapping: m, period: 1)!.totalDays, 31);
  });
  test('all cycles use anchor offsets', () {
    for (final entry in {'MONTHLY': '2027-02-28', 'QUARTERLY': '2027-04-30',
        'SEMI_ANNUAL': '2027-07-31', 'ANNUAL': '2028-01-31'}.entries) {
      expect(RecurringProrationPreview.iso(RecurringProrationPreview.boundary(
          terms(anchor: '2027-01-31', cycle: entry.key), 1)!), entry.value);
    }
  });
  test('only most recent earlier approved amendment determines old price', () {
    final history = <Map<String, dynamic>>[
      {'revisionId': 7, 'periodIndex': 0, 'effectiveFrom': '2027-01-16', 'priceCents': 300000, 'status': 'APPROVED'},
      {'revisionId': 7, 'periodIndex': 1, 'effectiveFrom': '2027-02-01', 'priceCents': 400000, 'status': 'PROPOSED'},
      {'revisionId': 8, 'periodIndex': 1, 'effectiveFrom': '2027-02-01', 'priceCents': 900000, 'status': 'APPROVED'},
    ];
    final q = quote('2027-03-16', period: 2, price: 250000, history: history)!;
    expect(q.oldPriceCents, 300000);
    expect(q.netCents, 274194);
    expect(quote('2027-03-16', period: 2, history: [...history, history.first]), isNull);
  });
  test('half-up cents and maximum supported price', () {
    final m = terms(anchor: '2027-02-01')..['priceCents'] = 1;
    expect(quote('2027-02-15', mapping: m, price: 2)!.netCents, 2);
    final high = terms()..['priceCents'] = 1000000000000;
    expect(quote('2027-01-16', mapping: high, price: 1000000000000)!.netCents, 1000000000000);
  });
  test('invalid calendar date, terms and revision fail closed', () {
    expect(RecurringProrationPreview.parseDate('2027-02-29'), isNull);
    expect(RecurringProrationPreview.parseDate('2027-01-01T00:00:00Z'), isNull);
    expect(quote('2027-01-16', mapping: terms()..['revisionId'] = 8), isNull);
    expect(quote('2027-01-16', price: 0), isNull);
    expect(quote('2027-01-16', mapping: terms(cycle: 'WEEKLY')), isNull);
  });
}
