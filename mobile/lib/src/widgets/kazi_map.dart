import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/theme.dart';
import '../data/models.dart';

/// Basemap keys, set at build time from a git-ignored file:
///   flutter build apk --dart-define-from-file=dart_defines.json
/// With a CARTO key the map is Voyager / Dark Matter; without one it falls
/// back to Esri's keyless grey canvas, so a build never shows a blank map.
const _cartoKey = String.fromEnvironment('KAZI_CARTO_KEY');
const _esriKey = String.fromEnvironment('KAZI_MAP_KEY');

String _esri(String layer) =>
    'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/$layer/MapServer/tile/{z}/{y}/{x}'
    '${_esriKey.isEmpty ? '' : '?token=$_esriKey'}';

/// The basemap every KAZI map draws.
///
/// CARTO Voyager by day — soft colours, main roads that stand out, quiet
/// labels: the ride-hailing look Bolt and Uber use — and Dark Matter by night,
/// so the workers and jobs drawn on top are what the eye lands on. These
/// replace the standard OpenStreetMap tiles, which looked busy, needed a colour
/// filter over the whole layer (a full repaint every frame, felt as jank on
/// Android) and are not meant for app traffic under OSM's tile policy.
List<Widget> kaziTiles(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  if (_cartoKey.isNotEmpty) {
    return [
      TileLayer(
        urlTemplate:
            'https://{s}.basemaps.cartocdn.com/'
            '${dark ? 'dark_all' : 'rastertiles/voyager'}'
            '/{z}/{x}/{y}{r}.png?key=$_cartoKey',
        // Four hosts, so a screenful of tiles downloads in parallel.
        subdomains: const ['a', 'b', 'c', 'd'],
        // Sharp @2x tiles on high-density phone screens.
        retinaMode: RetinaMode.isHighDensity(context),
        userAgentPackageName: 'com.kazi.kazi_mobile',
        maxZoom: 20,
      ),
    ];
  }
  // Keyless fallback: the grey canvas, then its labels as their own layer.
  final tone = dark ? 'Dark' : 'Light';
  return [
    for (final layer in ['Base', 'Reference'])
      TileLayer(
        urlTemplate: _esri('World_${tone}_Gray_$layer'),
        userAgentPackageName: 'com.kazi.kazi_mobile',
        maxNativeZoom: 16,
        maxZoom: 19,
      ),
  ];
}

/// Who to credit on the map, for whichever basemap is in use.
const kaziMapCredits = _cartoKey == ''
    ? ['OpenStreetMap contributors', 'Esri, HERE, Garmin']
    : ['OpenStreetMap contributors', 'CARTO'];

/// The basemap's own land colour, so tiles still loading read as map rather
/// than as a grey box.
Color kaziMapBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? (_cartoKey == '' ? const Color(0xFF3B3B3B) : const Color(0xFF0E0E0E))
    : (_cartoKey == '' ? const Color(0xFFEDEDED) : const Color(0xFFF7F5F2));

/// The KAZI map: a quiet, ride-hailing style basemap under the brand markers.
class KaziMap extends StatefulWidget {
  const KaziMap({
    super.key,
    required this.home,
    this.workers = const [],
    this.route,
    this.radiusMeters,
    this.focusedWorkerId,
    this.onWorkerTap,
    this.height = 260,
    this.searching = false,
    this.workersAsDots = false,
    this.extraMarkers = const [],
    this.tagWithName = false,
    this.overlayTop = 0,
  });

  final LatLng home;
  final List<Worker> workers;
  final List<LatLng>? route;
  final double? radiusMeters;
  final String? focusedWorkerId;
  final void Function(Worker worker)? onWorkerTap;
  final double height;

  /// Draws expanding rings out from [home]. Used while the job is still
  /// looking for someone, so an empty map reads as a search running rather
  /// than as nothing happening.
  final bool searching;

  /// Workers as plain dots — where they are, nothing about them. For a worker
  /// looking at the map, other workers are context, not people to hire, so
  /// their names and prices stay off it.
  final bool workersAsDots;

  /// Anything else to pin (jobs, on a worker's map). Included in the fit.
  final List<Marker> extraMarkers;

  /// Height of whatever floats over the top of the map (a summary card,
  /// filter chips), so framing keeps every marker below it.
  final double overlayTop;

  /// Tags show the worker's first name instead of a price: for someone
  /// already hired, the price is settled and who is coming is the point.
  final bool tagWithName;

  @override
  State<KaziMap> createState() => _KaziMapState();
}

/// The most worker tags drawn at once.
const _maxTags = 8;

class _KaziMapState extends State<KaziMap> with TickerProviderStateMixin {
  final _controller = MapController();

  /// Drives camera moves, so reframing glides instead of jumping.
  late final AnimationController _camera = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  VoidCallback? _cameraStep;

