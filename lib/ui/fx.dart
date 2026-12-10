// Table look: wood textures (assets/textures/, CC0 from Poly Haven) and
// animated weather drawn over a row by a fragment shader.

import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine.dart';
import 'card_icons.dart';
import 'theme.dart';

class Wood {
  static const _table = AssetImage('assets/textures/table.webp');
  static const _lane = AssetImage('assets/textures/lane.webp');

  /// The table surface: one continuous texture under the whole board.
  static const table = BoxDecoration(
    color: G.bg,
    image: DecorationImage(image: _table, repeat: ImageRepeat.repeat, scale: 1.6, alignment: Alignment.topLeft),
  );

  /// A row: no texture of its own, just a darkening mask over the table it
  /// sits on, so the grain runs on through the groove.
  static BoxDecoration lane({bool active = false}) => BoxDecoration(
        color: const Color(0x70000000),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: active ? G.gold.withValues(alpha: .7) : const Color(0x990E0905), width: 1.5),
        // Light catching the lower lip of the groove (no blur: cheap).
        boxShadow: const [BoxShadow(color: Color(0x40C9A36A), spreadRadius: .5, offset: Offset(0, 1.5))],
      );

  /// Panels (player bars): a raised board, darker, with a lit top edge.
  /// [docked]: flush with the screen edges and the action bar below.
  static BoxDecoration panel({Color border = Colors.transparent, bool docked = false}) => BoxDecoration(
        color: G.wood,
        borderRadius: docked ? const BorderRadius.vertical(top: Radius.circular(12)) : BorderRadius.circular(12),
        border: docked
            ? Border(top: BorderSide(color: border == Colors.transparent ? const Color(0x55C9A36A) : border, width: 2))
            : Border.all(color: border == Colors.transparent ? const Color(0x33C9A36A) : border, width: 2),
        image: DecorationImage(
          image: _lane,
          repeat: ImageRepeat.repeat,
          scale: 2,
          colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: .55), BlendMode.darken),
        ),
        boxShadow: [BoxShadow(color: const Color(0x99000000), offset: Offset(0, docked ? -2 : 3))],
      );
}

/// Inner shadows so a row reads as carved into the table: deep at the top
/// and the left, a soft vignette towards the middle.
class Recess extends StatelessWidget {
  const Recess({super.key});
  @override
  Widget build(BuildContext context) => const IgnorePointer(
        child: Stack(fit: StackFit.expand, children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(8)),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xAA000000), Color(0x00000000), Color(0x00000000), Color(0x55000000)],
                stops: [0, .2, .8, 1],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(8)),
              gradient: LinearGradient(
                colors: [Color(0x66000000), Color(0x00000000), Color(0x00000000), Color(0x44000000)],
                stops: [0, .06, .94, 1],
              ),
            ),
          ),
        ]),
      );
}

/// The row's symbol engraved into the middle of the lane, like on the game
/// board. Only the dark symbol of the row's card icon is kept, and since the
/// icons are tiny it is rebuilt as a smooth mask (see [_EngraveMask]) before
/// being drawn as a groove in the wood.
class RowEngraving extends StatelessWidget {
  final String row;
  final double size;
  const RowEngraving({super.key, required this.row, this.size = 62});

  /// Builds the masks in the background at app start, so they are ready
  /// before the first game opens.
  static Future<void> prewarm() async {
    for (final r in rowKeys) {
      final p = CardIcons.path('row.$r');
      if (p != null) await _EngraveMask.of(p);
    }
  }

  Widget _layer(ui.Image? mask, Color c) => mask == null
      ? Icon(rowIcon(row), size: size * .8, color: c)
      : RawImage(
          image: mask,
          width: size,
          height: size,
          color: c,
          colorBlendMode: BlendMode.srcIn,
          filterQuality: FilterQuality.medium,
        );

