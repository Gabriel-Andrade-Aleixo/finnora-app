import 'package:supabase_flutter/supabase_flutter.dart';
import 'models.dart';

abstract interface class FinanceRepository {
  Future<LedgerSnapshot> load();
  Future<void> createAccount(String name, int openingCents);
  Future<void> createCategory(String name);
  Future<void> updateAccount(Account account);
  Future<void> updateCategory(FinanceCategory category);
  Future<void> saveEntry(LedgerEntry entry);
  Future<void> deleteEntry(String id);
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
  ];
  late final List<LedgerEntry> _entries;
  DemoRepository() {
    final now = DateTime.now();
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
    ];
  }
  @override
  Future<LedgerSnapshot> load() async => LedgerSnapshot(
    accounts: List.of(_accounts),
    categories: List.of(_categories),
    entries: List.of(_entries)..sort((a, b) => b.date.compareTo(a.date)),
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
    final id = e.id.isEmpty ? '${_serial++}' : e.id;
    _entries.removeWhere((item) => item.id == id);
    _entries.add(
      LedgerEntry(
        id: id,
        accountId: e.accountId,
        categoryId: e.categoryId,
        description: e.description,
        kind: e.kind,
        cents: e.cents,
        date: e.date,
      ),
    );
  }

  @override
  Future<void> deleteEntry(String id) async =>
      _entries.removeWhere((e) => e.id == id);
}
