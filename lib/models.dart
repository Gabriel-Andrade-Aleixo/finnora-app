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

enum PaymentMethod {
  unknown('Não informado'),
  debit('Débito'),
  pix('Pix'),
  cash('Dinheiro'),
  other('Outro'),
  cardPayment('Pagamento de fatura');

  const PaymentMethod(this.label);
  final String label;
}

class CreditPurchase {
  final String id, cardName, description;
  final String? categoryId;
  final int cents, paidBeforeCents, installmentNo, installments;
  final DateTime purchasedOn, dueOn;
  const CreditPurchase({
    required this.id,
    required this.cardName,
    required this.description,
    this.categoryId,
    required this.cents,
    this.paidBeforeCents = 0,
    required this.purchasedOn,
    required this.dueOn,
    this.installmentNo = 1,
    this.installments = 1,
  });
  factory CreditPurchase.fromJson(Map<String, dynamic> json) => CreditPurchase(
    id: json['id'] as String,
    cardName: json['card_name'] as String,
    description: json['description'] as String,
    categoryId: json['category_id'] as String?,
    cents: centsFromDb(json['amount']),
    paidBeforeCents: centsFromDb(json['paid_before'] ?? 0),
    purchasedOn: DateTime.parse(json['purchased_on'] as String),
    dueOn: DateTime.parse(json['due_on'] as String),
    installmentNo: json['installment_no'] as int? ?? 1,
    installments: json['installments'] as int? ?? 1,
  );
  Map<String, dynamic> toJson() => {
    'card_name': cardName,
    'description': description,
    'category_id': categoryId,
    'amount': centsToDb(cents),
    'paid_before': centsToDb(paidBeforeCents),
    'purchased_on': dateKey(purchasedOn),
    'due_on': dateKey(dueOn),
    'installment_no': installmentNo,
    'installments': installments,
  };
  String get title => installments == 1
      ? description
      : '$description ($installmentNo/$installments)';
}

/// Split into exact cents and clamp due dates at the end of short months.
List<CreditPurchase> splitCreditPurchase({
  required String cardName,
  required String description,
  String? categoryId,
  required int totalCents,
  required DateTime purchasedOn,
  required DateTime firstDue,
  required int installments,
}) {
  if (installments < 1 ||
      installments > 60 ||
      totalCents < installments ||
      dateKey(firstDue).compareTo(dateKey(purchasedOn)) < 0) {
    throw ArgumentError('Valor, quantidade ou vencimento inválido.');
  }
  return List.generate(installments, (i) {
    final last = DateTime(firstDue.year, firstDue.month + i + 1, 0).day;
    final day = firstDue.day <= last ? firstDue.day : last;
    return CreditPurchase(
      id: '',
      cardName: cardName,
      description: description,
      categoryId: categoryId,
      cents:
          totalCents ~/ installments + (i < totalCents % installments ? 1 : 0),
      purchasedOn: purchasedOn,
      dueOn: DateTime(firstDue.year, firstDue.month + i, day),
      installmentNo: i + 1,
      installments: installments,
    );
  });
}

