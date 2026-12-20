import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../../model/instrument.dart';
import '../../model/preset_library.dart';
import '../../design/dropdown.dart';

String presetCategoryName(L10n l, PresetCategory c) => switch (c) {
  PresetCategory.bass => l.presetCatBass,
  PresetCategory.lead => l.presetCatLead,
  PresetCategory.pad => l.presetCatPad,
  PresetCategory.keys => l.presetCatKeys,
  PresetCategory.pluck => l.presetCatPluck,
  PresetCategory.brass => l.presetCatBrass,
  PresetCategory.strings => l.presetCatStrings,
  PresetCategory.bells => l.presetCatBells,
  PresetCategory.organ => l.presetCatOrganMenu,
  PresetCategory.arp => l.presetCatArp,
  PresetCategory.percussion => l.presetCatPercussion,
  PresetCategory.fx => l.presetCatFx,
};

/// The factory library of one synth as a blank patch plus one submenu per
/// family.
List<Mm6MenuEntry> presetMenuEntries(
  BuildContext context, {
  required bool orbit,
  required void Function(SynthPreset p) onPick,
  String? current,
}) {
  final l = L10n.of(context);
  final init = (orbit ? orbitPresets : trioPresets).first;
  return [
    Mm6MenuEntry(label: l.presetInit, checked: current == init.name, onSelected: () => onPick(init)),
    for (final MapEntry(key: cat, value: list) in byCategory(orbit ? orbitLibrary : trioLibrary).entries)
      Mm6MenuEntry(
        label: '${presetCategoryName(l, cat)}  ${list.length}',
        checked: current != null && list.any((p) => p.name == current),
        children: [
          for (final p in list)
            Mm6MenuEntry(label: p.name, checked: p.name == current, onSelected: () => onPick(p.preset)),
        ],
      ),
  ];
}
