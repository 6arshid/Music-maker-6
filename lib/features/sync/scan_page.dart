import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:zxing2/qrcode.dart';

import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/icon.dart';
import '../../l10n/app_localizations.dart';
import '../../services/sync/sync_pairing.dart';

/// Reads the code of another device with the camera. Null when the user
/// goes back.
Future<SyncLink?> scanCode(BuildContext context) => Navigator.of(context).push<SyncLink>(
  PageRouteBuilder(
    transitionDuration: context.motion(Motion.fast),
    reverseTransitionDuration: context.motion(Motion.fast),
    pageBuilder: (_, _, _) => const ScanPage(),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ),
);

/// The brightness of a picture: a byte for each point, [stride] for a row.
typedef Luminance = ({Uint8List bytes, int stride, int width, int height});

/// The text of the QR code in a picture, or null. Runs in an isolate.
String? readQrCode(Luminance p) {
  try {
    final source = RGBLuminanceSource.crop(
      Int8List.view(p.bytes.buffer, p.bytes.offsetInBytes, p.bytes.length),
      p.stride,
      p.bytes.length ~/ p.stride,
      0,
      0,
      p.width,
      p.height,
    );
    return QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source)), hints: _hints).text;
  } on Object {
    // No code in it, or not sharp enough.
    return null;
  }
}

final _hints = DecodeHints()..put(DecodeHintType.tryHarder);

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> with WidgetsBindingObserver {
  CameraController? _camera;
  bool _starting = false;
  bool _away = false;
  bool _failed = false;
  bool _other = false;
  bool _reading = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_camera?.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The camera belongs to whatever is in front.
    if (state == AppLifecycleState.paused) {
      _away = true;
      final camera = _camera;
      setState(() => _camera = null);
      unawaited(camera?.dispose());
    } else if (state == AppLifecycleState.resumed && _away) {
      _away = false;
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    // Two at once get in each other's way, and then no picture is ever read.
    if (_starting || _camera != null) return;
    _starting = true;
    CameraController? camera;
    try {
      final all = await availableCameras();
      if (all.isEmpty) throw CameraException('none', '');
      final back = all.where((c) => c.lensDirection == CameraLensDirection.back).firstOrNull ?? all.first;
      camera = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await camera.initialize();
      if (mounted && !_away) await camera.startImageStream(_look);
      if (!mounted || _away) {
        await camera.dispose();
      } else {
        setState(() {
          _camera = camera;
          _failed = false;
        });
      }
    } on Exception {
      unawaited(camera?.dispose().catchError((Object _) {}));
      if (mounted) setState(() => _failed = true);
    } finally {
      _starting = false;
      // Back again before the camera was put away.
      if (mounted && !_away && _camera == null && !_failed) unawaited(_start());
    }
  }

  Future<void> _look(CameraImage image) async {
    if (_reading || _done || !mounted) return;
    _reading = true;
    try {
      final y = image.planes.first;
      final text = await compute(readQrCode, (
        bytes: y.bytes,
        stride: y.bytesPerRow,
        width: image.width,
        height: image.height,
      ));
      if (text == null || _done || !mounted) return;
      final link = SyncLink.parse(text);
      if (link == null) return setState(() => _other = true);
      _done = true;
      Navigator.of(context).pop(link);
    } finally {
      _reading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final l = L10n.of(context);
    final camera = _camera;
    return ColoredBox(
      color: c.bg,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: Sp.x3),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.hairline)),
              ),
              child: Row(
                children: [
                  Container(width: 8, height: 8, color: c.accent),
                  const SizedBox(width: Sp.x3),
                  Expanded(
                    child: Text(
                      l.scanTitle,
                      style: t.title.copyWith(color: c.text1, decoration: TextDecoration.none),
                    ),
                  ),
                  Mm6Button(
                    icon: Mm6Icons.close,
                    height: 36,
                    minWidth: 36,
                    semanticLabel: l.dialogCancel,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (camera != null) CameraPreview(camera),
                  if (camera != null)
                    FractionallySizedBox(
                      widthFactor: 0.7,
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: Radii.panelBr,
                            border: Border.all(color: c.accent, width: 2),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Sp.x4),
              child: Text(
                _failed
                    ? l.scanNoCamera
                    : _other
                    ? l.scanOther
                    : l.scanText,
                textAlign: TextAlign.center,
                style: t.body.copyWith(
                  color: _failed || _other ? c.recordText : c.text2,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
