import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../../core/key_combo.dart';
import '../../core/theme/theme.dart';
import '../../l10n/app_localizations.dart';
import '../browser/browser_model.dart' show nameMatches;
import '../settings/settings_dialog.dart' show SettingsSection;

/// What the mouse does in each place, and the keys that cannot be changed.
class MouseList extends StatelessWidget {
  const MouseList({super.key, required this.words});

  /// Shows only what holds all of these (see [searchWords]).
  final List<String> words;

  static List<(String, List<(String, String)>)> _all(L10n l) {
    String with_(String key, String gesture) => l.gestureWith(key, gesture);
    return [
      (
        l.mouseGroupControls,
        [
          (l.gestureDragUpDown, l.mouseChange),
          (l.gestureWheel, l.mouseChange),
          (with_('Shift', l.gestureDrag), l.mouseFine),
          (l.gestureDoubleClick, l.mouseDefault),
          (l.gestureRightClick, l.mouseAutomate),
          (l.gestureArrows, l.keyChange),
          ('Enter', l.keyTypeValue),
          ('Delete', l.keyDefault),
        ],
      ),
      (
        l.mouseGroupEverywhere,
        [
          (l.gestureWheel, l.mouseScroll),
          (with_('Shift', l.gestureWheel), l.mouseScrollSideways),
          (with_('Ctrl', l.gestureWheel), l.mouseZoomTime),
          (with_('Alt', l.gestureWheel), l.mouseZoomRows),
          (l.gestureRuler, l.mouseLocate),
        ],
      ),
      (
        l.panelPianoRoll,
        [
          (l.gestureClick, l.mouseAddNote),
          (l.gestureDragEdge, l.mouseLength),
          (l.gestureRightClick, l.mouseDeleteNotes),
          (with_('Ctrl', l.gestureDrag), l.mouseSelectRegion),
          (with_('Shift', l.gestureClick), l.mouseAddToSelection),
        ],
      ),
      (
        l.panelPlaylist,
        [
          (l.gestureClick, l.mousePlaceClip),
          (l.gestureDragEdges, l.mouseLength),
          (with_('Shift', l.gestureDrag), l.mouseCopyClip),
          (with_('Alt', l.gestureDragEdge), l.mouseStretch),
          (with_('Ctrl', l.gestureDrag), l.mouseSelectRegion),
          (with_('Ctrl', l.gestureClick), l.mouseAddToSelection),
          (l.gestureDoubleClick, l.mouseOpenClip),
          (l.gestureRightClick, l.mouseMenu),
          (l.gestureMiddleDrag, l.mousePan),
          (l.gestureRulerDrag, l.mouseLoopRange),
          ('Enter', l.keyOpenClip),
        ],
      ),
      (
        l.mouseGroupAutomation,
        [
          (l.gestureDoubleClick, l.mousePointAdd),
          (l.gestureDrag, l.mousePointMove),
          ('← →', l.keyPointSelect),
          (with_('Shift', '← →'), l.keyPointMove),
          ('↑ ↓', l.keyPointValue),
          ('Enter', l.keyPointAdd),
        ],
      ),
      (
        l.panelChannelRack,
        [
          (l.gestureClick, l.mouseSteps),
          (l.gestureRightDrag, l.mouseStepsErase),
          (l.gestureLed, l.mouseMute),
          (l.gestureLedRight, l.mouseSolo),
          (l.gestureName, l.mousePlayChannel),
          (l.gestureNameDouble, l.mouseOpenInstrument),
          ('↑ ↓', l.keyRackChannel),
          ('← →', l.keyRackStep),
          ('Enter', l.keyRackToggle),
          (with_('Shift', 'Enter'), l.keySoloLight),
        ],
      ),
      (
        l.panelMixer,
        [
          (l.gestureClick, l.mouseSelectStrip),
          (l.gestureNameDouble, l.mouseRename),
          (l.gestureRoute, l.mouseRoute),
          (l.gestureRouteRight, l.mouseSidechain),
          ('← →', l.keyStrip),
          ('↑ ↓', l.keyStripVolume),
        ],
      ),
      (
        l.panelBrowser,
        [
          (l.gestureClick, l.mouseBrowserPlay),
          (l.gestureDrag, l.mouseBrowserDrag),
          (l.gestureDoubleClick, l.mouseBrowserUse),
          (l.gestureRightClick, l.mouseMenu),
          ('Enter', l.mouseBrowserUse),
          (KeyCombo.keyName(LogicalKeyboardKey.space), l.keyBrowserPlay),
          (l.gestureArrows, l.keyBrowserTree),
        ],
      ),
      (
        l.mouseGroupKeys,
        [
          (l.gestureArrows, l.keyMoveSelection),
          (with_('Shift', '↑ ↓'), l.keyOctave),
          ('Esc', l.keyEscape),
          ('Tab / Shift+Tab', l.keyTab),
          ('Enter', l.keyEnter),
          (l.keyMenuKey, l.keyMenuOpen),
          ('Z – M, Q – P', l.keyPiano),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final groups = [
      for (final (title, rows) in _all(l))
        if ([
              for (final r in rows)
                if (words.isEmpty || nameMatches('$title ${r.$1} ${r.$2}', words)) r,
            ]
            case final some when some.isNotEmpty)
          (title, some),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Sp.x8),
            child: Text(
              l.keysNoMatch,
              textAlign: TextAlign.center,
              style: t.sm.copyWith(color: c.text3),
            ),
          ),
        for (final (i, (title, rows)) in groups.indexed) ...[
          SettingsSection(number: i + 1, title: title),
          for (final (gesture, what) in rows)
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 220,
                      child: Text(gesture, style: t.sm.copyWith(color: c.text2)),
                    ),
                    const SizedBox(width: Sp.x3),
                    Expanded(
                      child: Text(what, style: t.sm.copyWith(color: c.text1)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
