import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/browser/browser_model.dart';
import 'package:edner_records_6/features/browser/browser_state.dart';
import 'package:edner_records_6/features/narration/narration_state.dart';
import 'package:edner_records_6/model/narration_mix.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';
import 'package:edner_records_6/services/narration/voicestudio_app.dart';
import 'package:edner_records_6/services/narration/voicestudio_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_narration.dart';

/// Lets microtasks and zero timers run.
Future<void> settle([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  late FakeNarration service;
  late FakeHost host;
  late FakeEngineApi engine;
  late Map<String, Uint8List> files;
  late ProviderContainer c;

  Future<ProviderContainer> container({
    Map<String, Object> prefs = const {'narration.enabled': true},
    List<Override>? overrides,
  }) async {
    SharedPreferences.setMockInitialValues({'settings.language': 'en', ...prefs});
    final box = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
        engineApiProvider.overrideWithValue(engine),
        ...overrides ?? narrationOverrides(service, host, files: files),
      ],
    );
    addTearDown(box.dispose);
    // As the shell does: jobs go on while the panel is closed.
    box.listen(narrationJobsProvider, (_, _) {});
    return box;
  }

  setUp(() async {
    service = FakeNarration();
    host = FakeHost();
    engine = FakeEngineApi();
    files = {};
    c = await container();
  });

  Project p() => c.read(projectProvider);
  ProjectNotifier pn() => c.read(projectProvider.notifier);
  NarrationServiceNotifier sn() => c.read(narrationServiceProvider.notifier);
  NarrationServiceView view() => c.read(narrationServiceProvider);
  NarrationJobsNotifier jobs() => c.read(narrationJobsProvider.notifier);
  Map<int, NarrationJob> state() => c.read(narrationJobsProvider);

  group('preferences', () {
    test('off and on this computer to begin with', () async {
      final box = await container(prefs: const {});
      final prefs = box.read(narrationPrefsProvider);
      expect(prefs.enabled, isFalse);
      expect(prefs.isLocal, isTrue);
      expect('${prefs.base}', 'http://127.0.0.1:3900');
      expect(box.read(narrationProviderProvider), isNull, reason: 'off: there is no client at all');
    });

    test('are kept, addresses tidied up', () async {
      final n = c.read(narrationPrefsProvider.notifier);
      expect(n.setAddress('192.168.1.20:3900/'), isTrue);
      n
        ..setApiKey('  key ')
        ..setAppPath(r'D:\vs.exe');
      final prefs = c.read(narrationPrefsProvider);
      expect(prefs.address, 'http://192.168.1.20:3900');
      expect(prefs.isLocal, isFalse);
      expect(n.setAddress('ftp://x'), isFalse);
      expect(c.read(narrationPrefsProvider), prefs, reason: 'a bad address changes nothing');

      final again = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance())],
      );
      addTearDown(again.dispose);
      expect(again.read(narrationPrefsProvider), prefs);

      expect(n.setAddress('http://127.0.0.1:3900'), isTrue);
      expect(c.read(narrationPrefsProvider).address, '', reason: 'the default');
    });

    test('another address makes another client, with the key', () async {
      final box = await container(overrides: const []);
      final first = box.read(narrationProviderProvider)! as VoiceStudioClient;
      expect(first.base, VoiceStudioClient.defaultBase);
      box.read(narrationPrefsProvider.notifier).setAddress('http://10.0.0.5:3900');
      final second = box.read(narrationProviderProvider)! as VoiceStudioClient;
      expect(second, isNot(same(first)));
      expect(second.base.host, '10.0.0.5');
      box.read(narrationPrefsProvider.notifier).setEnabled(false);
      expect(box.read(narrationProviderProvider), isNull);
    });
  });

  group('the service', () {
    test('running: voices are loaded, the installation is not looked for', () async {
      await sn().refresh();
      expect(view().ready, isTrue);
      expect(view().catalog!.voices, hasLength(3));
      expect(view().located, isFalse);
      expect(view().checking, isFalse);
      await sn().refresh();
      expect(service.catalogCalls, 1, reason: 'once is enough');
      await sn().refresh(reload: true);
      expect(service.catalogCalls, 2);
    });

    test('off: the installation is looked for; voices are forgotten', () async {
      await sn().refresh();
      service.now = NarrationStatus.offline;
      await sn().refresh();
      expect(view().status!.answers, isFalse);
      expect(view().install!.executable, FakeHost.program);
      expect(view().catalog, isNull);
    });

    test('not installed', () async {
      host.installed = false;
      service.now = NarrationStatus.offline;
      await sn().refresh();
      expect((view().located, view().installed), (true, false));
      host.installed = true;
      await sn().refresh();
      expect(view().installed, isFalse, reason: 'looked for once');
      await sn().refresh(locate: true);
      expect(view().installed, isTrue);
    });

    test('on another computer nothing is looked for here', () async {
      c.read(narrationPrefsProvider.notifier).setAddress('10.0.0.5:3900');
      service.now = NarrationStatus.offline;
      await sn().refresh(locate: true);
      expect((view().located, view().installed), (false, false));
    });

    test('voices that cannot be read are an error, not a crash', () async {
      service.catalogError = const NarrationException(NarrationErrorKind.unauthorized, 'key');
      await sn().refresh();
      expect(view().ready, isTrue);
      expect(view().catalogError!.kind, NarrationErrorKind.unauthorized);
      service.catalogError = null;
      await sn().refresh();
      expect(view().catalogError, isNull);
      expect(view().catalog, isNotNull);
    });

    test('a newer question answers for an older one', () async {
      service.now = NarrationStatus.offline;
      final older = sn().refresh();
      service.now = readyStatus;
      final newer = sn().refresh();
      await older;
      expect(view().ready, isTrue, reason: 'the older one waited for the newer');
      await newer;
    });

    test('starting: the program is run and waited for', () async {
      service.now = NarrationStatus.offline;
      await sn().refresh();
      final start = sn().launch();
      expect(sn().launch(), same(start), reason: 'one start at a time');
      await settle(50);
      expect(view().launching, isTrue);
      expect(host.started.single.$1, FakeHost.program);
      await sn().refresh();
      expect(view().launching, isTrue, reason: 'a status check does not end it');
      service.now = const NarrationStatus(NarrationServiceState.starting, detail: 'Loading');
      await settle(1100);
      expect(view().status!.state, NarrationServiceState.starting);
      service.now = readyStatus;
      expect(await start, isTrue);
      expect((view().launching, view().ready, view().catalog != null), (false, true, true));
    });

    test('a start that fails says so', () async {
      service.now = NarrationStatus.offline;
      host.startError = const ProcessException('x', [], 'denied');
      expect(await sn().launch(), isFalse);
      expect((view().launching, view().launchFailed), (false, true));
      host.startError = null;
      host.installed = false;
      c.invalidate(narrationServiceProvider);
      expect(await sn().launch(), isFalse, reason: 'nothing to start');
      expect(view().located, isTrue);
    });

    test('stopping the wait', () async {
      service.now = NarrationStatus.offline;
      final start = sn().launch();
      await settle(20);
      sn().stopWaiting();
      expect(view().launching, isFalse);
      expect(await start, isFalse);
      expect(view().launchFailed, isFalse, reason: 'the user stopped it');
    });

    test('another address while it starts: the old start is forgotten', () async {
      service.now = NarrationStatus.offline;
      final start = sn().launch();
      await settle(20);
      c.read(narrationPrefsProvider.notifier).setEnabled(false);
      expect(view().launching, isFalse);
      expect(await start, isFalse);
      expect(view().status, isNull);
    });

    test('a program picked by hand', () async {
      service.now = NarrationStatus.offline;
      await sn().useProgram(r'D:\picked\VoiceStudio.exe');
      expect(view().install!.source, VoiceStudioSource.manual);
      expect(c.read(narrationPrefsProvider).appPath, r'D:\picked\VoiceStudio.exe');
      await sn().useProgram('');
      expect(view().install!.executable, FakeHost.program);
    });
  });

  group('making takes', () {
    late SlowSpeech speech;
    setUp(() => speech = SlowSpeech(service));

    test('one at a time, in order; each becomes a take of its line', () async {
      pn().setNarrationSettings((s) => s.copyWith(voiceId: 'p-1', voiceName: 'Bahar', steps: 40, seed: 5));
      final ids = pn().addNarrationLines(['one', 'two']);
      jobs().generate(ids);
      expect([for (final id in ids) state()[id]!.state], [NarrationJobState.running, NarrationJobState.queued]);
      expect(jobs().busy, isTrue);
      await settle();
      expect(speech.open, hasLength(1));
      speech.finish(seconds: 2, seed: 5);
      await settle();
      expect(state().containsKey(ids[0]), isFalse);
      final t = p().narration.line(ids[0])!.take!;
      expect((t.text, t.seconds, t.seed, t.voiceName, t.steps), ('one', 2.0, 5, 'Bahar', 40));
      expect((t.service, t.route), ('fake', 'fake'));
      expect(files.keys, [t.path]);
      expect(speech.open, hasLength(2));
      speech.finish();
      await settle();
      expect(state(), isEmpty);
      expect(jobs().busy, isFalse);
      expect(p().narration.line(ids[1])!.takes, hasLength(1));
    });

    test('the voice is the one when it was asked, the text the latest', () async {
      pn().setNarrationSettings((s) => s.copyWith(voiceId: 'p-1'));
      final ids = pn().addNarrationLines(['one', 'two']);
      jobs().generate(ids);
      pn().setNarrationSettings((s) => s.copyWith(voiceId: 'p-2'));
      pn().setNarrationText(ids[1], 'two, corrected');
      await settle();
      speech.finish();
      await settle();
      expect(service.requests.last.voiceId, 'p-1');
      expect(service.requests.last.text, 'two, corrected');
      pn().setNarrationText(ids[1], 'changed while it spoke');
      speech.finish();
      await settle();
      final line = p().narration.line(ids[1])!;
      expect(line.take!.text, 'two, corrected');
      expect(line.outdated, isTrue);
    });

    test('progress, with when its phase began', () async {
      final id = pn().addNarrationLines(['one']).single;
      jobs().generate([id]);
      await settle();
      speech.progress(const NarrationProgress(NarrationPhase.generating, expected: Duration(seconds: 3)));
      final first = state()[id]!;
      expect(first.progress!.phase, NarrationPhase.generating);
      await settle(5);
      speech.progress(const NarrationProgress(NarrationPhase.generating, received: 1));
      expect(state()[id]!.phaseStarted, first.phaseStarted);
      speech.progress(const NarrationProgress(NarrationPhase.receiving, received: 1, total: 4));
      expect(state()[id]!.phaseStarted!.isAfter(first.phaseStarted!), isTrue);
      expect(state()[id]!.progress!.fraction, 0.25);
    });

    test('cancelling a waiting one, the running one, and all', () async {
      final ids = pn().addNarrationLines(['one', 'two', 'three']);
      jobs().generate(ids);
      await settle();
      jobs().cancel(ids[1]);
      expect(state().keys, [ids[0], ids[2]]);
      jobs().cancel(ids[0]);
      await settle();
      expect(state()[ids[2]]!.state, NarrationJobState.running);
      jobs().generate(ids);
      expect(state(), hasLength(3), reason: 'asked again');
      jobs().cancelAll();
      await settle();
      expect(state(), isEmpty);
      expect(p().narration.takes, isEmpty);
      expect(files, isEmpty);
    });

    test('a failure stays until it is dismissed or tried again; the next goes on', () async {
      final ids = pn().addNarrationLines(['one', 'two']);
      jobs().generate(ids);
      await settle();
      speech.fail(const NarrationException(NarrationErrorKind.rejected, 'no', 422));
      await settle();
      expect(state()[ids[0]]!.error!.status, 422);
      expect(state()[ids[0]]!.active, isFalse);
      expect(state()[ids[1]]!.state, NarrationJobState.running);
      speech.finish();
      await settle();
      jobs().dismiss(ids[0]);
      expect(state(), isEmpty);
    });

    test('an error nobody expected is a failure too, and the next one goes on', () async {
      final slow = service.speak;
      service.speak = (r, cancel, onProgress) =>
          r.text == 'one' ? throw StateError('surprise') : slow(r, cancel, onProgress);
      final ids = pn().addNarrationLines(['one', 'two']);
      jobs().generate(ids);
      await settle();
      expect(state()[ids[0]]!.state, NarrationJobState.failed);
      expect(state()[ids[0]]!.error!.message, contains('surprise'));
      expect(state()[ids[1]]!.state, NarrationJobState.running);
      speech.finish();
      await settle();
      expect(state().keys, [ids[0]]);
      expect(p().narration.line(ids[1])!.takes, hasLength(1));
      expect(jobs().busy, isFalse);
    });

    test('nothing answers: the others fail with the same reason', () async {
      final ids = pn().addNarrationLines(['one', 'two', 'three']);
      jobs().generate(ids);
      await settle();
      speech.fail(const NarrationException(NarrationErrorKind.offline));
      await settle();
      expect([for (final id in ids) state()[id]!.error!.kind], List.filled(3, NarrationErrorKind.offline));
      expect(speech.open, hasLength(1));
      jobs().generate([ids[0]]);
      expect(state()[ids[0]]!.state, NarrationJobState.running);
      jobs().cancelAll();
    });

    test('a file that cannot be written is said so', () async {
      final box = await container(
        overrides: [
          ...narrationOverrides(service, host),
          takeWriterProvider.overrideWithValue(
            (wav, {required lineId}) async => throw const FileSystemException('x', 'y', OSError('Disk full', 112)),
          ),
        ],
      );
      final id = box.read(projectProvider.notifier).addNarrationLines(['one']).single;
      box.read(narrationJobsProvider.notifier).generate([id]);
      await settle();
      speech.finish();
      await settle();
      final e = box.read(narrationJobsProvider)[id]!.error!;
      expect((e.kind, e.message), (NarrationErrorKind.save, 'Disk full'));
    });

    test('a line deleted meanwhile gets nothing', () async {
      final id = pn().addNarrationLines(['one']).single;
      jobs().generate([id]);
      await settle();
      pn().deleteNarrationLines([id]);
      speech.finish();
      await settle();
      expect(p().narration.lines, isEmpty);
      expect(state(), isEmpty);
    });

    test('opening another project ends them', () async {
      final ids = pn().addNarrationLines(['one', 'two']);
      jobs().generate(ids);
      await settle();
      pn().newProject();
      final others = pn().addNarrationLines(['other one', 'other two']);
      expect(others, ids, reason: 'the same ids mean other lines now');
      await settle();
      expect(state(), isEmpty);
      expect(p().narration.takes, isEmpty);
      expect(service.requests.map((r) => r.text), ['one']);
    });

    test('switching narration off ends them', () async {
      final ids = pn().addNarrationLines(['one', 'two']);
      jobs().generate(ids);
      await settle();
      c.read(narrationPrefsProvider.notifier).setEnabled(false);
      await settle();
      expect(state(), isEmpty);
      jobs().generate(ids);
      await settle();
      expect(state(), isEmpty, reason: 'nothing to ask');
    });

    test('an empty line is skipped', () async {
      final ids = pn().addNarrationLines(['one']);
      pn().setNarrationText(ids.single, '   ');
      jobs().generate(ids);
      await settle();
      expect(state(), isEmpty);
      expect(service.requests, isEmpty);
    });

    test('the clip already on the playlist gets the new take', () async {
      final id = pn().addNarrationLines(['one']).single;
      jobs().generate([id]);
      await settle();
      speech.finish(seconds: 1);
      await settle();
      final clip = pn().insertNarration([id], from: 0, tempo: 120).single;
      jobs().generate([id]);
      await settle();
      speech.finish(seconds: 3);
      await settle();
      final line = p().narration.line(id)!;
      expect(line.takes, hasLength(2));
      expect(placedClips(p(), line).single.id, clip);
      expect(p().arrangement.clipById(clip)!.sampleId, line.takes.last.sampleId);
    });
  });

  group('listening to a take', () {
    const take = NarrationTake(id: 3, sampleId: 'file:C:/takes/a.wav', text: 'x', seconds: 1);
    NarrationPreviewNotifier pv() => c.read(narrationPreviewProvider.notifier);
    int? sounding() => c.read(narrationSoundingProvider);

    test('plays through the preview voice at the browser\'s volume', () async {
      expect(await pv().play(take), isTrue);
      expect(engine.previews, ['C:/takes/a.wav']);
      expect(engine.previewGain, isNotNull);
      expect(c.read(narrationPreviewProvider), const NarrationPreview(take: 3));
      pv().stop();
      expect(engine.previews.last, 'stop');
      expect(sounding(), isNull);
    });

    test('a file inside the project archive or a missing one cannot be played', () async {
      expect(await pv().play(const NarrationTake(id: 4, sampleId: 'media:a.wav', text: 'x', seconds: 1)), isFalse);
    });

    test('the browser and narration give way to each other', () async {
      c.listen(narrationPreviewProvider, (_, _) {});
      await pv().play(take);
      const file = BrowserEntry(EntryKind.audio, 'C:/loops/x.wav', 'x.wav');
      await c.read(previewProvider.notifier).play(file);
      expect(c.read(narrationPreviewProvider), const NarrationPreview());
      expect(c.read(previewProvider).playing, isNotNull);
      await pv().play(take);
      expect(c.read(previewProvider).playing, isNull);
      expect(engine.previews.last, 'C:/takes/a.wav');
    });
  });
}