  @override
  Widget build(BuildContext context) {
    final path = CardIcons.path('row.$row');
    return IgnorePointer(
      // Centred over the card area, right of the row's score column.
      child: Padding(
        padding: const EdgeInsets.only(left: 89),
        child: Center(
          child: RepaintBoundary(
            child: SizedBox(
              width: size,
              height: size,
              child: FutureBuilder<(ui.Image, ui.Image)?>(
                future: path == null ? null : _EngraveMask.of(path),
                builder: (context, snap) {
                  if (path != null && snap.data == null) return const SizedBox();
                  final (sharp, soft) = snap.data ?? (null, null);
                  return Stack(children: [
                    // Lit lower lip, the cut, and a soft shadow inside the cut.
                    Transform.translate(offset: const Offset(0, 1.0), child: _layer(soft, const Color(0x1FC9A06A))),
                    _layer(sharp, const Color(0x99060302)),
                    Transform.translate(offset: const Offset(0, -.8), child: _layer(soft, const Color(0x40000000))),
                  ]);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Turns a small card icon into a smooth, high-resolution mask of its dark
/// symbol: key out the bright medallion, scale up, blur and re-threshold,
/// which rounds off the pixel steps. Computed once per icon at runtime.
class _EngraveMask {
  static final _cache = <String, Future<(ui.Image, ui.Image)?>>{};

  /// The mask and a blurred copy of it (for the soft shadow), so nothing has
  /// to be blurred while drawing.
  static Future<(ui.Image, ui.Image)?> of(String path) => _cache[path] ??= _build(path).catchError((_) => null);

  static Future<(ui.Image, ui.Image)?> _build(String path) async {
    final data = await rootBundle.load(path);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final src = (await codec.getNextFrame()).image;
    final w = src.width, h = src.height;
    final bytes = (await src.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
    // The pixel work runs off the UI thread so the board doesn't stutter.
    final (sharp, soft) = await Isolate.run(() => _masks(bytes, w, h));
    return (await _image(sharp, _n), await _image(soft, _n));
  }

  static const _n = 384;

  static (Float64List, Float64List) _masks(Uint8List rgbaIn, int w, int h) {
    final px = ByteData.sublistView(rgbaIn);
    // Darkness of the symbol, inside the medallion's inner circle only.
    final m = Float64List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final luma = (px.getUint8(i) * .3 + px.getUint8(i + 1) * .59 + px.getUint8(i + 2) * .11) / 255;
        final a = px.getUint8(i + 3) / 255;
        final r = sqrt(pow(x - (w - 1) / 2, 2) + pow(y - (h - 1) / 2, 2));
        m[y * w + x] = r < w * .41 ? ((.55 - luma) / .3).clamp(0.0, 1.0) * a : 0;
      }
    }
    const n = _n;
    // Bicubic (Catmull-Rom) upscale: smoother diagonals than bilinear.
    double cr(double p0, double p1, double p2, double p3, double t) =>
        p1 + .5 * t * (p2 - p0 + t * (2 * p0 - 5 * p1 + 4 * p2 - p3 + t * (3 * (p1 - p2) + p3 - p0)));
    double at(int x, int y) => m[y.clamp(0, h - 1) * w + x.clamp(0, w - 1)];
    var big = Float64List(n * n);
    for (var y = 0; y < n; y++) {
      final fy = (y + .5) * h / n - .5;
      final y0 = fy.floor(), ty = fy - y0;
      for (var x = 0; x < n; x++) {
        final fx = (x + .5) * w / n - .5;
        final x0 = fx.floor(), tx = fx - x0;
        final rows = [
          for (var j = -1; j <= 2; j++) cr(at(x0 - 1, y0 + j), at(x0, y0 + j), at(x0 + 1, y0 + j), at(x0 + 2, y0 + j), tx)
        ];
        big[y * n + x] = cr(rows[0], rows[1], rows[2], rows[3], ty).clamp(0.0, 1.0);
      }
    }
    // Separable Gaussian blur, then a soft threshold back to crisp edges.
    const sigma = 2.6, rad = 8;
    final k = [for (var i = -rad; i <= rad; i++) exp(-i * i / (2 * sigma * sigma))];
    final ks = k.reduce((a, b) => a + b);
    Float64List pass(Float64List inp, bool horizontal) {
      final out = Float64List(n * n);
      for (var y = 0; y < n; y++) {
        for (var x = 0; x < n; x++) {
          var acc = 0.0;
          for (var i = -rad; i <= rad; i++) {
            final xx = horizontal ? (x + i).clamp(0, n - 1) : x;
            final yy = horizontal ? y : (y + i).clamp(0, n - 1);
            acc += inp[yy * n + xx] * k[i + rad];
          }
          out[y * n + x] = acc / ks;
        }
      }
      return out;
    }

    big = pass(pass(big, true), false);
    final sharp = Float64List(n * n);
    for (var i = 0; i < n * n; i++) {
      // Wide enough ramp to stay anti-aliased after scaling down.
      var a = ((big[i] - .28) / .3).clamp(0.0, 1.0);
      sharp[i] = a * a * (3 - 2 * a);
    }
    final soft = pass(pass(sharp, true), false);
    return (sharp, soft);
  }

  static Future<ui.Image> _image(Float64List alpha, int n) {
    final rgba = Uint8List(n * n * 4);
    for (var i = 0; i < n * n; i++) {
      rgba[i * 4] = 255;
      rgba[i * 4 + 1] = 255;
      rgba[i * 4 + 2] = 255;
      rgba[i * 4 + 3] = (alpha[i] * 255).round();
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, n, n, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }
}

/// A shared, timer-driven clock for the table effects. Unlike an
/// AnimationController it doesn't make Flutter render every display frame:
/// the screen is redrawn only on its ticks, and only while something listens.
/// Whether the table effects animate (Prefs.fx); listened to by effects.
final fxAnimate = ValueNotifier<bool>(true);

class _Clock extends ChangeNotifier {
  final int fps;
  _Clock(this.fps);
  static final weather = _Clock(30);

  final _sw = Stopwatch()..start();
  Timer? _timer;

  /// Seconds, wrapping every 5 minutes to keep shader inputs small.
  double get seconds => (_sw.elapsedMilliseconds / 1000) % 300;

  /// 0..1 over 12 s, for the painter fallbacks.
  double get value => (seconds % 12) / 12;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(Duration(milliseconds: 1000 ~/ fps), (_) => notifyListeners());
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
    }
  }

  // Shared for the app's lifetime.
  @override
  // ignore: must_call_super
  void dispose() {}
}

/// A clock that never ticks, for "remove animations".
class _Still extends _Clock {
  _Still() : super(1);
  static final instance = _Still();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
  @override
  double get seconds => 3;
}

/// Weather over a row: frost (close combat), fog (ranged), rain (siege).
class WeatherFx extends StatefulWidget {
  final String row;
  const WeatherFx({super.key, required this.row});
  @override
  State<WeatherFx> createState() => _WeatherFxState();
}

class _WeatherFxState extends State<WeatherFx> {
  static Future<ui.FragmentProgram?>? _program;
  static Future<ui.Image?>? _noise;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _program ??= ui.FragmentProgram.fromAsset('shaders/weather.frag').then<ui.FragmentProgram?>((p) => p).catchError((_) => null);
    _noise ??= rootBundle
        .load('assets/textures/noise.png')
        .then((d) => ui.instantiateImageCodec(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes)))
        .then((c) => c.getNextFrame())
        .then<ui.Image?>((f) => f.image)
        .catchError((_) => null);
    Future.wait([_program!, _noise!]).then((r) {
      final p = r[0] as ui.FragmentProgram?, n = r[1] as ui.Image?;
      if (mounted && p != null && n != null) {
        setState(() => _shader = p.fragmentShader()..setImageSampler(0, n));
      }
    });
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kind = switch (widget.row) { 'melee' => 0.0, 'ranged' => 1.0, _ => 2.0 };
    // Respect "remove animations" in the system settings.
    final clock = MediaQuery.of(context).disableAnimations || !fxAnimate.value ? _Still.instance : _Clock.weather;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _shader != null
              ? _ShaderPainter(
                  _shader!,
                  clock,
                  kind,
                  // Render scale in physical pixels: rain needs sharp thin
                  // streaks, fog and frost are soft and can be cheaper.
                  MediaQuery.devicePixelRatioOf(context) * (kind == 2 ? 1.0 : (kind == 1 ? .5 : .75)),
                )
              : switch (widget.row) {
                  'melee' => _FrostPainter(clock),
                  'ranged' => _FogPainter(clock),
                  _ => _RainPainter(clock),
                },
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _ShaderPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final _Clock t;
  final double kind;
  final double scale;
  _ShaderPainter(this.shader, this.t, this.kind, this.scale) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    // Rendered into an image at [scale] pixels per logical pixel, then drawn
    // over the row; the shader works in pixels of that image.
    final w = (size.width * scale).ceil(), h = (size.height * scale).ceil();
    if (w <= 0 || h <= 0) return;
    shader
      ..setFloat(0, w.toDouble())
      ..setFloat(1, h.toDouble())
      // Everything drifts slowly; rain falls a little faster than the rest.
      ..setFloat(2, t.seconds * (kind == 2 ? .55 : .35))
      ..setFloat(3, kind);
    final rec = ui.PictureRecorder();
    Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..shader = shader);
    final pic = rec.endRecording();
    final img = pic.toImageSync(w, h);
    pic.dispose();
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium);
    img.dispose();
  }

  @override
  bool shouldRepaint(_ShaderPainter old) => old.shader != shader || old.kind != kind || old.scale != scale;
}

// Fallbacks when the shader is unavailable.

// ---------------- Frost ----------------

class _FrostPainter extends CustomPainter {
  final _Clock t;
  _FrostPainter(this.t) : super(repaint: t);

  static final _crystals = _makeCrystals();

  /// Ice crystals as branching strokes. Coordinates are in row heights, so
  /// the shapes keep their proportions; x runs up to 10 row heights.
  static List<List<Offset>> _makeCrystals() {
    final r = Random(3);
    final out = <List<Offset>>[];
    void branch(Offset p, double a, double len, int depth) {
      final q = p + Offset(cos(a), sin(a)) * len;
      out.add([p, q]);
      if (depth == 0) return;
      for (final s in [-1, 1]) {
        if (r.nextDouble() < .7) {
          branch(p + (q - p) * (.35 + r.nextDouble() * .4), a + s * (.8 + r.nextDouble() * .4), len * .5, depth - 1);
        }
      }
      branch(q, a + (r.nextDouble() - .5) * .4, len * .65, depth - 1);
    }

    // Seeds on the top and bottom edges, growing inwards.
    for (var i = 0; i < 16; i++) {
      final top = i.isEven;
      final p = Offset(i * .62 + r.nextDouble() * .4, top ? 0 : 1);
      final a = (top ? pi / 2 : -pi / 2) + (r.nextDouble() - .5) * 1.3;
      branch(p, a, .16 + r.nextDouble() * .12, 2);
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(8));
    // Icy wash, strongest on the left.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x8845789E), Color(0x4430526E), Color(0x22203A50)],
          stops: [0, .4, 1],
        ).createShader(rect),
    );
    // Frost creeping in from the edges.
    canvas.drawRRect(
      rr.deflate(2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..color = const Color(0x55DDF2FF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawRRect(
      rr.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x88E8F6FF),
    );
    final shimmer = .38 + .14 * sin(t.value * 2 * pi);
    final line = Paint()
      ..color = Color.fromRGBO(230, 246, 255, shimmer)
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    final h = size.height;
    for (final c in _crystals) {
      if (c[0].dx * h > size.width) continue;
      canvas.drawLine(c[0] * h, c[1] * h, line);
    }
  }

  @override
  bool shouldRepaint(_FrostPainter old) => false;
}

// ---------------- Fog ----------------

class _FogPainter extends CustomPainter {
  final _Clock t;
  _FogPainter(this.t) : super(repaint: t);

  static final _puffs = () {
    final r = Random(11);
    return [
      for (var i = 0; i < 9; i++) (r.nextDouble(), .2 + r.nextDouble() * .6, .35 + r.nextDouble() * .4, .5 + r.nextDouble()),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = const Color(0x2ED8DCE0));
    for (final (x0, y, rad, speed) in _puffs) {
      // Drift to the right and wrap around.
      final x = ((x0 + t.value * speed) % 1.4 - .2) * size.width;
      final c = Offset(x, y * size.height);
      final radius = rad * size.height * 1.6;
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..shader = RadialGradient(colors: const [Color(0x55E6E9EC), Color(0x00E6E9EC)])
              .createShader(Rect.fromCircle(center: c, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_FogPainter old) => false;
}

// ---------------- Rain ----------------

class _RainPainter extends CustomPainter {
  final _Clock t;
  _RainPainter(this.t) : super(repaint: t);

  static final _drops = () {
    final r = Random(5);
    return [for (var i = 0; i < 70; i++) (r.nextDouble(), r.nextDouble(), .6 + r.nextDouble() * .8)];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x55223344), Color(0x33223344)],
        ).createShader(rect),
    );
    final p = Paint()
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    const slant = Offset(-5, 14);
    for (final (x, y0, speed) in _drops) {
      final y = ((y0 + t.value * 9 * speed) % 1.2 - .1) * size.height;
      final start = Offset(x * (size.width + 30), y);
      p.color = Color.fromRGBO(190, 215, 235, .25 + .3 * (speed - .6));
      canvas.drawLine(start, start + slant * speed, p);
    }
    // Puddle sheen along the bottom.
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - 6, size.width, 6),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00AACCE6), Color(0x44AACCE6)],
        ).createShader(Rect.fromLTWH(0, size.height - 6, size.width, 6)),
    );
  }

  @override
  bool shouldRepaint(_RainPainter old) => false;
}

