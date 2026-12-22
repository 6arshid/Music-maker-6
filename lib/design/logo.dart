import 'package:flutter/widgets.dart';

/// The Edner records 6 mark, drawn from assets/branding/logo.png. The same
/// picture makes every application icon (tool/make_icons.py).
class Logo6 extends StatelessWidget {
  const Logo6({super.key, this.size = 28});

  static const asset = 'assets/branding/logo.png';

  final double size;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return Semantics(
      label: 'Edner records 6',
      image: true,
      child: Image.asset(
        asset,
        width: size,
        height: size,
        cacheWidth: (size * dpr).ceil(),
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
      ),
    );
  }
}
