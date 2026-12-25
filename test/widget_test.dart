import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size, TextFormField;
import 'package:intl/date_symbol_data_local.dart';
import 'package:finnora/main.dart';

void main() {
  testWidgets('login and demo dashboard render with manual entry button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await initializeDateFormatting('pt_BR');
    await tester.pumpWidget(const FinnoraApp());
    await tester.pumpAndSettle();
    expect(find.text('Explorar demonstração'), findsOneWidget);
    await tester.ensureVisible(find.text('Explorar demonstração'));
    await tester.tap(find.text('Explorar demonstração'));
    await tester.pumpAndSettle();
    expect(find.text('Saldo total'), findsOneWidget);
    expect(find.text('Novo lançamento'), findsOneWidget);
    await tester.tap(find.text('Novo lançamento'));
    await tester.pumpAndSettle();
    expect(find.text('Salvar lançamento'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), '45,00');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'Teste de combustível',
    );
    await tester.ensureVisible(find.text('Salvar lançamento'));
    await tester.tap(find.text('Salvar lançamento'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Extrato'));
    await tester.pumpAndSettle();
    expect(find.text('Teste de combustível'), findsOneWidget);
    await tester.tap(find.text('Orçamento'));
    await tester.pumpAndSettle();
    expect(find.text('Orçamento mensal'), findsOneWidget);
    expect(find.text('Metas por categoria'), findsOneWidget);
    final edit = find.text('Editar').first;
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('Salvar limite'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, '100,00');
    await tester.tap(find.text('Salvar limite'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Acima do limite'), findsOneWidget);
  });
}