/// A life gem: a faceted ruby rendered once by a fragment shader
/// (shaders/gem.frag) into a cached image, so it costs nothing per frame.
/// [lit] false shows a lost, empty gem.
class RubyGem extends StatelessWidget {
  final bool lit;
  final double size;
  const RubyGem({super.key, required this.lit, this.size = 22});

  static Future<ui.FragmentProgram?>? _program;
  static final _cache = <String, Future<ui.Image?>>{};

  static Future<ui.Image?> _render(bool lit, int px) => _cache['$lit/$px'] ??= () async {
        _program ??= ui.FragmentProgram.fromAsset('shaders/gem.frag').then<ui.FragmentProgram?>((p) => p).catchError((_) => null);
        final p = await _program;
        if (p == null) return null;
        final sh = p.fragmentShader()
          ..setFloat(0, px.toDouble())
          ..setFloat(1, px.toDouble())
          // A moment when the light sits nicely on the upper facets.
          ..setFloat(2, 1.6)
          ..setFloat(3, lit ? 1 : 0);
        final rec = ui.PictureRecorder();
        Canvas(rec).drawRect(Rect.fromLTWH(0, 0, px.toDouble(), px.toDouble()), Paint()..shader = sh);
        final pic = rec.endRecording();
        final img = await pic.toImage(px, px);
        pic.dispose();
        sh.dispose();
        return img;
      }();

  Widget _fallback() => SizedBox.square(
        dimension: size,
        child: Center(
          child: Transform.rotate(
            angle: pi / 4,
            child: Container(
              width: size * .62,
              height: size * .62,
              decoration: BoxDecoration(
                color: lit ? const Color(0xFFC0122C) : Colors.transparent,
                border: Border.all(color: G.gold, width: 2),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final px = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return FutureBuilder<ui.Image?>(
      future: _render(lit, px),
      builder: (context, snap) => snap.data == null
          ? _fallback()
          : RawImage(image: snap.data, width: size, height: size, filterQuality: FilterQuality.medium),
    );
  }
}
