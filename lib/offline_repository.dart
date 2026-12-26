import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'models.dart';
import 'repository.dart';

/// The per-user encrypted cache and outbox are written together before changes
/// are displayed. UUIDs make retries idempotent after a lost network response.
abstract interface class LedgerCache {
  Future<String?> read();
  Future<void> write(String data);
  Future<void> clear();
}

class SecureLedgerCache implements LedgerCache {
  final FlutterSecureStorage storage;
  final String key;
  SecureLedgerCache(String userId, {FlutterSecureStorage? storage})
    : key = 'finnora.ledger.v1.$userId',
      storage = storage ?? const FlutterSecureStorage();
  @override
  Future<String?> read() => storage.read(key: key);
  @override
  Future<void> write(String data) => storage.write(key: key, value: data);
  @override
  Future<void> clear() => storage.delete(key: key);
}

abstract interface class LedgerRemote {
  Future<LedgerSnapshot> load();
  Future<void> apply(OutboxChange change);
}

class SupabaseLedgerRemote implements LedgerRemote {
  final SupabaseClient client;
  final String userId;
  SupabaseLedgerRemote(this.client, this.userId);
  void _checkUser() {
    if (client.auth.currentUser?.id != userId) {
      throw StateError('Sessão alterada.');
    }
  }

  @override
  Future<LedgerSnapshot> load() async {
    _checkUser();
    final result = await SupabaseFinanceRepository(
      client,
      userId: userId,
    ).load();
    _checkUser();
    return result;
  }

  @override
  Future<void> apply(OutboxChange change) async {
    _checkUser();
    if (change.remove) {
      await client
          .from(change.table)
          .delete()
          .eq('id', change.id)
          .eq('user_id', userId);
    } else {
      final row = await client
          .from(change.table)
          .upsert(
            {...change.values, 'id': change.id, 'user_id': userId},
            onConflict: change.table == 'monthly_budgets'
                ? 'user_id,month,category_id'
                : 'id',
          )
          .select('id')
          .single();
      if (row['id'] != change.id) throw StateError('Confirmação inválida.');
    }
    _checkUser();
  }
}

class OutboxChange {
  final String table, id;
  final Map<String, dynamic> values;
  final bool remove;
  const OutboxChange(this.table, this.id, this.values, {this.remove = false});
  factory OutboxChange.fromJson(Map<String, dynamic> row) => OutboxChange(
    row['table'] as String,
    row['id'] as String,
    Map<String, dynamic>.from(row['values'] as Map),
    remove: row['remove'] as bool,
  );
  Map<String, dynamic> toJson() => {
    'table': table,
    'id': id,
    'values': values,
    'remove': remove,
  };
}

class OfflineState {
  final Map<String, List<Map<String, dynamic>>> rows;
  final List<OutboxChange> outbox;
  const OfflineState(this.rows, this.outbox);
  factory OfflineState.empty() => const OfflineState({
    'accounts': [],
    'categories': [],
    'transactions': [],
    'monthly_budgets': [],
    'credit_purchases': [],
  }, []);
  factory OfflineState.fromJson(String data) {
    final map = jsonDecode(data) as Map<String, dynamic>;
    final rows = (map['rows'] as Map).map(
      (k, v) => MapEntry(
        k as String,
        (v as List).map((r) => Map<String, dynamic>.from(r as Map)).toList(),
      ),
    );
    // Migrate v0.1/v0.2 encrypted snapshots without discarding queued edits.
    rows.putIfAbsent('monthly_budgets', () => []);
    rows.putIfAbsent('credit_purchases', () => []);
    return OfflineState(
      rows,
      (map['outbox'] as List)
          .map(
            (v) => OutboxChange.fromJson(Map<String, dynamic>.from(v as Map)),
          )
          .toList(),
    );
  }
  String encode() => jsonEncode({
    'rows': rows,
    'outbox': outbox.map((op) => op.toJson()).toList(),
  });
  LedgerSnapshot get snapshot => LedgerSnapshot(
    accounts: rows['accounts']!.map(Account.fromJson).toList()
      ..sort((a, b) => a.name.compareTo(b.name)),
    categories: rows['categories']!.map(FinanceCategory.fromJson).toList()
      ..sort((a, b) => a.name.compareTo(b.name)),
    entries: rows['transactions']!.map(LedgerEntry.fromJson).toList()
      ..sort((a, b) => b.date.compareTo(a.date)),
    budgets: (rows['monthly_budgets'] ?? []).map(BudgetLimit.fromJson).toList(),
    creditPurchases: (rows['credit_purchases'] ?? [])
        .map(CreditPurchase.fromJson)
        .toList(),
  );
  OfflineState applyLocal(OutboxChange op) {
    final copy = rows.map(
      (k, v) => MapEntry(k, List<Map<String, dynamic>>.of(v)),
    );
    final target = copy.putIfAbsent(op.table, () => []);
    target.removeWhere(
      (row) =>
          row['id'] == op.id ||
          (op.table == 'monthly_budgets' &&
              !op.remove &&
              row['month'] == op.values['month'] &&
              row['category_id'] == op.values['category_id']),
    );
    if (!op.remove) target.add({...op.values, 'id': op.id});
    return OfflineState(copy, [...outbox, op]);
  }

