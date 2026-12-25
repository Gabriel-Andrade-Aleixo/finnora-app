import 'package:intl/intl.dart';

String money(int cents) =>
    NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(cents / 100);
int centsFromDb(Object? value) => (num.parse(value.toString()) * 100).round();
String centsToDb(int cents) {
  final n = cents.abs();
  return '${cents < 0 ? '-' : ''}${n ~/ 100}.${(n % 100).toString().padLeft(2, '0')}';
}

int? parseMoney(String input) {
  var value = input.trim().replaceAll('R\$', '').replaceAll(RegExp(r'\s'), '');
  if (value.contains(',')) {
    if (!RegExp(r'^-?(?:\d+|\d{1,3}(?:\.\d{3})+),\d{1,2}$').hasMatch(value)) {
      return null;
    }
    value = value.replaceAll('.', '').replaceAll(',', '.');
  }
  final match = RegExp(r'^(-?)(\d{1,10})(?:\.(\d{1,2}))?$').firstMatch(value);
  if (match == null) return null;
  final whole = int.parse(match.group(2)!);
  final fraction = int.parse((match.group(3) ?? '').padRight(2, '0'));
  return (whole * 100 + fraction) * (match.group(1) == '-' ? -1 : 1);
}

String dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
String shortDate(DateTime date) =>
    DateFormat('dd/MM/yyyy', 'pt_BR').format(date);

class Account {
  final String id, name;
  final int openingCents;
  const Account(this.id, this.name, this.openingCents);
  factory Account.fromJson(Map<String, dynamic> json) => Account(
    json['id'] as String,
    json['name'] as String,
    centsFromDb(json['opening_balance']),
  );
}

class FinanceCategory {
  final String id, name;
  const FinanceCategory(this.id, this.name);
  factory FinanceCategory.fromJson(Map<String, dynamic> json) =>
      FinanceCategory(json['id'] as String, json['name'] as String);
}

enum EntryKind {
  income('Receita'),
  expense('Despesa');

  const EntryKind(this.label);
  final String label;
}

class LedgerEntry {
  final String id, accountId, description;
  final String? categoryId;
  final EntryKind kind;
  final int cents;
  final DateTime date;
  const LedgerEntry({
    required this.id,
    required this.accountId,
    this.categoryId,
    required this.description,
    required this.kind,
    required this.cents,
    required this.date,
  });
  factory LedgerEntry.fromJson(Map<String, dynamic> json) => LedgerEntry(
    id: json['id'] as String,
    accountId: json['account_id'] as String,
    categoryId: json['category_id'] as String?,
    description: json['description'] as String,
    kind: EntryKind.values.byName(json['kind'] as String),
    cents: centsFromDb(json['amount']),
    date: DateTime.parse(json['occurred_on'] as String),
  );
  int get signedCents => kind == EntryKind.income ? cents : -cents;
  Map<String, dynamic> toJson() => {
    'account_id': accountId,
    'category_id': categoryId,
    'description': description,
    'kind': kind.name,
    'amount': centsToDb(cents),
    'occurred_on': dateKey(date),
  };
}

/// Calendar-month spending ceiling. A zero amount disables the ceiling.
class BudgetLimit {
  final String id;
  final DateTime month;
  final String? categoryId;
  final int cents;
  const BudgetLimit({
    required this.id,
    required this.month,
    this.categoryId,
    required this.cents,
  });
  factory BudgetLimit.fromJson(Map<String, dynamic> json) => BudgetLimit(
    id: json['id'] as String,
    month: DateTime.parse(json['month'] as String),
    categoryId: json['category_id'] as String?,
    cents: centsFromDb(json['amount']),
  );
  Map<String, dynamic> toJson() => {
    'month': dateKey(DateTime(month.year, month.month)),
    'category_id': categoryId,
    'amount': centsToDb(cents),
  };
}

class LedgerSnapshot {
  final List<Account> accounts;
  final List<FinanceCategory> categories;
  final List<LedgerEntry> entries;
  final List<BudgetLimit> budgets;
  const LedgerSnapshot({
    required this.accounts,
    required this.categories,
    required this.entries,
    this.budgets = const [],
  });
  int get balance =>
      accounts.fold<int>(0, (v, a) => v + a.openingCents) +
      entries.fold<int>(0, (v, e) => v + e.signedCents);
  int accountBalance(Account account) =>
      account.openingCents +
      entries
          .where((e) => e.accountId == account.id)
          .fold<int>(0, (v, e) => v + e.signedCents);
  List<LedgerEntry> monthEntries(DateTime month) => entries
      .where((e) => e.date.month == month.month && e.date.year == month.year)
      .toList();
  int monthly(DateTime month, EntryKind kind) => monthEntries(
    month,
  ).where((e) => e.kind == kind).fold<int>(0, (v, e) => v + e.cents);
  BudgetLimit? budgetFor(DateTime month, String? categoryId) => budgets
      .where(
        (b) =>
            b.month.year == month.year &&
            b.month.month == month.month &&
            b.categoryId == categoryId,
      )
      .firstOrNull;
  int budgetSpent(DateTime month, String? categoryId) => monthEntries(month)
      .where(
        (e) =>
            e.kind == EntryKind.expense &&
            (categoryId == null || e.categoryId == categoryId),
      )
      .fold<int>(0, (sum, e) => sum + e.cents);
  String accountName(String id) =>
      accounts.where((a) => a.id == id).firstOrNull?.name ?? 'Conta';
  String categoryName(String? id) =>
      categories.where((c) => c.id == id).firstOrNull?.name ?? 'Sem categoria';
}

String normalizeSearch(String input) {
  const accented = 'áàâãäéèêëíìîïóòôõöúùûüç';
  const simple = 'aaaaaeeeeiiiiooooouuuuc';
  var result = input.toLowerCase().trim();
  for (var i = 0; i < accented.length; i++) {
    result = result.replaceAll(accented[i], simple[i]);
  }
  return result;
}

List<LedgerEntry> filterEntries(
  LedgerSnapshot d,
  DateTime month, {
  EntryKind? kind,
  String? account,
  String? category,
  String query = '',
  bool oldestFirst = false,
}) {
  final q = normalizeSearch(query);
  final result = d.monthEntries(month).where((e) {
    if (kind != null && e.kind != kind) return false;
    if (account != null && e.accountId != account) return false;
    if (category == '__uncategorized__' && e.categoryId != null) return false;
    if (category != null &&
        category != '__uncategorized__' &&
        e.categoryId != category) {
      return false;
    }
    return normalizeSearch(
      '${e.description} ${d.accountName(e.accountId)} ${d.categoryName(e.categoryId)}',
    ).contains(q);
  }).toList();
  result.sort((a, b) {
    final c = oldestFirst ? a.date.compareTo(b.date) : b.date.compareTo(a.date);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  return result;
}
