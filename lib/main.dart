import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'credit.dart';
import 'offline_repository.dart';
import 'repository.dart';
import 'secure_auth_storage.dart';
import 'spending_chart.dart';
import 'reports.dart';

const mint = Color(0xff7be7bf);
const bg = Color(0xff0b1523);
const panel = Color(0xff142337);
const muted = Color(0xffa6b6c8);
const negative = Color(0xffffa4ae);
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  SupabaseClient? client;
  String? setupError;
  if (url.isNotEmpty && key.isNotEmpty) {
    try {
      await Supabase.initialize(
        url: url,
        publishableKey: key,
        authOptions: FlutterAuthClientOptions(
          localStorage: SecureAuthStorage(),
          pkceAsyncStorage: SecurePkceStorage(),
        ),
      );
      client = Supabase.instance.client;
    } catch (_) {
      setupError =
          'Não foi possível inicializar a conexão. Você ainda pode explorar a demonstração.';
    }
  }
  runApp(FinnoraApp(client: client, setupError: setupError));
}

class FinnoraApp extends StatelessWidget {
  final SupabaseClient? client;
  final String? setupError;
  const FinnoraApp({super.key, this.client, this.setupError});
  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: mint,
      brightness: Brightness.dark,
      surface: panel,
    ).copyWith(primary: mint, error: negative, onPrimary: bg);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Finnora',
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: bg,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xff101e30),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xff2d425a)),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
          ),
        ),
        cardTheme: CardThemeData(
          color: panel,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xff263950)),
          ),
        ),
      ),
      home: SessionGate(client: client, setupError: setupError),
    );
  }
}

class SessionGate extends StatefulWidget {
  final SupabaseClient? client;
  final String? setupError;
  const SessionGate({super.key, this.client, this.setupError});
  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  StreamSubscription<AuthState>? _subscription;
  String? _userId;
  FinanceRepository? _repo;
  bool _demo = false;
  @override
  void initState() {
    super.initState();
    _selectUser();
    _subscription = widget.client?.auth.onAuthStateChange.listen((_) {
      if (mounted && !_demo) setState(_selectUser);
    }, onError: (Object _) {});
  }

  void _selectUser() {
    final client = widget.client;
    final id = client?.auth.currentUser?.id;
    if (id != _userId) {
      _userId = id;
      _repo = id == null
          ? null
          : OfflineFinanceRepository(
              cache: SecureLedgerCache(id),
              remote: SupabaseLedgerRemote(client!, id),
              ownerKey: id,
            );
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_demo) {
      return LedgerScreen(
        key: const ValueKey('demo'),
        repo: _repo!,
        demo: true,
        onExit: () {
          setState(() {
            _demo = false;
            _userId = null;
            _repo = null;
            _selectUser();
          });
        },
      );
    }
    if (_userId != null && _repo != null) {
      final repo = _repo! as OfflineFinanceRepository;
      return LedgerScreen(
        key: ValueKey(_userId),
        repo: repo,
        demo: false,
        onChangePassword: (password) async {
          await widget.client!.auth.updateUser(
            UserAttributes(password: password),
          );
        },
        onExit: () async {
          await repo.clearCache();
          await widget.client!.auth.signOut();
          if (mounted && !_demo) setState(_selectUser);
        },
      );
    }
    return AuthScreen(
      client: widget.client,
      setupError: widget.setupError,
      onDemo: () {
        setState(() {
          _demo = true;
          _repo = DemoRepository();
        });
      },
    );
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: mint,
          borderRadius: BorderRadius.circular(13),
        ),
        child: const Icon(Icons.account_balance_wallet_rounded, color: bg),
      ),
      const SizedBox(width: 12),
      const Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'finnora',
            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.4,
            ),
          ),
        ),
      ),
    ],
  );
}

