import 'package:flutter/material.dart';

class DashboardHistoryPoint {
  const DashboardHistoryPoint({
    required this.timestamp,
    required this.temperatureC,
    required this.humidityPct,
  });

  final DateTime timestamp;
  final double temperatureC;
  final double humidityPct;
}

class DashboardHistoryChart extends StatelessWidget {
  const DashboardHistoryChart({
    super.key,
    required this.points,
  });

  final List<DashboardHistoryPoint> points;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 220,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F0E5),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFDDCFBC)),
      ),
      child: points.length < 2
          ? const Center(
              child: Text(
                'Need at least two live frames to draw the history chart.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF657277),
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          : CustomPaint(
              painter: _HistoryPainter(points: points),
              child: const SizedBox.expand(),
            ),
    );
  }
}

class _HistoryPainter extends CustomPainter {
  const _HistoryPainter({
    required this.points,
  });

  final List<DashboardHistoryPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    const double leftGutter = 12;
    const double topPadding = 12;
    const double bottomPadding = 18;
    final Rect plot = Rect.fromLTWH(
      leftGutter,
      topPadding,
      size.width - leftGutter * 2,
      size.height - topPadding - bottomPadding,
    );

    final Paint gridPaint = Paint()
      ..color = const Color(0xFFDDCFBC)
      ..strokeWidth = 1;
    for (int index = 0; index < 4; index += 1) {
      final double y = plot.top + plot.height * (index / 3);
      canvas.drawLine(
        Offset(plot.left, y),
        Offset(plot.right, y),
        gridPaint,
      );
    }

    final Iterable<double> temperatures =
        points.map((DashboardHistoryPoint point) => point.temperatureC);
    final Iterable<double> humidities =
        points.map((DashboardHistoryPoint point) => point.humidityPct);
    final double minValue = <double>[
      ...temperatures,
      ...humidities,
    ].reduce((double a, double b) => a < b ? a : b);
    final double maxValue = <double>[
      ...temperatures,
      ...humidities,
    ].reduce((double a, double b) => a > b ? a : b);
    final double span = (maxValue - minValue).abs() < 0.1 ? 1 : maxValue - minValue;

    Path buildPath(double Function(DashboardHistoryPoint point) pickValue) {
      final Path path = Path();
      for (int index = 0; index < points.length; index += 1) {
        final DashboardHistoryPoint point = points[index];
        final double dx = plot.left +
            plot.width * (points.length == 1 ? 0 : index / (points.length - 1));
        final double normalized = (pickValue(point) - minValue) / span;
        final double dy = plot.bottom - plot.height * normalized;
        if (index == 0) {
          path.moveTo(dx, dy);
        } else {
          path.lineTo(dx, dy);
        }
      }
      return path;
    }

    final Paint temperaturePaint = Paint()
      ..color = const Color(0xFFC86B32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Paint humidityPaint = Paint()
      ..color = const Color(0xFF2D6770)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(
      buildPath((DashboardHistoryPoint point) => point.temperatureC),
      temperaturePaint,
    );
    canvas.drawPath(
      buildPath((DashboardHistoryPoint point) => point.humidityPct),
      humidityPaint,
    );

    final TextPainter legendPainter = TextPainter(
      textDirection: TextDirection.ltr,
    );
    legendPainter.text = const TextSpan(
      text: 'Temp',
      style: TextStyle(
        color: Color(0xFFC86B32),
        fontWeight: FontWeight.w700,
      ),
    );
    legendPainter.layout();
    legendPainter.paint(canvas, Offset(plot.left, size.height - 16));
    legendPainter.text = const TextSpan(
      text: 'Humidity',
      style: TextStyle(
        color: Color(0xFF2D6770),
        fontWeight: FontWeight.w700,
      ),
    );
    legendPainter.layout();
    legendPainter.paint(canvas, Offset(plot.left + 64, size.height - 16));
  }

  @override
  bool shouldRepaint(covariant _HistoryPainter oldDelegate) {
    return oldDelegate.points != points;
  }
}
