import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/fs.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../engine/engine_api.dart';
import '../../l10n/app_localizations.dart';
import '../../model/media.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../services/import/draft.dart';
import '../../services/import/foreign_project.dart';
import '../automation/target_name.dart';
import '../plugins/plugin_library.dart';
import 'document.dart';

typedef ForeignReader = Future<ForeignProject> Function(String path, {required String mediaDir});

/// Reads projects of other programs; a provider so tests can do without
/// the worker isolate.
final foreignReaderProvider = Provider<ForeignReader>((ref) => readForeignProject);

/// The same for FL Studio presets.
final presetReaderProvider = Provider<Future<DraftSong> Function(String path)>((ref) => readForeignPreset);

/// What came of a project of another program. [missing]: sound files it
/// uses that are not here.
typedef ImportReport = ({ForeignProgram program, List<Remark> remarks, List<String> missing});

/// Opens the project [path] of another program as a new, unsaved project.
/// Throws [ForeignProjectException].
Future<ImportReport> importForeignProject(WidgetRef ref, L10n l, String path) async {
  final settings = ref.read(settingsProvider);
  final engine = ref.read(engineApiProvider);
  final find = pluginMatcher(ref.read(pluginLibraryProvider).plugins);
  late ImportReport report;
  await ref.read(documentProvider.notifier).import(p.basenameWithoutExtension(path), () async {
    final (:program, song: draft, :seconds) = await ref.read(foreignReaderProvider)(
      path,
      mediaDir: ref.read(appDirsProvider).media,
    );
    for (final id in draft.unmeasured.difference(seconds.keys.toSet())) {
      final file = id.startsWith('file:') ? id.substring(5) : null;
      if (file == null || !fs.file(file).existsSync()) continue;
      try {
        seconds[id] = (await engine.loadSample(file)).durationSecs;
      } on Object {
        // It does not play either; the length it probably has will do.
      }
    }
    draft.fit(seconds);
    final made = draft.finish(names: _draftNames(l, settings), find: find);
    report = (program: program, remarks: draft.remarks.toList(), missing: _missingIn(made.project));
    return made;
  });
  return report;
}

DraftNames _draftNames(L10n l, AppSettings settings) => DraftNames(
  pattern: (n) => settings.uiDigits(l.patternName(n)),
  track: (n) => settings.uiDigits(l.trackName(n)),
  parameter: (project, target) => targetName(l, settings, project, target),
);

List<String> _missingIn(Project project) => [
  for (final file in project.mediaFiles.keys)
    if (!fs.file(file).existsSync()) file,
];

/// What a preset added to the project.
typedef PresetReport = ({
  /// The new channels.
  List<({int id, String name})> channels,

  /// How many effects there are now on [insert], and how many found no
  /// free slot.
  int effects,
  int insert,
  int noRoom,
  List<Remark> remarks,
  List<String> missing,
});

/// Adds the FL Studio preset [path] to the open project, as one undo step:
/// an instrument becomes a channel after channel [after], effects go into
/// the free slots of [insert]. Throws [ForeignProjectException].
Future<PresetReport> importForeignPreset(WidgetRef ref, L10n l, String path, {required int insert, int? after}) async {
  final settings = ref.read(settingsProvider);
  final find = pluginMatcher(ref.read(pluginLibraryProvider).plugins);
  final draft = await ref.read(presetReaderProvider)(path);
  final made = draft.finish(names: _draftNames(l, settings), find: find).project;
  final from = made.mixer[masterInsert];
  final effects = [for (final fx in from.slots) ?fx];
  final added = ref
      .read(projectProvider.notifier)
      .addPreset(
        l.histAddPreset,
        channels: [
          // Those without a colour of their own go on with the colours here.
          for (final (i, ch) in made.channels.indexed) ch.copyWith(color: draft.channels[i].color < 0 ? -1 : ch.color),
        ],
        effects: effects,
        insert: insert,
        levels: from.copyWith(name: draft.master.name),
        after: after,
      );
  return (
    channels: [for (final (i, id) in added.channels.indexed) (id: id, name: made.channels[i].name)],
    effects: added.effects,
    insert: insert,
    noRoom: effects.length - added.effects,
    remarks: draft.remarks.toList(),
    missing: _missingIn(made),
  );
}

/// Finds a plugin of a song among those that are [installed]: by its id, or
/// else by its name or file, in any form.
PluginUse? Function(DraftPlugin) pluginMatcher(List<InstalledPlugin> installed) {
  final byId = {for (final x in installed) '${x.ref.format}:${x.ref.id.toUpperCase()}': x};
  final byName = <String, List<InstalledPlugin>>{};
  for (final x in installed) {
    for (final key in {_plain(x.name), _plain(p.basenameWithoutExtension(x.ref.path))}) {
      if (key.isNotEmpty) (byName[key] ??= []).add(x);
    }
  }
  return (plugin) {
    if (plugin.id.isNotEmpty) {
      if (byId['${plugin.format}:${plugin.id.toUpperCase()}'] case final found?) return found.toUse();
    }
    final file = plugin.path.split(RegExp(r'[\\/]')).last;
    for (final key in {_plain(plugin.name), _plain(p.basenameWithoutExtension(file))}) {
      final found = byName[key];
      if (found == null) continue;
      return (found.where((x) => x.ref.format == plugin.format).firstOrNull ?? found.first).toUse();
    }
    return null;
  };
}

