import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Shows what [child] looked like the last time, until it changes.
///
/// Most of a frame is the same as in the one before: grids, clips, notes,
/// buttons, names. With Skia the engine can keep such a picture as a texture,
/// but by itself it does so only for what it takes to be complex, and
/// thousands of rectangles are not. Every picture in here asks for it (see
/// "Drawing" in docs/ARCHITECTURE.md).
///
/// It is a [RepaintBoundary]: one change draws everything in it again. What
/// moves by itself (meters, play positions, clocks) needs a boundary of its
/// own below this.
class Still extends SingleChildRenderObjectWidget {
  const Still({super.key, super.child});

  @override
  RenderStill createRenderObject(BuildContext context) => RenderStill();
}

class RenderStill extends RenderRepaintBoundary {
  @override
  OffsetLayer updateCompositedLayer({required covariant OffsetLayer? oldLayer}) => oldLayer ?? _StillLayer();
}

class _StillLayer extends OffsetLayer {
  @override
  void append(Layer child) {
    if (child is PictureLayer) child.isComplexHint = true;
    super.append(child);
  }
}
