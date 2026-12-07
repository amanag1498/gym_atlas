import 'package:flutter_test/flutter_test.dart';
import 'package:gym_flutter_core/india_time.dart';

void main() {
  test('UTC and numeric offsets resolve to the same Indian instant', () {
    final date = parseIndiaDate('2026-12-06T18:30:00Z');
    expect(date, parseIndiaDate('2026-12-06T10:30:00-08:00'));
    expect(date.toUtc(), DateTime.utc(2026, 12, 6, 18, 30));
    expect(date.timeZoneOffset, const Duration(hours: 5, minutes: 30));
    expect((date.year, date.month, date.day, date.hour), (2026, 12, 7, 0));
  });

  test('offset-less dates and times use the Indian calendar', () {
    expect(parseIndiaDate('2026-12-07'), indiaDateTime(2026, 12, 7));
    expect(
      parseIndiaDate('2026-03-08 02:30:00.123456').toUtc(),
      DateTime.utc(2026, 3, 7, 21, 0, 0, 123, 456),
    );
    expect(tryParseIndiaDate('invalid'), isNull);
  });
}
