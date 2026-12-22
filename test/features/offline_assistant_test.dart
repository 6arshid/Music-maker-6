import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/features/assistant/offline_assistant.dart';
import 'package:edner_records_6/model/part_maker.dart';
import 'package:edner_records_6/services/ai/ai_client.dart';

const _tools = {
  'generate_part',
  'make_sample',
  'auto_mix',
  'master_song',
  'analyze_audio',
  'audio_to_midi',
  'separate_stems',
  'app_help',
  'play',
  'stop',
  'set_song',
};

void main() {
  late Set<PartRole> roles;
  BuiltinSession session() => BuiltinSession(look: () => (roles: roles, hasAudio: true), tools: _tools);

  setUp(() => roles = {});

  Future<AiTurn> say(BuiltinSession s, String text) {
    s.addUser(text);
    return s.send();
  }

  test('a request becomes tool calls, one for each part of it', () async {
    final s = session();
    final t = await say(s, 'make a funk bass from bar 9, then mix it lo-fi and master for club');
    expect(t.stop, AiStop.tools);
    expect([for (final c in t.calls) c.name], ['generate_part', 'auto_mix', 'master_song']);
    expect(t.calls[0].arguments['instrument'], 'bass');
    expect(t.calls[0].arguments['from_bar'], 9);
    expect(t.calls[1].arguments['style'], 'lofi');
    expect(t.calls[2].arguments['loudness'], 'club');
  });

  test('Persian requests work the same way', () async {
    final s = session();
    final t = await say(s, 'درام و بیس بساز');
    expect([for (final c in t.calls) c.arguments['instrument']], ['drums', 'bass']);
    final stems = await say(s, 'وکال را جدا کن');
    expect(stems.calls.single.name, 'separate_stems');
    expect(stems.calls.single.arguments['stems'], ['vocals']);
    final midi = await say(s, 'صدا را به میدی تبدیل کن');
    expect(midi.calls.single.name, 'audio_to_midi');
  });

  test('a separation of drums is not a request for drums', () async {
    final t = await say(session(), 'separate the drums and bass');
    expect(t.calls.map((c) => c.name), ['separate_stems']);
  });

  test('it tells what came out and offers the next step, which waits for a yes', () async {
    roles = {PartRole.drums};
    final s = session();
    final first = await say(s, 'add drums');
    s.addResults([
      AiToolResult(
        call: first.calls.single,
        text: jsonEncode({
          'role': 'drums',
          'style': 'drums.pop',
          'key': 'A minor',
          'from_bar': 1,
          'to_bar': 9,
          'track': 2,
        }),
      ),
    ]);
    final told = await s.send();
    expect(told.calls, isEmpty);
    expect(told.text, contains('track 2'));
    expect(told.text, contains('Shall I?'));
    final yes = await say(s, 'yes');
    expect(yes.calls.single.name, 'generate_part');
    expect(yes.calls.single.arguments['instrument'], 'bass');
    // A no drops the offer.
    s.addResults([
      AiToolResult(call: yes.calls.single, text: jsonEncode({'role': 'bass'})),
    ]);
    await s.send();
    final no = await say(s, 'no');
    expect(no.calls, isEmpty);
    final again = await say(s, 'yes');
    expect(again.calls, isEmpty);
  });

  test('when every part is there it offers the mix, then the master', () async {
    roles = PartRole.values.toSet();
    final s = session();
    final mix = await say(s, 'mix it');
    s.addResults([
      AiToolResult(call: mix.calls.single, text: jsonEncode({'count': 5, 'measured': true})),
    ]);
    final told = await s.send();
    expect(told.text, contains('master'));
    expect((await say(s, 'ok')).calls.single.name, 'master_song');
  });

  test('errors are told in the language of the user', () async {
    final s = session();
    final t = await say(s, 'کلید و تمپوی کلیپ را پیدا کن');
    expect(t.calls.single.name, 'analyze_audio');
    s.addResults([AiToolResult(call: t.calls.single, text: 'The song has no audio clip.', isError: true)]);
    final told = await s.send();
    expect(told.text, startsWith('نشد'));
  });

  test('questions about the app are answered from the help', () async {
    final s = session();
    final en = await say(s, 'how does comping work?');
    expect(en.calls, isEmpty);
    expect(en.text.toLowerCase(), contains('take'));
    final fa = await say(s, 'جدا کردن استم چطور کار می‌کند؟');
    expect(fa.calls, isEmpty);
    expect(fa.text, isNot(contains('separate_stems')));
  });

  test('what it does not understand gets the list of what it can do', () async {
    final t = await say(session(), 'tell me a joke');
    expect(t.calls, isEmpty);
    expect(t.text, contains('built-in assistant'));
  });

  test('tools the app did not give are never called', () async {
    final s = BuiltinSession(look: () => (roles: const {}, hasAudio: false), tools: const {'play'});
    final t = await say(s, 'mix it');
    expect(t.calls, isEmpty);
  });

  test('the client lists one model and starts sessions', () async {
    final c = BuiltinAssistant(look: () => (roles: const {}, hasAudio: false));
    expect((await c.models()).single.id, 'builtin');
    final s = c.start(
      model: 'builtin',
      system: '',
      tools: const [AiTool(name: 'play', description: '', parameters: {})],
    );
    s.addUser('(From the app: The project changed since you last looked.)\n\nplay');
    expect((await s.send()).calls.single.name, 'play');
  });
}
