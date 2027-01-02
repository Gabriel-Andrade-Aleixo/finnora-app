import 'models.dart';

/// A read-only preview of how one bank payment could cover multiple purchases.
/// No ledger or credit rows are changed by creating a preview.
class CreditAllocationPlan {
  final int paymentCents;
  final Map<String, int> allocations;
  CreditAllocationPlan(this.paymentCents, Map<String, int> allocations)
    : allocations = Map.unmodifiable(allocations);

  int get allocatedCents => allocations.values.fold(0, (a, b) => a + b);
  int get unallocatedCents => paymentCents - allocatedCents;
}

/// Explicit amounts, fully validated in cents. The purchase list is the
/// selected category on one card and one invoice; no cross-invoice allocation.
CreditAllocationPlan previewCreditAllocation({
  required LedgerSnapshot data,
  required List<CreditPurchase> purchases,
  required int paymentCents,
  required Map<String, int> amounts,
}) {
  if (paymentCents <= 0 || purchases.isEmpty) {
    throw ArgumentError('Informe o valor do pagamento.');
  }
  final first = purchases.first;
  if (purchases.any(
    (p) =>
        p.cardName != first.cardName ||
        dateKey(p.dueOn) != dateKey(first.dueOn) ||
        p.categoryId != first.categoryId,
  )) {
    throw ArgumentError('Selecione uma categoria, cartão e vencimento.');
  }
  final eligible = {for (final p in purchases) p.id: p};
  if (eligible.length != purchases.length || eligible.containsKey('')) {
    throw ArgumentError('Compras inválidas.');
  }
  final result = <String, int>{};
  for (final entry in amounts.entries) {
    final p = eligible[entry.key];
    if (p == null || entry.value < 0 || entry.value > data.remainingFor(p)) {
      throw ArgumentError('O valor de uma compra supera seu saldo pendente.');
    }
    if (entry.value > 0) result[entry.key] = entry.value;
  }
  final plan = CreditAllocationPlan(paymentCents, result);
  if (plan.allocatedCents > paymentCents) {
    throw ArgumentError('O rateio supera o valor do pagamento.');
  }
  return plan;
}

/// Only used after the user explicitly asks for a distribution suggestion.
/// Stable order: earliest purchase, then exact purchase ID. Never saves it.
Map<String, int> suggestCreditAllocation({
  required LedgerSnapshot data,
  required List<CreditPurchase> purchases,
  required int paymentCents,
}) {
  if (paymentCents <= 0) return {};
  final sorted = [...purchases]
    ..sort((a, b) {
      final date = a.purchasedOn.compareTo(b.purchasedOn);
      return date == 0 ? a.id.compareTo(b.id) : date;
    });
  final result = <String, int>{};
  var remaining = paymentCents;
  for (final p in sorted) {
    final pending = data.remainingFor(p);
    final cents = pending < remaining ? pending : remaining;
    if (cents > 0) result[p.id] = cents;
    remaining -= cents;
    if (remaining == 0) break;
  }
  return result;
}
