# Dividir Conta — seu app de divisão de gastos

App parecido com o Splitwise, feito para dividir os gastos de uma
confraternização separando **comida** (divide entre todo mundo) e
**bebida** (divide só entre quem bebe).

- A página do app fica hospedada de graça no **GitHub Pages**.
- Os dados ficam salvos de graça no **Supabase** (banco de dados na nuvem).
- Todo mundo do grupo abre o mesmo link, entra com o **código de
  8 caracteres** da confraternização e lança os gastos do próprio celular.
  Tudo fica salvo e compartilhado.
- **Segurança reforçada:** as tabelas do banco ficam trancadas — nem a
  chave anon consegue ler ou apagar dados diretamente. O app só conversa
  com funções do servidor que exigem o código da conta e só mexem nos
  dados daquela conta. O código é gerado no servidor (8 caracteres) e
  tentativas com código errado são limitadas, contra força bruta.

Você só faz a instalação uma vez. Depois é só usar.

---

## Passo 1 — Criar a conta e o projeto no Supabase (grátis)

1. Acesse **https://supabase.com** e clique em **Start your project**.
2. Crie a conta (pode entrar com a conta do GitHub, é o mais fácil).
3. Clique em **New project**.
4. Dê um nome, por exemplo `dividir-conta`.
5. Crie uma senha para o banco de dados e guarde essa senha num lugar seguro
   (você quase nunca vai precisar dela, mas não perca).
6. Escolha a região mais perto do Brasil (ex.: **South America (São Paulo)**,
   se aparecer).
7. Clique em **Create new project** e espere 1–2 minutos até ele ficar pronto.

## Passo 2 — Criar as tabelas (rodar o schema.sql)

1. No menu da esquerda do Supabase, clique em **SQL Editor**.
2. Clique em **New query**.
3. Abra o arquivo **`schema.sql`** que veio junto, copie o conteúdo inteiro
   e cole no editor.
4. Clique em **Run** (ou aperte Ctrl+Enter).
5. Se aparecer “Success”, deu certo. As tabelas e as funções do app
   foram criadas. (Se aparecer um aviso de “operações destrutivas”,
   pode confirmar em **Run query**: o projeto é novo e está vazio.)

> Já rodou a **versão antiga** do schema neste projeto e ainda **não tem
> dados** para guardar? Antes de rodar o novo, descomente o bloco no
> topo do `schema.sql` (as linhas `drop table ...` / `drop schema ...`)
> para recomeçar do zero, e rode tudo de uma vez. Se já tiver dados,
> não descomente: o schema novo tranca as tabelas antigas e mantém os
> dados — só que contas criadas com código de 6 caracteres não abrem
> mais no app novo; crie uma conta nova (código de 8) e relance os gastos.

## Passo 3 — Pegar a URL do projeto e a chave anon

1. No menu da esquerda, clique na engrenagem **Project Settings**.
2. Clique em **API** (em alguns painéis aparece como **API Keys**).
3. Copie estes dois valores e guarde:
   - **Project URL** — algo como `https://abcdefgh.supabase.co`
   - **anon public** — uma chave longa que começa com `eyJ...`

> ⚠️ Use só a chave **anon public**. Nunca coloque a chave
> **service_role** no app nem compartilhe ela com ninguém: ela dá
> acesso total ao banco.

## Passo 4 — Publicar o app no GitHub Pages (grátis)

1. Acesse **https://github.com** e entre na sua conta.
2. Clique no **+** no canto superior direito → **New repository**.
3. Nome do repositório: `dividir-conta` (ou outro nome que você quiser).
4. Deixe como **Public** e clique em **Create repository**.
5. Na página do repositório vazio, clique em **uploading an existing file**.
6. Arraste o arquivo **`index.html`** para a área de upload
   (pode subir também este `README.md` e o `schema.sql`, para ficar tudo
   guardado junto).
