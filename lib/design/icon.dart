import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'icons.g.dart';

export 'icons.g.dart';

/// Draws one of our own SVG icons tinted with [color].
class Mm6Icon extends StatelessWidget {
  const Mm6Icon(this.icon, {super.key, this.size = 20, this.color, this.mirrorInRtl = false});

  final Mm6Icons icon;
  final double size;
  final Color? color;

  /// Directional icons (chevrons, undo) flip in RTL shells.
  final bool mirrorInRtl;

  @override
  Widget build(BuildContext context) {
    final c = color ?? DefaultTextStyle.of(context).style.color ?? const Color(0xFF000000);
    Widget w = SvgPicture.asset(
      icon.asset,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(c, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
    if (mirrorInRtl && Directionality.of(context) == TextDirection.rtl) {
      w = Transform.flip(flipX: true, child: w);
    }
    return w;
  }
}

/// Loads every icon into flutter_svg's cache so first paint is instant
/// (and golden tests render icons deterministically).
Future<void> precacheMm6Icons() async {
  await Future.wait([
    for (final icon in Mm6Icons.values)
      () {
        final loader = SvgAssetLoader(icon.asset);
        return svg.cache.putIfAbsent(loader.cacheKey(null), () => loader.loadBytes(null));
      }(),
  ]);
}
