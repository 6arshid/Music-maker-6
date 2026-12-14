import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../src/rust/api/engine.dart' as rust;
import '../src/rust/frb_generated.dart';

/// Facts about the native engine as the UI needs them.
class EngineInfoData {
  const EngineInfoData({required this.name, required this.version, required this.ppq});
  final String name;
  final String version;
  final int ppq;
}

/// Seam between the UI and the Rust engine, so widgets and tests do not
/// depend on the native library being loaded.
abstract interface class EngineApi {
  /// null when the native library could not be loaded.
  EngineInfoData? get info;
  String? get loadError;
}

class RustEngineApi implements EngineApi {
  RustEngineApi._(this.info, this.loadError);

  @override
  final EngineInfoData? info;
  @override
  final String? loadError;

  /// Loads the native library. Never throws: the UI stays usable and shows
  /// the error if the engine is missing.
  static Future<RustEngineApi> load() async {
    try {
      await RustLib.init();
      final i = rust.engineInfo();
      return RustEngineApi._(EngineInfoData(name: i.name, version: i.version, ppq: i.ppq), null);
    } catch (e) {
      return RustEngineApi._(null, e.toString());
    }
  }
}

/// A fixed engine description for tests and the design board goldens.
class FakeEngineApi implements EngineApi {
  const FakeEngineApi({
    this.info = const EngineInfoData(name: 'mm6_engine', version: '0.1.0', ppq: 960),
    this.loadError,
  });
  @override
  final EngineInfoData? info;
  @override
  final String? loadError;
}

final engineApiProvider = Provider<EngineApi>((ref) => const FakeEngineApi(info: null, loadError: 'not initialised'));
