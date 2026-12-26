import 'dart:math' as math;

import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'spending_chart.dart';

const reportAll = '__all_outflows__';
const reportWithoutOwnTransfers = '__without_own_transfers__';
const reportUncategorized = '__uncategorized__';
const _monthShort = [
  'Jan',
  'Fev',
  'Mar',
  'Abr',
  'Mai',
  'Jun',
  'Jul',
  'Ago',
  'Set',
  'Out',
  'Nov',
  'Dez',
];
const _reportMint = Color(0xff7be7bf);
const _reportBlue = Color(0xff79baff);
const _reportMuted = Color(0xffa6b6c8);

/// These exact, user-editable category names are not treated as consumption.
/// The filter is transparent; it does not reclassify any transaction.
bool isOwnMovement(LedgerSnapshot data, LedgerEntry entry) {
  final name = normalizeSearch(data.categoryName(entry.categoryId));
  return name == 'investimentos e reservas' ||
      name == 'transferencias proprias';
}

bool matchesReport(LedgerSnapshot data, LedgerEntry entry, String filter) {
  if (entry.kind != EntryKind.expense) return false;
  if (filter == reportAll) return true;
  if (filter == reportWithoutOwnTransfers) return !isOwnMovement(data, entry);
  if (filter == reportUncategorized) return entry.categoryId == null;
  return entry.categoryId == filter;
}

/// Integer cents throughout. A future month without recorded outflows is null,
/// not a prediction of zero spending. Past months without matching entries are 0.
List<int?> yearlyOutflow(
  LedgerSnapshot data,
  int year,
  String filter, {
  required DateTime now,
}) {
  final sums = List<int>.filled(12, 0);
  final recorded = List<bool>.filled(12, false);
  for (final entry in data.entries) {
    if (entry.date.year != year || !matchesReport(data, entry, filter)) {
      continue;
    }
    sums[entry.date.month - 1] += entry.cents;
    recorded[entry.date.month - 1] = true;
  }
  return List.generate(12, (i) {
    final future = year > now.year || (year == now.year && i + 1 > now.month);
    return future && !recorded[i] ? null : sums[i];
  });
}

/// The accounting basis is independent from the category and time filters.
enum ReportBasis {
  cash(
    'Saídas da conta',
    'Evolução das saídas',
    'Fluxo de caixa: inclui pagamentos de fatura e todas as saídas efetivas.',
  ),
  identified(
    'Compras e saídas identificadas',
    'Evolução das compras e saídas',
    'Inclui os gastos registrados com forma conhecida e as compras a crédito pela data da compra. Exclui pagamentos vinculados e lançamentos antigos sem forma identificada.',
  ),
  credit(
    'Somente crédito',
    'Evolução no crédito',
    'Mostra o valor das compras no crédito pela data da compra, inclusive parcelas futuras. Não soma pagamentos de fatura.',
  ),
  debit(
    'Somente débito',
    'Evolução no débito',
    'Mostra apenas despesas marcadas explicitamente como débito.',
  ),
  pix(
    'Somente Pix',
    'Evolução no Pix',
    'Mostra as saídas marcadas explicitamente como Pix; podem incluir transferências.',
  ),
  unknown(
    'Forma não informada',
    'Evolução sem forma identificada',
    'Mostra as saídas que ainda não têm forma de pagamento identificada, sem adivinhar o histórico.',
  );

  const ReportBasis(this.label, this.heading, this.explanation);
  final String label, heading, explanation;
}

/// Reuse the same source for the trend, annual total, monthly category values,
/// and drilldown. No synthetic entry is written to the repository.
LedgerSnapshot reportSnapshot(LedgerSnapshot d, ReportBasis basis) {
  if (basis == ReportBasis.cash) return d;
  final entries = switch (basis) {
    ReportBasis.cash => d.entries,
    ReportBasis.identified => d.recognizedSpending,
    ReportBasis.credit => d.creditSpending,
    ReportBasis.debit =>
      d.entries
          .where(
            (e) =>
                e.kind == EntryKind.expense &&
                e.paymentMethod == PaymentMethod.debit,
          )
          .toList(),
    ReportBasis.pix =>
      d.entries
          .where(
            (e) =>
                e.kind == EntryKind.expense &&
                e.paymentMethod == PaymentMethod.pix,
          )
          .toList(),
    ReportBasis.unknown =>
      d.entries
          .where(
            (e) =>
                e.kind == EntryKind.expense &&
                e.paymentMethod == PaymentMethod.unknown,
          )
          .toList(),
  };
  return LedgerSnapshot(
    accounts: d.accounts,
    categories: d.categories,
    entries: entries,
    budgets: d.budgets,
  );
}

