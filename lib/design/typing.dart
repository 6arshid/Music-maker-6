import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether a text field has the keyboard, so that keys type.
bool get isTyping {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  return context.widget is EditableText || context.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// Around a text field: its keys are its own before they are the app's.
/// Space types a space instead of starting the song; Ctrl+Z and Ctrl+Y
/// take back and redo typing instead of the project's steps. Everything
/// the field has no use for (Ctrl+S, F5…) still reaches the app.
class TypingKeys extends StatelessWidget {
  const TypingKeys({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DefaultTextEditingShortcuts(
    child: Shortcuts(
      // Flutter knows only Ctrl+Shift+Z.
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.keyY, control: true): RedoTextIntent(SelectionChangedCause.keyboard),
      },
      child: child,
    ),
  );
}