7. Clique em **Commit changes**.
8. Agora clique na aba **Settings** do repositório.
9. No menu da esquerda, clique em **Pages**.
10. Em **Build and deployment → Source**, escolha **Deploy from a branch**.
11. Em **Branch**, escolha **main** e a pasta **/ (root)**. Clique em **Save**.
12. Espere 1–2 minutos e atualize a página. Vai aparecer o link do app,
    algo como:
    `https://SEU-USUARIO.github.io/dividir-conta/`

Esse link é o endereço do seu app. É ele que você manda para o grupo.

## Passo 5 — Abrir o app e configurar (só na primeira vez)

1. Abra o link do GitHub Pages no celular.
2. Na tela de configuração, cole a **URL do projeto** e a **chave anon**
   do Passo 3.
3. Toque em **Testar conexão e salvar**. Se der “Conexão OK”, pronto:
   os dados ficam salvos neste navegador e você não precisa repetir.
4. Toque em **Criar uma conta nova**, dê o nome da confraternização
   (ex.: “Almoço das Resoluções”) e toque em **Criar conta**.
5. O app mostra um **código de 8 caracteres** (ex.: `K7M2QX9P`),
   gerado no servidor. Esse é o código daquela confraternização.

## Passo 6 — Compartilhar com o grupo

Mande no grupo do WhatsApp:

1. O **link do app** (o do GitHub Pages).
2. A **URL do Supabase** e a **chave anon** — cada pessoa cola isso uma
   única vez na tela de configuração do próprio celular.
   (A chave anon é feita para ser pública nesse tipo de app: sozinha,
   ela não lê nem apaga nada no banco. O que protege a conta do grupo
   é o código de 8 caracteres.)
3. O **código da confraternização**.

Aí cada um abre o link, configura uma vez, toca em
**Entrar com um código**, digita o código e já está dentro da mesma conta.

## Como usar no dia

1. **Adicione as pessoas** do grupo, marcando quem bebe e quem não bebe.
2. **Lance as despesas**: descrição, valor, quem pagou.
   - **Comida**: já vem marcada para dividir entre todos.
   - **Bebida**: já vem marcada só para quem bebe.
   - Dá para ajustar pessoa a pessoa em cada despesa.
3. Veja os **saldos** e o **acerto final**: o app calcula quem paga
   quanto para quem, com o menor número de transferências.
4. Quando alguém fizer o Pix, toque em **Registrar Pix feito** para
   baixar o saldo.
5. Toque em **Copiar resumo para o WhatsApp** e cole no grupo.

Dica: como outras pessoas também lançam gastos, toque em **🔄 Atualizar**
para ver os lançamentos novos dos outros.

---

## Avisos honestos

- **Projeto gratuito do Supabase pausa se ficar inativo.** No plano
  gratuito, se o projeto ficar cerca de 1 semana sem nenhum uso, o
  Supabase pausa o banco para economizar recursos. Se isso acontecer,
  é só entrar no painel do Supabase e clicar em **Restore project** —
  os dados voltam, nada é apagado. Usando o app de vez em quando,
  ele não pausa.
- **Quem tiver o link + a chave anon + o código da conta consegue ver,
  lançar e apagar gastos daquela conta.** Não há login nem senha por
  pessoa: o código de 8 caracteres é a “chave” da confraternização.
  Compartilhe só com o grupo, não poste em lugar público. Em compensação,
  ninguém consegue listar as outras contas nem mexer no banco por fora
  do app: as tabelas estão trancadas e só as funções do servidor, com o
  código certo, acessam os dados. Errar o código muitas vezes bloqueia
  as tentativas por alguns minutos.
- **A chave anon fica visível** para quem usa o app. Isso é normal nesse
  tipo de aplicativo (ela é a chave pública do projeto) e, com as tabelas
  trancadas, ela sozinha não dá acesso aos dados.
- Se um dia quiser trocar a chave ou começar do zero, dá para criar um
  projeto novo no Supabase e reconfigurar o app pelo botão
  **⚙️ Configurar** na tela inicial.