class AuthScreen extends StatefulWidget {
  final SupabaseClient? client;
  final String? setupError;
  final VoidCallback onDemo;
  const AuthScreen({
    super.key,
    this.client,
    this.setupError,
    required this.onDemo,
  });
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final email = TextEditingController(), password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool signup = false, busy = false, hide = true;
  String? message;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (widget.client == null || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      if (signup) {
        final result = await widget.client!.auth.signUp(
          email: email.text.trim(),
          password: password.text,
        );
        if (result.session == null && mounted) {
          setState(() {
            signup = false;
            message =
                'Cadastro enviado. Confirme seu e-mail e depois entre com a sua senha.';
            password.clear();
          });
        }
      } else {
        await widget.client!.auth.signInWithPassword(
          email: email.text.trim(),
          password: password.text,
        );
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(
          () => message = e.statusCode == '400'
              ? 'Confira o e-mail, a senha e a confirmação do cadastro.'
              : 'Não foi possível acessar a conta. Verifique a conexão e tente novamente.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message =
              'Conexão indisponível. Tente novamente quando estiver online.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Brand(),
                const SizedBox(height: 44),
                Text(
                  signup ? 'Comece a organizar.' : 'Seu dinheiro, mais claro.',
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.8,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Controle receitas, despesas e contas em um só lugar. Até quando a internet falhar.',
                  style: TextStyle(color: muted, fontSize: 16, height: 1.5),
                ),
                const SizedBox(height: 28),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            signup ? 'Criar conta' : 'Entrar',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 20),
                          TextFormField(
                            controller: email,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            decoration: const InputDecoration(
                              labelText: 'E-mail',
                              prefixIcon: Icon(Icons.mail_outline),
                            ),
                            validator: (s) => (s ?? '').contains('@')
                                ? null
                                : 'Informe um e-mail válido.',
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: password,
                            obscureText: hide,
                            autofillHints: [
                              signup
                                  ? AutofillHints.newPassword
                                  : AutofillHints.password,
                            ],
                            decoration: InputDecoration(
                              labelText: 'Senha',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () => setState(() => hide = !hide),
                                icon: Icon(
                                  hide
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                            validator: (s) => (s ?? '').length >= 8
                                ? null
                                : 'Use pelo menos 8 caracteres.',
                          ),
                          if (widget.client == null || message != null) ...[
                            const SizedBox(height: 14),
                            Text(
                              message ??
                                  widget.setupError ??
                                  'Configure o Supabase para entrar. A demonstração funciona sem conta.',
                              style: const TextStyle(color: muted),
                            ),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: busy || widget.client == null
                                ? null
                                : _submit,
                            child: busy
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(signup ? 'Criar minha conta' : 'Entrar'),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    signup = !signup;
                                    message = null;
                                  }),
                            child: Text(
                              signup ? 'Já tenho conta' : 'Criar conta',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: widget.onDemo,
                    icon: const Icon(Icons.explore_outlined),
                    label: const Text('Explorar demonstração'),
                  ),
                ),
                const SizedBox(height: 14),
                const Center(
                  child: Text(
                    '🔒  Dados privados, separados por conta • v$appVersion',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class LedgerScreen extends StatefulWidget {
  final FinanceRepository repo;
  final FutureOr<void> Function() onExit;
  final bool demo;
  final Future<void> Function(String)? onChangePassword;
  const LedgerScreen({
    super.key,
    required this.repo,
    required this.demo,
    required this.onExit,
    this.onChangePassword,
  });
  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen>
    with WidgetsBindingObserver {
  LedgerSnapshot? data;
  String? error;
  int page = 0;
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  EntryKind? filter;
  PaymentMethod? methodFilter;
  String? accountFilter, categoryFilter;
  final searchController = TextEditingController();
  bool oldestFirst = false;
  int visibleCount = 50;

  bool _syncing = false;
  Timer? timer;
  OfflineFinanceRepository? get offline =>
      widget.repo is OfflineFinanceRepository
      ? widget.repo as OfflineFinanceRepository
      : null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    if (offline != null) {
      timer = Timer.periodic(const Duration(seconds: 20), (_) => _sync());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  @override
  void dispose() {
    timer?.cancel();
    searchController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await widget.repo.load();
      if (mounted) {
        setState(() {
          data = result;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Não foi possível carregar o armazenamento local.',
        );
      }
    }
    if (offline != null) unawaited(_sync());
  }

  Future<void> _sync() async {
    if (offline == null || _syncing || !mounted) return;
    setState(() => _syncing = true);
    try {
      final result = await offline!.sync();
      if (mounted) {
        setState(() {
          data = result;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Não foi possível acessar o armazenamento local.',
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _change(Future<void> Function() action) async {
    try {
      await action();
      final result = await widget.repo.load();
      if (mounted) setState(() => data = result);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.demo
                  ? 'Alteração feita na demonstração.'
                  : 'Salvo no aparelho. A sincronização é automática.',
            ),
          ),
        );
      }
      if (offline != null) unawaited(_sync());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível salvar. Nenhuma confirmação foi registrada.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _exit() async {
    if ((offline?.pendingCount ?? 0) > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sincronize os lançamentos pendentes antes de sair.'),
        ),
      );
      return;
    }
    try {
      await widget.onExit();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível sair agora.')),
        );
      }
    }
  }

  Future<void> _changePassword() async {
    final callback = widget.onChangePassword;
    if (callback == null) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PasswordDialog(onSave: callback),
    );
  }

  Future<void> _account([Account? existing]) async {
    final result = await showDialog<(String, int)>(
      context: context,
      builder: (_) => NameDialog(
        account: true,
        initialName: existing?.name,
        initialBalance: existing?.openingCents ?? 0,
      ),
    );
    if (result != null) {
      if (existing == null) {
        await _change(() => widget.repo.createAccount(result.$1, result.$2));
      } else {
        await _change(
          () => widget.repo.updateAccount(
            Account(existing.id, result.$1, result.$2),
          ),
        );
      }
    }
  }

  Future<void> _category([FinanceCategory? existing]) async {
    final result = await showDialog<(String, int)>(
      context: context,
      builder: (_) => NameDialog(account: false, initialName: existing?.name),
    );
    if (result != null) {
      if (existing == null) {
        await _change(() => widget.repo.createCategory(result.$1));
      } else {
        await _change(
          () => widget.repo.updateCategory(
            FinanceCategory(existing.id, result.$1),
          ),
        );
      }
    }
  }

  Future<void> _entry([LedgerEntry? entry]) async {
    final d = data;
    if (d == null) return;
    if (d.accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Crie uma conta antes de cadastrar uma movimentação.'),
        ),
      );
      await _account();
      return;
    }
    final result = await showDialog<LedgerEntry>(
      context: context,
      builder: (_) => EntryDialog(snapshot: d, existing: entry),
    );
    if (result != null) await _change(() => widget.repo.saveEntry(result));
  }

  Future<void> _creditPurchase([CreditPurchase? existing]) async {
    final d = data;
    if (d == null) return;
    final result = await showDialog<List<CreditPurchase>>(
      context: context,
      builder: (_) => CreditPurchaseDialog(data: d, existing: existing),
    );
    if (result != null) {
      await _change(() => widget.repo.saveCreditPurchases(result));
      if (mounted && result.isNotEmpty) {
        setState(() {
          final due = result.first.dueOn;
          month = DateTime(due.year, due.month);
          page = 5;
        });
      }
    }
  }

  Future<void> _creditPayment(CreditPurchase purchase) async {
    final d = data;
    if (d == null) return;
    if (d.accounts.isEmpty) {
      await _account();
      return;
    }
    final result = await showDialog<LedgerEntry>(
      context: context,
      builder: (_) => CreditPaymentDialog(data: d, purchase: purchase),
    );
    if (result != null) await _change(() => widget.repo.saveEntry(result));
  }

  Future<void> _deleteCreditPurchase(CreditPurchase purchase) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Excluir compra?'),
        content: Text(purchase.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _change(() => widget.repo.deleteCreditPurchase(purchase.id));
    }
  }

  Widget _creditSummary(LedgerSnapshot d) => Card(
    child: ListTile(
      leading: const Icon(Icons.credit_card, color: mint),
      title: const Text('Cartões e faturas'),
      subtitle: Text(
        'Pendente: ${money(d.creditOutstanding)} • após quitar: ${money(d.balanceAfterCredit)}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _selectPage(5),
    ),
  );

  Future<void> _delete(LedgerEntry e) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Excluir movimentação?'),
        content: Text(e.description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _change(() => widget.repo.deleteEntry(e.id));
  }

  void _moveMonth(int delta) => setState(() {
    month = DateTime(month.year, month.month + delta);
    visibleCount = 50;
  });

  static const _navLabels = [
    'Visão geral',
    'Extrato',
    'Contas',
    'Orçamento',
    'Relatórios',
    'Cartões',
  ];
  static const _navIcons = [
    Icons.dashboard_outlined,
    Icons.receipt_long_outlined,
    Icons.wallet_outlined,
    Icons.flag_outlined,
    Icons.show_chart,
    Icons.credit_card_outlined,
  ];
  static const _navSelected = [
    Icons.dashboard,
    Icons.receipt_long,
    Icons.wallet,
    Icons.flag,
    Icons.analytics_outlined,
    Icons.credit_card,
  ];
  void _selectPage(int value) => setState(() => page = value);

  @override
  Widget build(BuildContext context) {
    final d = data;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900 && size.height >= 650;
    final content = SafeArea(
      child: d == null
          ? Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(error!),
                        TextButton(
                          onPressed: _load,
                          child: const Text('Tentar novamente'),
                        ),
                      ],
                    ),
            )
          : RefreshIndicator(
              onRefresh: offline != null ? _sync : _load,
              child: ListView(
                key: PageStorageKey('ledger-page-$page'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  wide ? 28 : 16,
                  14,
                  wide ? 28 : 16,
                  wide ? 32 : 100,
                ),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1260),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _status(),
                          const SizedBox(height: 20),
                          if (page == 0) ..._dashboard(d),
                          if (page == 1) ..._history(d),
                          if (page == 2) ..._accounts(d),
                          if (page == 3) ..._budgets(d),
                          if (page == 5)
                            CreditScreen(
                              data: d,
                              month: month,
                              onMonth: (value) => setState(() => month = value),
                              onCreate: () => _creditPurchase(),
                              onEdit: _creditPurchase,
                              onPay: _creditPayment,
                              onDelete: _deleteCreditPurchase,
                              isPending: (id) =>
                                  offline?.isPending(id) ?? false,
                            ),
                          if (page == 4)
                            SpendingReport(
                              data: d,
                              month: month,
                              onMonth: (value) => setState(() {
                                month = value;
                                visibleCount = 50;
                              }),
                              onCategory: _openExpenseCategory,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
    return Scaffold(
      appBar: wide
          ? null
          : AppBar(
              backgroundColor: bg,
              scrolledUnderElevation: 0,
              title: const Brand(),
              actions: [
                if (!widget.demo)
                  IconButton(
                    tooltip: 'Sincronizar agora',
                    onPressed: _syncing ? null : _sync,
                    icon: _syncing
                        ? const SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync),
                  ),
                IconButton(
                  tooltip: widget.demo
                      ? 'Sair da demonstração'
                      : 'Sair da conta',
                  onPressed: _exit,
                  icon: const Icon(Icons.logout),
                ),
                const SizedBox(width: 4),
              ],
            ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              backgroundColor: panel,
              indicatorColor: const Color(0xff25465a),
              selectedIndex: page == 5 ? 2 : page,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              onDestinationSelected: _selectPage,
              destinations: [
                for (var i = 0; i < 5; i++)
                  NavigationDestination(
                    icon: Icon(_navIcons[i]),
                    selectedIcon: Icon(_navSelected[i]),
                    label: _navLabels[i],
                  ),
              ],
            ),
      floatingActionButton: wide || page == 5
          ? null
          : FloatingActionButton.extended(
              backgroundColor: mint,
              foregroundColor: bg,
              onPressed: d == null
                  ? null
                  : page == 5
                  ? () => _creditPurchase()
                  : () => _entry(),
              icon: const Icon(Icons.add),
              label: Text(page == 5 ? 'Compra no crédito' : 'Novo lançamento'),
            ),
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 228,
                  child: Material(
                    color: panel,
                    child: SafeArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Padding(
                            padding: EdgeInsets.fromLTRB(20, 24, 20, 26),
                            child: Brand(),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 16,
                                ),
                              ),
                              onPressed: d == null ? null : () => _entry(),
                              icon: const Icon(Icons.add),
                              label: const Text('Novo lançamento'),
                            ),
                          ),
                          const SizedBox(height: 28),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 24),
                            child: Text(
                              'GERENCIAMENTO',
                              style: TextStyle(
                                color: muted,
                                fontSize: 11,
                                letterSpacing: 1.3,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (var i = 0; i < _navLabels.length; i++)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 3,
                              ),
                              child: ListTile(
                                selected: page == i,
                                selectedColor: mint,
                                selectedTileColor: const Color(0xff25465a),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                leading: Icon(
                                  page == i ? _navSelected[i] : _navIcons[i],
                                ),
                                title: Text(_navLabels[i]),
                                onTap: () => _selectPage(i),
                              ),
                            ),
                          const Spacer(),
                          if (!widget.demo)
                            ListTile(
                              onTap: _syncing ? null : _sync,
                              leading: const Icon(Icons.sync),
                              title: const Text('Sincronizar agora'),
                            ),
                          ListTile(
                            leading: const Icon(Icons.logout),
                            title: Text(
                              widget.demo
                                  ? 'Sair da demonstração'
                                  : 'Sair da conta',
                            ),
                            onTap: _exit,
                          ),
                          const Padding(
                            padding: EdgeInsets.fromLTRB(20, 12, 20, 20),
                            child: Text(
                              'Finnora • v$appVersion',
                              style: TextStyle(color: muted, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(child: content),
              ],
            )
          : content,
    );
  }

