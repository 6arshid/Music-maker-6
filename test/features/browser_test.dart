import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show TextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/notice.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/design/dropdown.dart';
import 'package:edner_records_6/design/hint.dart';
import 'package:edner_records_6/design/icon.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/browser/browser_model.dart';
import 'package:edner_records_6/features/browser/browser_panel.dart';
import 'package:edner_records_6/features/browser/browser_state.dart';
import 'package:edner_records_6/features/channel_rack/channel_rack.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/playlist/playlist_painters.dart';
import 'package:edner_records_6/features/playlist/playlist_state.dart';
import 'package:edner_records_6/features/project/document.dart';
import 'package:edner_records_6/features/project/midi_exchange.dart';
import 'package:edner_records_6/features/project/templates.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/file_dialogs.dart';
import 'package:edner_records_6/services/import/foreign_project.dart' show ClosedProgram;
import 'package:edner_records_6/services/midi_file.dart';
import 'package:edner_records_6/services/project_file.dart';
import 'package:edner_records_6/services/reveal.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_app.dart';

const bar = ppq * 4;

/// A small sound library:
///
///     Bass/Deep Kick Bass.flac
///     Drums/Kick 10.wav  kick 2.WAV  notes.txt  .hidden.wav
///     Keys/Piano.sf2
///     kick.mid
///     Song.mm6
Directory makeLibrary() {
  final root = Directory.systemTemp.createTempSync('mm6_browser_');
  for (final f in [
    'Bass/Deep Kick Bass.flac',
    'Drums/Kick 10.wav',
    'Drums/kick 2.WAV',
    'Drums/notes.txt',
    'Drums/.hidden.wav',
    'Keys/Piano.sf2',
    'kick.mid',
    'Song.mm6',
  ]) {
    File(p.join(root.path, f)).createSync(recursive: true);
  }
  return root;
}

List<String> names(Iterable<BrowserEntry> entries) => [for (final e in entries) e.name];

