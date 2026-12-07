import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

const indiaTimeZone = 'Asia/Kolkata';

final tz.Location _india = _loadIndia();

tz.Location _loadIndia() {
  data.initializeTimeZones();
  return tz.getLocation(indiaTimeZone);
}

/// Converts an instant to Indian time without changing its epoch.
DateTime inIndia(DateTime instant) => tz.TZDateTime.from(instant, _india);

DateTime indiaNow() => inIndia(DateTime.now());

DateTime indiaToday() {
  final now = indiaNow();
  return indiaDateTime(now.year, now.month, now.day);
}

/// Constructs an Indian calendar date or a wall time entered by an operator.
DateTime indiaDateTime(
  int year, [
  int month = 1,
  int day = 1,
  int hour = 0,
  int minute = 0,
  int second = 0,
  int millisecond = 0,
  int microsecond = 0,
]) => tz.TZDateTime(
  _india,
  year,
  month,
  day,
  hour,
  minute,
  second,
  millisecond,
  microsecond,
);

final _offsetSuffix = RegExp(r'(?:[zZ]|[+-]\d{2}(?::?\d{2})?)$');
final _timePart = RegExp(r'[T ]\d{2}');

/// Interprets calendar dates and legacy offset-less timestamps as Indian wall
/// time. Explicit UTC and numeric offsets are preserved as instants.
DateTime? tryParseIndiaDate(String value) {
  final text = value.trim();
  if (_timePart.hasMatch(text) && _offsetSuffix.hasMatch(text)) {
    final instant = DateTime.tryParse(text);
    return instant == null ? null : inIndia(instant);
  }

  // Parse the components in UTC so the device's DST rules cannot adjust them.
  final wall = DateTime.tryParse('${text}Z');
  if (wall != null) {
    return indiaDateTime(
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
      wall.second,
      wall.millisecond,
      wall.microsecond,
    );
  }
  final day = DateTime.tryParse('${text}T00:00:00Z');
  return day == null ? null : indiaDateTime(day.year, day.month, day.day);
}

DateTime parseIndiaDate(String value) =>
    tryParseIndiaDate(value) ?? (throw FormatException('Invalid date', value));