  /// Drives workers from where they were to where the last poll put them, so
  /// a worker on the way slides along the road instead of teleporting.
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    value: 1,
  );
  final _from = <String, LatLng>{};
  final _to = <String, LatLng>{};

  bool get _calm => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void initState() {
    super.initState();
    for (final w in widget.workers) {
      _to[w.id] = LatLng(w.lat, w.lng);
    }
  }

  @override
  void dispose() {
    _camera.dispose();
    _glide.dispose();
    super.dispose();
  }

  /// Where a worker is drawn right now: part-way along their last move.
  LatLng _shown(Worker w) {
    final to = _to[w.id] ?? LatLng(w.lat, w.lng);
    final from = _from[w.id];
    if (from == null || _glide.value >= 1) return to;
    final t = Curves.easeInOutCubic.transform(_glide.value);
    return LatLng(
      from.latitude + (to.latitude - from.latitude) * t,
      from.longitude + (to.longitude - from.longitude) * t,
    );
  }

  void _retarget(List<Worker> workers) {
    var moved = false;
    final next = <String, LatLng>{};
    for (final w in workers) {
      final target = LatLng(w.lat, w.lng);
      final was = _to[w.id];
      if (was != null && was != target) {
        _from[w.id] = _shown(w);
        moved = true;
      } else {
        _from.remove(w.id);
      }
      next[w.id] = target;
    }
    _to
      ..clear()
      ..addAll(next);
    _from.removeWhere((id, _) => !next.containsKey(id));
    if (moved && !_calm) {
      _glide.forward(from: 0);
    } else {
      _glide.value = 1;
    }
  }

  /// Glides the camera to [target] — or jumps, if motion is turned down.
  void _moveTo(MapCamera target) {
    // A camera with no finite zoom or centre (a fit on a map not laid out
    // yet) would poison every tile and line drawn after it.
    if (!mounted ||
        !target.zoom.isFinite ||
        !target.center.latitude.isFinite ||
        !target.center.longitude.isFinite) {
      return;
    }
    _camera.stop();
    if (_cameraStep != null) _camera.removeListener(_cameraStep!);
    final start = _controller.camera;
    if (_calm) {
      _controller.move(target.center, target.zoom);
      return;
    }
    final curve = CurvedAnimation(
      parent: _camera,
      curve: Curves.easeInOutCubic,
    );
    _cameraStep = () {
      final t = curve.value;
      _controller.move(
        LatLng(
          start.center.latitude +
              (target.center.latitude - start.center.latitude) * t,
          start.center.longitude +
              (target.center.longitude - start.center.longitude) * t,
        ),
        start.zoom + (target.zoom - start.zoom) * t,
      );
    };
    _camera
      ..addListener(_cameraStep!)
      ..forward(from: 0);
  }

  /// Identifies the marker set, so the camera is only refitted when who is on
  /// the map actually changes — not on every rebuild, which would fight the
  /// customer panning around.
  String get _markerKey => [
    ...widget.workers.map((w) => w.id),
    ...widget.extraMarkers.map(
      (m) => '${m.point.latitude},${m.point.longitude}',
    ),
  ].join(',');

  @override
  void didUpdateWidget(KaziMap old) {
    super.didUpdateWidget(old);
    final before = [
      ...old.workers.map((w) => w.id),
      ...old.extraMarkers.map(
        (m) => '${m.point.latitude},${m.point.longitude}',
      ),
    ].join(',');
    _retarget(widget.workers);
    if (before != _markerKey) {
      // After the frame: fitting during build would drive the camera while the
      // map is still laying itself out.
      WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
    }
    // A worker picked from the list: bring them to the middle, the way a
    // ride-hailing map follows the driver you tapped.
    final focus = widget.focusedWorkerId;
    if (focus != null && focus != old.focusedWorkerId) {
      final w = widget.workers.where((w) => w.id == focus).firstOrNull;
      if (w != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final cam = _controller.camera;
          _moveTo(
            cam.withPosition(
              center: LatLng(w.lat, w.lng),
              zoom: cam.zoom < 15 ? 15 : cam.zoom,
            ),
          );
        });
      }
    }
  }

  void _fit() {
    if (!mounted) return;
    final bounds = _bounds();
    if (bounds == null) return;
    _moveTo(
      CameraFit.bounds(
        bounds: bounds,
        padding: _fitPadding(),
        maxZoom: 17,
      ).fit(_controller.camera),
    );
  }

  LatLngBounds? _bounds() {
    final points = <LatLng>[
      widget.home,
      if (widget.route != null) ...widget.route!,
      for (final w in widget.workers) LatLng(w.lat, w.lng),
      for (final m in widget.extraMarkers) m.point,
    ];
    if (points.length < 2) return null;
    final b = LatLngBounds.fromPoints(points);
    // Everyone on one spot — a worker standing at the customer's door, the
    // same pin twice — is a box with no size, and fitting it asks for an
    // infinite zoom: the map threw "Infinity or NaN" right after a bid was
    // accepted. Give it at least a few hundred metres to frame.
    const minSpan = 0.003; // degrees, about 330 m
    final latPad = (minSpan - (b.north - b.south)) / 2;
    final lngPad = (minSpan - (b.east - b.west)) / 2;
    if (latPad <= 0 && lngPad <= 0) return b;
    return LatLngBounds(
      LatLng(
        b.south - (latPad > 0 ? latPad : 0),
        b.west - (lngPad > 0 ? lngPad : 0),
      ),
      LatLng(
        b.north + (latPad > 0 ? latPad : 0),
        b.east + (lngPad > 0 ? lngPad : 0),
      ),
    );
  }

  EdgeInsets _fitPadding() {
    if (widget.route != null && widget.route!.length > 1) {
      return EdgeInsets.only(
        left: 48,
        right: 48,
        top: 48 + widget.overlayTop,
        bottom: 48,
      );
    }
    // A marker is drawn centred on its point, so a wide one (a 132dp job pin)
    // needs half its width of room or it is cut by the map's edge.
    var side = 46.0;
    for (final m in widget.extraMarkers) {
      if (m.width / 2 + 8 > side) side = m.width / 2 + 8;
    }
    // Extra room at the top so a marker cannot sit under the status strip.
    return EdgeInsets.only(
      left: side,
      right: side,
      top: 78 + widget.overlayTop,
      bottom: 36,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;

    final bounds = _bounds();

    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: FlutterMap(
          mapController: _controller,
          options: MapOptions(
            // The basemap's own land colour, so tiles still loading read as
            // map rather than as a grey box.
            backgroundColor: kaziMapBackground(context),
            initialCenter: widget.home,
            initialZoom: 14,
            initialCameraFit: bounds == null
                ? null
                : CameraFit.bounds(
                    bounds: bounds,
                    padding: _fitPadding(),
                    maxZoom: 17,
                  ),
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
            ),
          ),
          children: [
            ...kaziTiles(context),
            if (widget.radiusMeters != null)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: widget.home,
                    radius: widget.radiusMeters!,
                    useRadiusInMeter: true,
                    color: c.brand.withValues(alpha: 0.06),
                    borderColor: c.brand,
                    borderStrokeWidth: 1,
                  ),
                ],
              ),
            if (widget.route != null && widget.route!.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: widget.route!,
                    strokeWidth: 5,
                    color: c.brand,
                  ),
                ],
              ),
            if (widget.searching)
              MarkerLayer(
                markers: [
                  Marker(
                    point: widget.home,
                    width: 260,
                    height: 260,
                    child: _Radar(color: c.brand),
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                Marker(
                  point: widget.home,
                  width: 72,
                  height: 72,
                  // The radar already pulses while searching; two pulses
                  // from one point read as noise.
                  child: _UserPuck(pulse: !widget.searching),
                ),
              ],
            ),
            AnimatedBuilder(
              animation: _glide,
              builder: (context, _) => MarkerLayer(
                markers: [
                  if (widget.workersAsDots)
                    for (final w in widget.workers)
                      Marker(
                        key: ValueKey('dot-${w.id}'),
                        point: _shown(w),
                        width: 14,
                        height: 14,
                        child: _PopIn(
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: c.ink3.withValues(alpha: 0.75),
                              border: Border.all(color: c.surface, width: 2.5),
                            ),
                          ),
                        ),
                      ),
                  for (final m in widget.extraMarkers)
                    Marker(
                      key: m.key,
                      point: m.point,
                      width: m.width,
                      height: m.height,
                      alignment: m.alignment,
                      rotate: m.rotate,
                      child: _PopIn(child: m.child),
                    ),
                  // The nearest few, not everyone: past about eight the tags
                  // pile up into an unreadable stack. The list has the rest.
                  for (final w
                      in widget.workersAsDots
                          ? const <Worker>[]
                          : widget.workers.take(_maxTags))
                    Marker(
                      key: ValueKey('tag-${w.id}'),
                      point: _shown(w),
                      width: 180,
                      height: 34,
                      // Centred so the tag is as wide as its text; the marker
                      // box is only the space it may use.
                      child: Center(
                        child: _PopIn(
                          child: AnimatedScale(
                            // The picked worker lifts a little off the map.
                            scale: w.id == widget.focusedWorkerId ? 1.12 : 1,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutBack,
                            child: _PriceChip(
                              worker: w,
                              nameOnly: widget.tagWithName,
                              focused: w.id == widget.focusedWorkerId,
                              onTap: widget.onWorkerTap == null
                                  ? null
                                  : () => widget.onWorkerTap!(w),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            RichAttributionWidget(
              attributions: [
                for (final c in kaziMapCredits) TextSourceAttribution(c),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Three rings expanding out of the customer's pin on a staggered loop.
///
/// Deliberately drawn in screen space rather than as map circles: it reads as
/// the app widget.searching, not as a real coverage radius, and it keeps its size when
/// the user zooms.
class _Radar extends StatefulWidget {
  const _Radar({required this.color});
  final Color color;

  @override
  State<_Radar> createState() => _RadarState();
}

class _RadarState extends State<_Radar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(
            painter: _RadarPainter(progress: _c.value, color: widget.color),
          ),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  static const _rings = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final maxRadius = size.shortestSide / 2;

    for (var i = 0; i < _rings; i++) {
      // Stagger the rings so one is always leaving the pin as another fades.
      final t = (progress + i / _rings) % 1.0;
      final radius = maxRadius * Curves.easeOut.transform(t);
      final fade = (1 - t).clamp(0.0, 1.0);

      canvas.drawCircle(
        centre,
        radius,
        Paint()..color = color.withValues(alpha: 0.10 * fade),
      );
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = color.withValues(alpha: 0.45 * fade),
      );
    }
  }

  @override
  bool shouldRepaint(_RadarPainter old) =>
      old.progress != progress || old.color != color;
}

/// Where you are, the way ride-hailing apps draw it: a solid brand dot in a
/// white ring, lifted by a soft shadow, with a halo breathing out of it.
///
/// Replaces a house icon in a circle, which read as a building on the map
/// rather than as "you".
class _UserPuck extends StatefulWidget {
  const _UserPuck({this.pulse = true});
  final bool pulse;

  @override
  State<_UserPuck> createState() => _UserPuckState();
}

class _UserPuckState extends State<_UserPuck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_UserPuck old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.pulse && !still) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    // Its own layer: the halo repaints every frame, the map under it need not.
    return RepaintBoundary(
      child: IgnorePointer(
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.pulse)
              AnimatedBuilder(
                animation: _c,
                builder: (_, __) {
                  final t = Curves.easeOut.transform(_c.value);
                  return Container(
                    width: 22 + 50 * t,
                    height: 22 + 50 * t,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.brand.withValues(alpha: 0.22 * (1 - t)),
                    ),
                  );
                },
              ),
            // A constant soft field, so the puck is findable between pulses.
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.brand.withValues(alpha: 0.14),
              ),
            ),
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: c.brand,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3.5),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.30),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grows a marker into place the first time it appears, with a small
/// overshoot, so pins arrive instead of blinking on.
class _PopIn extends StatelessWidget {
  const _PopIn({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (_, t, child) => Transform.scale(
        scale: 0.4 + 0.6 * t,
        child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
      ),
      child: child,
    );
  }
}

/// "15k", "from 12k", or a first name: the shortest thing that tells pins
/// apart. Full amounts ("TSh 15,000") made every tag wide enough to cover its
/// neighbours, and a worker with no quote yet read "TSh 0".
String _label(Worker w) {
  String k(int n) => n >= 1000
      ? '${(n / 1000).toStringAsFixed(n % 1000 == 0 ? 0 : 1)}k'
      : '$n';
  final quote = w.quotedPrice ?? 0;
  if (quote > 0) return k(quote);
  final prices = w.priceItems.map((p) => p.amount).where((a) => a > 0).toList()
    ..sort();
  if (prices.isNotEmpty) return 'from ${k(prices.first)}';
  return w.name.split(' ').first;
}

class _PriceChip extends StatelessWidget {
  const _PriceChip({
    required this.worker,
    required this.focused,
    this.onTap,
    this.nameOnly = false,
  });
  final Worker worker;
  final bool nameOnly;
  final bool focused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: focused ? c.brand : c.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: focused ? c.brand : c.line),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.24),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: focused ? Colors.white24 : c.brandSoft,
                shape: BoxShape.circle,
              ),
              child: Text(
                worker.initials.characters.first,
                style: sans(
                  10,
                  weight: 700,
                  color: focused ? Colors.white : c.brand,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              nameOnly ? worker.name.split(' ').first : _label(worker),
              style: sans(
                11,
                weight: 700,
                color: focused ? Colors.white : c.ink,
              ),
            ),
            // Price alone is half the decision. A rating beside it is what
            // stops the cheapest pin always looking like the best one.
            if (worker.ratingCount > 0) ...[
              const SizedBox(width: 5),
              Icon(
                Icons.star_rounded,
                size: 11,
                color: focused ? Colors.white70 : c.accent,
              ),
              const SizedBox(width: 1),
              Text(
                worker.rating.toStringAsFixed(1),
                style: sans(
                  10.5,
                  weight: 700,
                  color: focused ? Colors.white70 : c.ink2,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