  Widget _status() {
    final pending = offline?.pendingCount ?? 0;
    final (IconData icon, String label, Color color) = widget.demo
        ? (Icons.science_outlined, 'Demonstração • dados fictícios', muted)
        : pending > 0
        ? (Icons.check, '$pending pendente(s) no aparelho', Colors.amberAccent)
        : offline?.syncFailed == true
        ? (
            Icons.cloud_off_outlined,
            'Sincronização indisponível • cópia local',
            Colors.amberAccent,
          )
        : _syncing
        ? (Icons.sync, 'Atualizando com o Supabase', muted)
        : (
            Icons.done_all,
            offline?.lastSyncedAt == null
                ? 'Cópia local pronta'
                : 'Sincronizado às ${DateFormat('HH:mm').format(offline!.lastSyncedAt!)}',
            mint,
          );
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: panel,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: color, fontSize: 13)),
                if (!widget.demo && offline?.syncIssue != null)
                  Text(
                    offline!.syncIssue!,
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
              ],
            ),
          ),
          if (!widget.demo && (pending > 0 || offline?.syncFailed == true))
            TextButton(
              onPressed: _syncing ? null : _sync,
              child: const Text('Tentar'),
            ),
        ],
      ),
    );
  }

  Future<void> _editBudget(LedgerSnapshot d, String? category) async {
    final selectedMonth = month;
    final current = d.budgetFor(selectedMonth, category);
    final title = category == null
        ? 'Orçamento total'
        : d.categoryName(category);
    final result = await showDialog<int>(
      context: context,
      builder: (_) => BudgetDialog(
        title: title,
        month: selectedMonth,
        initialCents: current?.cents ?? 0,
      ),
    );
    if (result != null) {
      await _change(
        () => widget.repo.setBudget(selectedMonth, category, result),
      );
    }
  }

  Widget _budgetCard(
    LedgerSnapshot d,
    String? category, {
    bool dashboard = false,
  }) {
    final current = d.budgetFor(month, category);
    final spent = d.budgetSpent(month, category);
    final limit = current?.cents ?? 0;
    final active = limit > 0;
    final ratio = active ? spent / limit : 0.0;
    final color = ratio > 1
        ? negative
        : ratio >= .8
        ? Colors.amberAccent
        : mint;
    final label = category == null
        ? 'Orçamento mensal'
        : d.categoryName(category);
    final pending =
        current != null && (offline?.isPending(current.id) ?? false);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (pending)
                  const Tooltip(
                    message: 'Meta salva localmente',
                    child: Icon(
                      Icons.check,
                      color: Colors.amberAccent,
                      size: 18,
                    ),
                  ),
                if (!widget.demo && current != null && !pending)
                  const Tooltip(
                    message: 'Meta confirmada no banco',
                    child: Icon(Icons.done_all, color: mint, size: 18),
                  ),
                TextButton.icon(
                  onPressed: () => dashboard
                      ? setState(() => page = 3)
                      : _editBudget(d, category),
                  icon: Icon(
                    dashboard ? Icons.chevron_right : Icons.edit_outlined,
                    size: 18,
                  ),
                  label: Text(
                    dashboard
                        ? 'Planejar'
                        : active
                        ? 'Editar'
                        : 'Definir',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (active) ...[
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Já gasto',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            money(spent),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'Limite',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            money(limit),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0).toDouble(),
                color: color,
                backgroundColor: const Color(0xff294157),
                borderRadius: BorderRadius.circular(6),
                minHeight: 9,
              ),
              const SizedBox(height: 9),
              Text(
                spent > limit
                    ? 'Acima do limite: ${money(spent - limit)}'
                    : spent == limit
                    ? 'Limite atingido'
                    : 'Disponível: ${money(limit - spent)}',
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
            ] else ...[
              Text(
                'Gasto acumulado: ${money(spent)}',
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 6),
              const Text(
                'Sem limite definido para este mês.',
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _budgets(LedgerSnapshot d) => [
    const Text(
      'Orçamento',
      style: TextStyle(
        fontSize: 30,
        fontWeight: FontWeight.w800,
        letterSpacing: -1,
      ),
    ),
    const SizedBox(height: 6),
    const Text(
      'Defina seus próprios limites e acompanhe o quanto ainda pode gastar.',
      style: TextStyle(color: muted),
    ),
    const SizedBox(height: 12),
    _monthSelector(),
    const SizedBox(height: 8),
    _budgetCard(d, null),
    const SizedBox(height: 22),
    const Text(
      'Metas por categoria',
      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
    ),
    const SizedBox(height: 6),
    const Text(
      'Os limites por categoria são independentes do orçamento total.',
      style: TextStyle(color: muted, fontSize: 13),
    ),
    const SizedBox(height: 12),
    if (d.categories.isEmpty)
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Crie categorias para estabelecer limites específicos.',
              ),
              TextButton(
                onPressed: () => setState(() => page = 2),
                child: const Text('Gerenciar categorias'),
              ),
            ],
          ),
        ),
      )
    else
      ...d.categories.map(
        (c) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _budgetCard(d, c.id),
        ),
      ),
  ];

  void _openExpenseCategory(String? category) => setState(() {
    page = 1;
    filter = EntryKind.expense;
    methodFilter = null;
    categoryFilter = category;
    accountFilter = null;
    searchController.clear();
    oldestFirst = false;
    visibleCount = 50;
  });

  List<Widget> _dashboard(LedgerSnapshot d) {
    final income = d.monthly(month, EntryKind.income);
    final expense = d.monthly(month, EntryKind.expense);
    final entries = filterEntries(d, month);
    final balanceCard = Container(
      padding: const EdgeInsets.all(23),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [Color(0xff1a4c4d), Color(0xff183249)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: const Color(0xff426a6b)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined, color: mint),
              SizedBox(width: 8),
              Text(
                'Saldo total',
                style: TextStyle(
                  color: Color(0xffd0f6eb),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money(d.balance),
              style: const TextStyle(
                fontSize: 38,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.5,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${d.accounts.length} conta(s) • inclui saldos iniciais',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
          if (d.accounts.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Divider(height: 1, color: Color(0xff426a6b)),
            const SizedBox(height: 12),
            const Text(
              'Saldo por conta',
              style: TextStyle(
                color: Color(0xffd0f6eb),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 3),
            for (final account in d.accounts)
              Padding(
                key: ValueKey('dashboard-account-${account.id}'),
                padding: const EdgeInsets.only(top: 9),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.account_balance_outlined,
                      color: muted,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        account.name,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          money(d.accountBalance(account)),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: d.accountBalance(account) < 0
                                ? negative
                                : const Color(0xffd0f6eb),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
    final metrics = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _metric('Entradas', income, Icons.south_west, mint)),
        const SizedBox(width: 10),
        Expanded(child: _metric('Saídas', expense, Icons.north_east, negative)),
      ],
    );
    final chart = SpendingChart(
      slices: spendingSlices(d, month),
      onSelect: (slice) => _openExpenseCategory(slice.filter),
      onViewAll: () => _selectPage(4),
    );
    final recent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          'Últimas movimentações',
          () => setState(() {
            page = 1;
            filter = null;
            methodFilter = null;
            accountFilter = null;
            categoryFilter = null;
            searchController.clear();
            oldestFirst = false;
            visibleCount = 50;
          }),
        ),
        const SizedBox(height: 8),
        if (entries.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'Comece registrando uma receita ou despesa.',
                style: TextStyle(color: muted),
              ),
            ),
          )
        else
          ...entries.take(4).map((e) => _entryTile(d, e)),
      ],
    );
    final monthlyNet = Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Expanded(child: Text('Resultado do mês')),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  money(income - expense),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                    color: income >= expense ? mint : negative,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return [
      const Text(
        'Visão geral',
        style: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.2,
        ),
      ),
      const SizedBox(height: 5),
      const Text(
        'Seu controle financeiro, sem complicação.',
        style: TextStyle(color: muted),
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, constraints) {
          final twoColumns = constraints.maxWidth >= 680;
          if (!twoColumns) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                balanceCard,
                const SizedBox(height: 12),
                _creditSummary(d),
                const SizedBox(height: 12),
                _monthSelector(),
                const SizedBox(height: 8),
                metrics,
                const SizedBox(height: 10),
                monthlyNet,
                const SizedBox(height: 16),
                chart,
                const SizedBox(height: 16),
                _budgetCard(d, null, dashboard: true),
                const SizedBox(height: 20),
                recent,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: balanceCard),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      children: [
                        _monthSelector(),
                        const SizedBox(height: 8),
                        metrics,
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              monthlyNet,
              _creditSummary(d),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: chart),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _budgetCard(d, null, dashboard: true),
                        const SizedBox(height: 20),
                        recent,
                      ],
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ];
  }

  Widget _metric(String label, int cents, IconData icon, Color color) => Card(
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 9),
          Text(label, style: const TextStyle(color: muted)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money(cents),
              style: TextStyle(
                color: color,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    ),
  );
  Widget _heading(String title, VoidCallback? action) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      if (action != null)
        TextButton(onPressed: action, child: const Text('Ver todas')),
    ],
  );
  Widget _monthSelector() => Card(
    child: Row(
      children: [
        IconButton(
          tooltip: 'Mês anterior',
          onPressed: () => _moveMonth(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            DateFormat("MMMM 'de' yyyy", 'pt_BR').format(month),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          tooltip: 'Voltar ao mês atual',
          onPressed: () => setState(() {
            final now = DateTime.now();
            month = DateTime(now.year, now.month);
            visibleCount = 50;
          }),
          icon: const Icon(Icons.today_outlined, size: 20),
        ),
        IconButton(
          tooltip: 'Próximo mês',
          onPressed: () => _moveMonth(1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    ),
  );
  List<Widget> _history(LedgerSnapshot d) {
    final account = d.accounts.any((a) => a.id == accountFilter)
        ? accountFilter
        : null;
    final category =
        categoryFilter == '__uncategorized__' ||
            d.categories.any((c) => c.id == categoryFilter)
        ? categoryFilter
        : null;
    final list =
        filterEntries(
              d,
              month,
              kind: filter,
              account: account,
              category: category,
              query: searchController.text,
              oldestFirst: oldestFirst,
            )
            .where(
              (e) => methodFilter == null || e.paymentMethod == methodFilter,
            )
            .toList();
    final total = list.fold<int>(0, (sum, e) => sum + e.signedCents);
    return [
      const Text(
        'Extrato',
        style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      _monthSelector(),
      const SizedBox(height: 8),
      TextField(
        controller: searchController,
        decoration: InputDecoration(
          labelText: 'Buscar movimentações',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: searchController.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Limpar busca',
                  onPressed: () => setState(() {
                    searchController.clear();
                    visibleCount = 50;
                  }),
                  icon: const Icon(Icons.close),
                ),
        ),
        onChanged: (_) => setState(() => visibleCount = 50),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('Todos'),
            selected: filter == null,
            onSelected: (_) => setState(() {
              filter = null;
              visibleCount = 50;
            }),
          ),
          ...EntryKind.values.map(
            (k) => ChoiceChip(
              label: Text('${k.label}s'),
              selected: filter == k,
              onSelected: (_) => setState(() {
                filter = k;
                visibleCount = 50;
              }),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: ValueKey('method-${methodFilter?.name ?? ""}'),
        isExpanded: true,
        initialValue: methodFilter?.name ?? '',
        decoration: const InputDecoration(labelText: 'Forma de pagamento'),
        items: [
          const DropdownMenuItem(value: '', child: Text('Todas as formas')),
          for (final m in PaymentMethod.values)
            DropdownMenuItem(value: m.name, child: Text(m.label)),
        ],
        onChanged: (v) => setState(() {
          methodFilter = v == null || v.isEmpty
              ? null
              : PaymentMethod.values.byName(v);
          visibleCount = 50;
        }),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: ValueKey('account-${account ?? ""}'),
        initialValue: account ?? '',
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Filtrar por conta'),
        items: [
          const DropdownMenuItem(value: '', child: Text('Todas as contas')),
          ...d.accounts.map(
            (a) => DropdownMenuItem(
              value: a.id,
              child: Text(a.name, overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
        onChanged: (v) => setState(() {
          accountFilter = v == '' ? null : v;
          visibleCount = 50;
        }),
      ),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        key: ValueKey('category-${category ?? ""}'),
        initialValue: category ?? '',
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Filtrar por categoria'),
        items: [
          const DropdownMenuItem(value: '', child: Text('Todas as categorias')),
          const DropdownMenuItem(
            value: '__uncategorized__',
            child: Text('Sem categoria'),
          ),
          ...d.categories.map(
            (c) => DropdownMenuItem(
              value: c.id,
              child: Text(c.name, overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
        onChanged: (v) => setState(() {
          categoryFilter = v == '' ? null : v;
          visibleCount = 50;
        }),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: Text(
              '${list.length} movimentação(ões)',
              style: const TextStyle(color: muted),
            ),
          ),
          IconButton(
            tooltip: oldestFirst
                ? 'Mais recentes primeiro'
                : 'Mais antigas primeiro',
            onPressed: () => setState(() => oldestFirst = !oldestFirst),
            icon: Icon(oldestFirst ? Icons.arrow_upward : Icons.arrow_downward),
          ),
          TextButton(
            onPressed: () => setState(() {
              searchController.clear();
              filter = null;
              accountFilter = null;
              categoryFilter = null;
              oldestFirst = false;
              visibleCount = 50;
            }),
            child: const Text('Limpar filtros'),
          ),
        ],
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Expanded(child: Text('Total filtrado')),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    money(total),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: total >= 0 ? mint : negative,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (list.isEmpty)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(22),
            child: Text('Nenhuma movimentação encontrada.'),
          ),
        )
      else
        ...list.take(visibleCount).map((e) => _entryTile(d, e)),
      if (list.length > visibleCount)
        OutlinedButton(
          onPressed: () => setState(() => visibleCount += 50),
          child: Text('Mostrar mais (${list.length - visibleCount} restantes)'),
        ),
    ];
  }

  Widget _entryTile(LedgerSnapshot d, LedgerEntry e) {
    final isIncome = e.kind == EntryKind.income;
    final color = isIncome ? mint : negative;
    final pending = offline?.isPending(e.id) ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 5,
          ),
          onTap: () => _entry(e),
          leading: CircleAvatar(
            backgroundColor: color.withValues(alpha: .13),
            child: Icon(
              isIncome ? Icons.south_west : Icons.north_east,
              color: color,
            ),
          ),
          title: Text(
            e.description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            '${d.categoryName(e.categoryId)} • ${d.accountName(e.accountId)}\n${shortDate(e.date)} • ${e.paymentMethod.label}',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
          isThreeLine: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${isIncome ? '+' : '−'}${money(e.cents)}',
                    style: TextStyle(color: color, fontWeight: FontWeight.w700),
                  ),
                  Tooltip(
                    message: widget.demo
                        ? 'Dado fictício'
                        : pending
                        ? 'Salvo localmente, pendente'
                        : 'Confirmado no banco de dados',
                    child: Icon(
                      widget.demo
                          ? Icons.science_outlined
                          : pending
                          ? Icons.check
                          : Icons.done_all,
                      size: 17,
                      color: pending ? Colors.amberAccent : mint,
                    ),
                  ),
                ],
              ),
              PopupMenuButton<String>(
                tooltip: 'Opções da movimentação',
                onSelected: (v) {
                  if (v == 'edit') {
                    _entry(e);
                  } else {
                    _delete(e);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Editar')),
                  PopupMenuItem(value: 'delete', child: Text('Excluir')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _accounts(LedgerSnapshot d) => [
    const Text(
      'Contas e categorias',
      style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: 6),
    const Text(
      'Toque em uma conta ou categoria para editar.',
      style: TextStyle(color: muted),
    ),
    const SizedBox(height: 12),
    _creditSummary(d),
    if (widget.onChangePassword != null) ...[
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          leading: const Icon(Icons.lock_outline, color: mint),
          title: const Text('Alterar senha de acesso'),
          subtitle: const Text('Escolha uma senha que só você conhece.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: _changePassword,
        ),
      ),
    ],
    const SizedBox(height: 16),
    Row(
      children: [
        const Expanded(
          child: Text(
            'Suas contas',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        TextButton.icon(
          onPressed: () => _account(),
          icon: const Icon(Icons.add),
          label: const Text('Criar conta'),
        ),
      ],
    ),
    if (d.accounts.isEmpty)
      const Card(
        child: Padding(
          padding: EdgeInsets.all(18),
          child: Text('Crie sua primeira conta para controlar os saldos.'),
        ),
      )
    else
      ...d.accounts.map(
        (a) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            child: ListTile(
              leading: const Icon(
                Icons.account_balance_wallet_outlined,
                color: mint,
              ),
              onTap: () => _account(a),
              title: Text(a.name),
              subtitle: Text(
                'Saldo inicial: ${money(a.openingCents)}',
                style: const TextStyle(color: muted),
              ),
              trailing: Text(
                money(d.accountBalance(a)),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    const SizedBox(height: 20),
    Row(
      children: [
        const Expanded(
          child: Text(
            'Categorias',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),
        TextButton.icon(
          onPressed: () => _category(),
          icon: const Icon(Icons.add),
          label: const Text('Nova categoria'),
        ),
      ],
    ),
    if (d.categories.isEmpty)
      const Text(
        'Crie categorias como alimentação, salário e transporte.',
        style: TextStyle(color: muted),
      )
    else
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: d.categories
            .map(
              (c) => ActionChip(
                onPressed: () => _category(c),
                label: Text(c.name),
                avatar: const Icon(Icons.edit_outlined, size: 17),
              ),
            )
            .toList(),
      ),
    const SizedBox(height: 16),
    const Text(
      'Finnora • v$appVersion',
      style: TextStyle(color: muted, fontSize: 12),
    ),
  ];
}

class PasswordDialog extends StatefulWidget {
  final Future<void> Function(String) onSave;
  const PasswordDialog({super.key, required this.onSave});
  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final form = GlobalKey<FormState>();
  final password = TextEditingController(),
      confirmation = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!form.currentState!.validate() || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onSave(password.text);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        const SnackBar(content: Text('Senha alterada com sucesso.')),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error =
              'Não foi possível alterar a senha. Confira sua conexão e entre novamente se necessário.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Alterar senha de acesso'),
    content: SizedBox(
      width: 360,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: password,
                enabled: !busy,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(labelText: 'Nova senha'),
                validator: (value) => (value ?? '').length < 12
                    ? 'Use pelo menos 12 caracteres.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: confirmation,
                enabled: !busy,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Confirmar senha'),
                validator: (value) =>
                    value != password.text ? 'As senhas não coincidem.' : null,
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(error!, style: const TextStyle(color: negative)),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: busy ? null : _save,
        child: Text(busy ? 'Salvando...' : 'Alterar senha'),
      ),
    ],
  );
}

class NameDialog extends StatefulWidget {
  final bool account;
  final String? initialName;
  final int initialBalance;
  const NameDialog({
    super.key,
    required this.account,
    this.initialName,
    this.initialBalance = 0,
  });
  @override
  State<NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<NameDialog> {
  late final TextEditingController name, opening;
  final form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.initialName ?? '');
    opening = TextEditingController(
      text: centsToDb(widget.initialBalance).replaceAll('.', ','),
    );
  }

  @override
  void dispose() {
    name.dispose();
    opening.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.initialName == null
          ? (widget.account ? 'Nova conta' : 'Nova categoria')
          : (widget.account ? 'Editar conta' : 'Editar categoria'),
    ),
    content: Form(
      key: form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: name,
              autofocus: true,
              maxLength: 80,
              decoration: InputDecoration(
                labelText: widget.account
                    ? 'Nome da conta'
                    : 'Nome da categoria',
              ),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Informe um nome.' : null,
            ),
            if (widget.account)
              TextFormField(
                controller: opening,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Saldo inicial (R\$)',
                ),
                validator: (v) =>
                    parseMoney(v ?? '') == null ? 'Valor inválido.' : null,
              ),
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
          if (form.currentState!.validate()) {
            Navigator.pop(context, (
              name.text.trim(),
              widget.account ? parseMoney(opening.text)! : 0,
            ));
          }
        },
        child: const Text('Salvar'),
      ),
    ],
  );
}

class EntryDialog extends StatefulWidget {
  final LedgerSnapshot snapshot;
  final LedgerEntry? existing;
  const EntryDialog({super.key, required this.snapshot, this.existing});
  @override
  State<EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<EntryDialog> {
  late final TextEditingController description, amount;
  final form = GlobalKey<FormState>();
  late String account;
  String? category;
  late EntryKind kind;
  late PaymentMethod method;
  late DateTime date;
  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    description = TextEditingController(text: e?.description ?? '');
    amount = TextEditingController(
      text: e == null ? '' : centsToDb(e.cents).replaceAll('.', ','),
    );
    account = e?.accountId ?? widget.snapshot.accounts.first.id;
    category = e?.categoryId;
    kind = e?.kind ?? EntryKind.expense;
    method = e?.paymentMethod ?? PaymentMethod.unknown;
    date = e?.date ?? DateTime.now();
  }

  @override
  void dispose() {
    description.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    title: Text(
      widget.existing == null ? 'Novo lançamento' : 'Editar lançamento',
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
              SegmentedButton<EntryKind>(
                segments: const [
                  ButtonSegment(
                    value: EntryKind.expense,
                    label: Text('Despesa'),
                    icon: Icon(Icons.north_east),
                  ),
                  ButtonSegment(
                    value: EntryKind.income,
                    label: Text('Receita'),
                    icon: Icon(Icons.south_west),
                  ),
                ],
                selected: {kind},
                onSelectionChanged: widget.existing?.creditPurchaseId != null
                    ? null
                    : (s) => setState(() => kind = s.first),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: amount,
                autofocus:
                    widget.existing == null &&
                    MediaQuery.sizeOf(context).width >= 600,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Valor (R\$)',
                  hintText: '0,00',
                ),
                validator: (v) => (parseMoney(v ?? '') ?? 0) <= 0
                    ? 'Informe um valor maior que zero.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: description,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Descrição',
                  hintText: 'Ex.: almoço, combustível',
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Informe uma descrição.' : null,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: account,
                decoration: const InputDecoration(labelText: 'Conta'),
                items: widget.snapshot.accounts
                    .map(
                      (a) => DropdownMenuItem(
                        value: a.id,
                        child: Text(
                          a.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => account = v);
                },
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
                  ...widget.snapshot.categories.map(
                    (c) => DropdownMenuItem(
                      value: c.id,
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => setState(
                  () => category = (v == null || v.isEmpty) ? null : v,
                ),
              ),
              const SizedBox(height: 12),
              if (widget.existing?.creditPurchaseId != null)
                const Text('Pagamento vinculado a uma compra de crédito.')
              else
                DropdownButtonFormField<PaymentMethod>(
                  isExpanded: true,
                  initialValue: method,
                  decoration: const InputDecoration(
                    labelText: 'Forma de pagamento',
                  ),
                  items: [
                    for (final m in PaymentMethod.values.where(
                      (m) => m != PaymentMethod.cardPayment,
                    ))
                      DropdownMenuItem(value: m, child: Text(m.label)),
                  ],
                  onChanged: (m) {
                    if (m != null) setState(() => method = m);
                  },
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final chosen = await showDatePicker(
                    context: context,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (chosen != null && mounted) setState(() => date = chosen);
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(shortDate(date)),
              ),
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
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(
              context,
              LedgerEntry(
                id: widget.existing?.id ?? '',
                accountId: account,
                categoryId: category,
                description: description.text.trim(),
                kind: kind,
                paymentMethod: method,
                creditPurchaseId: widget.existing?.creditPurchaseId,
                cents: parseMoney(amount.text)!,
                date: date,
              ),
            );
          }
        },
        child: const Text('Salvar lançamento'),
      ),
    ],
  );
}

class BudgetDialog extends StatefulWidget {
  final String title;
  final DateTime month;
  final int initialCents;
  const BudgetDialog({
    super.key,
    required this.title,
    required this.month,
    required this.initialCents,
  });
  @override
  State<BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<BudgetDialog> {
  late final TextEditingController amount;
  final form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    amount = TextEditingController(
      text: widget.initialCents > 0
          ? centsToDb(widget.initialCents).replaceAll('.', ',')
          : '',
    );
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            DateFormat("MMMM 'de' yyyy", 'pt_BR').format(widget.month),
            style: const TextStyle(color: muted),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Limite (R\$)',
              hintText: '0,00',
            ),
            validator: (v) {
              final cents = parseMoney(v ?? '');
              return cents == null || cents < 0
                  ? 'Informe um valor entre zero e o limite desejado.'
                  : null;
            },
          ),
          const SizedBox(height: 10),
          const Text(
            'Use zero para desativar o limite. Nenhum lançamento será excluído.',
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, parseMoney(amount.text));
          }
        },
        child: const Text('Salvar limite'),
      ),
    ],
  );
}