class LedgerEntry {
  final String id, accountId, description;
  final String? categoryId;
  final EntryKind kind;
  final PaymentMethod paymentMethod;
  final String? creditPurchaseId;
  final int cents;
  final DateTime date;
  const LedgerEntry({
    required this.id,
    required this.accountId,
    this.categoryId,
    required this.description,
    required this.kind,
    this.paymentMethod = PaymentMethod.unknown,
    this.creditPurchaseId,
    required this.cents,
    required this.date,
  });
  factory LedgerEntry.fromJson(Map<String, dynamic> json) => LedgerEntry(
    id: json['id'] as String,
    accountId: json['account_id'] as String,
    categoryId: json['category_id'] as String?,
    description: json['description'] as String,
    kind: EntryKind.values.byName(json['kind'] as String),
    paymentMethod:
        PaymentMethod.values
            .where((m) => m.name == json['payment_method'])
            .firstOrNull ??
        PaymentMethod.unknown,
    creditPurchaseId: json['credit_purchase_id'] as String?,
    cents: centsFromDb(json['amount']),
    date: DateTime.parse(json['occurred_on'] as String),
  );
  int get signedCents => kind == EntryKind.income ? cents : -cents;
  Map<String, dynamic> toJson() => {
    'account_id': accountId,
    'category_id': categoryId,
    'description': description,
    'kind': kind.name,
    'payment_method': paymentMethod.name,
    'credit_purchase_id': creditPurchaseId,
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
  final List<CreditPurchase> creditPurchases;
  const LedgerSnapshot({
    required this.accounts,
    required this.categories,
    required this.entries,
    this.budgets = const [],
    this.creditPurchases = const [],
  });
  int get balance =>
      accounts.fold<int>(0, (v, a) => v + a.openingCents) +
      entries.fold<int>(0, (v, e) => v + e.signedCents);
  int accountBalance(Account account) =>
      account.openingCents +
      entries
          .where((e) => e.accountId == account.id)
          .fold<int>(0, (v, e) => v + e.signedCents);
  int paidFor(CreditPurchase purchase) =>
      purchase.paidBeforeCents +
      entries
          .where(
            (e) =>
                e.creditPurchaseId == purchase.id &&
                e.kind == EntryKind.expense,
          )
          .fold<int>(0, (v, e) => v + e.cents);
  int remainingFor(CreditPurchase purchase) =>
      (purchase.cents - paidFor(purchase)).clamp(0, purchase.cents).toInt();
  int get creditOutstanding =>
      creditPurchases.fold<int>(0, (v, p) => v + remainingFor(p));
  int get balanceAfterCredit => balance - creditOutstanding;
  int debitSpent(DateTime month) => monthEntries(month)
      .where(
        (e) =>
            e.kind == EntryKind.expense &&
            e.paymentMethod == PaymentMethod.debit,
      )
      .fold<int>(0, (v, e) => v + e.cents);

  /// Synthetic reporting entries only. They are never saved as bank movements.
  List<LedgerEntry> get creditSpending => creditPurchases
      .map(
        (p) => LedgerEntry(
          id: 'credit:${p.id}',
          accountId: '',
          description: p.title,
          categoryId: p.categoryId,
          kind: EntryKind.expense,
          cents: p.cents,
          date: p.purchasedOn,
        ),
      )
      .toList();
  List<LedgerEntry> get recognizedSpending => [
    ...entries.where(
      (e) =>
          e.creditPurchaseId == null &&
          e.paymentMethod != PaymentMethod.unknown,
    ),
    ...creditSpending,
  ];
  List<LedgerEntry> monthEntries(DateTime month) => entries
      .where((e) => e.date.month == month.month && e.date.year == month.year)
      .toList();
  int monthly(DateTime month, EntryKind kind) =>
      monthEntries(month)
          .where((e) => e.kind == kind)
          .fold<int>(0, (v, e) => v + e.cents);
  BudgetLimit? budgetFor(DateTime month, String? categoryId) => budgets
      .where(
        (b) =>
            b.month.year == month.year &&
            b.month.month == month.month &&
            b.categoryId == categoryId,
      )
      .firstOrNull;
  int budgetSpent(DateTime month, String? categoryId) =>
      monthEntries(month)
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

void validateCreditAllocation(LedgerSnapshot state, LedgerEntry entry) {
  if (entry.creditPurchaseId == null) {
    if (entry.paymentMethod == PaymentMethod.cardPayment) {
      throw StateError('Selecione uma compra.');
    }
    return;
  }
  if (entry.kind != EntryKind.expense ||
      entry.paymentMethod != PaymentMethod.cardPayment ||
      entry.cents <= 0) {
    throw StateError('Pagamento inválido.');
  }
  final p = state.creditPurchases
      .where((p) => p.id == entry.creditPurchaseId)
      .firstOrNull;
  if (p == null) throw StateError('Compra inexistente.');
  final paid =
      p.paidBeforeCents +
      state.entries
          .where((e) => e.creditPurchaseId == p.id && e.id != entry.id)
          .fold<int>(0, (v, e) => v + e.cents);
  if (paid + entry.cents > p.cents) {
    throw StateError('Pagamento maior que o saldo pendente.');
  }
}
