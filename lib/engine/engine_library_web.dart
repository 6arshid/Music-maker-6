import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

/// A browser always loads the engine from `pkg/`; there are no paths.
ExternalLibrary openEngineLibrary(String path) => throw UnsupportedError('no engine files in a browser');
