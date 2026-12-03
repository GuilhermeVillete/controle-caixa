# Servidor do Controle de Caixa

É o "cérebro" que fica ligado no PC da loja. Os apps de Windows e de Android conversam com ele.
Ele cuida de login com código por e-mail, perfis espelho, produtos e lotes, entradas (manual ou XML),
vendas (sempre do lote mais antigo), caixa, histórico e aviso em tempo real.

## Rodar pela primeira vez (Windows)

Abra o **PowerShell** dentro desta pasta (`servidor`). No Explorador de Arquivos: clique na barra de endereço, digite `powershell` e aperte Enter.

### 1. Criar o banco

No **pgAdmin** (vem com o PostgreSQL): clique com o botão direito em *Databases* → *Create* → *Database…*, nome `controle_caixa`, salvar.

Ou pelo terminal:

```powershell
psql -U postgres -c "CREATE DATABASE controle_caixa;"
```

### 2. Configurar o `.env`

```powershell
copy .env.example .env
notepad .env
```

Preencha:

- `DATABASE_URL`: troque `SUA_SENHA_DO_POSTGRES` pela senha que você definiu ao instalar o PostgreSQL.
- `JWT_SEGREDO`: gere um com o comando abaixo e cole o resultado.
  ```powershell
  node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"
  ```
- `SMTP_PASS`: a senha de app do Gmail **carteirobusiness15@gmail.com**, sem espaços.
- Para testar sem mandar e-mail de verdade, coloque `EMAIL_DESLIGADO=1`: o código aparece no terminal.

O `.env` nunca vai para o Git nem para o chat.

### 3. Instalar e preparar

```powershell
npm install
npm run setup
```

O `setup` cria as tabelas, os perfis **Adm**, **Gerente** e **Vendedor**, e pergunta nome, e-mail e senha do primeiro Adm.

Se quiser os produtos do esboço para testar:

```powershell
npm run exemplo
```

### 4. Ligar o servidor

```powershell
npm run dev
```

Vai aparecer algo assim:

```
Controle de Caixa rodando
  Neste PC:        http://localhost:3000
  Celular (Wi-Fi): http://192.168.0.15:3000
  Banco:           ok
  Carteiro:        ok (carteirobusiness15@gmail.com)
```

Abra http://localhost:3000/saude no navegador. Se mostrar `"ok": true`, está funcionando.

Para o celular alcançar o servidor, ele precisa estar no mesmo Wi-Fi. Na primeira vez, o Windows pergunta se libera o Node.js no firewall: marque **Redes privadas** e permita.

### Começar do zero (apagar dados de teste)

Dê dois cliques em **`limpar-dados-de-teste.bat`**. Ele apaga todos os produtos, lotes, entradas, vendas, caixas e o histórico, e mantém os usuários.
Para confirmar, é preciso digitar `LIMPAR`. Depois disso, o próximo produto cadastrado volta a ser o 000001.

### 5. Testar sem o app

Abra o arquivo `exemplos.http` no VS Code com a extensão **REST Client** e vá clicando em *Send Request* bloco por bloco.

## Problemas comuns

| Mensagem | O que fazer |
|---|---|
| `Variável DATABASE_URL não definida` | O arquivo `.env` não existe ou está em outra pasta. |
| `Banco: ERRO — password authentication failed` | Senha do PostgreSQL errada no `DATABASE_URL`. |
| `Banco: ERRO — database "controle_caixa" does not exist` | Faltou o passo 1. |
| `Carteiro: ERRO — Invalid login` | Senha de app errada ou com espaços. Gere outra no Google. |
| `npm` não é reconhecido | Feche e abra o PowerShell depois de instalar o Node.js. |

## Regras que o servidor garante

- **Lote mais antigo sai primeiro.** A venda baixa L1 antes de L2 e cobra o preço de cada lote.
- **Sem venda da mesma última unidade.** Quando dois aparelhos vendem ao mesmo tempo, o banco trava a linha do lote, e o segundo recebe "estoque insuficiente".
- **Venda não duplica.** Cada venda tem um `clienteUuid` gerado no aparelho. Se a internet cair e o app reenviar, conta uma vez só.
- **Histórico imutável.** A tabela `eventos` recusa edição e exclusão, inclusive do Adm.
- **Valores em centavos.** R$ 312,99 é guardado como `31299`. O sugerido é custo + 20%, sem arredondar para ,90.
- **Vendedor não vê custo.** Custo, sugerido e lucro nem saem do servidor para quem não tem a permissão `ver_custo`.
- **Desconto limitado pelo perfil.** Adm até 100%, Gerente até 15%, Vendedor até 5%. Dá para mudar nos perfis.

## Rotas (para o app)

| Área | Rotas |
|---|---|
| Login | `POST /auth/registrar`, `/auth/verificar-email`, `/auth/entrar`, `/auth/confirmar-dispositivo`, `/auth/esqueci-senha`, `/auth/nova-senha`, `/auth/reenviar-codigo`, `GET /auth/eu` |
| Usuários | `GET/POST /usuarios`, `PATCH /usuarios/:id`, `GET/POST /perfis`, `PATCH /perfis/:id` |
| Estoque | `GET /produtos?busca=`, `GET /produtos/:id`, `POST /produtos`, `PATCH /produtos/:id`, `POST /produtos/:id/desativar`, `/reativar`, `DELETE /produtos/:id`, `GET /produtos/:id/historico`, `GET /movimentacoes` |
| Lotes | `PATCH /lotes/:id/preco`, `POST /lotes/:id/ajuste` |
| Entrada | `POST /entradas/ler-xml`, `POST /entradas`, `GET /entradas` |
| Vendas | `POST /vendas`, `POST /vendas/:id/cancelar`, `GET /vendas?de=&ate=`, `GET /relatorios/hoje` |
| Caixa | `GET /caixa/atual`, `GET /caixa/abertos`, `POST /caixa/abrir`, `POST /caixa/movimento`, `POST /caixa/fechar` |
| Tempo real | Socket.IO com `auth: { token, dispositivo }`. Eventos: `estoque_alterado`, `movimento`, `aparelhos` |