/// A plugin's name without what programs and file names add to it.
String _plain(String name) => name
    .toLowerCase()
    .replaceFirst(RegExp(r'^(vst3?i?|clapi?|au):\s*'), '')
    .replaceAll(RegExp(r'\([^)]*\)'), '')
    .replaceAll(RegExp(r'[\s_-]*(x64|x86_64|64[\s-]?bit|vst3|vst2|vst)$'), '')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// Tells what is different in a song that came from another program.
Future<void> showImportReport(BuildContext context, String name, ImportReport report) {
  final l = L10n.of(context);
  return showMm6Dialog<void>(
    context,
    (_) => _ImportReportDialog(
      title: l.importTitle(report.program.title),
      intro: l.importIntro(name),
      remarks: report.remarks,
    ),
  );
}

/// The same for a preset: [intro] says what came of it.
Future<void> showPresetReport(BuildContext context, String intro, List<Remark> remarks) => showMm6Dialog<void>(
  context,
  (_) => _ImportReportDialog(title: L10n.of(context).presetTitle, intro: intro, remarks: remarks),
);

class _ImportReportDialog extends ConsumerWidget {
  const _ImportReportDialog({required this.title, required this.intro, required this.remarks});

  final String title;
  final String intro;
  final List<Remark> remarks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    List<Remark> of(RemarkKind kind) => [
      for (final r in remarks)
        if (r.kind == kind) r,
    ];
    (String, String) text(RemarkKind kind) => switch (kind) {
      RemarkKind.missingPlugin => (l.importMissingPlugin, l.importMissingPluginText),
      RemarkKind.freshPlugin => (l.importFreshPlugin, l.importFreshPluginText),
      RemarkKind.replaced => (l.importReplaced, l.importReplacedText),
      RemarkKind.sound => (l.importSound, l.importSoundText),
      RemarkKind.dropped => (l.importDropped, l.importDroppedText),
      RemarkKind.automation => (l.importAutomation, l.importAutomationText),
      RemarkKind.signature => (l.importSignature, l.importSignatureText),
      RemarkKind.silent => (l.importSilent, l.importSilentText),
      RemarkKind.session => (l.importSession, l.importSessionText),
      RemarkKind.sessionLeft => (l.importSession, l.importSessionLeftText(s.uiDigits(of(kind).first.name))),
      RemarkKind.merged => (
        l.importMerged,
        l.importMergedText(s.uiDigits(of(kind).first.name), s.uiDigits('${mixerInsertCount - 1}')),
      ),
    };
    const order = [
      RemarkKind.missingPlugin,
      RemarkKind.freshPlugin,
      RemarkKind.replaced,
      RemarkKind.sound,
      RemarkKind.dropped,
      RemarkKind.silent,
      RemarkKind.automation,
      RemarkKind.signature,
      RemarkKind.session,
      RemarkKind.sessionLeft,
      RemarkKind.merged,
    ];
    // These are one sentence each.
    const single = {RemarkKind.session, RemarkKind.sessionLeft, RemarkKind.merged};
    return Mm6Dialog(
      title: title,
      closeLabel: l.dialogOk,
      width: 600,
      bottom: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Mm6Button(
            label: l.dialogOk,
            primary: true,
            tone: Mm6ButtonTone.accent,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(intro, style: t.body.copyWith(color: c.text1)),
            for (final kind in order)
              if (of(kind) case final list when list.isNotEmpty) ...[
                const SizedBox(height: Sp.x5),
                Text(text(kind).$1, style: t.title.copyWith(color: c.text1)),
                const SizedBox(height: Sp.x1),
                Text(text(kind).$2, style: t.xs.copyWith(color: c.text2)),
                if (!single.contains(kind)) ...[
                  const SizedBox(height: Sp.x2),
                  _Names([
                    for (final r in list)
                      (r.name, kind == RemarkKind.sound ? builtinSoundName(l, 'builtin:${r.by}') ?? r.by : r.by),
                  ]),
                ],
              ],
          ],
        ),
      ),
    );
  }
}

/// What it was, and what it is now.
class _Names extends StatelessWidget {
  const _Names(this.rows);

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    Widget cell(String text, Color color) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: t.sm.copyWith(color: color),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: Sp.x1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (name, by) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(flex: 3, child: cell(name, c.text1)),
                    if (by.isNotEmpty) ...[const SizedBox(width: Sp.x3), Expanded(flex: 2, child: cell(by, c.text2))],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
