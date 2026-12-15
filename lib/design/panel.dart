import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../core/digits.dart';
import '../core/theme/theme.dart';
import 'buttons.dart';
import 'icon.dart';

/// Editorial panel header: "01 — CHANNEL RACK", followed by actions.
class PanelHeader extends StatelessWidget {
  const PanelHeader({
    super.key,
    required this.number,
    required this.title,
    this.actions = const [],
    this.leading,
    this.onDoubleTap,
    this.dragHandle = false,
  });

  final int number;
  final String title;
  final List<Widget> actions;
  final Widget? leading;
  final VoidCallback? onDoubleTap;
  final bool dragHandle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final lang = Localizations.localeOf(context).languageCode;
    final num = Digits.localize(NumberFormat('00').format(number), lang);
    final label = t.isPersian ? title : title.toUpperCase();
    return GestureDetector(
      onDoubleTap: onDoubleTap,
      child: Container(
        height: 30,
        padding: const EdgeInsetsDirectional.only(start: Sp.x3, end: Sp.x1),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.hairline)),
        ),
        child: Row(
          children: [
            if (dragHandle) ...[Mm6Icon(Mm6Icons.grip, size: 14, color: c.text3), const SizedBox(width: Sp.x1)],
            Text(
              num,
              style: t.mono(11, weight: FontWeight.w600).copyWith(color: c.accentText),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
              child: Text('—', style: t.label.copyWith(color: c.text3)),
            ),
            // Takes all the room there is, so the actions sit at the edge.
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      label,
                      style: t.label.copyWith(color: c.text2),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                  if (leading != null) ...[const SizedBox(width: Sp.x3), leading!],
                ],
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

/// Small borderless icon action used in panel headers.
class HeaderAction extends StatelessWidget {
  const HeaderAction({super.key, required this.icon, required this.label, required this.onPressed});

  final Mm6Icons icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 2),
    child: Mm6Button(
      icon: icon,
      onPressed: onPressed,
      hint: label,
      semanticLabel: label,
      height: 22,
      minWidth: 22,
      iconSize: 14,
    ),
  );
}

/// A panel: surface, 6 px corners, hairline border, editorial header.
class Mm6Panel extends StatelessWidget {
  const Mm6Panel({super.key, required this.header, required this.child, this.highlighted = false});

  final Widget header;
  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surface1,
        borderRadius: Radii.panelBr,
        border: Border.all(color: highlighted ? c.accent : c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Plain horizontal hairline.
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.vertical = false});
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final c = context.colors.hairline;
    return vertical ? Container(width: 1, color: c) : Container(height: 1, color: c);
  }
}