  factory OfflineState.fromRemote(LedgerSnapshot s) => OfflineState({
    'accounts': s.accounts
        .map(
          (a) => {
            'id': a.id,
            'name': a.name,
            'opening_balance': centsToDb(a.openingCents),
          },
        )
        .toList(),
    'categories': s.categories
        .map((c) => {'id': c.id, 'name': c.name})
        .toList(),
    'transactions': s.entries.map((e) => {'id': e.id, ...e.toJson()}).toList(),
    'credit_purchases': s.creditPurchases
        .map((p) => {'id': p.id, ...p.toJson()})
        .toList(),
    'monthly_budgets': s.budgets
        .map((b) => {'id': b.id, ...b.toJson()})
        .toList(),
  }, []);
}

class OfflineFinanceRepository implements FinanceRepository {
  final LedgerCache cache;
  final LedgerRemote remote;
  OfflineState _state = OfflineState.empty();
  bool _initialized = false;
  bool syncFailed = false;
  String? syncIssue;
  DateTime? lastSyncedAt;
  bool syncing = false;
  Future<void> _tail = Future.value();
  Future<LedgerSnapshot>? _flight;
  int _generation = 0;
  final String ownerKey;
  OfflineFinanceRepository({
    required this.cache,
    required this.remote,
    this.ownerKey = "local-test",
  });
  int get pendingCount => _state.outbox.length;
  bool isPending(String id) => _state.outbox.any((c) => c.id == id);
  LedgerSnapshot get snapshot => _state.snapshot;

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _initialize() async {
    if (_initialized) return;
    final data = await cache.read();
    if (data != null) _state = OfflineState.fromJson(data);
    _initialized = true;
  }

  Future<void> _persist(OfflineState next) async {
    await cache.write(next.encode());
    _state = next;
  }

