import 'package:finnora/credit.dart';
import 'package:finnora/credit_allocation.dart';
import 'package:finnora/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

final date = DateTime(2027, 1, 1);
final due = DateTime(2027, 2, 4);
CreditPurchase purchase(
  String id,
  int cents, {
  String card = 'Teste',
  int day = 1,
}) => CreditPurchase(
  id: id,
  cardName: card,
  description: id,
  categoryId: 'food',
  cents: cents,
  purchasedOn: DateTime(2027, 1, day),
  dueOn: due,
);
final a = purchase('Compra A', 6000);
final b = purchase('Compra B', 4000, day: 2);
final source = LedgerEntry(
  id: 'bank-payment',
  accountId: 'bank',
  categoryId: 'food',
  description: 'Fatura registrada',
  kind: EntryKind.expense,
  cents: 10000,
  date: date,
  paymentMethod: PaymentMethod.pix,
);
final data = LedgerSnapshot(
  accounts: const [Account('bank', 'Banco fictício', 50000)],
  categories: const [FinanceCategory('food', 'Alimentação')],
  entries: [source],
  creditPurchases: [a, b],
);

void main() {
  test('R\$100 preview allocates 60 and 40 without changing ledger', () {
    final plan = previewCreditAllocation(
      data: data,
      purchases: [a, b],
      paymentCents: source.cents,
      amounts: {a.id: 6000, b.id: 4000},
    );
    expect(plan.allocatedCents, 10000);
    expect(plan.unallocatedCents, 0);
    expect(data.balance, 40000);
    expect(data.creditOutstanding, 10000);
    expect(data.entries.single.id, source.id);
    expect(data.entries.single.paymentMethod, PaymentMethod.pix);
    expect(data.entries.single.cents, 10000);
    expect(() => plan.allocations[a.id] = 1, throwsUnsupportedError);
  });
  test(
    'partial preview retains unallocated amount and rejects both overages',
    () {
      final plan = previewCreditAllocation(
        data: data,
        purchases: [a, b],
        paymentCents: 10000,
        amounts: {a.id: 6000},
      );
      expect(plan.unallocatedCents, 4000);
      expect(
        () => previewCreditAllocation(
          data: data,
          purchases: [a, b],
          paymentCents: 5000,
          amounts: {a.id: 6000},
        ),
        throwsArgumentError,
      );
      expect(
        () => previewCreditAllocation(
          data: data,
          purchases: [a, b],
          paymentCents: 10000,
          amounts: {b.id: 4001},
        ),
        throwsArgumentError,
      );
      expect(
        () => previewCreditAllocation(
          data: data,
          purchases: [a, b],
          paymentCents: 10000,
          amounts: {'not selected': 1},
        ),
        throwsArgumentError,
      );
      expect(
        () => previewCreditAllocation(
          data: data,
          purchases: [
            a,
            purchase('other', 2000, card: 'Other'),
          ],
          paymentCents: 10000,
          amounts: {a.id: 1000},
        ),
        throwsArgumentError,
      );
    },
  );
  test('suggestion respects remaining and deterministic order', () {
    expect(
      suggestCreditAllocation(
        data: data,
        purchases: [b, a],
        paymentCents: 7501,
      ),
      {a.id: 6000, b.id: 1501},
    );
    expect(
      suggestCreditAllocation(
        data: data,
        purchases: [b, a],
        paymentCents: 11000,
      ),
      {a.id: 6000, b.id: 4000},
    );
  });
  testWidgets('mobile rateio preview, explicit suggestion, no write', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CreditAllocationPreviewDialog(data: data, purchases: [a, b]),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Valor do pagamento (R\$)'),
      '100,00',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sugerir pelas compras mais antigas'));
    await tester.tap(find.text('Sugerir pelas compras mais antigas'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Total rateado: ${money(10000)}'));
    expect(find.text('Sem alocação: ${money(0)}'), findsOneWidget);
    expect(
      find.text('Pendente no grupo após o rateio: ${money(0)}'),
      findsOneWidget,
    );
    expect(
      find.text('Prévia apenas. Nenhuma baixa ou saída será registrada.'),
      findsOneWidget,
    );
    expect(data.creditOutstanding, 10000);
    expect(tester.takeException(), isNull);
  });
  testWidgets('merchant filter preserves invoice total and exposes preview', (
    tester,
  ) async {
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CreditScreen(
              data: data,
              month: due,
              onMonth: (_) {},
              onCreate: () {},
              onEdit: (_) async {},
              onPay: (_) async {},
              onDelete: (_) async {},
              isPending: (_) => false,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Simular rateio'), findsOneWidget);
    final filter = find.widgetWithText(
      TextField,
      'Filtrar por estabelecimento',
    );
    await tester.ensureVisible(filter);
    await tester.enterText(filter, 'Compra A');
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((w) => w is Text && w.data == 'Compra A'),
      findsOneWidget,
    );
    expect(find.text('Compra B'), findsNothing);
    expect(find.text('Simular rateio'), findsNothing);
    expect(
      find.text('O filtro afeta a lista abaixo, não o total da fatura.'),
      findsOneWidget,
    );
    expect(find.text(money(10000)), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
