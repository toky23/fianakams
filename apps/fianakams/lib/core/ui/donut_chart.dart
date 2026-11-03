import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme.dart';

class FkDonutSegment {
  const FkDonutSegment({required this.label, required this.value, required this.color});
  final String label;
  final int value;
  final Color color;
}

/// Anneau de répartition avec total au centre et légende chiffrée (lisible sans les couleurs).
class FkDonutChart extends StatelessWidget {
  const FkDonutChart({super.key, required this.segments, required this.centerLabel, this.size = 160});

  final List<FkDonutSegment> segments;
  final String centerLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = segments.fold<int>(0, (sum, s) => sum + s.value);
    final description = segments.map((s) => '${s.label} : ${s.value}').join(', ');
    return Column(
      children: [
        Semantics(
          label: '$centerLabel : $total. $description',
          excludeSemantics: true,
          child: SizedBox.square(
            dimension: size,
            child: CustomPaint(
              painter: _DonutPainter(segments, total),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$total', style: theme.textTheme.headlineSmall),
                    Text(centerLabel, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: FkSpacing.md),
        for (final segment in segments)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: segment.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: FkSpacing.sm),
                Expanded(child: Text(segment.label)),
                Text('${segment.value}', style: theme.textTheme.titleSmall),
              ],
            ),
          ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.segments, this.total);
  final List<FkDonutSegment> segments;
  final int total;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 18.0;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(arcRect, 0, 2 * math.pi, false, paint..color = FkColors.border);
    if (total == 0) return;

    const gap = 0.04;
    var start = -math.pi / 2;
    for (final segment in segments.where((s) => s.value > 0)) {
      final sweep = 2 * math.pi * segment.value / total;
      final visible = segments.where((s) => s.value > 0).length > 1 ? sweep - gap : sweep;
      canvas.drawArc(arcRect, start, visible, false, paint..color = segment.color);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) => oldDelegate.total != total || oldDelegate.segments != segments;
}