  @override
  Future<LedgerSnapshot> load() => _serialize(() async {
    await _initialize();
    return snapshot;
  });
  Future<void> _enqueue(OutboxChange op) => _serialize(() async {
    await _initialize();
    await _persist(_state.applyLocal(op));
  });
  @override
  Future<void> createAccount(String name, int openingCents) => _enqueue(
    OutboxChange('accounts', const Uuid().v4(), {
      'name': name.trim(),
      'opening_balance': centsToDb(openingCents),
    }),
  );
  @override
  Future<void> createCategory(String name) => _enqueue(
    OutboxChange('categories', const Uuid().v4(), {'name': name.trim()}),
  );
  @override
  Future<void> updateAccount(Account a) => _enqueue(
    OutboxChange('accounts', a.id, {
      'name': a.name,
      'opening_balance': centsToDb(a.openingCents),
    }),
  );
  @override
  Future<void> updateCategory(FinanceCategory c) =>
      _enqueue(OutboxChange('categories', c.id, {'name': c.name}));
  @override
  Future<void> saveEntry(LedgerEntry entry) => _serialize(() async {
    await _initialize();
    validateCreditAllocation(snapshot, entry);
    await _persist(
      _state.applyLocal(
        OutboxChange(
          'transactions',
          entry.id.isEmpty ? const Uuid().v4() : entry.id,
          entry.toJson(),
        ),
      ),
    );
  });
  @override
  Future<void> deleteEntry(String id) =>
      _enqueue(OutboxChange('transactions', id, {}, remove: true));
  @override
  Future<void> saveCreditPurchases(List<CreditPurchase> purchases) =>
      _serialize(() async {
        await _initialize();
        var next = _state;
        for (final p in purchases) {
          final id = p.id.isEmpty ? const Uuid().v4() : p.id;
          final paid = snapshot.entries
              .where((e) => e.creditPurchaseId == id)
              .fold<int>(0, (v, e) => v + e.cents);
          if (p.cents <= 0 ||
              p.paidBeforeCents < 0 ||
              p.paidBeforeCents + paid > p.cents) {
            throw StateError('Valor da compra inválido.');
          }
          next = next.applyLocal(
            OutboxChange('credit_purchases', id, p.toJson()),
          );
        }
        await _persist(next);
      });
  @override
  Future<void> deleteCreditPurchase(String id) => _serialize(() async {
    await _initialize();
    if (snapshot.entries.any((e) => e.creditPurchaseId == id)) {
      throw StateError('Compra possui pagamentos.');
    }
    await _persist(
      _state.applyLocal(OutboxChange('credit_purchases', id, {}, remove: true)),
    );
  });
  @override
  Future<void> setBudget(DateTime month, String? categoryId, int cents) {
    if (cents < 0) throw ArgumentError('Orçamento negativo.');
    final id = budgetId(ownerKey, month, categoryId);
    return _enqueue(
      OutboxChange(
        'monthly_budgets',
        id,
        BudgetLimit(
          id: id,
          month: month,
          categoryId: categoryId,
          cents: cents,
        ).toJson(),
      ),
    );
  }

  Future<LedgerSnapshot> sync() {
    return _flight ??= _syncOnce().whenComplete(() => _flight = null);
  }

  Future<LedgerSnapshot> _syncOnce() async {
    await _serialize(_initialize);
    final generation = _generation;
    syncing = true;
    try {
      // Network waits do not hold the local-storage lock. Save locally even
      // while a remote request is stalled, preserving the entire outbox.
      while (generation == _generation) {
        final op = await _serialize(
          () async => _state.outbox.isEmpty ? null : _state.outbox.first,
        );
        if (op == null) break;
        await remote.apply(op).timeout(const Duration(seconds: 12));
        await _serialize(() async {
          if (generation != _generation) return;
          if (_state.outbox.isNotEmpty && identical(_state.outbox.first, op)) {
            await _persist(
              OfflineState(_state.rows, _state.outbox.skip(1).toList()),
            );
          }
        });
      }
      if (generation == _generation) {
        final latest = await remote.load().timeout(const Duration(seconds: 15));
        await _serialize(() async {
          if (generation != _generation) return;
          // Preserve edits saved while the fetch was in flight.
          var next = OfflineState.fromRemote(latest);
          for (final op in _state.outbox) {
            next = next.applyLocal(op);
          }
          await _persist(next);
        });
      }
      syncFailed = false;
      syncIssue = null;
      lastSyncedAt = DateTime.now();
    } on AuthException {
      syncFailed = true;
      syncIssue =
          "Sessão não confirmada. Reconecte e tente novamente; pendências preservadas.";
    } on PostgrestException {
      syncFailed = true;
      syncIssue =
          "O servidor não confirmou uma alteração. Seus dados locais foram mantidos.";
    } catch (_) {
      syncFailed = true;
      syncIssue = "Sem conexão confirmada. Dados locais mantidos.";
    } finally {
      syncing = false;
    }
    return snapshot;
  }

  Future<void> clearCache() => _serialize(() async {
    await _initialize();
    if (pendingCount > 0) throw StateError('Há movimentações pendentes.');
    _generation++;
    await cache.clear();
    _state = OfflineState.empty();
    _initialized = false;
  });
}
