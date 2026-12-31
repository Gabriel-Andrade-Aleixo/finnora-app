import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:finnora/credit.dart';
import 'package:finnora/main.dart';
import 'package:finnora/models.dart';
import 'package:finnora/offline_repository.dart';
import 'package:finnora/repository.dart';
import 'package:finnora/reports.dart';
import 'offline_test.dart' show MemoryCache, FakeRemote;

final dec = DateTime(2026, 12, 26);

void main() {
  test('parcelas split integer cents and preserve due day in short month', () {
    final purchases = splitCreditPurchase(
      cardName: 'Teste',
      description: 'Tênis',
      categoryId: 'r',
      totalCents: 10001,
      purchasedOn: dec,
      firstDue: DateTime(2027, 1, 31),
      installments: 3,
    );
    expect(purchases.map((p) => p.cents), [3334, 3334, 3333]);
    expect(purchases.map((p) => dateKey(p.dueOn)), [
      '2027-01-31',
      '2027-02-28',
      '2027-03-31',
    ]);
    expect(purchases.map((p) => p.installmentNo), [1, 2, 3]);
  });
  test(
    'credit purchase does not debit bank, partial payment does not double-count, and linked historical payment preserves cash',
    () async {
      final demo = DemoRepository();
      final original = await demo.load();
      final month = DateTime(dec.year, dec.month);
      final account = original.accounts.first.id;
      await demo.saveCreditPurchases([
        CreditPurchase(
          id: 'p',
          cardName: 'Teste',
          description: 'Tênis',
          categoryId: 'leisure',
          cents: 30000,
          purchasedOn: dec,
          dueOn: DateTime(2027, 1, 10),
        ),
      ]);
      var d = await demo.load();
      expect(d.balance, original.balance);
      expect(d.creditOutstanding, 30000);
      expect(d.balanceAfterCredit, original.balance - 30000);
      await demo.saveEntry(
        LedgerEntry(
          id: 'payment',
          accountId: account,
          description: 'Baixa',
          kind: EntryKind.expense,
          cents: 10000,
          date: dec,
          paymentMethod: PaymentMethod.cardPayment,
          creditPurchaseId: 'p',
        ),
      );
      d = await demo.load();
      expect(d.balance, original.balance - 10000);
      expect(d.creditOutstanding, 20000);
      expect(d.balanceAfterCredit, original.balance - 30000);
      expect(d.recognizedSpending.where((e) => e.id == 'payment'), isEmpty);
      expect(
        d.recognizedSpending.where((e) => e.id == 'credit:p').single.cents,
        30000,
      );
      expect(
        yearlyOutflow(
          LedgerSnapshot(
            accounts: d.accounts,
            categories: d.categories,
            entries: d.recognizedSpending,
          ),
          2026,
          'leisure',
          now: dec,
        )[11],
        30000,
      );
      await expectLater(
        demo.saveEntry(
          LedgerEntry(
            id: 'overpay',
            accountId: account,
            description: 'Excesso',
            kind: EntryKind.expense,
            cents: 20001,
            date: dec,
            paymentMethod: PaymentMethod.cardPayment,
            creditPurchaseId: 'p',
          ),
        ),
        throwsStateError,
      );
      await demo.saveEntry(
        LedgerEntry(
          id: 'previous',
          accountId: account,
          description: 'Fatura',
          kind: EntryKind.expense,
          cents: 2000,
          date: dec,
          paymentMethod: PaymentMethod.debit,
        ),
      );
      final before = (await demo.load()).balance;
      await demo.saveEntry(
        LedgerEntry(
          id: 'previous',
          accountId: account,
          description: 'Fatura',
          kind: EntryKind.expense,
          cents: 2000,
          date: dec,
          paymentMethod: PaymentMethod.cardPayment,
          creditPurchaseId: 'p',
        ),
      );
      d = await demo.load();
      expect(d.balance, before);
      expect(d.creditOutstanding, 18000);
      expect(d.debitSpent(month), 0);
    },
  );
  test(
    'offline credit and payment survive restart and retry without duplicate rows',
    () async {
      final cache = MemoryCache(), remote = FakeRemote();
      var repo = OfflineFinanceRepository(cache: cache, remote: remote);
      await repo.load();
      await repo.createAccount('Banco fictício', 50000);
      final a = repo.snapshot.accounts.single.id;
      await repo.saveCreditPurchases([
        CreditPurchase(
          id: '',
          cardName: 'Teste',
          description: 'Compra',
          cents: 30000,
          purchasedOn: dec,
          dueOn: DateTime(2027, 1, 10),
        ),
      ]);
      final id = repo.snapshot.creditPurchases.single.id;
      await repo.saveEntry(
        LedgerEntry(
          id: '',
          accountId: a,
          description: 'Baixa',
          kind: EntryKind.expense,
          cents: 10000,
          date: dec,
          paymentMethod: PaymentMethod.cardPayment,
          creditPurchaseId: id,
        ),
      );
      final payment = repo.snapshot.entries.single.id;
      expect(repo.pendingCount, 3);
      expect(repo.snapshot.balance, 40000);
      expect(repo.snapshot.creditOutstanding, 20000);
      repo = OfflineFinanceRepository(cache: cache, remote: remote);
      await repo.load();
      expect(repo.isPending(id), isTrue);
      expect(repo.isPending(payment), isTrue);
      expect(repo.snapshot.creditOutstanding, 20000);
      remote.online = true;
      remote.loseResponse = true;
      await repo.sync();
      expect(repo.pendingCount, 3);
      await repo.sync();
      expect(repo.pendingCount, 0);
      expect(remote.server.snapshot.creditPurchases.length, 1);
      expect(remote.server.snapshot.entries.length, 1);
      expect(repo.snapshot.creditOutstanding, 20000);
    },
  );
  for (final size in [const Size(360, 780), const Size(1280, 900)]) {
    testWidgets('tela de cartões e formulário responsivos ${size.width}', (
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
      await Scrollable.ensureVisible(
        tester.element(find.text('Cartões e faturas').first),
        alignment: 0.35,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cartões e faturas').first);
      await tester.pumpAndSettle();
      expect(find.byType(CreditScreen), findsOneWidget);
      expect(find.text('Total pendente no crédito'), findsOneWidget);
      await tester.ensureVisible(find.text('Registrar compra no crédito'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar compra no crédito'));
      await tester.pumpAndSettle();
      expect(find.byType(CreditPurchaseDialog), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Tênis de teste',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'Cartão de teste',
      );
      await tester.enterText(find.byType(TextFormField).at(2), '300,00');
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      expect(find.text('Cartões e faturas'), findsOneWidget);
      expect(
        find.text('Saldo após quitar todas as pendências'),
        findsOneWidget,
      );
      // The item is below the fold on a small phone.
      await tester.ensureVisible(find.text('Registrar pagamento').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registrar pagamento').first);
      await tester.pumpAndSettle();
      expect(find.byType(CreditPaymentDialog), findsOneWidget);
      await tester.tap(find.text('Confirmar baixa'));
      await tester.pumpAndSettle();
      expect(find.byType(CreditPaymentDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
