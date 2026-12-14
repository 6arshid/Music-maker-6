import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';
import 'buttons.dart';
import 'icon.dart';

/// Opens [builder] as a modal sheet with a short fade (no scale bounce).
Future<T?> showMm6Dialog<T>(BuildContext context, WidgetBuilder builder) {
  final c = context.colors;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'dismiss',
    barrierColor: c.bg.withValues(alpha: 0.72),
    transitionDuration: Motion.normal,
    pageBuilder: (ctx, _, _) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Motion.curve),
      child: child,
    ),
  );
}

/// Dialog frame: surface, 6 px radius, hairline, editorial title row.
class Mm6Dialog extends StatelessWidget {
  const Mm6Dialog({super.key, required this.title, required this.child, this.width = 560, this.closeLabel = 'Close'});

  final String title;
  final Widget child;
  final double width;
  final String closeLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop()},
      child: Center(
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            width: width,
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height - 64),
            decoration: BoxDecoration(
              color: c.surface1,
              borderRadius: Radii.panelBr,
              border: Border.all(color: c.hairline),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 40,
                  padding: const EdgeInsetsDirectional.only(start: Sp.x4, end: Sp.x2),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.hairline)),
                  ),
                  child: Row(
                    children: [
                      Container(width: 8, height: 8, color: c.accent),
                      const SizedBox(width: Sp.x3),
                      Expanded(
                        child: Text(
                          t.isPersian ? title : title.toUpperCase(),
                          style: t.label.copyWith(color: c.text2, fontSize: 12),
                        ),
                      ),
                      Mm6Button(
                        icon: Mm6Icons.close,
                        semanticLabel: closeLabel,
                        hint: closeLabel,
                        iconSize: 14,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ],
                  ),
                ),
                Flexible(child: SingleChildScrollView(child: child)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Text link: accent text, underline on hover.
class Mm6Link extends StatefulWidget {
  const Mm6Link({super.key, required this.text, required this.onTap, this.style});
  final String text;
  final VoidCallback onTap;
  final TextStyle? style;

  @override
  State<Mm6Link> createState() => _Mm6LinkState();
}

class _Mm6LinkState extends State<Mm6Link> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final base = widget.style ?? context.type.body;
    return Semantics(
      link: true,
      label: widget.text,
      excludeSemantics: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
        child: GestureDetector(
          onTap: widget.onTap,
          child: Text(
            widget.text,
            style: base.copyWith(
              color: c.accentText,
              decoration: _hover || _focus ? TextDecoration.underline : TextDecoration.none,
              decorationColor: c.accentText,
            ),
          ),
        ),
      ),
    );
  }
}
