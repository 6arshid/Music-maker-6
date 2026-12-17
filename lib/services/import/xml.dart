/// An element of an XML file.
class XmlNode {
  XmlNode(this.name, this.attributes, [this.parent]);

  final String name;
  final Map<String, String> attributes;
  final XmlNode? parent;
  final List<XmlNode> children = [];
  StringBuffer? _text;

  /// The text directly inside, without the space around it.
  String get text => _text?.toString().trim() ?? '';

  String? operator [](String attribute) => attributes[attribute];

  /// The first child named [name].
  XmlNode? child(String name) {
    for (final c in children) {
      if (c.name == name) return c;
    }
    return null;
  }

  Iterable<XmlNode> all(String name) => children.where((c) => c.name == name);

  /// The element at [path] (`Mixer/Volume/Manual`).
  XmlNode? at(String path) {
    XmlNode? here = this;
    for (final part in path.split('/')) {
      here = here?.child(part);
    }
    return here;
  }

  /// Every element below this one, in the order of the file.
  Iterable<XmlNode> get descendants sync* {
    final stack = [...children.reversed];
    while (stack.isNotEmpty) {
      final x = stack.removeLast();
      yield x;
      stack.addAll(x.children.reversed);
    }
  }
}

/// A small XML reader for the project files of other programs: elements,
/// attributes and text. It knows no document types, so a file cannot make
/// it read others or grow without end.
XmlNode parseXml(String s) {
  final root = XmlNode('', const {});
  var here = root;
  var i = 0;
  Never fail(String why) => throw FormatException('XML: $why', null, i);

  void addText(String raw) {
    if (raw.trim().isEmpty || here == root) return;
    (here._text ??= StringBuffer()).write(_unescape(raw));
  }

  int find(String what, int from) {
    final k = s.indexOf(what, from);
    return k < 0 ? fail('it ends too early') : k;
  }

  while (i < s.length) {
    final open = s.indexOf('<', i);
    if (open < 0) break;
    if (open > i) addText(s.substring(i, open));
    i = open + 1;
    if (s.startsWith('!--', i)) {
      i = find('-->', i) + 3;
    } else if (s.startsWith('![CDATA[', i)) {
      final end = find(']]>', i);
      if (here != root) (here._text ??= StringBuffer()).write(s.substring(i + 8, end));
      i = end + 3;
    } else if (s.startsWith('?', i)) {
      i = find('?>', i) + 2;
    } else if (s.startsWith('!', i)) {
      // A document type, which may have a part in brackets.
      final end = find('>', i);
      final bracket = s.indexOf('[', i);
      i = bracket >= 0 && bracket < end ? find('>', find(']', bracket)) + 1 : end + 1;
    } else if (s.startsWith('/', i)) {
      final end = find('>', i);
      final name = s.substring(i + 1, end).trim();
      if (here.name != name || here.parent == null) fail('</$name> closes <${here.name}>');
      here = here.parent!;
      i = end + 1;
    } else {
      final start = i;
      while (i < s.length && !_endsName(s.codeUnitAt(i))) {
        i++;
      }
      final node = XmlNode(s.substring(start, i), {}, here);
      if (node.name.isEmpty) fail('a name is missing');
      while (true) {
        while (i < s.length && s.codeUnitAt(i) <= 0x20) {
          i++;
        }
        if (i >= s.length) fail('it ends too early');
        final c = s.codeUnitAt(i);
        if (c == 0x3E || c == 0x2F) break;
        final from = i;
        while (i < s.length && s.codeUnitAt(i) != 0x3D && s.codeUnitAt(i) != 0x3E) {
          i++;
        }
        if (i >= s.length || s.codeUnitAt(i) != 0x3D) fail('an attribute has no value');
        final key = s.substring(from, i).trim();
        i++;
        while (i < s.length && s.codeUnitAt(i) <= 0x20) {
          i++;
        }
        if (i >= s.length) fail('it ends too early');
        final quote = s[i];
        if (quote != '"' && quote != "'") fail('an attribute has no quotes');
        final end = find(quote, i + 1);
        node.attributes[key] = _unescape(s.substring(i + 1, end));
        i = end + 1;
      }
      here.children.add(node);
      if (s.codeUnitAt(i) == 0x2F) {
        i = find('>', i) + 1;
      } else {
        here = node;
        i++;
      }
    }
  }
  if (here != root) fail('<${here.name}> is not closed');
  if (root.children.isEmpty) fail('there is nothing in it');
  return root.children.first;
}

bool _endsName(int c) => c <= 0x20 || c == 0x2F || c == 0x3E;

final _entity = RegExp('&(#x[0-9a-fA-F]+|#[0-9]+|[a-z]+);');

String _unescape(String s) => !s.contains('&')
    ? s
    : s.replaceAllMapped(_entity, (m) {
        final e = m[1]!;
        if (e.startsWith('#')) {
          final code = e.startsWith('#x') ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
          return code == null || code > 0x10FFFF || (code >= 0xD800 && code < 0xE000)
              ? m[0]!
              : String.fromCharCode(code);
        }
        return switch (e) {
          'amp' => '&',
          'lt' => '<',
          'gt' => '>',
          'quot' => '"',
          'apos' => "'",
          _ => m[0]!,
        };
      });
