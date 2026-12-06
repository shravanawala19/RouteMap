import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../domain/models/route_point.dart';

/// Lightweight vector polyline preview rendered inside Saved Route cards
/// (works 100% offline with zero network calls).
class RouteMiniPreview extends StatelessWidget {
  const RouteMiniPreview({
    super.key,
    required this.points,
    this.strokeColor = const Color(0xFFE85D2A),
    this.backgroundColor = const Color(0xFF141517),
  });

  final List<RoutePoint> points;
  final Color strokeColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: CustomPaint(
        painter: _MiniPolylinePainter(
          points: points,
          strokeColor: strokeColor,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MiniPolylinePainter extends CustomPainter {
  _MiniPolylinePainter({required this.points, required this.strokeColor});

  final List<RoutePoint> points;
  final Color strokeColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle tactical grid
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    const step = 16.0;
    for (double x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (points.length < 2) return;

    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }

    const pad = 10.0;
    final drawW = math.max(1.0, size.width - pad * 2);
    final drawH = math.max(1.0, size.height - pad * 2);
    final spanLng = math.max(1e-6, maxLng - minLng);
    final spanLat = math.max(1e-6, maxLat - minLat);
    final scale = math.min(drawW / spanLng, drawH / spanLat);

    final offsetX = pad + (drawW - spanLng * scale) / 2;
    final offsetY = pad + (drawH - spanLat * scale) / 2;

    Offset toCanvas(RoutePoint p) {
      final x = offsetX + (p.longitude - minLng) * scale;
      final y = size.height - (offsetY + (p.latitude - minLat) * scale);
      return Offset(x, y);
    }

    final path = Path();
    final first = toCanvas(points.first);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < points.length; i++) {
      final pt = toCanvas(points[i]);
      path.lineTo(pt.dx, pt.dy);
    }

    final stroke = Paint()
      ..color = strokeColor
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, stroke);

    // Start (green) and End (amber) dots
    canvas.drawCircle(first, 3.8, Paint()..color = const Color(0xFF34D399));
    final last = toCanvas(points.last);
    canvas.drawCircle(last, 3.8, Paint()..color = const Color(0xFFF59E0B));
  }

  @override
  bool shouldRepaint(covariant _MiniPolylinePainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.strokeColor != strokeColor;
}
