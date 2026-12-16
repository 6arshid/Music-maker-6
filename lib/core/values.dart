import 'package:flutter/foundation.dart';

/// A list that equals another one with the same items. A widget that watches
/// a part of the project gets such a list: a plain one differs after every
/// edit, and the widget would rebuild every time.
@immutable
class Values<T> {
  const Values(this.items);

  final List<T> items;

  @override
  bool operator ==(Object other) => other is Values<T> && listEquals(other.items, items);

  @override
  int get hashCode => Object.hashAll(items);
}
