# Finnora ❄
Aplicativo financeiro pessoal em Flutter, para Android e Web. Versão inicial: cadastro/login, contas, categorias, receitas e despesas, dashboard, extrato, edição/exclusão de lançamentos e sincronização local.
 
## Tecnologias
- Flutter 3.50.4 / Dart 3.14; dependências fixadas no lockfile.
- Supabase Auth + Postgres, com RLS por proprietário e chaves estrangeiras por usuário.
- Cache local por usuário em Flutter Secure Storage; fila persistente com UUIDs e reenvio idempotente.

## Como rodar
Instale Flutter 3.50.4 e Android Studio para o Android. Copie os valores públicos do projeto Supabase (URL + chave publishable, **nunca** service_role).
```bash
flutter pub get --enforce-lockfile
flutter run -d chrome --dart-define=SUPABASE_URL=https://ynvozhtgvuvghhpxhcls.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=SUA_CHAVE_PUBLICA
flutter test
```
Sem essas variáveis, o modo demonstração permite explorar a interface com dados fictícios sem acessar o banco. Para Android, selecione seu dispositivo com `flutter devices`; para gerar APK de desenvolvimento, use `flutter build apk --debug` com as mesmas variáveis. Para publicar uma release, configure sua própria assinatura Android fora do Git.

## Funcionamento offline
Após a primeira autenticação online, cada alteração é salva primeiro na cópia local criptografada. Um check indica pendência; dois checks indicam confirmação do banco. O app tenta enviar a fila em ordem ao abrir, após uma alteração, ao retornar ao primeiro plano e a cada 20 segundos enquanto aberto. Também existe botão de sincronizar. Alterações feitas diretamente no Supabase aparecem após a atualização. A fila e a cópia local são separadas por usuário; sair da conta é bloqueado enquanto houver alterações pendentes.
 
A Web é uma versão de prévia: a cópia local usa WebCrypto em HTTPS, e o primeiro carregamento da página exige conexão. Não é projetada para uso em navegadores compartilhados. A sincronização não executa continuamente com a app fechada. Conflitos em um mesmo registro entre dispositivos seguem a última alteração confirmada; o UUID impede criar lançamentos duplicados ao reenviar. Não apague os dados do aplicativo enquanto houver pendências.

## Banco de dados
A migração inicial em `supabase/migrations` reproduz as três tabelas do projeto Finnora existente. Não aplique novamente no projeto já configurado. A integração usa `kind` (income/expense), `amount` decimal, `description`, `occurred_on`, `account_id`, `category_id` e `user_id`. Nunca escreva uma transação sem validar o proprietário da conta e da categoria. A fila usa um ID UUID estável por registro.

## Prévia na Vercel
Configure as variáveis públicas `SUPABASE_URL` e `SUPABASE_PUBLISHABLE_KEY` no projeto Vercel. O script `scripts/build-web.sh` instala uma versão fixa do Flutter e gera `build/web`. A implantação é independente do APK.
 
