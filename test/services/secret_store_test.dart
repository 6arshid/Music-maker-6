import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/features/narration/narration_prefs.dart';
import 'package:edner_records_6/services/secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const secrets = SecretStore();

  test('what was sealed opens again, and does not show the secret', () {
    for (final secret in ['test-key', 'کلید آزمون', 'x' * 5000]) {
      final sealed = secrets.seal(secret)!;
      expect(sealed, isNot(contains(secret)));
      expect(secrets.isSealed(sealed), isTrue);
      expect(secrets.open(sealed), secret);
    }
  }, skip: !Platform.isWindows);

  test('nothing is sealed as nothing; plain text stays readable', () {
    expect(secrets.seal(''), '');
    expect(secrets.open(''), '');
    expect(secrets.open('plain'), 'plain');
  });

  test('what cannot be opened here is no key', () {
    expect(secrets.open('dpapi:AAAA'), isNull);
    expect(secrets.open('dpapi:***'), isNull);
    expect(secrets.open('dpapi:'), isNull);
  });

  test('a key an earlier version wrote in plain text is sealed when read', () async {
    SharedPreferences.setMockInitialValues({'narration.apiKey': 'test-key'});
    final prefs = await SharedPreferences.getInstance();
    Future<String> read() async {
      final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      return c.read(narrationPrefsProvider).apiKey;
    }

    expect(await read(), 'test-key');
    expect(prefs.getString('narration.apiKey'), startsWith('dpapi:'));
    expect(await read(), 'test-key');
  }, skip: !Platform.isWindows);
}