class SpendingReport extends StatefulWidget {
  final LedgerSnapshot data;
  final DateTime month;
  final ValueChanged<DateTime> onMonth;
  final void Function(String?) onCategory;
  const SpendingReport({
    super.key,
    required this.data,
    required this.month,
    required this.onMonth,
    required this.onCategory,
  });

  @override
  State<SpendingReport> createState() => _SpendingReportState();
}

class _SpendingReportState extends State<SpendingReport> {
  String selected = reportAll;
  bool showMonthly = false;
  ReportBasis basis = ReportBasis.cash;
  bool get purchasesMode => basis != ReportBasis.cash;
  String _label(String value) {
    if (value == reportAll) {
      return basis == ReportBasis.cash
          ? 'Todas as saídas'
          : 'Todas as categorias';
    }
    if (value == reportWithoutOwnTransfers) {
      return 'Sem aplicações e transferências próprias';
    }
    if (value == reportUncategorized) return 'Sem categoria';
    return widget.data.categoryName(value);
  }

  @override
  Widget build(BuildContext context) {
    final actual = widget.data, month = widget.month;
    final d = reportSnapshot(actual, basis);
    final now = DateTime.now();
    final filters = [
      reportAll,
      reportWithoutOwnTransfers,
      reportUncategorized,
      ...d.categories.map((c) => c.id),
    ];
    final filter = filters.contains(selected) ? selected : reportAll;
    final series = yearlyOutflow(d, month.year, filter, now: now);
    final yearTotal = series.fold<int>(0, (sum, value) => sum + (value ?? 0));
    final selectedValue = series[month.month - 1];
    final previousMonth = DateTime(month.year, month.month - 1);
    final previous = yearlyOutflow(
      d,
      previousMonth.year,
      filter,
      now: now,
    )[previousMonth.month - 1];
    final totals = spendingTotals(d, month);
    final total = totals.fold<int>(0, (sum, s) => sum + s.cents);
    final own = d
        .monthEntries(month)
        .where((e) => e.kind == EntryKind.expense && isOwnMovement(d, e))
        .fold<int>(0, (sum, e) => sum + e.cents);
    final yearSelector = Row(
      children: [
        IconButton(
          tooltip: 'Ano anterior',
          icon: const Icon(Icons.chevron_left),
          onPressed: () =>
              widget.onMonth(DateTime(month.year - 1, month.month)),
        ),
        Expanded(
          child: Text(
            '${month.year}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          tooltip: 'Próximo ano',
          icon: const Icon(Icons.chevron_right),
          onPressed: () =>
              widget.onMonth(DateTime(month.year + 1, month.month)),
        ),
        IconButton(
          tooltip: 'Voltar ao mês atual',
          icon: const Icon(Icons.today_outlined),
          onPressed: () => widget.onMonth(DateTime(now.year, now.month)),
        ),
      ],
    );
    final trend = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              basis.heading,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            const Text(
              'Compare o valor registrado em cada mês.',
              style: TextStyle(color: _reportMuted, fontSize: 13),
            ),
            const SizedBox(height: 15),
            DropdownButtonFormField<String>(
              key: ValueKey('report-filter-$filter'),
              initialValue: filter,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Categoria da evolução',
              ),
              items: [
                for (final value in filters)
                  DropdownMenuItem(
                    value: value,
                    child: Text(
                      _label(value),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => selected = value);
              },
            ),
            const SizedBox(height: 17),
            const Text(
              'Total registrado no ano',
              style: TextStyle(color: _reportMuted, fontSize: 12),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                money(yearTotal),
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: _reportMint,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Semantics(
              label:
                  'Gráfico de linha mensal, ${_label(filter)}, total anual ${money(yearTotal)}. Valores completos disponíveis abaixo.',
              child: SizedBox(
                height: 220,
                width: double.infinity,
                child: CustomPaint(
                  painter: _TrendPainter(series, month.month - 1),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${_monthShort[month.month - 1]}: ${selectedValue == null ? 'sem registro futuro' : money(selectedValue)}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            if (selectedValue != null && previous != null)
              Text(
                selectedValue == previous
                    ? 'Igual ao mês anterior.'
                    : selectedValue > previous
                    ? 'Aumento de ${money(selectedValue - previous)} em relação ao mês anterior.'
                    : 'Redução de ${money(previous - selectedValue)} em relação ao mês anterior.',
                style: TextStyle(
                  color: selectedValue > previous
                      ? const Color(0xffffa4ae)
                      : _reportMint,
                  fontSize: 13,
                ),
              ),
            const SizedBox(height: 7),
            const Text(
              'Meses passados sem registros aparecem em zero. Meses futuros sem registros não são projetados.',
              style: TextStyle(color: _reportMuted, fontSize: 12),
            ),
            if (filter == reportWithoutOwnTransfers) ...[
              const SizedBox(height: 8),
              const Text(
                'Exclui apenas as categorias Investimentos e reservas e Transferências próprias; Pix e faturas ainda podem conter outros tipos de saída.',
                style: TextStyle(color: _reportMuted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => setState(() => showMonthly = !showMonthly),
              icon: Icon(showMonthly ? Icons.expand_less : Icons.expand_more),
              label: Text(
                showMonthly
                    ? 'Ocultar valores mensais'
                    : 'Ver valores de cada mês',
              ),
            ),
            if (showMonthly)
              for (var i = 0; i < 12; i++)
                InkWell(
                  onTap: () => widget.onMonth(DateTime(month.year, i + 1)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _monthShort[i],
                            style: TextStyle(
                              color: i + 1 == month.month ? _reportMint : null,
                              fontWeight: i + 1 == month.month
                                  ? FontWeight.w700
                                  : null,
                            ),
                          ),
                        ),
                        Text(
                          series[i] == null ? '—' : money(series[i]!),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
    final breakdown = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Todas as categorias do mês',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            Text(
              DateFormat("MMMM 'de' yyyy", 'pt_BR').format(month),
              style: const TextStyle(color: _reportMuted),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              key: ValueKey('report-month-${month.year}-${month.month}'),
              initialValue: month.month,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Mês do detalhamento',
              ),
              items: [
                for (var i = 1; i <= 12; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      DateFormat(
                        'MMMM',
                        'pt_BR',
                      ).format(DateTime(month.year, i)),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value != null) widget.onMonth(DateTime(month.year, value));
              },
            ),
            const SizedBox(height: 16),
            Text(
              purchasesMode
                  ? 'Total identificado no mês'
                  : 'Total de saídas do mês',
              style: TextStyle(color: _reportMuted, fontSize: 12),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                money(total),
                style: const TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (own > 0) ...[
              const SizedBox(height: 10),
              Text(
                'Investimentos e transferências próprias: ${money(own)}',
                style: const TextStyle(color: _reportBlue, fontSize: 13),
              ),
              const SizedBox(height: 4),
              Text(
                'Demais saídas: ${money(total - own)}',
                style: const TextStyle(
                  color: _reportMint,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'As demais saídas podem incluir transferências e outras movimentações; não são necessariamente consumo.',
                style: TextStyle(color: _reportMuted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 14),
            if (totals.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Nenhuma saída registrada neste mês.',
                  style: TextStyle(color: _reportMuted),
                ),
              )
            else ...[
              Text(
                '${totals.length} categorias • toque para ver os lançamentos',
                style: const TextStyle(color: _reportMuted, fontSize: 12),
              ),
              const SizedBox(height: 6),
              for (var i = 0; i < totals.length; i++)
                InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () {
                    if (!purchasesMode) {
                      widget.onCategory(totals[i].filter);
                      return;
                    }
                    final category = totals[i].filter;
                    final rows = d
                        .monthEntries(month)
                        .where(
                          (e) => matchesReport(d, e, category ?? reportAll),
                        )
                        .toList();
                    showDialog<void>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text(totals[i].label),
                        content: SizedBox(
                          width: 440,
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final e in rows)
                                ListTile(
                                  title: Text(e.description),
                                  subtitle: Text(shortDate(e.date)),
                                  trailing: Text(money(e.cents)),
                                ),
                            ],
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('Fechar'),
                          ),
                        ],
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color:
                                    spendingColors[i % spendingColors.length],
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                totals[i].label,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      money(totals[i].cents),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${(totals[i].cents / total * 100).toStringAsFixed(1).replaceAll('.', ',')}%',
                                    style: const TextStyle(
                                      color: _reportMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right,
                              size: 17,
                              color: _reportMuted,
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        LinearProgressIndicator(
                          value: totals[i].cents / total,
                          color: spendingColors[i % spendingColors.length],
                          backgroundColor: const Color(0xff294157),
                          minHeight: 5,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Relatórios',
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Entenda quanto saiu e com o que, sem esconder categorias.',
          style: TextStyle(color: _reportMuted),
        ),
        const SizedBox(height: 14),
        Card(child: yearSelector),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<ReportBasis>(
                  key: ValueKey('report-basis-${basis.name}'),
                  initialValue: basis,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Tipo de movimentação',
                  ),
                  items: [
                    for (final b in ReportBasis.values)
                      DropdownMenuItem(
                        value: b,
                        child: Text(
                          b.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => basis = value);
                  },
                ),
                const SizedBox(height: 9),
                Text(
                  basis.explanation,
                  style: const TextStyle(color: _reportMuted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 760) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: trend),
                  const SizedBox(width: 16),
                  Expanded(flex: 5, child: breakdown),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [trend, const SizedBox(height: 16), breakdown],
            );
          },
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  final List<int?> series;
  final int selectedMonth;
  const _TrendPainter(this.series, this.selectedMonth);

  @override
  void paint(Canvas canvas, Size size) {
    const left = 54.0, right = 12.0, top = 18.0, bottom = 27.0;
    final width = size.width - left - right,
        height = size.height - top - bottom;
    if (width <= 0 || height <= 0) return;
    final high = series.fold<int>(
      0,
      (maxValue, v) => math.max(maxValue, v ?? 0),
    );
    final maxVal = high <= 0 ? 100.0 : high * 1.15;
    final grid = Paint()
      ..color = const Color(0xff294157)
      ..strokeWidth = 1;
    final axisStyle = const TextStyle(fontSize: 10, color: _reportMuted);
    void label(String text, double x, double y, {bool rightAlign = false}) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: axisStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: 52);
      painter.paint(canvas, Offset(rightAlign ? x - painter.width : x, y));
    }

    for (var i = 0; i <= 3; i++) {
      final y = top + height * i / 3;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), grid);
      label(
        NumberFormat.compact(locale: 'pt_BR')
            .format(maxVal * (1 - i / 3) / 100),
        left - 6,
        y - 6,
        rightAlign: true,
      );
    }
    final step = width / 11;
    Offset point(int i, int v) =>
        Offset(left + step * i, top + height * (1 - v / maxVal));
    final selectionX = left + step * selectedMonth;
    canvas.drawLine(
      Offset(selectionX, top),
      Offset(selectionX, top + height),
      Paint()
        ..color = const Color(0xff425f76)
        ..strokeWidth = 1.5,
    );
    final line = Path();
    var active = false;
    for (var i = 0; i < 12; i++) {
      final v = series[i];
      if (v == null) {
        active = false;
        continue;
      }
      final p = point(i, v);
      if (active) {
        line.lineTo(p.dx, p.dy);
      } else {
        line.moveTo(p.dx, p.dy);
      }
      active = true;
    }
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = _reportMint,
    );
    for (var i = 0; i < 12; i++) {
      final v = series[i];
      if (v != null) {
        final p = point(i, v);
        canvas.drawCircle(
          p,
          i == selectedMonth ? 5 : 3,
          Paint()..color = _reportMint,
        );
        if (i == selectedMonth) {
          canvas.drawCircle(p, 2, Paint()..color = const Color(0xff142337));
        }
      }
      if (width >= 390 || i.isEven || i == 11) {
        final x = left + step * i;
        final name = _monthShort[i];
        final tp = TextPainter(
          text: TextSpan(text: name, style: axisStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, top + height + 8));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.selectedMonth != selectedMonth ||
      series.asMap().entries.any((e) => oldDelegate.series[e.key] != e.value);
}