## Referências de produto
- Actual Budget: visão geral das contas, extrato e relatórios de receitas e despesas (https://actualbudget.org/docs/reports/).
- A indicação de envio local/confirmado é inspirada no feedback de mensagens, adaptado à sincronização financeira.

### Versão 0.2
Busca por descrição, conta e categoria (inclui busca sem acentos), filtros de tipo e mês, ordenação e carregamento progressivo do extrato. Contas e categorias podem ser renomeadas; o saldo inicial pode ser corrigido sem apagar o histórico. A sincronização indica a hora da última confirmação e distingue falhas de sessão/servidor. Todos os lançamentos continuam usando IDs estáveis e fila persistente.

### Versão 0.3
Planejamento mensal independente por mês e categoria. A nova tabela `monthly_budgets` tem RLS por proprietário, vínculo composto de categoria e uma única meta por mês/categoria; UUIDs determinísticos evitam duplicar metas de dois aparelhos. O dashboard e a aba Orçamento mostram gasto acumulado, limite, saldo disponível ou excedente, e atualizam os valores a partir dos lançamentos inclusive os locais pendentes. A meta de valor zero fica desativada, sem excluir movimentações. A migração aplicada ao Supabase está em `20261225203702_create_monthly_budgets.sql`. A cópia local de versões anteriores é migrada preservando a fila de sincronização.

### Android: APK assinado para distribuição

O projeto aceita a chave de assinatura privada do proprietário em
`android/key.properties` (arquivo ignorado pelo Git). Este arquivo deve
conter `storeFile` (caminho absoluto da chave), `storePassword`,
`keyAlias` e `keyPassword`. Não faça commit da chave, senhas ou arquivos
locais. Guarde a mesma chave de assinatura para que futuras versões possam
ser instaladas por cima da anterior, sem apagar dados locais pendentes.
Sem esse arquivo, o APK release é assinado com chave de debug apenas para
testes.

Com a versão Flutter fixada e o Android SDK preparado:

```bash
flutter pub get --enforce-lockfile
flutter build apk --release --target-platform android-arm64 \
  --dart-define=APP_VERSION=0.5.0 \
  --dart-define="SUPABASE_URL=$SUPABASE_URL" \
  --dart-define="SUPABASE_PUBLISHABLE_KEY=$SUPABASE_PUBLISHABLE_KEY"
```

Use exclusivamente a chave publicável do Supabase no cliente. Confira
o certificado e o AndroidManifest do APK com `apksigner verify --print-certs`
e `apkanalyzer manifest print` antes de entregar.

### Versão 0.5 — Relatórios
A aba Relatórios mostra todas as categorias do mês sem agrupar ou esconder
valores pequenos, com percentuais e acesso ao extrato filtrado. O gráfico de
linha compara 12 meses de um ano, com filtro por categoria e lista dos valores
mensais; meses futuros sem registro não são projetados. O filtro sem aplicações
e transferências próprias usa explicitamente os nomes das categorias
Investimentos e reservas e Transferências próprias, sem modificar nenhum
lançamento. Pix e faturas podem incluir outros fluxos, não somente consumo.
A análise consulta o mesmo snapshot local protegido usado pelo dashboard.

### v0.6 — Cartões, faturas e formas de pagamento

- Dentro de **Visão geral → Cartões e faturas** ou **Contas**, registre uma compra de crédito (à vista ou parcelada). O vencimento é informado para cada compra/parcela; o nome do cartão é apenas um rótulo, não são necessários número ou CVV.
- A compra não altera o caixa. **Registrar pagamento** permite baixa parcial ou total para uma compra, escolhendo a conta de origem. Use **Já saiu da minha conta** para associar uma saída existente de valor integral e não duplicar o saldo. Um pagamento bancário maior que uma única parcela deve ser distribuído de modo explícito entre as compras.
- A tela mostra saldo atual, total pendente, saldo projetado após quitar todas as pendências e vencimentos por mês, cartão e categoria. A projeção não prevê receitas ou outros gastos.
- Relatórios alternam entre fluxo de caixa (inclui pagamentos) e compras identificadas (inclui as compras a crédito pela data da compra e exclui pagamentos de fatura vinculados e registros antigos de forma não identificada). Os registros históricos não são reclassificados automaticamente.
- Migração SQL aditiva em `supabase/migrations/20261226104500_credit_purchases.sql`; teste de isolamento, duplicidade e baixa em `supabase/tests/credit_purchases.sql` (dados sintéticos, rollback).
- A compilação web usa arquivos com hash de conteúdo, recursos locais de renderização e cache de shell separado. Avisos de atualização permitem salvar edições antes de atualizar e nunca apagam o armazenamento de lançamentos. Testes JS: `node --test scripts/tests/web-cache.test.cjs`.

### v0.6.1 — Relatórios por tipo de movimentação

Em **Relatórios → Tipo de movimentação**, selecione saídas da conta, compras e saídas identificadas, somente crédito, somente débito, somente Pix ou forma não informada. O filtro vale para a evolução anual, os totais e todas as categorias do mês. Compras de crédito são reconhecidas pela data da compra; pagamentos de fatura vinculados não entram novamente nessa visão. A opção "forma não informada" permite localizar movimentações históricas ainda não classificadas, sem alterar o extrato.

### v0.6.2 — Saldos por conta na visão geral

O cartão **Saldo total** exibe o detalhamento de cada conta, considerando seu
saldo inicial e todas as movimentações (inclusive as salvas localmente).
O total e o detalhamento usam o mesmo snapshot, independentemente do mês
selecionado para as entradas e saídas.

### v0.6.3 — Prévia de rateio por categoria

Em Cartões e faturas, filtre as compras por estabelecimento sem alterar os totais da fatura. Em uma categoria com mais de uma compra pendente, **Simular rateio** permite escolher um cartão/vencimento, digitar um valor ou consultar uma saída existente, propor a distribuição pelas compras mais antigas e ajustar os valores em centavos. A prévia mostra quanto foi distribuído, quanto ainda ficou sem alocação e o saldo restante das compras. Não modifica transações nem registra baixas; a gravação múltipla atômica continua sendo um próximo passo, com migração e sincronização próprias.
