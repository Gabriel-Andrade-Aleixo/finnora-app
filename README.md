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
