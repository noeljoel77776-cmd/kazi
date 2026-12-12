import 'package:flutter_test/flutter_test.dart';
import 'package:kazi_mobile/src/data/models.dart';
import 'package:kazi_mobile/src/features/jobs/history_filter.dart';

Job job(
  String task, {
  String status = 'paid',
  String service = 'gardening',
  int? price,
  int daysAgo = 1,
  String worker = 'Amina Mwakalinga',
}) => Job.fromJson({
  'id': task,
  'reference': 'KZ$task',
  'status': status,
  'mode': 'bid',
  'description': task,
  'task': task,
  'service': {
    'id': service,
    'slug': service,
    'name_en': service,
    'name_sw': service,
    'base_price': 0,
  },
  'estimated_duration': '1 hour',
  'budget_min': 10000,
  'budget_max': 20000,
  'agreed_price': price,
  'scheduled_for': DateTime.now()
      .subtract(Duration(days: daysAgo))
      .toIso8601String(),
  'address': {
    'id': 'a',
    'label': 'Home',
    'line1': 'Mikocheni',
    'lat': 0,
    'lng': 0,
  },
  'customer_id': 'c',
  'customer_name': 'Fatma Hamad',
  'worker': null,
  'bid_count': 0,
});

HistoryPage page(List<Job> items, {int? next, int total = 3}) => HistoryPage(
  items: items,
  total: total,
  counts: {'all': total},
  value: 0,
  services: const [],
  nextOffset: next,
);

void main() {
  test('an untouched filter asks for everything, newest first', () {
    expect(const HistoryFilter().params, isEmpty);
    expect(const HistoryFilter().active, 0);
  });

  test('every choice becomes a server parameter', () {
    const f = HistoryFilter(
      query: '  tap  ',
      status: HistoryStatus.cancelled,
      period: HistoryPeriod.month,
      service: 'plumbing',
      sort: HistorySort.priceHigh,
    );
    expect(f.params, {
      'q': 'tap',
      'status': 'cancelled',
      'period': 'month',
      'service': 'plumbing',
      'sort': 'price_high',
    });
    expect(f.active, 5);
    expect(
      const HistoryFilter(sort: HistorySort.priceLow).params['sort'],
      'price_low',
    );
  });

  test('filters compare by value, so the same choice does not reload', () {
    expect(
      const HistoryFilter(query: 'a'),
      const HistoryFilter().copyWith(query: 'a'),
    );
    expect(
      const HistoryFilter(service: 'x').copyWith(clearService: true),
      const HistoryFilter(),
    );
  });

  test('pages join in order without repeats', () {
    final first = page([job('A'), job('B')], next: 2);
    // A job finished between the two requests shifts the second page by one.
    final joined = first.append(page([job('B'), job('C')], next: null));
    expect(joined.items.map((j) => j.id), ['A', 'B', 'C']);
    expect(joined.hasMore, isFalse);
  });

  test('reads the server page', () {
    final p = HistoryPage.fromJson({
      'items': <Object>[],
      'total': 41,
      'counts': {'all': 41, 'done': 30, 'cancelled': 11, 'disputed': 0},
      'value': 520000,
      'services': [
        {'slug': 'plumbing', 'name_en': 'Plumbing', 'name_sw': 'Ufundi bomba'},
      ],
      'next_offset': 20,
    });
    expect(p.total, 41);
    expect(p.counts['cancelled'], 11);
    expect(p.services.single.$3, 'Ufundi bomba');
    expect(p.hasMore, isTrue);
  });
}
