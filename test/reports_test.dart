import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:finnora/main.dart';
import 'package:finnora/models.dart';
import 'package:finnora/reports.dart';
import 'package:finnora/spending_chart.dart';

LedgerEntry expense(String id, String? category, DateTime date, int cents) =>
    LedgerEntry(
      id: id,
      accountId: 'account',
      categoryId: category,
      description: 'Test $id',
      kind: EntryKind.expense,
      cents: cents,
      date: date,
    );

void main() {
  test('relatório preserva categorias e distingue saídas de transferências próprias', () {
    final d = LedgerSnapshot(
      accounts: const [],
      categories: [
        const FinanceCategory('investment', 'Investimentos e reservas'),
        const FinanceCategory('transfer', 'Transferências próprias'),
        ...List.generate(7, (i) => FinanceCategory('c$i', 'Categoria $i')),
      ],
      entries: [
        expense('own', 'investment', DateTime(2026, 1, 1), 50000),
        expense('transfer', 'transfer', DateTime(2026, 1, 1), 20000),
        for (var i = 0; i < 7; i++)
          expense('j$i', 'c$i', DateTime(2026, 1, 2), 100 * (i + 1)),
        expense('none', null, DateTime(2026, 1, 1), 200),
        expense('feb', 'c1', DateTime(2026, 2, 1), 500),
        expense('future', 'c1', DateTime(2026, 12, 1), 700),
        expense('other-year', 'c1', DateTime(2025, 1, 1), 8000),
        LedgerEntry(
          id: 'income',
          accountId: 'account',
          description: 'Renda',
          kind: EntryKind.income,
          cents: 100000,
          date: DateTime(2026, 1, 1),
        ),
      ],
    );
    final now = DateTime(2026, 3, 10);
    final all = yearlyOutflow(d, 2026, reportAll, now: now);
    expect(all, [
      73000,
      500,
      0,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      700,
    ]);
    final nonOwn = yearlyOutflow(d, 2026, reportWithoutOwnTransfers, now: now);
    expect(nonOwn[0], 3000);
    final category = yearlyOutflow(d, 2026, 'c1', now: now);
    expect(category[0], 200);
    expect(category[1], 500);
    expect(category[11], 700);
    expect(yearlyOutflow(d, 2026, reportUncategorized, now: now)[0], 200);
    final full = spendingTotals(d, DateTime(2026, 1));
    expect(full.length, 10);
    expect(full.fold<int>(0, (sum, s) => sum + s.cents), 73000);
    expect(spendingSlices(d, DateTime(2026, 1)).length, 6);
    expect(spendingTotals(d, DateTime(2026, 3)), isEmpty);
  });

  test(
    'crédito, débito, Pix, caixa e histórico sem forma são visões distintas',
    () {
      final month = DateTime(2026, 12, 1), now = DateTime(2026, 12, 26);
      final d = LedgerSnapshot(
        accounts: const [Account('account', 'Teste', 50000)],
        categories: const [
          FinanceCategory('food', 'Alimentação'),
          FinanceCategory('clothes', 'Roupas'),
        ],
        creditPurchases: [
          CreditPurchase(
            id: 'purchase',
            cardName: 'Teste',
            description: 'Compra teste',
            categoryId: 'clothes',
            cents: 30000,
            purchasedOn: month,
            dueOn: DateTime(2027, 1, 1),
          ),
        ],
        entries: [
          LedgerEntry(
            id: 'debit',
            accountId: 'account',
            categoryId: 'food',
            kind: EntryKind.expense,
            description: 'Débito teste',
            cents: 4500,
            date: month,
            paymentMethod: PaymentMethod.debit,
          ),
          LedgerEntry(
            id: 'pix',
            accountId: 'account',
            categoryId: 'food',
            kind: EntryKind.expense,
            description: 'Pix teste',
            cents: 2000,
            date: month,
            paymentMethod: PaymentMethod.pix,
          ),
          LedgerEntry(
            id: 'payment',
            accountId: 'account',
            categoryId: 'clothes',
            kind: EntryKind.expense,
            description: 'Fatura teste',
            cents: 10000,
            date: month,
            paymentMethod: PaymentMethod.cardPayment,
            creditPurchaseId: 'purchase',
          ),
          expense('old', 'clothes', month, 5000),
        ],
      );
      final expected = {
        ReportBasis.cash: 21500,
        ReportBasis.identified: 36500,
        ReportBasis.credit: 30000,
        ReportBasis.debit: 4500,
        ReportBasis.pix: 2000,
        ReportBasis.unknown: 5000,
      };
      for (final entry in expected.entries) {
        final snapshot = reportSnapshot(d, entry.key);
        expect(
          yearlyOutflow(snapshot, 2026, reportAll, now: now)[11],
          entry.value,
        );
        expect(
          spendingTotals(snapshot, month).fold<int>(0, (v, s) => v + s.cents),
          entry.value,
        );
      }
      expect(
        yearlyOutflow(
          reportSnapshot(d, ReportBasis.credit),
          2027,
          reportAll,
          now: now,
        )[0],
        isNull,
      );
      expect(
        yearlyOutflow(
          reportSnapshot(d, ReportBasis.credit),
          2026,
          'food',
          now: now,
        )[11],
        0,
      );
      expect(
        yearlyOutflow(
          reportSnapshot(d, ReportBasis.credit),
          2026,
          'clothes',
          now: now,
        )[11],
        30000,
      );
      expect(d.balance, 28500);
      expect(d.creditOutstanding, 20000);
    },
  );

  for (final size in [const Size(360, 780), const Size(1280, 900)]) {
    testWidgets('relatórios e gráfico em ${size.width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await initializeDateFormatting('pt_BR');
      await tester.pumpWidget(const FinnoraApp());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Explorar demonstração'));
      await tester.tap(find.text('Explorar demonstração'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Relatórios'));
      await tester.pumpAndSettle();
      expect(find.byType(SpendingReport), findsOneWidget);
      expect(find.text('Evolução das saídas'), findsOneWidget);
      expect(find.text('Todas as categorias do mês'), findsOneWidget);
      await tester.ensureVisible(find.text('Saídas da conta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saídas da conta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Somente crédito').last);
      await tester.pumpAndSettle();
      expect(find.text('Evolução no crédito'), findsOneWidget);
      await tester.tap(find.text('Somente crédito'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Somente débito').last);
      await tester.pumpAndSettle();
      expect(find.text('Evolução no débito'), findsOneWidget);
      await tester.tap(find.text('Somente débito'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saídas da conta').last);
      await tester.pumpAndSettle();
      expect(find.text('Evolução das saídas'), findsOneWidget);
      final expand = find.text('Ver valores de cada mês');
      await tester.ensureVisible(expand);
      await tester.pumpAndSettle();
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(find.text('Ocultar valores mensais'), findsOneWidget);
      final category = find.text('Transporte').last;
      await tester.ensureVisible(category);
      await tester.pumpAndSettle();
      await tester.tap(category);
      await tester.pumpAndSettle();
      expect(find.text('Buscar movimentações'), findsOneWidget);
      expect(find.text('Combustível (exemplo)'), findsOneWidget);
    });
  }
}
