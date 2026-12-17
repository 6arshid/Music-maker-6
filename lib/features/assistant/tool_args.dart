/// A tool could not do what it was asked; [message] tells the model what to
/// do differently.
class ToolError implements Exception {
  const ToolError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The arguments of a tool call, checked while they are read. What a model
/// sends follows the schema most of the time, not always; numbers written
/// as text are taken too.
class ToolArgs {
  const ToolArgs(this.values, [this.where = '']);

  final Map<String, Object?> values;

  /// Which part of the arguments this is ("channels[2]."), for messages.
  final String where;

  bool has(String key) => values[key] != null;

  Never _wrong(String key, String expected) => throw ToolError('"$where$key" must be $expected.');

  String? text(String key) => switch (values[key]) {
    null => null,
    final String s => s,
    final num n => '$n',
    _ => _wrong(key, 'a text'),
  };

  String textOf(String key) {
    final t = text(key);
    return t == null || t.trim().isEmpty ? _wrong(key, 'given') : t;
  }

  double? number(String key, {double? min, double? max}) {
    final v = switch (values[key]) {
      null => null,
      final num n => n.toDouble(),
      final String s => double.tryParse(s.trim()) ?? _wrong(key, 'a number'),
      _ => _wrong(key, 'a number'),
    };
    if (v == null) return null;
    if (!v.isFinite || (min != null && v < min) || (max != null && v > max)) {
      _wrong(key, max == null ? 'at least ${_short(min!)}' : 'between ${_short(min ?? 0)} and ${_short(max)}');
    }
    return v;
  }

  int? integer(String key) {
    final v = number(key);
    if (v == null) return null;
    return v == v.roundToDouble() ? v.round() : _wrong(key, 'a whole number');
  }

  int integerOf(String key) => integer(key) ?? _wrong(key, 'given');

  bool? flag(String key) => switch (values[key]) {
    null => null,
    final bool b => b,
    'true' => true,
    'false' => false,
    _ => _wrong(key, 'true or false'),
  };

  List<ToolArgs> objects(String key) {
    final v = values[key];
    if (v == null) return const [];
    if (v is! List) _wrong(key, 'a list');
    return [
      for (final (i, x) in v.indexed)
        if (x is Map) ToolArgs(x.cast<String, Object?>(), '$where$key[$i].') else _wrong('$key[$i]', 'an object'),
    ];
  }

  List<int> integers(String key) => [
    for (final (i, x) in _list(key).indexed) ToolArgs({'$key[$i]': x}, where).integerOf('$key[$i]'),
  ];

  List<String> texts(String key) => [
    for (final (i, x) in _list(key).indexed) ToolArgs({'$key[$i]': x}, where).textOf('$key[$i]'),
  ];

  List<Object?> _list(String key) => switch (values[key]) {
    null => const [],
    final List<Object?> l => l,
    _ => _wrong(key, 'a list'),
  };

  static String _short(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';
}
