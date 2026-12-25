import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:finnora/models.dart';
import 'package:finnora/offline_repository.dart';
import 'package:finnora/repository.dart';

class MemoryCache implements LedgerCache {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String data) async => value = data;
  @override
  Future<void> clear() async => value = null;
}

class FakeRemote implements LedgerRemote {
  bool online = false;
  bool loseResponse = false;
  Completer<void>? loadGate;
  OfflineState server = OfflineState.empty();
  @override
  Future<LedgerSnapshot> load() async {
    if (!online) throw StateError('offline');
    if (loadGate != null) await loadGate!.future;
    return server.snapshot;
  }

  @override
  Future<void> apply(OutboxChange change) async {
    if (!online) throw StateError('offline');
    final next = server.applyLocal(change);
    server = OfflineState(next.rows, []);
    if (loseResponse) {
      loseResponse = false;
      throw StateError('response lost');
    }
  }
}

void main() {
  test('BRL parsing avoids rounding and rejects malformed amounts', () {
    expect(parseMoney('1.234,56'), 123456);
    expect(parseMoney('45,12'), 4512);
    expect(parseMoney('R\$ 10,5'), 1050);
    expect(parseMoney('-5,32'), -532);
    expect(parseMoney('12,999'), isNull);
    expect(parseMoney('1.2.3,45'), isNull);
    expect(centsToDb(-751), '-7.51');
  });
  test(
    'offline write survives app restart, sync is idempotent after lost reply, server data comes back',
    () async {
      final cache = MemoryCache(), remote = FakeRemote();
      var repo = OfflineFinanceRepository(cache: cache, remote: remote);
      await repo.load();
      await repo.createAccount('Carteira', 10000);
      await repo.createCategory('Transporte');
      final a = repo.snapshot.accounts.single.id,
          c = repo.snapshot.categories.single.id;
      await repo.saveEntry(
        LedgerEntry(
          id: '',
          accountId: a,
          categoryId: c,
          description: 'Combustível',
          kind: EntryKind.expense,
          cents: 4512,
          date: DateTime(2026, 12, 25),
        ),
      );
      final id = repo.snapshot.entries.single.id;
      expect(repo.snapshot.balance, 5488);
      expect(repo.isPending(id), isTrue);
      await repo.sync();
      expect(repo.pendingCount, 3);
      repo = OfflineFinanceRepository(cache: cache, remote: remote);
      await repo.load();
      expect(repo.pendingCount, 3);
      expect(repo.snapshot.entries.single.id, id);
      await expectLater(repo.clearCache(), throwsStateError);
      remote.online = true;
      remote.loseResponse = true;
      await repo.sync();
      expect(repo.pendingCount, 3);
      await repo.sync();
      expect(repo.pendingCount, 0);
      expect(repo.isPending(id), isFalse);
      expect(remote.server.snapshot.entries.length, 1);
      await remote.apply(
        OutboxChange('transactions', 'external', {
          'account_id': a,
          'category_id': null,
          'description': 'Filó',
          'kind': 'income',
          'amount': '20.00',
          'occurred_on': '2026-12-25',
        }),
      );
      await repo.sync();
      expect(repo.snapshot.entries.length, 2);
      expect(repo.snapshot.balance, 7488);
      remote.online = false;
      await repo.deleteEntry(id);
      expect(repo.pendingCount, 1);
      expect(repo.snapshot.entries.length, 1);
      remote.online = true;
      await repo.sync();
      expect(repo.pendingCount, 0);
      expect(remote.server.snapshot.entries.single.id, 'external');
    },
  );
  test('local writes do not wait on a stalled network fetch', () async {
    final remote = FakeRemote()
      ..online = true
      ..loadGate = Completer<void>();
    final repo = OfflineFinanceRepository(cache: MemoryCache(), remote: remote);
    await repo.load();
    final pending = repo.sync();
    await Future<void>.delayed(Duration.zero);
    await repo.createAccount('Offline', 0).timeout(const Duration(seconds: 1));
    expect(repo.snapshot.accounts.single.name, 'Offline');
    remote.loadGate!.complete();
    await pending;
    expect(repo.pendingCount, 1);
    await repo.sync();
    expect(repo.pendingCount, 0);
  });
  test(
    'rename account and category offline preserves linked entries',
    () async {
      final remote = FakeRemote(),
          repo = OfflineFinanceRepository(cache: MemoryCache(), remote: remote);
      await repo.load();
      await repo.createAccount('Banco', 100);
      await repo.createCategory('Alimento');
      final account = repo.snapshot.accounts.single;
      final category = repo.snapshot.categories.single;
      await repo.saveEntry(
        LedgerEntry(
          id: '',
          accountId: account.id,
          categoryId: category.id,
          description: 'Café',
          kind: EntryKind.expense,
          cents: 20,
          date: DateTime(2026, 12, 25),
        ),
      );
      await repo.updateAccount(Account(account.id, 'Banco principal', 100));
      await repo.updateCategory(FinanceCategory(category.id, 'Alimentação'));
      expect(repo.snapshot.balance, 80);
      expect(
        filterEntries(repo.snapshot, DateTime(2026, 12), query: 'cafe').length,
        1,
      );
      expect(
        filterEntries(
          repo.snapshot,
          DateTime(2026, 12),
          query: 'alimentacao',
          account: account.id,
        ).length,
        1,
      );
      expect(
        filterEntries(
          repo.snapshot,
          DateTime(2026, 12),
          kind: EntryKind.income,
        ),
        isEmpty,
      );
      remote.online = true;
      await repo.sync();
      expect(repo.pendingCount, 0);
      expect(repo.snapshot.accountName(account.id), 'Banco principal');
      expect(repo.snapshot.categoryName(category.id), 'Alimentação');
    },
  );
  test(
    'v0.2 cache upgrades with queued transactions intact and budgets are idempotent',
    () async {
      final cache = MemoryCache(), remote = FakeRemote();
      // Exact shape of the earlier encrypted cache, with no monthly_budgets key.
      cache.value =
          '{"rows":{"accounts":[{"id":"old-account","name":"Carteira","opening_balance":"30.00"}],"categories":[],"transactions":[]},"outbox":[{"table":"accounts","id":"old-account","values":{"name":"Carteira","opening_balance":"30.00"},"remove":false}]}';
      final repo = OfflineFinanceRepository(
        cache: cache,
        remote: remote,
        ownerKey: 'owner-a',
      );
      await repo.load();
      expect(repo.pendingCount, 1);
      expect(repo.snapshot.balance, 3000);
      final month = DateTime(2026, 12, 25);
      await repo.setBudget(month, null, 10000);
      await repo.setBudget(month, null, 15000);
      expect(repo.snapshot.budgets.length, 1);
      expect(repo.snapshot.budgetFor(month, null)?.cents, 15000);
      final id = repo.snapshot.budgetFor(month, null)!.id;
      expect(id, budgetId('owner-a', DateTime(2026, 12), null));
      expect(id, isNot(budgetId('owner-b', month, null)));
      await repo.saveEntry(
        LedgerEntry(
          id: '',
          accountId: 'old-account',
          description: 'Teste',
          kind: EntryKind.expense,
          cents: 2500,
          date: month,
        ),
      );
      expect(repo.snapshot.budgetSpent(month, null), 2500);
      remote.online = true;
      remote.loseResponse = true;
      await repo.sync();
      await repo.sync();
      expect(repo.pendingCount, 0);
      expect(repo.snapshot.budgets.single.cents, 15000);
      await repo.setBudget(month, null, 0);
      await repo.sync();
      expect(repo.snapshot.budgetFor(month, null)?.cents, 0);
      expect(repo.snapshot.entries.length, 1);
    },
  );
  test('demo data is independent from actual database', () async {
    final demo = DemoRepository();
    final before = await demo.load();
    await demo.createAccount('Teste', 100);
    expect((await demo.load()).accounts.length, before.accounts.length + 1);
  });
}
