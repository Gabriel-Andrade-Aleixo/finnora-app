import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';

abstract interface class FinanceRepository {
  Future<LedgerSnapshot> load();
  Future<void> createAccount(String name, int openingCents);
  Future<void> createCategory(String name);
  Future<void> updateAccount(Account account);
  Future<void> updateCategory(FinanceCategory category);
  Future<void> saveEntry(LedgerEntry entry);
  Future<void> deleteEntry(String id);
  Future<void> saveCreditPurchases(List<CreditPurchase> purchases);
  Future<void> deleteCreditPurchase(String id);
  Future<void> setBudget(DateTime month, String? categoryId, int cents);
}

class SupabaseFinanceRepository implements FinanceRepository {
  final SupabaseClient client;
  final String? userId;
  SupabaseFinanceRepository(this.client, {this.userId});

  Future<List<Map<String, dynamic>>> _all(String table) async {
    final List<Map<String, dynamic>> data = [];
    const pageSize = 500;
    for (var offset = 0; ; offset += pageSize) {
      final owner = userId ?? client.auth.currentUser?.id;
      if (owner == null) throw StateError('Sessão ausente.');
      final rows = await client
          .from(table)
          .select()
          .eq('user_id', owner)
          .order('id')
          .range(offset, offset + pageSize - 1);
      data.addAll(rows);
      if (rows.length < pageSize) return data;
    }
  }

  @override
  Future<LedgerSnapshot> load() async {
    final all = await Future.wait([
      _all('accounts'),
      _all('categories'),
      _all('transactions'),
      _all('monthly_budgets'),
      _all('credit_purchases'),
    ]);
    final accounts = all[0].map(Account.fromJson).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final categories = all[1].map(FinanceCategory.fromJson).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final entries = all[2].map(LedgerEntry.fromJson).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return LedgerSnapshot(
      accounts: accounts,
      categories: categories,
      entries: entries,
      budgets: all[3].map(BudgetLimit.fromJson).toList(),
      creditPurchases: all[4].map(CreditPurchase.fromJson).toList(),
    );
  }

  @override
  Future<void> createAccount(String name, int openingCents) async {
    await client.from('accounts').insert({
      'name': name.trim(),
      'opening_balance': centsToDb(openingCents),
    });
  }

  @override
  Future<void> createCategory(String name) async {
    await client.from('categories').insert({'name': name.trim()});
  }

  @override
  Future<void> updateAccount(Account a) async {
    await client
        .from('accounts')
        .update({'name': a.name, 'opening_balance': centsToDb(a.openingCents)})
        .eq('id', a.id)
        .select()
        .single();
  }

  @override
  Future<void> updateCategory(FinanceCategory c) async {
    await client
        .from('categories')
        .update({'name': c.name})
        .eq('id', c.id)
        .select()
        .single();
  }

  @override
  Future<void> saveEntry(LedgerEntry entry) async {
    if (entry.id.isEmpty) {
      await client.from('transactions').insert(entry.toJson());
    } else {
      await client
          .from('transactions')
          .update(entry.toJson())
          .eq('id', entry.id)
          .select()
          .single();
    }
  }

  @override
  Future<void> deleteEntry(String id) async {
    await client.from('transactions').delete().eq('id', id).select().single();
  }

  @override
  Future<void> saveCreditPurchases(List<CreditPurchase> purchases) async {
    if (purchases.isEmpty) return;
    final owner = userId ?? client.auth.currentUser?.id;
    if (owner == null) throw StateError('Sessão ausente.');
    await client.from('credit_purchases').upsert([
      for (final p in purchases)
        {
          'id': p.id.isEmpty ? const Uuid().v4() : p.id,
          'user_id': owner,
          ...p.toJson(),
        },
    ]);
  }

  @override
  Future<void> deleteCreditPurchase(String id) async {
    await client
        .from('credit_purchases')
        .delete()
        .eq('id', id)
        .select()
        .single();
  }

  @override
  Future<void> setBudget(DateTime month, String? categoryId, int cents) async {
    final owner = userId ?? client.auth.currentUser?.id;
    if (owner == null) throw StateError('Sessão ausente.');
    if (cents < 0) throw ArgumentError('Orçamento negativo.');
    final id = budgetId(owner, month, categoryId);
    await client
        .from('monthly_budgets')
        .upsert({
          'id': id,
          'user_id': owner,
          ...BudgetLimit(
            id: id,
            month: month,
            categoryId: categoryId,
            cents: cents,
          ).toJson(),
        }, onConflict: 'user_id,month,category_id')
        .select('id')
        .single();
  }
}

