# App do Controle de Caixa (Flutter)

Um código só para **Windows** (.exe) e **Android** (.apk).

## Rodar no Windows

1. O servidor precisa estar ligado (`..\servidor\iniciar-servidor.bat`).
2. Dê dois cliques em **`preparar-app.bat`**.
   - Na primeira vez ele cria os arquivos de Windows/Android, baixa as bibliotecas e compila. Isso demora alguns minutos.
   - Depois disso o app abre numa janela.
3. Para gerar o **.exe** de verdade: dê dois cliques em **`gerar-exe.bat`**.
   O programa fica em `CodidoControlTotal\ControleCaixa-Windows\controle_caixa.exe`.

## Primeiro login

- Neste PC o servidor é `localhost:3000`, que já é o padrão.
- Entre com o e-mail e a senha do Adm criado no `configurar.bat`.
- Na primeira vez em cada aparelho chega um **código de 6 dígitos** no e-mail.
- Para trocar o endereço do servidor, use o link "Servidor: …" embaixo do login.

## Telas

| Tela | Quem vê (padrão) |
|---|---|
| Estoque (linha por lote, reposição, movimentações ao vivo, caixa do dia) | todos |
| Caixa / Vendas (abrir caixa, vender, sangria, fechar, cancelar venda) | todos |
| Gerência (produtos, lotes, preço, ajuste, desativar/excluir) | Adm, Gerente |
| Entrada de mercadoria (XML da NF-e ou manual) | Adm, Gerente |
| Histórico do produto (clicar numa linha do Estoque) | todos (custo só para quem pode) |
| Usuários e perfis espelho | Adm |

Atalhos no caixa: **F2** vai para a busca, **F12** finaliza a venda, e **Enter** na busca adiciona o produto quando ela acha um só.

## Problemas comuns

| Mensagem | O que fazer |
|---|---|
| `Não consegui falar com o servidor` | Ligue o `iniciar-servidor.bat` e confira o endereço no link "Servidor: …". |
| `Unable to find suitable Visual Studio toolchain` | No Visual Studio Installer, marque "Desenvolvimento para desktop com C++". |
| `flutter` não é reconhecido | Coloque a pasta `flutter\bin` no PATH do Windows e abra uma janela nova. |
| Erro de compilação em algum arquivo `.dart` | Copie a mensagem e mande no chat. |