void main() {
  group('names', () {
    test('files are known by their extension; system files stay hidden', () {
      expect(kindOfFile('Kick.WAV'), EntryKind.audio);
      expect(kindOfFile('loop.aiff'), EntryKind.audio);
      expect(kindOfFile('song.mm6'), EntryKind.project);
      expect(kindOfFile('groove.MID'), EntryKind.midi);
      expect(kindOfFile('piano.sf2'), EntryKind.soundFont);
      expect(kindOfFile('lead.fst'), EntryKind.preset);
      expect(kindOfFile('chords.fsc'), EntryKind.score);
      expect(kindOfFile('tune.zip'), EntryKind.archive);
      for (final ext in closedExtensions) {
        expect(kindOfFile('song.$ext'), EntryKind.closed);
        expect(ClosedProgram.of('song.$ext'), isNotNull);
      }
      expect(BrowserEntry.at('/m/Tune.band', folder: true)!.kind, EntryKind.closed, reason: 'a folder on a Mac');
      expect(kindOfFile('notes.txt'), isNull);
      expect(kindOfFile('README'), isNull);
      expect(isHiddenName('.DS_Store'), isTrue);
      expect(isHiddenName(r'$RECYCLE.BIN'), isTrue);
      expect(isHiddenName('Thumbs.db'), isTrue);
      expect(isHiddenName('Drums'), isFalse);
    });

    test('natural order: numbers by value, case ignored, Persian digits as numbers', () {
      final list = ['Kick 10', 'snare 3b', 'kick 2', 'Snare 03', 'Kick 1', 'clap']..sort(naturalCompare);
      expect(list, ['clap', 'Kick 1', 'kick 2', 'Kick 10', 'Snare 03', 'snare 3b']);
      expect(naturalCompare('\u0635\u062F\u0627 \u06F1\u06F0', '\u0635\u062F\u0627 2'), greaterThan(0));
      expect(naturalCompare('\u0635\u062F\u0627 \u06F2', '\u0635\u062F\u0627 10'), lessThan(0));
    });

    test('folding: case, Arabic letter forms, Persian digits and ZWNJ match their plain forms', () {
      expect(foldName('KICK'), 'kick');
      expect(foldName('\u0643\u064A\u0643 \u06F1\u06F2'), '\u06A9\u06CC\u06A9 12');
      expect(foldName('\u0645\u06CC\u200C\u0631\u0648\u062F'), '\u0645\u06CC \u0631\u0648\u062F');
      expect(nameMatches('Deep Kick Bass.flac', searchWords('bass  KICK')), isTrue);
      expect(nameMatches('Deep Kick Bass.flac', searchWords('kick snare')), isFalse);
      expect(nameMatches('anything', searchWords('   ')), isFalse);
      expect(nameMatches('\u06A9\u06CC\u06A9 \u06F1\u06F2.wav', searchWords('\u0643\u064A\u0643 12')), isTrue);
    });
  });

  group('folders', () {
    late Directory lib;
    setUp(() => lib = makeLibrary());
    tearDown(() => lib.deleteSync(recursive: true));

    String at(String rel) => p.normalize(p.join(lib.path, rel));

    test('a listing has folders first in natural order and only files the app can use', () async {
      expect(names(listFolderSync(lib.path)), ['Bass', 'Drums', 'Keys', 'kick.mid', 'Song.mm6']);
      expect(names(await listFolder(at('Drums'))), ['kick 2.WAV', 'Kick 10.wav']);
      expect(listFolderSync(at('Keys')).single.kind, EntryKind.soundFont);
      expect(() => listFolderSync(at('missing')), throwsA(isA<FileSystemException>()));
    });

    test('search goes breadth-first in display order and reads each folder once', () {
      final found = searchFolders(FolderSearch([lib.path], 'kick'));
      expect(found.complete, isTrue);
      expect(names(found.entries), ['kick.mid', 'Deep Kick Bass.flac', 'kick 2.WAV', 'Kick 10.wav']);

      final overlapping = searchFolders(FolderSearch([lib.path, at('Drums')], 'kick'));
      expect(names(overlapping.entries).toSet(), names(found.entries).toSet());
      expect(overlapping.entries, hasLength(4), reason: 'a folder under two roots is read once');

      expect(names(searchFolders(FolderSearch([lib.path], 'kick bass')).entries), ['Deep Kick Bass.flac']);
      final folder = searchFolders(FolderSearch([lib.path], 'drum')).entries.single;
      expect((folder.kind, folder.name), (EntryKind.folder, 'Drums'));
      expect(searchFolders(FolderSearch([lib.path], 'hidden')).entries, isEmpty);
      expect(searchFolders(FolderSearch([lib.path], 'notes')).entries, isEmpty);
      expect(searchFolders(FolderSearch([at('missing')], 'kick')).complete, isTrue);

      final capped = searchFolders(FolderSearch([lib.path], 'kick', limit: 2));
      expect(capped.complete, isFalse);
      expect(names(capped.entries), ['kick.mid', 'Deep Kick Bass.flac']);
    });

    test('the search also runs in a worker isolate', () async {
      final found = await searchFoldersInBackground(FolderSearch([lib.path], 'kick'));
      expect(names(found.entries), ['kick.mid', 'Deep Kick Bass.flac', 'kick 2.WAV', 'Kick 10.wav']);
      expect(found.entries.first.kind, EntryKind.midi);
    });

    test('the tree flattens open nodes, with rows for reading, empty and unreadable folders', () {
      final folderRoot = BrowserRoot(RootKind.folder, lib.path);
      final drums = BrowserEntry(EntryKind.folder, at('Drums'), 'Drums');
      const builtin = BrowserRoot(RootKind.builtin);
      const favorites = BrowserRoot(RootKind.favorites);
      List<BrowserRow> rows(Map<String, FolderListing> listings) => flattenTree(
        roots: [builtin, favorites, folderRoot],
        expanded: {builtin.id, favorites.id, folderRoot.id, nodeId(folderRoot, drums)},
        listings: listings,
        childrenOf: (r) => switch (r.kind) {
          RootKind.builtin => const [BrowserEntry(EntryKind.builtin, 'builtin:kick', 'Kick')],
          RootKind.favorites => const [],
          _ => null,
        },
      );

      final listed = rows({
        pathKey(lib.path): FolderListing(folder: lib.path, entries: listFolderSync(lib.path)),
        pathKey(at('Drums')): FolderListing(folder: at('Drums'), loading: true),
      });
      expect(
        [for (final r in listed) (r.kind, r.depth, r.entry?.name)],
        [
          (RowKind.root, 0, null),
          (RowKind.entry, 1, 'Kick'),
          (RowKind.root, 0, null),
          (RowKind.empty, 1, null),
          (RowKind.root, 0, null),
          (RowKind.entry, 1, 'Bass'),
          (RowKind.entry, 1, 'Drums'),
          (RowKind.loading, 2, null),
          (RowKind.entry, 1, 'Keys'),
          (RowKind.entry, 1, 'kick.mid'),
          (RowKind.entry, 1, 'Song.mm6'),
        ],
      );
      expect(listed[1].id, 'root:builtin|builtin:kick');
      expect(listed[6].expanded, isTrue);
      expect({for (final r in listed) r.id}, hasLength(listed.length), reason: 'row ids are unique');

      final failed = rows({pathKey(lib.path): const FolderListing(error: 'denied')});
      expect((failed.last.kind, failed.last.message), (RowKind.error, 'denied'));
      expect(rows(const {}).last.kind, RowKind.loading, reason: 'not read yet');
    });
  });

  group('preferences', () {
    test('round-trip through JSON and survive damaged values', () {
      const prefs = BrowserPrefs(
        folders: ['C:/Sounds'],
        favorites: ['builtin:kick', 'C:/Sounds/a.wav'],
        autoPreview: false,
        volume: 0.5,
      );
      final back = BrowserPrefs.fromJson(jsonDecode(jsonEncode(prefs.toJson())) as Map<String, Object?>);
      expect(back.folders, prefs.folders);
      expect(back.favorites, prefs.favorites);
      expect((back.autoPreview, back.volume), (false, 0.5));

      final damaged = BrowserPrefs.fromJson({
        'folders': ['a', 3, ''],
        'favorites': 'x',
        'autoPreview': 'yes',
        'volume': 7,
      });
      expect(damaged.folders, ['a']);
      expect(damaged.favorites, isEmpty);
      expect((damaged.autoPreview, damaged.volume), (true, 1.0));

      expect(previewGain(previewUnity), 1);
      expect(previewGain(0), 0);
      expect(previewGain(1), closeTo(1.5625, 1e-9));
    });
  });

  group('panel', () {
    late FakeEngineApi engine;
    late ProviderContainer c;
    late L10n l;
    late Directory lib;
    String? pickedFolder;
    final opened = <String>[];

    setUp(() {
      lib = makeLibrary();
      pickedFolder = null;
      opened.clear();
    });
    tearDown(() => lib.deleteSync(recursive: true));

    String at(String rel) => p.normalize(p.join(lib.path, rel));

    Future<void> pumpShell(WidgetTester tester, {String lang = 'en'}) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      engine = FakeEngineApi();
      await prepareAssets(tester);
      await tester.pumpWidget(
        testApp(
          await testPrefs(lang: lang),
          engine: engine,
          extraOverrides: [
            folderReaderProvider.overrideWithValue((dir) async => listFolderSync(dir)),
            folderSearchProvider.overrideWithValue((search) async => searchFolders(search)),
            folderDialogProvider.overrideWithValue(({initialDirectory}) async => pickedFolder),
            revealFileProvider.overrideWithValue((path) async {}),
            projectOpenerProvider.overrideWithValue((path, {required mediaDir}) async {
              opened.add(path);
              return OpenedProject(project: Project.initial(), song: const SongSettings(), missing: const [], app: '');
            }),
          ],
        ),
      );
      await settleAll(tester);
      final ctx = tester.element(find.byType(BrowserPanel));
      l = L10n.of(ctx);
      c = ProviderScope.containerOf(ctx);
    }

    Finder inBrowser(Finder f) => find.descendant(of: find.byType(BrowserPanel), matching: f);

    /// A row of the tree, or of the search results (`name  where`).
    Finder row(String text) => find.descendant(of: inBrowser(find.byType(ListView)), matching: find.text(text));
    Finder button(String label) => inBrowser(find.byWidgetPredicate((w) => w is Mm6Button && w.semanticLabel == label));
    Finder builtinRoot() => row(l.localeName == 'fa' ? l.browserRootBuiltin : l.browserRootBuiltin.toUpperCase());
    double y(WidgetTester tester, String text) => tester.getTopLeft(row(text)).dy;
    BrowserView view() => c.read(browserViewProvider);

    Future<void> click(WidgetTester tester, Finder f) async {
      await tester.tap(f);
      await tester.pump();
    }

    Future<void> doubleClick(WidgetTester tester, Finder f) async {
      await tester.tap(f);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(f);
      await tester.pump();
    }

    Future<void> rightClick(WidgetTester tester, Finder f) async {
      await tester.tap(f, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    Future<void> addLibrary(WidgetTester tester) async {
      pickedFolder = lib.path;
      await click(tester, button(l.browserAddFolder));
      await tester.pump();
    }

    Future<void> search(WidgetTester tester, String text) async {
      await tester.enterText(inBrowser(find.byType(TextField)), text);
      await tester.pump(BrowserViewNotifier.searchDelay + const Duration(milliseconds: 50));
      await tester.pump();
    }

    /// Drags [from] with the mouse and drops it at [to].
    Future<void> dragTo(WidgetTester tester, Finder from, Offset to) async {
      final g = await tester.startGesture(tester.getCenter(from), kind: PointerDeviceKind.mouse);
      await g.moveBy(const Offset(12, 0));
      await tester.pump();
      await g.moveTo(to);
      await tester.pump();
      await g.up();
      await tester.pump();
      await tester.pump();
    }

    /// Lets real file and isolate work finish until [f] shows.
    Future<void> pumpUntil(WidgetTester tester, Finder f) async {
      for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
    }

    testWidgets('a click previews a built-in sound and shows its facts; Space stops it', (tester) async {
      await pumpShell(tester);
      expect(builtinRoot(), findsOneWidget);
      expect(row('Kick'), findsNothing, reason: 'every root starts closed');
      await click(tester, builtinRoot());
      expect(row('Kick'), findsOneWidget);
      expect(row('Sub Bass'), findsOneWidget);

      await click(tester, row('Kick'));
      expect(engine.previews, ['builtin:kick']);
      expect(engine.previewGain, 1);
      expect(inBrowser(find.text('0.50 s · 48 kHz · ${l.browserMono}')), findsOneWidget);

      // The engine reports it sounding: play becomes stop, Space stops it
      // (in the list Space is the preview, not the transport).
      engine.telemetryController.add(FakeEngineApi.frame(0, playing: false, previewPosition: 0.25));
      await tester.pump();
      expect(button(l.browserStop), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine.previews, ['builtin:kick', 'stop']);
      expect(engine.calls, isNot(contains('play')));
      expect(button(l.browserPreview), findsOneWidget);
    });

    testWidgets('with auto preview off a click only shows the sound; play and the volume still work', (tester) async {
      await pumpShell(tester);
      await click(tester, button(l.browserAutoPreview));
      expect(c.read(browserPrefsProvider).autoPreview, isFalse);
      await click(tester, builtinRoot());
      await click(tester, row('Snare'));
      expect(engine.previews, isEmpty);
      expect(inBrowser(find.text('0.50 s · 48 kHz · ${l.browserMono}')), findsOneWidget);
      await click(tester, button(l.browserPreview));
      expect(engine.previews, ['builtin:snare']);

      c.read(browserPrefsProvider.notifier).setVolume(0.4);
      expect(engine.previewGain, closeTo(0.25, 1e-9));
      final saved = jsonDecode(c.read(sharedPreferencesProvider).getString(BrowserPrefsNotifier.key)!) as Map;
      expect((saved['autoPreview'], saved['volume']), (false, 0.4));

      // A sound the engine cannot decode says why.
      engine.previewFailures.add('builtin:clap');
      await click(tester, row('Clap'));
      await click(tester, button(l.browserPreview));
      expect(inBrowser(find.text(l.browserPreviewFailed('cannot decode'))), findsOneWidget);
    });

    testWidgets('an added folder lists folders first in natural order, is saved, and refreshes', (tester) async {
      await pumpShell(tester);
      await addLibrary(tester);
      final rootName = p.basename(lib.path);
      expect(row(rootName), findsOneWidget);
      expect(y(tester, 'Bass') < y(tester, 'Drums'), isTrue);
      expect(y(tester, 'Drums') < y(tester, 'Keys'), isTrue);
      expect(y(tester, 'Keys') < y(tester, 'kick.mid'), isTrue);
      await click(tester, row('Drums'));
      expect(y(tester, 'kick 2.WAV') < y(tester, 'Kick 10.wav'), isTrue);
      expect(row('notes.txt'), findsNothing);
      expect(row('.hidden.wav'), findsNothing);
      expect(c.read(browserPrefsProvider).folders, [p.normalize(lib.path)]);

      // The same folder again only says so.
      await addLibrary(tester);
      expect(c.read(appNoticeProvider)?.text, l.browserFolderExists(rootName));
      expect(c.read(browserPrefsProvider).folders, hasLength(1));

      // A file added meanwhile shows after Refresh.
      File(at('Drums/Kick 3.wav')).createSync();
      await click(
        tester,
        inBrowser(find.byWidgetPredicate((w) => w is Mm6MenuButton && w.semanticLabel == l.browserMore)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.browserRefresh));
      await tester.pumpAndSettle();
      expect(y(tester, 'kick 2.WAV') < y(tester, 'Kick 3.wav'), isTrue);
      expect(y(tester, 'Kick 3.wav') < y(tester, 'Kick 10.wav'), isTrue);
    });

    testWidgets('search lists built-in sounds and files with where they are; Escape leaves it', (tester) async {
      await pumpShell(tester);
      await addLibrary(tester);
      await tester.enterText(inBrowser(find.byType(TextField)), 'k');
      await tester.pump(const Duration(milliseconds: 300));
      expect(view().results, isNull, reason: 'one letter searches nothing');
      await tester.enterText(inBrowser(find.byType(TextField)), 'kick');
      await tester.pump();
      expect(inBrowser(find.text(l.browserSearching)), findsOneWidget);
      await tester.pump(BrowserViewNotifier.searchDelay + const Duration(milliseconds: 50));
      await tester.pump();
      expect(inBrowser(find.text(l.browserResults('6'))), findsOneWidget);

      final builtin = l.browserRootBuiltin;
      final base = p.basename(lib.path);
      for (final r in [
        'Kick  $builtin',
        'Kick Punch  $builtin',
        'kick.mid  $base',
        'Deep Kick Bass.flac  Bass',
        'kick 2.WAV  Drums',
        'Kick 10.wav  Drums',
      ]) {
        expect(row(r), findsOneWidget, reason: r);
      }
      expect(y(tester, 'Kick Punch  $builtin') < y(tester, 'kick.mid  $base'), isTrue, reason: 'built-in first');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(view().query, isEmpty);
      expect(row(base), findsOneWidget, reason: 'the tree is back');

      await search(tester, 'zzz');
      expect(inBrowser(find.text(l.browserNoResults('zzz'))), findsOneWidget);
    });

    testWidgets('search results show in the tree: a file from its menu, a folder on double click', (tester) async {
      await pumpShell(tester);
      await addLibrary(tester);
      final root = BrowserRoot(RootKind.folder, p.normalize(lib.path));
      await click(tester, row(p.basename(lib.path)));
      expect(view().expanded, isNot(contains(root.id)), reason: 'closed, so the reveal has to open it');

      await search(tester, 'kick 10');
      await rightClick(tester, row('Kick 10.wav  Drums'));
      await tester.tap(find.text(l.browserShowInTree));
      await tester.pumpAndSettle();
      final drums = BrowserEntry(EntryKind.folder, at('Drums'), 'Drums');
      expect(view().query, isEmpty);
      expect(tester.widget<TextField>(inBrowser(find.byType(TextField))).controller!.text, isEmpty);
      expect(view().expanded, containsAll([root.id, nodeId(root, drums)]));
      expect(view().selected, '${root.id}|${pathKey(at('Drums/Kick 10.wav'))}');
      expect(row('Kick 10.wav'), findsOneWidget);

      await click(tester, row('Drums'));
      expect(view().expanded, isNot(contains(nodeId(root, drums))));
      await search(tester, 'drum');
      await doubleClick(tester, row('Drums  ${p.basename(lib.path)}'));
      await tester.pumpAndSettle();
      expect(view().query, isEmpty);
      expect(view().selected, nodeId(root, drums));
    });

    testWidgets('favorites: the menu stars a sound, the favorites root lists it, its star removes it', (tester) async {
      await pumpShell(tester);
      await click(tester, builtinRoot());
      await rightClick(tester, row('Clap'));
      await tester.tap(find.text(l.browserAddFavorite));
      await tester.pumpAndSettle();
      expect(c.read(browserPrefsProvider).favorites, ['builtin:clap']);
      final saved = jsonDecode(c.read(sharedPreferencesProvider).getString(BrowserPrefsNotifier.key)!) as Map;
      expect(saved['favorites'], ['builtin:clap']);

      await click(tester, builtinRoot());
      await click(tester, row(l.browserRootFavorites.toUpperCase()));
      expect(row('Clap'), findsOneWidget);
      final star = find.descendant(
        of: find.ancestor(of: row('Clap'), matching: find.byType(Row)).first,
        matching: find.byWidgetPredicate((w) => w is Mm6Icon && w.icon == Mm6Icons.starFilled),
      );
      await tester.tap(star);
      await tester.pump();
      expect(c.read(browserPrefsProvider).favorites, isEmpty);
      expect(row(l.browserNoFavorites), findsOneWidget);
    });

    testWidgets('a double click adds a channel: sounds play in a sampler, SoundFonts on their first preset', (
      tester,
    ) async {
      await pumpShell(tester);
      final before = c.read(projectProvider).channels.length;
      await click(tester, builtinRoot());
      await doubleClick(tester, row('Kick Punch'));
      var channels = c.read(projectProvider).channels;
      expect(channels, hasLength(before + 1));
      expect((channels.last.name, channels.last.sampleId), ('Kick Punch', 'builtin:kick_punch'));
      expect(c.read(rackViewProvider).selected, {channels.last.id});
      expect(c.read(appNoticeProvider)?.text, l.browserChannelAdded('Kick Punch'));

      await click(tester, builtinRoot());
      await addLibrary(tester);
      await click(tester, row('Keys'));
      await click(tester, row('Piano.sf2'));
      expect(inBrowser(find.text(l.browserKindSoundFont)), findsOneWidget);
      await doubleClick(tester, row('Piano.sf2'));
      channels = c.read(projectProvider).channels;
      expect(channels, hasLength(before + 2));
      expect(channels.last.name, 'Grand Piano');
      expect(engine.calls, contains('font:${at('Keys/Piano.sf2')}'));

      await click(tester, row('Drums'));
      await doubleClick(tester, row('Kick 10.wav'));
      channels = c.read(projectProvider).channels;
      expect((channels.last.name, channels.last.sampleId), ('Kick 10', 'file:${at('Drums/Kick 10.wav')}'));
    });

    testWidgets('a project opens on double click; a MIDI file imports through its dialog', (tester) async {
      final en = lookupL10n(const Locale('en'));
      final beat = builtinTemplate(BuiltinTemplate.beat, en).project;
      File(at('kick.mid')).writeAsBytesSync(encodeMidi(projectToMidi(beat, const SongSettings(), wholeSong: false)));
      await pumpShell(tester);
      await addLibrary(tester);

      await click(tester, row('Song.mm6'));
      expect(inBrowser(find.text(l.browserKindProject)), findsOneWidget);
      await doubleClick(tester, row('Song.mm6'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(opened, [at('Song.mm6')]);
      expect(c.read(appNoticeProvider)?.text, l.docOpened('Song'));

      await doubleClick(tester, row('kick.mid'));
      // Dialog titles are set in capitals in English.
      final title = find.text(l.midiImportTitle.toUpperCase());
      await pumpUntil(tester, title);
      expect(title, findsOneWidget);
      await tester.tap(find.text(l.midiImport));
      await tester.pumpAndSettle();
      expect(c.read(projectProvider).patterns.map((x) => x.name), contains('kick'));
    });

    testWidgets('a sound dropped on the Channel Rack adds a channel; on a sampler row it replaces its sound', (
      tester,
    ) async {
      await pumpShell(tester);
      await click(tester, builtinRoot());
      final before = c.read(projectProvider).channels.length;
      final rack = tester.getRect(find.byType(ChannelRack));

      final g = await tester.startGesture(tester.getCenter(row('Cowbell')), kind: PointerDeviceKind.mouse);
      await g.moveBy(const Offset(12, 0));
      await tester.pump();
      await g.moveTo(Offset(rack.center.dx, rack.bottom - 40));
      await tester.pump();
      expect(c.read(hintProvider), l.browserDropAdd);
      await g.up();
      await tester.pump();
      await tester.pump();
      expect(c.read(hintProvider), isNull);
      var channels = c.read(projectProvider).channels;
      expect(channels, hasLength(before + 1));
      expect((channels.last.name, channels.last.sampleId), ('Cowbell', 'builtin:cowbell'));

      final kickId = channels.first.id;
      await dragTo(tester, row('Shaker'), tester.getCenter(find.byType(ChannelRow).first));
      channels = c.read(projectProvider).channels;
      expect(channels, hasLength(before + 1), reason: 'replaced, not added');
      final kick = c.read(projectProvider).channelById(kickId)!;
      expect((kick.name, kick.sampleId), ('Shaker', 'builtin:shaker'));
    });

    testWidgets('a sound dropped on the Playlist becomes an audio clip where it lands', (tester) async {
      await pumpShell(tester);
      await click(tester, builtinRoot());
      expect(c.read(transportProvider).songMode, isFalse);
      final grid = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PlaylistClipsPainter);
      final g = PlaylistGeometry(c.read(playlistProvider));
      final target = tester.getTopLeft(grid) + Offset(g.x(2 * bar + ppq), g.y(1) + g.v.trackHeight * 0.6);
      await dragTo(tester, row('Clap'), target);
      final a = c.read(projectProvider).arrangement;
      final clip = a.clips.single;
      expect(
        (clip.kind, clip.sampleId, clip.start, a.indexOfTrack(clip.trackId)),
        (ClipKind.audio, 'builtin:clap', 2 * bar, 1),
      );
      expect(c.read(transportProvider).songMode, isTrue, reason: 'the first clip of a song');
      expect(c.read(playlistProvider).selection, {clip.id});
    });

    testWidgets('in a Persian shell the arrows are mirrored and Enter adds the sound', (tester) async {
      await pumpShell(tester, lang: 'fa');
      await click(tester, builtinRoot());
      expect(view().expanded, contains('root:builtin'));
      expect(view().selected, 'root:builtin');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(view().selected, 'root:builtin|builtin:kick');
      expect(engine.previews, ['builtin:kick']);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(view().selected, 'root:builtin|builtin:kick_punch');
      expect(engine.previews.last, 'builtin:kick_punch');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      final last = c.read(projectProvider).channels.last;
      expect((last.name, last.sampleId), (l.soundKickPunch, 'builtin:kick_punch'));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(view().selected, 'root:builtin');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(view().expanded, isNot(contains('root:builtin')));
    });
  });
}
