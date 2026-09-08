import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/formatting.dart';
import '../core/theme.dart';
import '../data/models.dart';

/// OpenStreetMap view tinted to the KAZI palette.
///
/// Light mode desaturates the raster; dark mode inverts it, so the map sits
/// under the brand colours instead of fighting them.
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

  @override
  State<KaziMap> createState() => _KaziMapState();
}

class _KaziMapState extends State<KaziMap> {
  final _controller = MapController();

  /// Identifies the marker set, so the camera is only refitted when who is on
  /// the map actually changes — not on every rebuild, which would fight the
  /// customer panning around.
  String get _markerKey => widget.workers.map((w) => w.id).join(',');

  @override
  void didUpdateWidget(KaziMap old) {
    super.didUpdateWidget(old);
    if (old.workers.map((w) => w.id).join(',') != _markerKey) {
      // After the frame: fitting during build would drive the camera while the
      // map is still laying itself out.
      WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
    }
  }

  void _fit() {
    if (!mounted) return;
    final bounds = _bounds();
    if (bounds == null) return;
    _controller.fitCamera(
      CameraFit.bounds(bounds: bounds, padding: _fitPadding()),
    );
  }

  LatLngBounds? _bounds() {
    final points = <LatLng>[
      widget.home,
      if (widget.route != null) ...widget.route!,
      for (final w in widget.workers) LatLng(w.lat, w.lng),
    ];
    return points.length > 1 ? LatLngBounds.fromPoints(points) : null;
  }

  EdgeInsets _fitPadding() => widget.route != null && widget.route!.length > 1
      ? const EdgeInsets.all(48)
      // Extra room at the top so a marker cannot sit under the status strip or
      // be clipped by the map's own edge.
      : const EdgeInsets.only(left: 46, right: 46, top: 78, bottom: 36);

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final dark = Theme.of(context).brightness == Brightness.dark;

    final bounds = _bounds();

    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: widget.home,
            initialZoom: 14,
            initialCameraFit: bounds == null
                ? null
                : CameraFit.bounds(bounds: bounds, padding: _fitPadding()),
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
            ),
          ),
          children: [
            ColorFiltered(
              colorFilter: dark
                  ? const ColorFilter.matrix(<double>[
                      // Invert, then pull saturation and brightness down.
                      -0.5, -0.3, -0.2, 0, 235,
                      -0.2, -0.6, -0.2, 0, 235,
                      -0.2, -0.3, -0.5, 0, 235,
                      0, 0, 0, 1, 0,
                    ])
                  : const ColorFilter.matrix(<double>[
                      0.78, 0.16, 0.06, 0, 6,
                      0.10, 0.84, 0.06, 0, 6,
                      0.10, 0.16, 0.74, 0, 6,
                      0, 0, 0, 1, 0,
                    ]),
              child: TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.kazi.kazi_mobile',
                maxZoom: 19,
              ),
            ),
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
                  Polyline(points: widget.route!, strokeWidth: 5, color: c.brand),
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
                  width: 36,
                  height: 36,
                  child: _HomePin(color: c.brand, ring: c.surface),
                ),
                for (final w in widget.workers)
                  Marker(
                    point: LatLng(w.lat, w.lng),
                    width: 150,
                    height: 34,
                    child: _PriceChip(
                      worker: w,
                      focused: w.id == widget.focusedWorkerId,
                      onTap: widget.onWorkerTap == null ? null : () => widget.onWorkerTap!(w),
                    ),
                  ),
              ],
            ),
            RichAttributionWidget(
              attributions: [TextSourceAttribution('OpenStreetMap contributors')],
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
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => CustomPaint(
          painter: _RadarPainter(progress: _c.value, color: widget.color),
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

class _HomePin extends StatelessWidget {
  const _HomePin({required this.color, required this.ring});
  final Color color;
  final Color ring;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: 3),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: const Icon(Icons.home_rounded, size: 16, color: Colors.white),
    );
  }
}

class _PriceChip extends StatelessWidget {
  const _PriceChip({required this.worker, required this.focused, this.onTap});
  final Worker worker;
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
            BoxShadow(color: Colors.black.withValues(alpha: 0.24), blurRadius: 10, offset: const Offset(0, 3)),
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
                style: sans(10, weight: 700, color: focused ? Colors.white : c.brand),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              tsh(worker.quotedPrice ?? 0),
              style: sans(11, weight: 700, color: focused ? Colors.white : c.ink),
            ),
            // Price alone is half the decision. A rating beside it is what
            // stops the cheapest pin always looking like the best one.
            if (worker.ratingCount > 0) ...[
              const SizedBox(width: 5),
              Icon(Icons.star_rounded,
                  size: 11, color: focused ? Colors.white70 : c.accent),
              const SizedBox(width: 1),
              Text(
                worker.rating.toStringAsFixed(1),
                style: sans(10.5,
                    weight: 700, color: focused ? Colors.white70 : c.ink2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
