import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'models.dart';

const spendingColors = [
  Color(0xff7be7bf),
  Color(0xff79baff),
  Color(0xffc2a5ff),
  Color(0xffffc27a),
  Color(0xffffa4ae),
  Color(0xff8bd8e6),
];

class SpendingSlice {
  final String label;
  final int cents;
  final String? filter;
  const SpendingSlice(this.label, this.cents, this.filter);
}

/// Group by identifier, not name, so similarly named categories stay distinct.
List<SpendingSlice> spendingTotals(LedgerSnapshot data, DateTime month) {
  final totals = <String?, int>{};
  for (final e in data.monthEntries(month)) {
    if (e.kind == EntryKind.expense && e.cents > 0) {
      totals[e.categoryId] = (totals[e.categoryId] ?? 0) + e.cents;
    }
  }
  final sorted =
      totals.entries
          .map(
            (e) => SpendingSlice(
              data.categoryName(e.key),
              e.value,
              e.key ?? '__uncategorized__',
            ),
          )
          .toList()
        ..sort((a, b) {
          final c = b.cents.compareTo(a.cents);
          return c != 0 ? c : (a.filter ?? '').compareTo(b.filter ?? '');
        });
  return sorted;
}

/// Only the chart is grouped. The report uses the complete category list.
List<SpendingSlice> spendingSlices(LedgerSnapshot data, DateTime month) {
  final sorted = spendingTotals(data, month);
  if (sorted.length <= spendingColors.length) return sorted;
  return [
    ...sorted.take(spendingColors.length - 1),
    SpendingSlice(
      'Outras categorias',
      sorted
          .skip(spendingColors.length - 1)
          .fold<int>(0, (v, s) => v + s.cents),
      null,
    ),
  ];
}

class SpendingChart extends StatelessWidget {
  final List<SpendingSlice> slices;
  final void Function(SpendingSlice) onSelect;
  final VoidCallback? onViewAll;
  const SpendingChart({
    super.key,
    required this.slices,
    required this.onSelect,
    this.onViewAll,
  });

  @override
  Widget build(BuildContext context) {
    final total = slices.fold<int>(0, (v, s) => v + s.cents);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Saídas por categoria',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Saídas da conta, incluindo transferências e aplicações',
              style: TextStyle(color: muted, fontSize: 13),
            ),
            const SizedBox(height: 20),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 330),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    return SizedBox(
                      width: width,
                      height: width * .54 + 18,
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        children: [
                          Positioned.fill(
                            child: Semantics(
                              label:
                                  'Gráfico de meia rosca: total de saídas ${money(total)}',
                              child: CustomPaint(
                                painter: _HalfDonut(
                                  slices.map((s) => s.cents).toList(),
                                  const Color(0xff294157),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              width * .15,
                              0,
                              width * .15,
                              8,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Total de saídas',
                                  style: TextStyle(color: muted, fontSize: 12),
                                ),
                                const SizedBox(height: 3),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    money(total),
                                    style: const TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (slices.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  'Nenhuma saída neste mês.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted),
                ),
              )
            else
              for (var i = 0; i < slices.length; i++)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: slices[i].filter == null
                      ? null
                      : () => onSelect(slices[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 3,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: spendingColors[i],
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            slices[i].label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              money(slices[i].cents),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${(slices[i].cents / total * 100).toStringAsFixed(1).replaceAll('.', ',')}%',
                              style: TextStyle(color: muted, fontSize: 12),
                            ),
                          ],
                        ),
                        const SizedBox(width: 4),
                        if (slices[i].filter != null)
                          Icon(Icons.chevron_right, size: 18, color: muted),
                      ],
                    ),
                  ),
                ),
            if (slices.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Toque em uma categoria para abrir o extrato.',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ),
            if (onViewAll != null) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: onViewAll,
                icon: const Icon(Icons.show_chart),
                label: const Text('Ver relatório completo'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HalfDonut extends CustomPainter {
  final List<int> values;
  final Color track;
  const _HalfDonut(this.values, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = math.min(30.0, size.width * .105);
    final radius = (size.width - stroke) / 2 - 4;
    if (radius <= 0) return;
    final center = Offset(size.width / 2, size.height - stroke / 2 - 3);
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt
      ..color = track;
    canvas.drawArc(rect, math.pi, math.pi, false, paint);
    final total = values.fold<int>(0, (v, n) => v + n);
    if (total <= 0) return;
    var start = math.pi;
    for (var i = 0; i < values.length; i++) {
      final sweep = math.pi * values[i] / total;
      final gap = values.length > 1 ? math.min(.038, sweep * .18) : 0.0;
      paint.color = spendingColors[i];
      canvas.drawArc(rect, start + gap / 2, sweep - gap, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _HalfDonut oldDelegate) =>
      oldDelegate.track != track ||
      oldDelegate.values.length != values.length ||
      values.asMap().entries.any((e) => oldDelegate.values[e.key] != e.value);
}
