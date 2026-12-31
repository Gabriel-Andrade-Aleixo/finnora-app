import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:finnora/main.dart';
import 'package:finnora/models.dart';
import 'package:finnora/repository.dart';
import 'package:finnora/spending_chart.dart';

void main() {
  test('meia rosca agrupa todas as despesas, incluindo sem categoria', () {
    final date = DateTime(2026, 12, 1);
    final categories = List.generate(
      8,
      (i) => FinanceCategory('c$i', 'Categoria $i'),
    );
    final data = LedgerSnapshot(
      accounts: const [],
      categories: categories,
      entries: [
        for (var i = 0; i < 8; i++)
          LedgerEntry(
            id: 'e$i',
            accountId: 'a',
            categoryId: 'c$i',
            description: 'Teste',
            kind: EntryKind.expense,
            cents: 100 * (i + 1),
            date: date,
          ),
        LedgerEntry(
          id: 'other',
          accountId: 'a',
          description: 'Sem categoria',
          kind: EntryKind.expense,
          cents: 1000,
          date: date,
        ),
        LedgerEntry(
          id: 'income',
          accountId: 'a',
          description: 'Renda',
          kind: EntryKind.income,
          cents: 5000,
          date: date,
        ),
        LedgerEntry(
          id: 'next',
          accountId: 'a',
          description: 'Outro mês',
          kind: EntryKind.expense,
          cents: 5000,
          date: DateTime(2027, 1, 1),
        ),
      ],
    );
    final slices = spendingSlices(data, date);
    expect(slices.length, 6);
    expect(slices.first.filter, '__uncategorized__');
    expect(slices.last.label, 'Outras categorias');
    expect(slices.last.filter, isNull);
    expect(slices.fold<int>(0, (sum, slice) => sum + slice.cents), 4600);
    expect(spendingSlices(data, DateTime(2020, 1, 1)), isEmpty);
  });
  for (final size in [const Size(360, 780), const Size(1280, 900)]) {
    testWidgets('dashboard responsivo ${size.width.toInt()}', (tester) async {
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
      expect(find.byType(SpendingChart), findsOneWidget);
      expect(find.text('Resultado do mês'), findsOneWidget);
      expect(find.text('Saldo por conta'), findsOneWidget);
      final demoSnapshot = await DemoRepository().load();
      expect(find.text(money(demoSnapshot.balance)), findsOneWidget);
      for (final account in demoSnapshot.accounts) {
        final row = find.byKey(ValueKey('dashboard-account-${account.id}'));
        expect(row, findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.text(account.name)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: row,
            matching: find.text(money(demoSnapshot.accountBalance(account))),
          ),
          findsOneWidget,
        );
      }
      expect(
        find.byType(NavigationBar),
        size.width < 900 ? findsOneWidget : findsNothing,
      );
      final chart = tester.widget<SpendingChart>(find.byType(SpendingChart));
      final first = chart.slices.first.label;
      await tester.ensureVisible(find.text(first).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(first).first);
      await tester.pumpAndSettle();
      expect(find.text('Buscar movimentações'), findsOneWidget);
    });
  }
}
