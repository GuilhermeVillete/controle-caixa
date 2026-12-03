# Controle de Caixa

App de estoque e caixa para **Windows** e **Android**, com estoque por lotes sincronizado em tempo real.

| Pasta | O que é | Situação |
|---|---|---|
| `servidor/` | Node.js + TypeScript + PostgreSQL. Login, estoque, lotes, vendas, caixa, histórico, tempo real | pronto para rodar, veja `servidor/README.md` |
| `app/` | Flutter (Dart): Windows e Android | Windows pronto para testar, veja `app/README.md` |

Ordem combinada:
1. Servidor + banco ✅
2. App de Windows ✅ (testar): login, estoque, gerência, entrada de mercadoria, histórico e caixa
3. App de Android: tela do vendedor
4. Fila sem internet: vendas feitas offline sincronizam depois

Fora da primeira versão: nota fiscal (NFC-e).
