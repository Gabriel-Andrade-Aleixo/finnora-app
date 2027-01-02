import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'models.dart';
import 'credit_allocation.dart';

const _green = Color(0xff7be7bf);
const _muted = Color(0xffa6b6c8);
const _red = Color(0xffff9db2);

class CreditScreen extends StatefulWidget {
  final LedgerSnapshot data;
  final DateTime month;
  final ValueChanged<DateTime> onMonth;
  final VoidCallback onCreate;
  final Future<void> Function(CreditPurchase) onEdit, onPay, onDelete;
  final bool Function(String) isPending;
  const CreditScreen({
    super.key,
    required this.data,
    required this.month,
    required this.onMonth,
    required this.onCreate,
    required this.onEdit,
    required this.onPay,
    required this.onDelete,
    required this.isPending,
  });
  @override
  State<CreditScreen> createState() => _CreditScreenState();
}

class _CreditScreenState extends State<CreditScreen> {
  bool allMonths = false, showPaid = true;
  String? card;
  String merchantQuery = '';
  @override
  Widget build(BuildContext context) {
    final d = widget.data, month = widget.month;
    final cards = d.creditPurchases.map((p) => p.cardName).toSet().toList()
      ..sort();
    final selected = cards.contains(card) ? card : null;
    final relevant =
        d.creditPurchases
            .where(
              (p) =>
                  (selected == null || selected == p.cardName) &&
                  (allMonths ||
                      (p.dueOn.year == month.year &&
                          p.dueOn.month == month.month)),
            )
            .toList()
          ..sort((a, b) => a.dueOn.compareTo(b.dueOn));
    final total = relevant.fold<int>(0, (s, p) => s + p.cents);
    final paid = relevant.fold<int>(0, (s, p) => s + d.paidFor(p));
    final remaining = relevant.fold<int>(0, (s, p) => s + d.remainingFor(p));
    final debit = d.debitSpent(month);
    final creditInMonth = d.creditPurchases
        .where(
          (p) =>
              p.purchasedOn.year == month.year &&
              p.purchasedOn.month == month.month,
        )
        .fold<int>(0, (s, p) => s + p.cents);
    final unidentified = d
        .monthEntries(month)
        .where(
          (e) =>
              e.kind == EntryKind.expense &&
              e.paymentMethod == PaymentMethod.unknown,
        )
        .fold<int>(0, (s, e) => s + e.cents);
    final groups = <String?, List<CreditPurchase>>{};
    for (final p in relevant) {
      if ((showPaid || d.remainingFor(p) > 0) &&
          normalizeSearch(
            p.description,
          ).contains(normalizeSearch(merchantQuery))) {
        (groups[p.categoryId] ??= []).add(p);
      }
    }
    final groupKeys = groups.keys.toList()
      ..sort(
        (a, b) => groups[b]!
            .fold<int>(0, (s, p) => s + d.remainingFor(p))
            .compareTo(
              groups[a]!.fold<int>(0, (s, p) => s + d.remainingFor(p)),
            ),
      );
    final future = <String, int>{};
    for (final p in d.creditPurchases.where(
      (p) =>
          d.remainingFor(p) > 0 && (selected == null || p.cardName == selected),
    )) {
      final key = dateKey(DateTime(p.dueOn.year, p.dueOn.month));
      future[key] = (future[key] ?? 0) + d.remainingFor(p);
    }
    final months = future.keys.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Cartões e faturas',
          style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Compras no crédito não diminuem o saldo da conta até o pagamento.',
          style: TextStyle(color: _muted),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _value('Saldo atual das contas', d.balance),
                const Divider(),
                _value(
                  'Total pendente no crédito',
                  d.creditOutstanding,
                  color: _red,
                ),
                const Divider(),
                _value(
                  'Saldo após quitar todas as pendências',
                  d.balanceAfterCredit,
                  color: d.balanceAfterCredit < 0 ? _red : _green,
                ),
                const SizedBox(height: 6),
                const Text(
                  'Projeção: não inclui receitas ou outros gastos futuros.',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: widget.onCreate,
          icon: const Icon(Icons.add_card),
          label: const Text('Registrar compra no crédito'),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            IconButton(
              tooltip: 'Mês anterior',
              onPressed: () =>
                  widget.onMonth(DateTime(month.year, month.month - 1)),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                DateFormat("MMMM 'de' yyyy", 'pt_BR').format(month),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: 'Próximo mês',
              onPressed: () =>
                  widget.onMonth(DateTime(month.year, month.month + 1)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Compras registradas no mês',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                _value('No débito', debit),
                const SizedBox(height: 6),
                _value('No crédito (data da compra)', creditInMonth),
                if (unidentified > 0) ...[
                  const SizedBox(height: 6),
                  _value('Saídas sem forma identificada', unidentified),
                  const Text(
                    'Lançamentos antigos mantidos sem adivinhar crédito ou débito.',
                    style: TextStyle(fontSize: 12, color: _muted),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: selected ?? '',
          decoration: const InputDecoration(labelText: 'Cartão'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Todos os cartões')),
            for (final c in cards)
              DropdownMenuItem(
                value: c,
                child: Text(c, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => card = v == '' ? null : v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Todas as faturas'),
          value: allMonths,
          onChanged: (v) => setState(() => allMonths = v),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  allMonths
                      ? 'Todas as faturas registradas'
                      : 'Fatura com vencimento no mês',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                _value('Total', total),
                const SizedBox(height: 6),
                _value('Já pago', paid, color: _green),
                const SizedBox(height: 6),
                _value('Ainda a pagar', remaining, color: _red),
                const SizedBox(height: 9),
                LinearProgressIndicator(
                  value: total == 0
                      ? 0
                      : (paid / total).clamp(0.0, 1.0).toDouble(),
                  color: _green,
                ),
              ],
            ),
          ),
        ),
        if (months.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text(
            'Vencimentos pendentes',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Card(
            child: Column(
              children: [
                for (final key in months)
                  ListTile(
                    dense: true,
                    title: Text(
                      DateFormat(
                        'MMMM yyyy',
                        'pt_BR',
                      ).format(DateTime.parse(key)),
                    ),
                    trailing: Text(
                      money(future[key]!),
                      style: const TextStyle(
                        color: _red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onTap: () => setState(() {
                      allMonths = false;
                      widget.onMonth(DateTime.parse(key));
                    }),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        const Text(
          'Por categoria',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Filtrar por estabelecimento',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (value) => setState(() => merchantQuery = value),
        ),
        if (merchantQuery.isNotEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'O filtro afeta a lista abaixo, não o total da fatura.',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mostrar compras quitadas'),
          value: showPaid,
          onChanged: (v) => setState(() => showPaid = v),
        ),
        if (groups.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('Nenhuma compra de crédito neste filtro.'),
            ),
          ),
        for (final category in groupKeys)
          Card(
            child: ExpansionTile(
              key: PageStorageKey(
                'credit-group-${category ?? "uncategorized"}',
              ),
              initiallyExpanded: true,
              title: Text(
                d.categoryName(category),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                'Pendente: ${money(groups[category]!.fold<int>(0, (s, p) => s + d.remainingFor(p)))}',
              ),
              children: [
                if (groups[category]!
                        .where((p) => d.remainingFor(p) > 0)
                        .length >=
                    2)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: OutlinedButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => CreditAllocationPreviewDialog(
                          data: d,
                          purchases: groups[category]!,
                        ),
                      ),
                      icon: const Icon(Icons.calculate_outlined),
                      label: const Text('Simular rateio'),
                    ),
                  ),
                for (final p in groups[category]!) _purchaseTile(p, d),
              ],
            ),
          ),
        const SizedBox(height: 12),
        const Text(
          'O acompanhamento por compra é um controle interno; o banco pode receber um pagamento único para toda a fatura. Vincule um lançamento existente caso o dinheiro já tenha saído da conta.',
          style: TextStyle(color: _muted, fontSize: 12),
        ),
      ],
    );
  }

  Widget _value(String label, int cents, {Color? color}) => Row(
    children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 8),
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            money(cents),
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w800,
              fontSize: 17,
            ),
          ),
        ),
      ),
    ],
  );
  Widget _purchaseTile(CreditPurchase p, LedgerSnapshot d) {
    final rest = d.remainingFor(p), paid = d.paidFor(p);
    final pending =
        widget.isPending(p.id) ||
        d.entries.any(
          (e) => e.creditPurchaseId == p.id && widget.isPending(e.id),
        );
    final linked = d.entries.any((e) => e.creditPurchaseId == p.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Tooltip(
                message: pending ? 'Pendente de sincronização' : 'Salvo',
                child: Icon(
                  pending ? Icons.check : Icons.done_all,
                  color: pending ? Colors.amber : _green,
                  size: 18,
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') {
                    widget.onEdit(p);
                  } else {
                    widget.onDelete(p);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Editar')),
                  if (!linked)
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Excluir'),
                    ),
                ],
              ),
            ],
          ),
          Text(
            '${p.cardName} • vence ${shortDate(p.dueOn)}',
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          _value('Original', p.cents),
          _value('Pago', paid, color: _green),
          _value('Restante', rest, color: rest > 0 ? _red : _green),
          if (rest > 0)
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () => widget.onPay(p),
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Registrar pagamento'),
              ),
            ),
          const Divider(),
        ],
      ),
    );
  }
}