/// Explicit demo mode. Nothing is sent to Supabase, and all changes reset on exit.
class DemoRepository implements FinanceRepository {
  int _serial = 100;
  final List<Account> _accounts = [
    const Account('wallet', 'Carteira', 35000),
    const Account('bank', 'Conta principal', 230000),
  ];
  final List<FinanceCategory> _categories = [
    const FinanceCategory('food', 'Alimentação'),
    const FinanceCategory('fuel', 'Transporte'),
    const FinanceCategory('salary', 'Salário'),
    const FinanceCategory('leisure', 'Lazer'),
    const FinanceCategory('services', 'Serviços'),
  ];
  late final List<LedgerEntry> _entries;
  late final List<BudgetLimit> _budgets;
  final List<CreditPurchase> _creditPurchases = [];
  DemoRepository() {
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);
    _budgets = [
      BudgetLimit(
        id: budgetId('demo', month, null),
        month: month,
        cents: 100000,
      ),
      BudgetLimit(
        id: budgetId('demo', month, 'fuel'),
        month: month,
        categoryId: 'fuel',
        cents: 30000,
      ),
      BudgetLimit(
        id: budgetId('demo', month, 'food'),
        month: month,
        categoryId: 'food',
        cents: 35000,
      ),
    ];
    _entries = [
      LedgerEntry(
        id: '1',
        accountId: 'bank',
        categoryId: 'salary',
        description: 'Salário (exemplo)',
        kind: EntryKind.income,
        cents: 150000,
        date: now,
      ),
      LedgerEntry(
        id: '2',
        accountId: 'bank',
        categoryId: 'fuel',
        description: 'Combustível (exemplo)',
        kind: EntryKind.expense,
        cents: 4500,
        date: now,
      ),
      LedgerEntry(
        id: '3',
        accountId: 'wallet',
        categoryId: 'food',
        description: 'Almoço (exemplo)',
        kind: EntryKind.expense,
        cents: 3290,
        date: now,
      ),
      // Historical examples only: make the annual demo chart meaningful.
      for (var i = 1; i <= 6; i++) ...[
        LedgerEntry(
          id: 'demo-income-$i',
          accountId: 'bank',
          categoryId: 'salary',
          description: 'Receita (exemplo)',
          kind: EntryKind.income,
          cents: 150000,
          date: DateTime(now.year, now.month - i, 5),
        ),
        LedgerEntry(
          id: 'demo-food-$i',
          accountId: 'bank',
          categoryId: 'food',
          description: 'Mercado (exemplo)',
          kind: EntryKind.expense,
          cents: [21000, 26000, 18000, 31000, 22000, 25000][i - 1],
          date: DateTime(now.year, now.month - i, 10),
        ),
        LedgerEntry(
          id: 'demo-fuel-$i',
          accountId: 'bank',
          categoryId: 'fuel',
          description: 'Transporte (exemplo)',
          kind: EntryKind.expense,
          cents: [9500, 14000, 8000, 18000, 12500, 10000][i - 1],
          date: DateTime(now.year, now.month - i, 12),
        ),
        LedgerEntry(
          id: 'demo-leisure-$i',
          accountId: 'bank',
          categoryId: 'leisure',
          description: 'Lazer (exemplo)',
          kind: EntryKind.expense,
          cents: [15000, 8000, 22000, 11000, 17500, 9000][i - 1],
          date: DateTime(now.year, now.month - i, 15),
        ),
        LedgerEntry(
          id: 'demo-service-$i',
          accountId: 'bank',
          categoryId: 'services',
          description: 'Contas (exemplo)',
          kind: EntryKind.expense,
          cents: 16000,
          date: DateTime(now.year, now.month - i, 20),
        ),
      ],
    ];
  }
  @override
  Future<LedgerSnapshot> load() async => LedgerSnapshot(
    accounts: List.of(_accounts),
    categories: List.of(_categories),
    entries: List.of(_entries)..sort((a, b) => b.date.compareTo(a.date)),
    budgets: List.of(_budgets),
    creditPurchases: List.of(_creditPurchases),
  );
  @override
  Future<void> createAccount(String name, int openingCents) async =>
      _accounts.add(Account('${_serial++}', name, openingCents));
  @override
  Future<void> createCategory(String name) async =>
      _categories.add(FinanceCategory('${_serial++}', name));
  @override
  Future<void> updateAccount(Account a) async {
    final index = _accounts.indexWhere((v) => v.id == a.id);
    if (index < 0) throw StateError('Conta inexistente.');
    _accounts[index] = a;
  }

  @override
  Future<void> updateCategory(FinanceCategory c) async {
    final index = _categories.indexWhere((v) => v.id == c.id);
    if (index < 0) throw StateError('Categoria inexistente.');
    _categories[index] = c;
  }

  @override
  Future<void> saveEntry(LedgerEntry e) async {
    validateCreditAllocation(await load(), e);
    final id = e.id.isEmpty ? '${_serial++}' : e.id;
    _entries.removeWhere((item) => item.id == id);
    _entries.add(
      LedgerEntry(
        id: id,
        accountId: e.accountId,
        categoryId: e.categoryId,
        description: e.description,
        kind: e.kind,
        paymentMethod: e.paymentMethod,
        creditPurchaseId: e.creditPurchaseId,
        cents: e.cents,
        date: e.date,
      ),
    );
  }

  @override
  Future<void> saveCreditPurchases(List<CreditPurchase> purchases) async {
    for (final p in purchases) {
      final id = p.id.isEmpty ? '${_serial++}' : p.id;
      _creditPurchases.removeWhere((v) => v.id == id);
      _creditPurchases.add(CreditPurchase.fromJson({'id': id, ...p.toJson()}));
    }
  }

  @override
  Future<void> deleteCreditPurchase(String id) async {
    if (_entries.any((e) => e.creditPurchaseId == id)) {
      throw StateError('Compra possui pagamentos.');
    }
    _creditPurchases.removeWhere((p) => p.id == id);
  }

  @override
  Future<void> setBudget(DateTime month, String? categoryId, int cents) async {
    if (cents < 0) throw ArgumentError('Orçamento negativo.');
    final id = budgetId('demo', month, categoryId);
    _budgets.removeWhere((b) => b.id == id);
    _budgets.add(
      BudgetLimit(
        id: id,
        month: DateTime(month.year, month.month),
        categoryId: categoryId,
        cents: cents,
      ),
    );
  }

  @override
  Future<void> deleteEntry(String id) async =>
      _entries.removeWhere((e) => e.id == id);
}

// A UUID v5 derived from the owner, month and category avoids duplicate ceilings
// when two previously-offline devices configure the same budget independently.
String budgetId(
  String owner,
  DateTime month,
  String? categoryId,
) => const Uuid().v5(
  '6ba7b811-9dad-11d1-80b4-00c04fd430c8',
  'finnora:$owner:${dateKey(DateTime(month.year, month.month))}:${categoryId ?? "all"}',
);
