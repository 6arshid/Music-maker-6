import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/background.dart';
import '../../core/error_log.dart';
import '../../core/fs.dart';
import '../../core/notice.dart';
import '../../core/os.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project_notifier.dart';
import '../../services/download.dart';
import '../../services/file_dialogs.dart';
import '../../services/import/bundle.dart';
import '../../services/import/draft.dart' show RemarkKind;
import '../../services/import/foreign_project.dart';
import '../../services/midi_file.dart';
import '../../services/phone_link.dart';
import '../../services/project_file.dart';
import '../channel_rack/rack_state.dart';
import '../mixer/mixer_state.dart';
import '../playlist/playlist_state.dart';
import '../plugins/plugin_install.dart';
import '../plugins/plugin_library.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/shortcuts_state.dart';
import '../transport/transport_state.dart';
import '../workspace/workspace_state.dart';
import '../about/about_dialog.dart' show packageInfoProvider;
import '../../services/export/dawproject_writer.dart';
import 'bring_over.dart';
import 'document.dart';
import 'export_dialog.dart';
import 'midi_exchange.dart';
import 'project_import.dart';
import 'templates.dart';
import 'versions.dart';

enum _Unsaved { save, discard, cancel }

/// The File menu's commands: they ask (unsaved changes, where to save),
/// report errors and leave the work to [DocumentNotifier].
class ProjectActions {
  ProjectActions(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  L10n get _l => L10n.of(context);
  DocumentNotifier get _doc => ref.read(documentProvider.notifier);
  AppNotice get _notice => ref.read(appNoticeProvider.notifier);
  bool get _busy => ref.read(documentProvider).busy;
  String _digits(String s) => ref.read(settingsProvider).uiDigits(s);

  FileKind get _projectKind => FileKind(_l.fileKindProject, projectExtensions);

  /// The open project's name for messages and titles.
  String get documentName => ref.read(documentProvider).name ?? _l.docUntitled;

  /// Where file dialogs for projects start.
  String get projectFolder {
    final path = ref.read(documentProvider).path;
    if (path != null) return p.dirname(path);
    final recent = ref.read(recentProjectsProvider);
    if (recent.isNotEmpty) return p.dirname(recent.first);
    final dir = ref.read(appDirsProvider).projects;
    try {
      fs.directory(dir).createSync(recursive: true);
    } on FileSystemException {
      // The dialog falls back to its own default.
    }
    return dir;
  }

  /// Asks what to do with unsaved changes; true when it is fine to replace
  /// or close the project.
  Future<bool> confirmDiscard() async {
    if (!ref.read(documentProvider).dirty) return true;
    final choice = await showChoiceDialog<_Unsaved>(
      context,
      title: _l.docUnsavedTitle,
      message: _l.docUnsavedMessage(documentName),
      closeLabel: _l.dialogCancel,
      choices: [
        Choice(_Unsaved.discard, _l.docDontSave, leading: true),
        Choice(_Unsaved.cancel, _l.dialogCancel),
        Choice(_Unsaved.save, _l.docSave, primary: true),
      ],
    );
    if (!context.mounted) return false;
    return switch (choice) {
      _Unsaved.save => save(),
      _Unsaved.discard => true,
      _ => false,
    };
  }

  Future<void> newProject() => newFromTemplate(BuiltinTemplate.basic);

  Future<void> newFromTemplate(BuiltinTemplate t) async {
    if (_busy || !await confirmDiscard() || !context.mounted) return;
    final start = builtinTemplate(t, _l);
    _doc.load(start.project, start.song);
  }

  /// Opens the sample song as a new project, with its arrangement in view.
  /// True when it opened.
  Future<bool> openSampleSong() async {
    if (_busy || !await confirmDiscard() || !context.mounted) return false;
    final start = builtinTemplate(BuiltinTemplate.song, _l);
    _doc.load(start.project, start.song);
    ref.read(workspaceProvider.notifier).show(PanelId.playlist);
    final a = start.project.arrangement;
    ref.read(playlistProvider.notifier).fit(a.end, a.tracks.length);
    _notice.show(_l.songOpened(ref.read(shortcutsProvider).label(AppCommand.playStop) ?? _l.transportPlay));
    return true;
  }

  Future<void> newFromTemplateFile(String path) async {
    if (_busy || !await confirmDiscard() || !context.mounted) return;
    try {
      final opened = await runWithProgress(context, _l.docOpening, () => _doc.openTemplate(path));
      if (opened.missing.isNotEmpty && context.mounted) await showMissingFiles(context, opened.missing);
    } on ProjectFileException catch (e) {
      if (context.mounted) await _fileError(e, path, opening: true);
    }
  }

  /// Opens [path], or asks for a file. Projects of other programs, also
  /// those in a ZIP file, become new ones; presets, scores and MIDI files
  /// are added to the open project.
  Future<void> open([String? path]) async {
    if (_busy) return;
    final target =
        path ??
        await ref.read(openFileDialogProvider)(
          FileKind(_l.fileKindProjects, openableExtensions),
          initialDirectory: projectFolder,
        );
    if (target == null || !context.mounted) return;
    if (ClosedProgram.of(target) case final program?) return _bringOver(program, target);
    if (hasExtension(target, presetExtensions)) return importPreset(target);
    if (hasExtension(target, const [...scoreExtensions, ...midiExtensions])) return importMidi(target);
    final zip = hasExtension(target, const ['zip']);
    final program = ForeignProgram.inside(target);
    if (zip && program == null) return _openArchive(target);
    if (!await confirmDiscard() || !context.mounted) return;
    if (program != null) return _import(target, program);
    try {
      final opened = await runWithProgress(context, _l.docOpening, () => _doc.open(target));
      _notice.show(_l.docOpened(p.basenameWithoutExtension(target)));
      if (opened.missing.isNotEmpty && context.mounted) await showMissingFiles(context, opened.missing);
    } on ProjectFileException catch (e) {
      if (e.error == ProjectFileError.notFound) ref.read(recentProjectsProvider.notifier).remove(target);
      if (context.mounted) await _fileError(e, target, opening: true);
    }
  }

  /// A ZIP file without a project: it may still hold plugins.
  Future<void> _openArchive(String path) async {
    final plugins = projectInZip(path, (name) => hasExtension(name, const ['clap', 'vst3', 'dll'])) != null;
    if (plugins && ref.read(pluginLibraryProvider).supported) return installPlugins(context, ref, [path]);
    await showMessageDialog(
      context,
      title: _l.docOpenFailed,
      message: fs.file(path).existsSync() ? _l.importErrEmptyZip(p.basename(path)) : _l.docErrNotFound(path),
      okLabel: _l.dialogOk,
    );
  }

  /// A project nobody else can read: tells how its song gets here all the
  /// same, and opens what comes of that.
  Future<void> _bringOver(ClosedProgram program, String path) async {
    final go = await showBringOver(context, program, name: p.basename(path));
    if (go && context.mounted) await open();
  }

  Future<void> _import(String path, ForeignProgram from) async {
    final l = _l;
    final name = p.basenameWithoutExtension(path);
    final ImportReport report;
    try {
      report = await runWithProgress(context, l.docOpening, () => importForeignProject(ref, l, path));
    } on ForeignProjectException catch (e) {
      if (e.error == ForeignProjectError.unreadable) ref.read(errorLogProvider).write(e, null, doing: 'import');
      if (!context.mounted) return;
      final program = from.title;
      return showMessageDialog(
        context,
        title: l.docOpenFailed,
        message: switch (e.error) {
          ForeignProjectError.notFound => l.docErrNotFound(path),
          ForeignProjectError.unreadable => l.importErrUnreadable(p.basename(path), program),
          ForeignProjectError.locked => l.importErrLocked(p.basename(path), program),
        },
        okLabel: l.dialogOk,
      );
    }
    if (!context.mounted) return;
    final a = ref.read(projectProvider).arrangement;
    if (a.clips.isNotEmpty) {
      ref.read(workspaceProvider.notifier).show(PanelId.playlist);
      ref.read(playlistProvider.notifier).fit(a.end, a.tracks.length);
    }
    _notice.show(l.importDone(name, report.program.title));
    if (report.remarks.isNotEmpty && context.mounted) await showImportReport(context, name, report);
    if (report.missing.isNotEmpty && context.mounted) await showMissingFiles(context, report.missing);
  }

  /// Saves to the document's file, or asks for one. True when saved.
  Future<bool> save() async {
    final path = ref.read(documentProvider).path;
    return path == null ? saveAs() : _saveTo(path);
  }

  Future<bool> saveAs() async {
    if (_busy) return false;
    final picked = onMobile || onWeb
        ? await _askName()
        : await ref.read(saveFileDialogProvider)(
            _projectKind,
            initialDirectory: projectFolder,
            suggestedName: '$documentName.$projectExtension',
          );
    if (picked == null || !context.mounted) return false;
    final path = withExtension(picked, projectExtensions);
    // The dialog asked about replacing the name as typed, not this one.
    if (path != picked && fs.file(path).existsSync() && !await _confirmReplace(path)) return false;
    if (!context.mounted) return false;
    return _saveTo(path);
  }

  /// Phones and web pages have no dialog for saving: songs have a name, not
  /// a place.
  Future<String?> _askName() async {
    final name = await showTextInputDialog(
      context,
      title: _l.phoneSaveName,
      initial: documentName,
      okLabel: _l.docSave,
      cancelLabel: _l.dialogCancel,
    );
    final safe = safeFileName(name ?? '');
    return safe.isEmpty ? null : p.join(ref.read(appDirsProvider).projects, safe);
  }

  Future<bool> _saveTo(String path) async {
    if (_busy) return false;
    try {
      final saved = await runWithProgress(context, _l.docSaving, () => _doc.saveTo(path));
      unawaited(ref.read(versionKeeperProvider).keep(VersionKind.saved));
      final name = p.basenameWithoutExtension(path);
      if (saved.silentPlugins.isNotEmpty) {
        _notice.warn(_l.docSavedPlugins(name, saved.silentPlugins.join(', ')));
      } else if (saved.missing.isEmpty) {
        _notice.show(_l.docSaved(name));
      } else {
        _notice.warn(_l.docSavedMissing(name, _digits('${saved.missing.length}')));
      }
      return true;
    } on ProjectFileException catch (e) {
      if (context.mounted) await _fileError(e, path, opening: false);
      return false;
    }
  }

  /// In a web page: saves the project and puts a copy of its file (sounds
  /// inside) in the browser's downloads, to keep outside the browser.
  Future<void> downloadProject() async {
    if (!await save() || !context.mounted) return;
    final path = ref.read(documentProvider).path;
    if (path != null) await downloadFile(path);
  }

  /// Time Travel: makes an old version the open project, as one undo
  /// step. The versions after it stay.
  void restoreVersion(VersionContent v) {
    ref.read(versionPreviewProvider).end();
    ref.read(projectProvider.notifier).edit(_l.histRestoreVersion, (_) => v.project);
    ref.read(transportProvider.notifier).applySong(v.song);
    unawaited(ref.read(versionKeeperProvider).keep(VersionKind.restored));
    _notice.show(_l.versionRestored);
  }

  /// Saves an old version as a project file of its own; the open project
  /// stays as it is.
  Future<bool> saveVersionAs(VersionContent v) async {
    if (_busy) return false;
    final picked = onMobile || onWeb
        ? await _askName()
        : await ref.read(saveFileDialogProvider)(
            _projectKind,
            initialDirectory: projectFolder,
            suggestedName: '$documentName ${_l.versionSuffix}.$projectExtension',
          );
    if (picked == null || !context.mounted) return false;
    final path = withExtension(picked, projectExtensions);
    if (path != picked && fs.file(path).existsSync() && !await _confirmReplace(path)) return false;
    if (!context.mounted) return false;
    try {
      await runWithProgress(
        context,
        _l.docSaving,
        () => ref.read(projectSaverProvider)(
          path,
          v.project,
          v.song,
          app: ref.read(packageInfoProvider).value?.version ?? '',
        ),
      );
      ref.read(recentProjectsProvider.notifier).add(path);
      _notice.show(_l.docSaved(p.basenameWithoutExtension(path)));
      return true;
    } on ProjectFileException catch (e) {
      if (context.mounted) await _fileError(e, path, opening: false);
      return false;
    }
  }

  /// File › Export for other programs: a DAWproject file that Bitwig
  /// Studio, Studio One, Cubase and others open.
  Future<void> exportDawProject() async {
    if (_busy) return;
    final l = _l;
    final picked = onMobile || onWeb
        ? await _askName()
        : await ref.read(saveFileDialogProvider)(
            const FileKind('DAWproject', ['dawproject']),
            initialDirectory: ref.read(appDirsProvider).exports,
            suggestedName: '$documentName.dawproject',
          );
    if (picked == null || !context.mounted) return;
    final path = withExtension(picked, const ['dawproject']);
    // Plugins are not part of DAWproject: their settings are not needed.
    final project = ref.read(projectProvider);
    final song = ref.read(transportProvider.notifier).song;
    final title = documentName;
    final app = ref.read(packageInfoProvider).value?.version ?? '';
    if (!context.mounted) return;
    final DawExportReport report;
    try {
      report = await runWithProgress(
        context,
        l.dawExporting,
        () => inBackground(() => writeDawProject(path, project, song, title: title, app: app)),
      );
    } on Object catch (e) {
      if (context.mounted) {
        await showMessageDialog(context, title: l.dawExportFailed, message: '$e', okLabel: l.dialogOk);
      }
      return;
    }
    if (onWeb) unawaited(downloadFile(path));
    if (!context.mounted) return;
    final lines = <String>[
      for (final n in report.notes.toSet())
        switch (n.split(':').first) {
          'instruments' => l.dawNoteInstruments,
          'effects' => l.dawNoteEffects,
          'automation' => l.dawNoteAutomation,
          'pattern' => l.dawNotePattern,
          'builtin' => l.dawNoteBuiltin(n.substring(8)),
          'pitch' => l.dawNotePitch(n.substring(6)),
          'gain' => l.dawNoteGain(n.substring(5)),
          _ => n,
        },
      if (report.missing.isNotEmpty) l.dawNoteMissing(report.missing.map(p.basename).join(', ')),
    ];
    await showMessageDialog(
      context,
      title: l.dawExported(p.basename(path)),
      message: [l.dawExportedBody, ...lines.map((x) => '• $x')].join('\n'),
      okLabel: l.dialogOk,
    );
  }

  /// Saves a copy of the project as a user template.
  Future<void> saveAsTemplate() async {
    if (_busy) return;
    final name = await showTextInputDialog(
      context,
      title: _l.tplSaveTitle,
      initial: ref.read(documentProvider).name ?? '',
      okLabel: _l.docSave,
      cancelLabel: _l.dialogCancel,
    );
    final safe = safeFileName(name ?? '');
    if (safe.isEmpty || !context.mounted) return;
    final path = p.join(ref.read(appDirsProvider).templates, '$safe.$projectExtension');
    if (fs.file(path).existsSync() && !await _confirmReplace(path)) return;
    if (!context.mounted) return;
    try {
      await runWithProgress(context, _l.docSaving, () => _doc.saveCopy(path));
      ref.read(userTemplatesProvider.notifier).refresh();
      _notice.show(_l.tplSaved(safe));
    } on ProjectFileException catch (e) {
      if (context.mounted) await _fileError(e, path, opening: false);
    }
  }

  /// Adds an FL Studio preset to the project: an instrument as a new
  /// channel, effects on the selected insert of the mixer.
  Future<void> importPreset(String path) async {
    if (_busy) return;
    final l = _l;
    final file = p.basename(path);
    final s = ref.read(settingsProvider);
    final selected = ref.read(rackViewProvider).selected;
    final PresetReport report;
    try {
      report = await runWithProgress(
        context,
        l.docOpening,
        () => importForeignPreset(
          ref,
          l,
          path,
          insert: ref.read(mixerSelectionProvider),
          after: ref.read(projectProvider).channels.where((x) => selected.contains(x.id)).lastOrNull?.id,
        ),
      );
    } on ForeignProjectException catch (e) {
      if (e.error == ForeignProjectError.unreadable) ref.read(errorLogProvider).write(e, null, doing: 'preset');
      if (!context.mounted) return;
      return showMessageDialog(
        context,
        title: l.presetTitle,
        message: e.error == ForeignProjectError.notFound ? l.docErrNotFound(path) : l.presetErrUnreadable(file),
        okLabel: l.dialogOk,
      );
    }
    if (!context.mounted) return;
    final (:channels, :effects, :insert, :noRoom, :remarks, :missing) = report;
    final where = insertName(l, s, ref.read(projectProvider).mixer[insert], insert);
    final done = [
      if (channels.length == 1) l.presetChannel(channels.single.name),
      if (channels.length > 1) l.presetChannels(s.uiDigits('${channels.length}')),
      if (effects > 0) l.presetEffects(s.uiDigits('$effects'), where),
      if (noRoom > 0) l.presetNoRoom(s.uiDigits('$noRoom'), where),
    ];
    if (channels.isNotEmpty) {
      ref.read(rackViewProvider.notifier).select(channels.last.id);
      ref.read(workspaceProvider.notifier).show(PanelId.channelRack);
    }
    if (effects > 0) ref.read(workspaceProvider.notifier).show(PanelId.mixer);
    if (channels.isEmpty && effects == 0) {
      if (noRoom == 0) done.add(l.presetNothing(file));
      return showPresetReport(context, done.join('\n'), remarks);
    }
    // That the sound is the nearest one here is the rule, and fits in a
    // line; what is missing or left out gets a list.
    const usual = {RemarkKind.replaced, RemarkKind.sound};
    final near = remarks.isNotEmpty && remarks.every((r) => usual.contains(r.kind));
    _notice.show([...done, if (near) l.presetNear].join(' '));
    if (remarks.isNotEmpty && !near) await showPresetReport(context, done.join('\n'), remarks);
    if (missing.isNotEmpty && context.mounted) await showMissingFiles(context, missing);
  }

  // ---- MIDI ---------------------------------------------------------------

  /// Reads a MIDI file or an FL Studio score ([file], or one the user
  /// picks) and adds its parts (one undo step), optionally with its tempo
  /// and time signature.
  Future<void> importMidi([String? file]) async {
    final path =
        file ??
        await ref.read(openFileDialogProvider)(
          FileKind(_l.fileKindMidi, const [...midiExtensions, ...scoreExtensions]),
          initialDirectory: projectFolder,
        );
    if (path == null || !context.mounted) return;
    final name = p.basenameWithoutExtension(path);
    final score = hasExtension(path, scoreExtensions);
    final title = score ? _l.scoreImportTitle : _l.midiImportTitle;
    final MidiSong song;
    try {
      song = score ? await readForeignScore(path) : await decodeMidiInBackground(await fs.file(path).readAsBytes());
    } on Object catch (e) {
      final why = e is MidiFormatException ? e.message : '$e';
      if (context.mounted) {
        await showMessageDialog(
          context,
          title: title,
          message: switch (e) {
            ForeignProjectException(error: ForeignProjectError.notFound) => _l.docErrNotFound(path),
            ForeignProjectException() => _l.scoreErrUnreadable(p.basename(path)),
            _ => _l.midiReadFailed(p.basename(path), why),
          },
          okLabel: _l.dialogOk,
        );
      }
      return;
    }
    if (!context.mounted) return;
    if (song.noteCount == 0) {
      await showMessageDialog(context, title: title, message: _l.midiNoNotes(p.basename(path)), okLabel: _l.dialogOk);
      return;
    }
    final project = ref.read(projectProvider);
    final empty = project.patterns.every((pat) => pat.notes.isEmpty);
    final useTempo = await showMm6Dialog<bool>(
      context,
      (_) => _MidiImportDialog(
        title: title,
        fileName: p.basename(path),
        song: song,
        useTempo: empty && song.tempo != null,
      ),
    );
    if (useTempo == null || !context.mounted) return;
    final s = ref.read(settingsProvider);
    final parts = song.parts.where((x) => x.notes.isNotEmpty).length;
    ref
        .read(projectProvider.notifier)
        .edit(
          score ? _l.histImportScore : _l.histImportMidi,
          (p0) => withMidiSong(
            p0,
            song,
            patternName: name,
            drumsName: _l.midiDrums,
            partName: (n) => s.uiDigits(_l.midiPartName('$n')),
            trackName: (n) => s.uiDigits(_l.trackName(n)),
          ),
        );
    if (useTempo) {
      final tn = ref.read(transportProvider.notifier);
      final now = tn.song;
      final unit = song.beatUnit;
      tn.applySong(
        now.copyWith(
          tempo: song.tempo,
          beatsPerBar: song.beatsPerBar?.clamp(1, 16),
          beatUnit: unit != null && TransportState.allowedBeatUnits.contains(unit) ? unit : null,
        ),
      );
    }
    _notice.show(_l.midiImported(s.uiDigits('$parts'), s.uiDigits('${song.noteCount}'), name));
  }

  /// Writes the whole song or the current pattern as a MIDI file.
  /// File › Export audio.
  Future<void> exportAudio() => showExportDialog(context);

  Future<void> exportMidi() async {
    final project = ref.read(projectProvider);
    final hasSong = project.arrangement.clips.any((c) => c.isPattern);
    var wholeSong = hasSong && ref.read(transportProvider).songMode;
    if (hasSong) {
      final choice = await showChoiceDialog<bool>(
        context,
        title: _l.midiExportTitle,
        message: _l.midiExportWhat,
        closeLabel: _l.dialogCancel,
        choices: [
          Choice(false, _l.midiExportPattern(project.pattern.name), primary: !wholeSong),
          Choice(true, _l.midiExportSong, primary: wholeSong),
        ],
      );
      if (choice == null || !context.mounted) return;
      wholeSong = choice;
    }
    final midi = projectToMidi(
      ref.read(projectProvider),
      ref.read(transportProvider.notifier).song,
      wholeSong: wholeSong,
      name: documentName,
    );
    if (midi.noteCount == 0) {
      await showMessageDialog(context, title: _l.midiExportTitle, message: _l.midiNothing, okLabel: _l.dialogOk);
      return;
    }
    final suggested = safeFileName(wholeSong ? documentName : project.pattern.name);
    final picked = await ref.read(saveFileDialogProvider)(
      FileKind(_l.fileKindMidi, midiExtensions),
      initialDirectory: projectFolder,
      suggestedName: '${suggested.isEmpty ? 'song' : suggested}.mid',
    );
    if (picked == null || !context.mounted) return;
    final path = withExtension(picked, midiExtensions);
    if (path != picked && fs.file(path).existsSync() && !await _confirmReplace(path)) return;
    try {
      await fs.file(path).writeAsBytes(encodeMidi(midi), flush: true);
      if (onWeb) await downloadFile(path);
      _notice.show(_l.midiExported(p.basename(path)));
    } on FileSystemException catch (e) {
      if (context.mounted) {
        await showMessageDialog(
          context,
          title: _l.midiExportTitle,
          message: _l.midiWriteFailed(path, e.message),
          okLabel: _l.dialogOk,
        );
      }
    }
  }

  Future<bool> _confirmReplace(String path) => showConfirmDialog(
    context,
    title: _l.docReplaceTitle,
    message: _l.docReplaceMessage(p.basename(path)),
    okLabel: _l.docReplace,
    cancelLabel: _l.dialogCancel,
  );

  Future<void> _fileError(ProjectFileException e, String path, {required bool opening}) {
    final name = p.basename(path);
    return showMessageDialog(
      context,
      title: opening ? _l.docOpenFailed : _l.docSaveFailed,
      message: switch (e.error) {
        ProjectFileError.notFound => _l.docErrNotFound(path),
        ProjectFileError.unreadable => _l.docErrUnreadable(name),
        ProjectFileError.notAProject => _l.docErrNotAProject(name),
        ProjectFileError.newerVersion => _l.docErrNewer(name),
        ProjectFileError.writeFailed => _l.docErrWrite(path, e.detail ?? ''),
      },
      okLabel: _l.dialogOk,
    );
  }
}

/// Decodes a MIDI file in a worker isolate. Top level on purpose: a
/// closure made inside a method carries that method's whole context to the
/// isolate (widgets and timers included, which cannot be sent).
Future<MidiSong> decodeMidiInBackground(Uint8List bytes) => inBackground(() => decodeMidi(bytes));

/// Looks under [folder] (any depth) for files named like the [missing]
/// ones; returns missing path → found path.
Future<Map<String, String>> findMovedFiles(List<String> missing, String folder) =>
    inBackground(() => findMovedFilesSync(missing, folder));

@visibleForTesting
Map<String, String> findMovedFilesSync(List<String> missing, String folder, {int maxEntries = 400000}) {
  String base(String path) => path.split(RegExp(r'[\\/]')).last.toLowerCase();
  final wanted = <String, List<String>>{};
  for (final m in missing) {
    wanted.putIfAbsent(base(m), () => []).add(m);
  }
  final found = <String, String>{};
  final stack = [fs.directory(folder)];
  var seen = 0;
  while (stack.isNotEmpty && wanted.isNotEmpty && seen < maxEntries) {
    final List<FileSystemEntity> entries;
    try {
      entries = stack.removeLast().listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }
    for (final e in entries) {
      seen++;
      if (e is Directory) {
        stack.add(e);
      } else if (e is File) {
        for (final m in wanted.remove(base(e.path)) ?? const <String>[]) {
          found[m] = e.path;
        }
      }
    }
  }
  return found;
}

/// Lists files an opened project uses but that were not found, and can
/// look for them in a folder.
Future<void> showMissingFiles(BuildContext context, List<String> missing) =>
    showMm6Dialog<void>(context, (_) => _MissingFilesDialog(missing: missing));

class _MissingFilesDialog extends ConsumerStatefulWidget {
  const _MissingFilesDialog({required this.missing});