/// New purchases may be split at exact cents into installments; existing ones
/// are edited individually. "Previously paid" never creates a bank debit.
class CreditPurchaseDialog extends StatefulWidget {
  final LedgerSnapshot data;
  final CreditPurchase? existing;
  const CreditPurchaseDialog({super.key, required this.data, this.existing});
  @override
  State<CreditPurchaseDialog> createState() => _CreditPurchaseDialogState();
}

class _CreditPurchaseDialogState extends State<CreditPurchaseDialog> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, card, amount, prior, count;
  late DateTime purchased, due;
  String? category;
  @override
  void initState() {
    super.initState();
    final p = widget.existing;
    name = TextEditingController(text: p?.description ?? '');
    card = TextEditingController(text: p?.cardName ?? '');
    amount = TextEditingController(
      text: p == null ? '' : centsToDb(p.cents).replaceAll('.', ','),
    );
    prior = TextEditingController(
      text: p == null ? '0' : centsToDb(p.paidBeforeCents).replaceAll('.', ','),
    );
    count = TextEditingController(text: '1');
    category = p?.categoryId;
    purchased = p?.purchasedOn ?? DateTime.now();
    due = p?.dueOn ?? DateTime.now().add(const Duration(days: 30));
  }

  @override
  void dispose() {
    name.dispose();
    card.dispose();
    amount.dispose();
    prior.dispose();
    count.dispose();
    super.dispose();
  }

  Future<void> _date(bool purchase) async {
    final result = await showDatePicker(
      context: context,
      initialDate: purchase ? purchased : due,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (result != null && mounted) {
      setState(() => purchase ? purchased = result : due = result);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.existing == null ? 'Compra no crédito' : 'Editar compra',
    ),
    content: SizedBox(
      width: 440,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: name,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Compra / estabelecimento',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Informe a compra.' : null,
              ),
              TextFormField(
                controller: card,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Nome do cartão (ex.: Nubank)',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Informe o cartão.' : null,
              ),
              if (widget.data.creditPurchases.isNotEmpty)
                Wrap(
                  spacing: 5,
                  children: [
                    for (final c
                        in widget.data.creditPurchases
                            .map((p) => p.cardName)
                            .toSet())
                      ActionChip(
                        label: Text(c),
                        onPressed: () => card.text = c,
                      ),
                  ],
                ),
              const SizedBox(height: 10),
              TextFormField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Valor total (R\$)',
                ),
                validator: (v) => (parseMoney(v ?? '') ?? 0) <= 0
                    ? 'Informe um valor positivo.'
                    : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: category ?? '',
                decoration: const InputDecoration(labelText: 'Categoria'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Sem categoria'),
                  ),
                  for (final c in widget.data.categories)
                    DropdownMenuItem(
                      value: c.id,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => category = v == '' ? null : v),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _date(true),
                icon: const Icon(Icons.calendar_today),
                label: Text('Compra: ${shortDate(purchased)}'),
              ),
              OutlinedButton.icon(
                onPressed: () => _date(false),
                icon: const Icon(Icons.event),
                label: Text('Vencimento: ${shortDate(due)}'),
              ),
              if (widget.existing == null) ...[
                TextFormField(
                  controller: count,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Quantidade de parcelas',
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    final n = int.tryParse(v ?? '');
                    return n == null || n < 1 || n > 60
                        ? 'Informe de 1 a 60.'
                        : null;
                  },
                ),
                const Text(
                  'O valor total será dividido em parcelas mensais.',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ],
              if (widget.existing != null || count.text == '1') ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: prior,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Já pago antes do cadastro (R\$)',
                  ),
                  validator: (v) {
                    final n = parseMoney(v ?? '');
                    return n == null || n < 0 ? 'Valor inválido.' : null;
                  },
                ),
                const Text(
                  'Use somente para pagamentos que já saíram da conta anteriormente. Não gera nova saída.',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _save, child: const Text('Salvar')),
    ],
  );
  void _save() {
    if (!form.currentState!.validate()) return;
    final value = parseMoney(amount.text)!, n = int.tryParse(count.text) ?? 1;
    final before = (widget.existing != null || n == 1)
        ? parseMoney(prior.text)!
        : 0;
    final existing = widget.existing;
    final linked = existing == null
        ? 0
        : widget.data.paidFor(existing) - existing.paidBeforeCents;
    if (due.isBefore(
          DateTime(purchased.year, purchased.month, purchased.day),
        ) ||
        before + linked > value ||
        value < n) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Verifique o vencimento, valor e pagamentos anteriores.',
          ),
        ),
      );
      return;
    }
    if (existing != null || n == 1) {
      Navigator.pop(context, [
        CreditPurchase(
          id: existing?.id ?? '',
          cardName: card.text.trim(),
          description: name.text.trim(),
          categoryId: category,
          cents: value,
          paidBeforeCents: before,
          purchasedOn: purchased,
          dueOn: due,
          installmentNo: existing?.installmentNo ?? 1,
          installments: existing?.installments ?? 1,
        ),
      ]);
      return;
    }
    Navigator.pop(
      context,
      splitCreditPurchase(
        cardName: card.text.trim(),
        description: name.text.trim(),
        categoryId: category,
        totalCents: value,
        purchasedOn: purchased,
        firstDue: due,
        installments: n,
      ),
    );
  }
}

