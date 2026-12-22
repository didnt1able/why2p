class ParsedLogLine {
  ParsedLogLine({
    required this.raw,
    required this.level,
    required this.time,
    required this.component,
    required this.message,
  });

  final String raw;
  final String level;
  final String time;
  final String component;
  final String message;
}

final _stamp = RegExp(
  r'^(?:\[)?(?:(\d{1,2}/[A-Za-z]{3}/\d{4}|\d{4}[-/]\d{2}[-/]\d{2})[: T])?(\d{2}:\d{2}:\d{2})(?:[.,]\d+)?',
);
final _i2pd = RegExp(
  r'^(?:\[)?(?:\d{1,2}/[A-Za-z]{3}/\d{4}:|\d{4}[-/]\d{2}[-/]\d{2}[ T])?(\d{2}:\d{2}:\d{2})(?:[.,]\d+)?(?: [+\-]\d{4})?\]?(?:@\d+)?[@/]([A-Za-z0-9_.-]+)(?:/([A-Za-z]+))?\s*[-:]?\s*(.*)$',
);
final _componentPrefix = RegExp(r'^([A-Za-z][A-Za-z0-9_.-]{1,24}):\s+(.*)$');
final _levelToken = RegExp(
  r'\b(DEBUG|INFO|WARN(?:ING)?|ERROR|CRIT(?:ICAL)?|DBG|INF|WRN|ERR)\b',
  caseSensitive: false,
);

ParsedLogLine parseLogLine(String raw, {String fallbackLevel = 'info'}) {
  final text = raw.trimRight();
  final i2pd = _i2pd.firstMatch(text);
  if (i2pd != null) {
    final first = i2pd.group(2) ?? '';
    final second = i2pd.group(3);
    final levelToken = (second == null || second.isEmpty) ? first : second;
    var component = (second == null || second.isEmpty) ? first : first;
    var message = (i2pd.group(4) ?? '').trim();
    final prefixed = _componentPrefix.firstMatch(message);
    if (prefixed != null) {
      component = prefixed.group(1) ?? component;
      message = (prefixed.group(2) ?? message).trim();
    }
    return ParsedLogLine(
      raw: raw,
      level: _normalizeLevel(levelToken, fallbackLevel, text),
      time: i2pd.group(1) ?? '',
      component: _componentLabel(component),
      message: message.isEmpty ? text : message,
    );
  }

  final stamp = _stamp.firstMatch(text);
  var rest = text;
  var time = '';
  if (stamp != null) {
    time = stamp.group(2) ?? '';
    rest = text.substring(stamp.end).trim();
  }

  var level = fallbackLevel;
  final token = _levelToken.firstMatch(rest);
  if (token != null) {
    level = _normalizeLevel(token.group(1) ?? '', fallbackLevel, text);
    rest = rest.replaceFirst(token.group(0)!, '').trim();
    if (rest.startsWith('-') || rest.startsWith(':')) {
      rest = rest.substring(1).trim();
    }
  } else {
    level = _normalizeLevel('', fallbackLevel, text);
  }

  var component = '';
  final slash = RegExp(r'^([A-Za-z][A-Za-z0-9_.-]{1,24})\s*[:/]\s*(.*)$')
      .firstMatch(rest);
  if (slash != null) {
    component = _componentLabel(slash.group(1) ?? '');
    rest = (slash.group(2) ?? '').trim();
  }

  return ParsedLogLine(
    raw: raw,
    level: level,
    time: time,
    component: component.isEmpty ? 'i2pd' : component,
    message: rest.isEmpty ? text : rest,
  );
}

String _normalizeLevel(String token, String fallback, String raw) {
  final value = token.toLowerCase();
  if (value.contains('debug') || value == 'dbg') return 'debug';
  if (value.contains('warn') || value == 'wrn') return 'warn';
  if (value.contains('error') || value.contains('crit') || value == 'err') {
    return 'error';
  }
  if (value.contains('info') || value == 'inf') return 'info';
  final lower = raw.toLowerCase();
  if (lower.contains('error') || lower.contains('crit')) return 'error';
  if (lower.contains('warn')) return 'warn';
  if (lower.contains('debug')) return 'debug';
  return fallback.isEmpty ? 'info' : fallback;
}

String _componentLabel(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return 'i2pd';
  switch (value.toLowerCase()) {
    case 'info':
    case 'debug':
    case 'warn':
    case 'warning':
    case 'error':
    case 'crit':
      return 'i2pd';
    default:
      return value;
  }
}

String logLevelLabel(String level) {
  switch (level) {
    case 'debug':
      return 'DEBUG';
    case 'warn':
      return 'WARN';
    case 'error':
      return 'ERROR';
    default:
      return 'INFO';
  }
}