  final List<String> missing;

  @override
  ConsumerState<_MissingFilesDialog> createState() => _MissingFilesDialogState();
}

class _MissingFilesDialogState extends ConsumerState<_MissingFilesDialog> {
  late List<String> _missing = widget.missing;
  String? _result;
  bool _searching = false;

  Future<void> _search() async {
    final l = L10n.of(context);
    final documents = ref.read(appDirsProvider).documents;
    // A web page has no folders to choose: it looks through all it keeps,
    // sounds uploaded since included.
    final folder = onWeb ? documents : await ref.read(folderDialogProvider)(initialDirectory: documents);
    if (folder == null || !mounted) return;
    setState(() => _searching = true);
    final found = await findMovedFiles(_missing, folder);
    if (!mounted) return;
    if (found.isNotEmpty) ref.read(projectProvider.notifier).relinkMedia(found);
    final s = ref.read(settingsProvider);
    setState(() {
      _searching = false;
      _result = l.missingFound(s.uiDigits('${found.length}'), s.uiDigits('${_missing.length}'));
      _missing = [
        for (final m in _missing)
          if (!found.containsKey(m)) m,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    return Mm6Dialog(
      title: l.missingTitle,
      closeLabel: l.dialogOk,
      width: 560,
      child: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _missing.isEmpty ? l.missingNone : l.missingMessage(s.uiDigits('${_missing.length}')),
              style: t.body.copyWith(color: c.text1),
            ),
            if (_missing.isNotEmpty) ...[
              const SizedBox(height: Sp.x3),
              Container(
                constraints: const BoxConstraints(maxHeight: 180),
                decoration: BoxDecoration(
                  color: c.bg,
                  borderRadius: Radii.controlBr,
                  border: Border.all(color: c.hairline),
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: Sp.x1),
                    itemCount: _missing.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: 2),
                      child: Text(
                        _missing[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.mono(11).copyWith(color: c.text2),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: Sp.x2),
              Text(_result!, style: t.xs.copyWith(color: c.text2)),
            ],
            const SizedBox(height: Sp.x4),
            Row(
              children: [
                if (_missing.isNotEmpty)
                  Mm6Button(
                    label: _searching ? l.missingSearching : l.missingSearch,
                    onPressed: _searching ? null : _search,
                  ),
                const Spacer(),
                Mm6Button(
                  label: l.dialogOk,
                  primary: true,
                  tone: Mm6ButtonTone.accent,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What a MIDI file holds, and whether to take on its tempo. Resolves to
/// that choice, or null when cancelled.
class _MidiImportDialog extends ConsumerStatefulWidget {
  const _MidiImportDialog({required this.title, required this.fileName, required this.song, required this.useTempo});

  final String title;
  final String fileName;
  final MidiSong song;
  final bool useTempo;

  @override
  ConsumerState<_MidiImportDialog> createState() => _MidiImportDialogState();
}

class _MidiImportDialogState extends ConsumerState<_MidiImportDialog> {
  late bool _useTempo = widget.useTempo;

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final s = ref.watch(settingsProvider);
    final song = widget.song;
    final bars = (song.endTick / song.ppq / 4).ceil();
    final parts = song.parts.where((x) => x.notes.isNotEmpty).length;
    final tempo = song.tempo;
    return Mm6Dialog(
      title: widget.title,
      closeLabel: l.dialogCancel,
      width: 480,
      child: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l.midiImportSummary(
                widget.fileName,
                s.uiDigits('$parts'),
                s.uiDigits('${song.noteCount}'),
                s.uiDigits('$bars'),
              ),
              style: t.body.copyWith(color: c.text1),
            ),
            if (tempo != null) ...[
              const SizedBox(height: Sp.x3),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Mm6Button(
                  label: l.midiUseTempo(s.uiDigits(tempo.toStringAsFixed(tempo == tempo.roundToDouble() ? 0 : 2))),
                  selected: _useTempo,
                  onPressed: () => setState(() => _useTempo = !_useTempo),
                ),
              ),
            ],
            const SizedBox(height: Sp.x4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Mm6Button(label: l.dialogCancel, onPressed: () => Navigator.of(context).pop()),
                const SizedBox(width: Sp.x2),
                Mm6Button(
                  label: l.midiImport,
                  primary: true,
                  tone: Mm6ButtonTone.accent,
                  onPressed: () => Navigator.of(context).pop(_useTempo && tempo != null),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