class CreditPaymentDialog extends StatefulWidget {
  final LedgerSnapshot data;
  final CreditPurchase purchase;
  const CreditPaymentDialog({
    super.key,
    required this.data,
    required this.purchase,
  });
  @override
  State<CreditPaymentDialog> createState() => _CreditPaymentDialogState();
}

class _CreditPaymentDialogState extends State<CreditPaymentDialog> {
  late final TextEditingController amount;
  late String account;
  DateTime date = DateTime.now();
  bool link = false;
  String? existing;
  @override
  void initState() {
    super.initState();
    account = widget.data.accounts.first.id;
    amount = TextEditingController(
      text: centsToDb(
        widget.data.remainingFor(widget.purchase),
      ).replaceAll('.', ','),
    );
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data, p = widget.purchase, rest = d.remainingFor(p);
    final candidates =
        d.entries
            .where(
              (e) =>
                  e.kind == EntryKind.expense &&
                  e.creditPurchaseId == null &&
                  e.cents <= rest,
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    return AlertDialog(
      title: Text('Baixar ${p.title}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Pendente: ${money(rest)}',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Já saiu da minha conta'),
                subtitle: const Text(
                  'Vincular uma saída existente em vez de duplicá-la.',
                ),
                value: link,
                onChanged: (v) => setState(() => link = v),
              ),
              if (link) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: candidates.any((e) => e.id == existing)
                      ? existing
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Saída já registrada',
                  ),
                  items: [
                    for (final e in candidates)
                      DropdownMenuItem(
                        value: e.id,
                        child: Text(
                          '${shortDate(e.date)} • ${money(e.cents)} • ${e.description}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => existing = v),
                ),
                const Text(
                  'Vincula integralmente um lançamento, sem reduzir o caixa novamente.',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ] else ...[
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor pago (R\$)',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: account,
                  decoration: const InputDecoration(
                    labelText: 'Conta de origem',
                  ),
                  items: [
                    for (final a in d.accounts)
                      DropdownMenuItem(
                        value: a.id,
                        child: Text(a.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => account = v);
                  },
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                    );
                    if (selected != null && mounted) {
                      setState(() => date = selected);
                    }
                  },
                  icon: const Icon(Icons.today),
                  label: Text(shortDate(date)),
                ),
                const Text(
                  'Registra uma saída do caixa e reduz o pendente do cartão. Nenhum pagamento real será realizado pelo app.',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final old = link
                ? candidates.where((e) => e.id == existing).firstOrNull
                : null;
            final cents = link ? old?.cents : parseMoney(amount.text);
            if (cents == null || cents <= 0 || cents > rest) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Selecione um lançamento ou informe um valor entre zero e o saldo pendente.',
                  ),
                ),
              );
              return;
            }
            Navigator.pop(
              context,
              LedgerEntry(
                id: old?.id ?? '',
                accountId: old?.accountId ?? account,
                categoryId: old?.categoryId ?? p.categoryId,
                description:
                    old?.description ?? 'Pagamento de fatura: ${p.title}',
                kind: EntryKind.expense,
                paymentMethod: PaymentMethod.cardPayment,
                creditPurchaseId: p.id,
                cents: cents,
                date: old?.date ?? date,
              ),
            );
          },
          child: const Text('Confirmar baixa'),
        ),
      ],
    );
  }
}

