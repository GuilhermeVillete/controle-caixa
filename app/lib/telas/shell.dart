import 'package:flutter/material.dart';

import '../sessao.dart';
import '../tempo_real.dart';
import '../util.dart';
import '../widgets.dart';
import 'entrada.dart';
import 'estoque.dart';
import 'gerencia.dart';
import 'login.dart';
import 'usuarios.dart';
import 'vendas.dart';

class _Item {
  const _Item(this.rotulo, this.icone, this.permissao, this.tela);
  final String rotulo;
  final IconData icone;
  final String permissao;
  final Widget Function() tela;
}

final _itens = <_Item>[
  _Item('Estoque', Icons.inventory_2_outlined, 'ver_estoque', () => const EstoqueTela()),
  _Item('Caixa / Vendas', Icons.point_of_sale_outlined, 'registrar_venda', () => const VendasTela()),
  _Item('Gerência', Icons.tune, 'editar_produto', () => const GerenciaTela()),
  _Item('Entrada de mercadoria', Icons.local_shipping_outlined, 'entrada_mercadoria', () => const EntradaTela()),
  _Item('Usuários', Icons.group_outlined, 'gerenciar_usuarios', () => const UsuariosTela()),
];

/// Moldura do app: menu lateral (ou gaveta no celular) + barra de cima.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _atual = 0;

  List<_Item> get _visiveis => _itens.where((i) => Sessao.eu.pode(i.permissao)).toList();

  @override
  Widget build(BuildContext context) {
    final itens = _visiveis;
    if (itens.isEmpty) {
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Seu perfil ainda não tem nenhuma tela liberada.'),
            const SizedBox(height: 12),
            FilledButton(onPressed: Sessao.eu.sair, child: const Text('Sair')),
          ]),
        ),
      );
    }
    if (_atual >= itens.length) _atual = 0;
    final item = itens[_atual];
    final largo = MediaQuery.sizeOf(context).width >= 900;

    final menu = _Menu(itens: itens, atual: _atual, aoEscolher: (i) {
      setState(() => _atual = i);
      if (!largo) Navigator.of(context).maybePop();
    });

    final conteudo = KeyedSubtree(key: ValueKey(item.rotulo), child: item.tela());

    if (largo) {
      return Scaffold(
        body: Row(children: [
          SizedBox(width: 230, child: menu),
          Expanded(
            child: Column(children: [
              _BarraTopo(titulo: item.rotulo),
              Expanded(child: conteudo),
            ]),
          ),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(item.rotulo),
        backgroundColor: Colors.white,
        actions: [
          ListenableBuilder(
            listenable: TempoReal.eu,
            builder: (_, __) => Padding(
              padding: const EdgeInsets.only(right: 12),
              child: IndicadorAoVivo(conectado: TempoReal.eu.conectado),
            ),
          ),
        ],
      ),
      drawer: Drawer(backgroundColor: Cores.escuro, child: menu),
      body: conteudo,
    );
  }
}

class _Menu extends StatelessWidget {
  const _Menu({required this.itens, required this.atual, required this.aoEscolher});
  final List<_Item> itens;
  final int atual;
  final void Function(int) aoEscolher;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Cores.escuro,
      padding: const EdgeInsets.fromLTRB(14, 20, 14, 14),
      child: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Padding(padding: EdgeInsets.fromLTRB(6, 4, 6, 22), child: LogoCaixa(tamanho: 32)),
          for (var i = 0; i < itens.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Material(
                color: i == atual ? Cores.escuro2 : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => aoEscolher(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    child: Row(children: [
                      Icon(itens[i].icone, size: 18, color: i == atual ? Colors.white : const Color(0xFFC9D1D8)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(itens[i].rotulo,
                            style: TextStyle(
                              fontSize: 14,
                              color: i == atual ? Colors.white : const Color(0xFFC9D1D8),
                              fontWeight: i == atual ? FontWeight.w600 : FontWeight.w400,
                            )),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          const Spacer(),
          ListenableBuilder(
            listenable: TempoReal.eu,
            builder: (_, __) {
              final ap = TempoReal.eu.aparelhos;
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFF1A2128), borderRadius: BorderRadius.circular(8)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    TempoReal.eu.conectado ? '${ap.length} aparelho(s) conectado(s)' : 'Sem conexão ao vivo',
                    style: TextStyle(
                      color: TempoReal.eu.conectado ? Colors.white : const Color(0xFFE0A030),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  for (final a in ap.take(6))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('${a['dispositivo']} · ${a['usuario']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFC9D1D8), fontSize: 12)),
                    ),
                ]),
              );
            },
          ),
          const SizedBox(height: 10),
          Text('${Sessao.eu.nome} · ${Sessao.eu.perfil}',
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
          TextButton.icon(
            style: TextButton.styleFrom(alignment: Alignment.centerLeft, padding: EdgeInsets.zero),
            onPressed: Sessao.eu.sair,
            icon: const Icon(Icons.logout, size: 16, color: Color(0xFFA9B3BC)),
            label: const Text('Sair', style: TextStyle(color: Color(0xFFA9B3BC))),
          ),
        ]),
      ),
    );
  }
}

class _BarraTopo extends StatelessWidget {
  const _BarraTopo({required this.titulo});
  final String titulo;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Cores.borda))),
      child: Row(children: [
        Text(titulo, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        const Spacer(),
        ListenableBuilder(
          listenable: TempoReal.eu,
          builder: (_, __) => IndicadorAoVivo(conectado: TempoReal.eu.conectado),
        ),
        const SizedBox(width: 16),
        Text.rich(TextSpan(children: [
          TextSpan(text: Sessao.eu.nome, style: const TextStyle(fontWeight: FontWeight.w600)),
          TextSpan(text: ' · ${Sessao.eu.perfil}', style: const TextStyle(color: Cores.texto2)),
        ])),
      ]),
    );
  }
}