/// Read-only, explicit allocation preview. Existing cash transactions are
/// selected only for their reference value; no save callback or write exists.
class CreditAllocationPreviewDialog extends StatefulWidget {
  final LedgerSnapshot data;
  final List<CreditPurchase> purchases;
  const CreditAllocationPreviewDialog({
    super.key,
    required this.data,
    required this.purchases,
  });

  @override
  State<CreditAllocationPreviewDialog> createState() =>
      _CreditAllocationPreviewDialogState();
}

class _CreditAllocationPreviewDialogState
    extends State<CreditAllocationPreviewDialog> {
  late final Map<String, List<CreditPurchase>> scopes;
  late String scope;
  final payment = TextEditingController();
  final fields = <String, TextEditingController>{};
  String? existing;
  bool useExisting = false;

  @override
  void initState() {
    super.initState();
    scopes = {};
    for (final p in widget.purchases.where(
      (p) => widget.data.remainingFor(p) > 0,
    )) {
      final key = '${p.cardName} • ${shortDate(p.dueOn)}';
      (scopes[key] ??= []).add(p);
      fields[p.id] = TextEditingController();
    }
    scope = scopes.keys.first;
  }

  @override
  void dispose() {
    payment.dispose();
    for (final field in fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final items = scopes[scope]!;
    final candidates =
        data.entries
            .where(
              (e) =>
                  e.kind == EntryKind.expense &&
                  e.creditPurchaseId == null &&
                  e.paymentMethod != PaymentMethod.cardPayment,
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final source = useExisting
        ? candidates.where((e) => e.id == existing).firstOrNull
        : null;
    final value = useExisting ? source?.cents : parseMoney(payment.text);
    CreditAllocationPlan? plan;
    String? error;
    if (value != null && value > 0) {
      try {
        plan = previewCreditAllocation(
          data: data,
          purchases: items,
          paymentCents: value,
          amounts: {
            for (final p in items)
              p.id: fields[p.id]!.text.trim().isEmpty
                  ? 0
                  : (parseMoney(fields[p.id]!.text) ?? -1),
          },
        );
      } on ArgumentError catch (e) {
        error = e.message.toString();
      }
    } else if (!useExisting && payment.text.isNotEmpty) {
      error = 'Informe um valor maior que zero.';
    }
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      title: const Text('Simular rateio de pagamento'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Prévia apenas. Nenhuma baixa ou saída será registrada.',
                style: TextStyle(color: _muted),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: scope,
                decoration: const InputDecoration(
                  labelText: 'Cartão e vencimento',
                ),
                items: [
                  for (final key in scopes.keys)
                    DropdownMenuItem(
                      value: key,
                      child: Text(key, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => scope = v);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Usar saída já registrada'),
                subtitle: const Text(
                  'Apenas consultar o valor, sem alterar o lançamento.',
                ),
                value: useExisting,
                onChanged: (v) => setState(() => useExisting = v),
              ),
              if (useExisting)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: source?.id,
                  decoration: const InputDecoration(
                    labelText: 'Saída de referência',
                  ),
                  items: [
                    for (final e in candidates)
                      DropdownMenuItem(
                        value: e.id,
                        child: Text(
                          '${shortDate(e.date)} • ${money(e.cents)} • ${e.description}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => existing = v),
                )
              else
                TextField(
                  controller: payment,
                  decoration: const InputDecoration(
                    labelText: 'Valor do pagamento (R\$)',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: value != null && value > 0
                    ? () => setState(() {
                        final suggested = suggestCreditAllocation(
                          data: data,
                          purchases: items,
                          paymentCents: value,
                        );
                        for (final p in items) {
                          fields[p.id]!.text = centsToDb(
                            suggested[p.id] ?? 0,
                          ).replaceAll('.', ',');
                        }
                      })
                    : null,
                child: const Text('Sugerir pelas compras mais antigas'),
              ),
              const Text(
                'Ajuste os valores de cada compra abaixo.',
                style: TextStyle(color: _muted, fontSize: 12),
              ),
              for (final p in items) ...[
                const SizedBox(height: 12),
                Text(
                  p.title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  'Pendente: ${money(data.remainingFor(p))}',
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
                TextField(
                  key: ValueKey('allocation-${p.id}'),
                  controller: fields[p.id],
                  decoration: const InputDecoration(
                    labelText: 'Valor para esta compra (R\$)',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
              const Divider(),
              if (error != null)
                Text(error, style: const TextStyle(color: _red)),
              if (plan != null) ...[
                Text(
                  'Total rateado: ${money(plan.allocatedCents)}',
                  style: const TextStyle(
                    color: _green,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text('Sem alocação: ${money(plan.unallocatedCents)}'),
                Text(
                  'Pendente no grupo após o rateio: ${money(items.fold<int>(0, (s, p) => s + data.remainingFor(p)) - plan.allocatedCents)}',
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar prévia'),
        ),
      ],
    );
  }
}
