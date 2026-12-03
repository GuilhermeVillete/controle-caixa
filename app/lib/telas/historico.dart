import 'dart:async';

import 'package:flutter/material.dart';

import '../cadeado.dart';
import '../sessao.dart';
import '../tempo_real.dart';
import '../util.dart';
import '../widgets.dart';

/// Abre o histórico do produto (por ID) numa página própria.
Future<void> abrirHistorico(BuildContext context, int produtoId) => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => HistoricoTela(produtoId: produtoId)),
    );

/// Linha do tempo do produto: entradas, vendas, preços, ajustes. Ninguém apaga.
class HistoricoTela extends StatefulWidget {
  const HistoricoTela({super.key, required this.produtoId});
  final int produtoId;
  @override
  State<HistoricoTela> createState() => _HistoricoTelaState();
}

class _HistoricoTelaState extends State<HistoricoTela> {
  Map<String, dynamic>? _dados;
  String _filtro = 'tudo';
  StreamSubscription? _sub;
  final _s = Sessao.eu;

  @override
  void initState() {
    super.initState();
    _carregar();
    _sub = TempoReal.eu.estoqueAlterado.listen((d) {
      final ids = (d['produtoIds'] as List? ?? const []).map(inteiro);
      if (ids.contains(widget.produtoId)) _carregar();
    });
    _s.cadeado.addListener(_carregar);
  }

  @override
  void dispose() {
    _s.cadeado.removeListener(_carregar);
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _carregar() async {
    final r = await executar(context, () => _s.api.get('/produtos/${widget.produtoId}/historico'));
    if (r != null && mounted) setState(() => _dados = Map<String, dynamic>.from(r as Map));
  }

  Future<void> _alterarPreco(Map<String, dynamic> lote) async {
    final r = await pedirCampos(
      context,
      titulo: 'Alterar preço do ${lote['codigo']}',
      explicacao: 'Preço atual: ${brl(lote['vendaCentavos'])}. O preço antigo continua no histórico.',
      campos: [
        CampoDialogo('Novo preço de venda (R\$)', inicial: centavosParaCampo(lote['vendaCentavos']), moeda: true),
        const CampoDialogo('Motivo (obrigatório)', dica: 'Ex.: fornecedor reajustou'),
      ],
    );
    if (r == null || !mounted) return;
    final centavos = paraCentavos(r[0]);
    if (centavos == null || centavos <= 0) {
      avisar(context, 'Preço inválido.', erro: true);
      return;
    }
    final ok = await executar(
      context,
      () => _s.api.patch('/lotes/${lote['id']}/preco', {'vendaCentavos': centavos, 'motivo': r[1]}),
      sucesso: 'Preço alterado e registrado no histórico.',
    );
    if (ok != null) _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final d = _dados;
    final produto = (d?['produto'] as Map?) ?? const {};
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: Row(children: [
          Text(idProduto(widget.produtoId), style: mono.copyWith(fontWeight: FontWeight.w600, fontSize: 18)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '${produto['nome'] ?? 'Histórico'}${'${produto['cor'] ?? ''}'.isEmpty ? '' : ' · ${produto['cor']}'}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ]),
      ),
      body: d == null ? const Carregando() : _corpo(d),
    );
  }

  Widget _corpo(Map<String, dynamic> d) {
    final lotes = listaDeMapas(d['lotes']);
    final eventos = listaDeMapas(d['eventos']).where((e) {
      return switch (_filtro) {
        'entradas' => e['tipo'] == 'entrada',
        'precos' => e['tipo'] == 'preco_alterado',
        'vendas' => '${e['tipo']}'.startsWith('venda'),
        _ => true,
      };
    }).toList();
    final ativos = lotes.where((l) => inteiro(l['resta']) > 0).toList();
    final emEstoque = ativos.fold<int>(0, (s, l) => s + inteiro(l['resta']));
    final vendidos = lotes.fold<int>(0, (s, l) => s + inteiro(l['vendidos']));
    final verCusto = _s.pode('ver_custo');
    final largo = MediaQuery.sizeOf(context).width > 1000;

    final cartoes = Wrap(spacing: 14, runSpacing: 14, children: [
      _cartao('Em estoque', '$emEstoque un · ${ativos.length} lote(s)'),
      _cartao('Vendendo agora (lote mais antigo)',
          ativos.isEmpty ? '—' : 'L${ativos.first['numero']} · ${brl(ativos.first['vendaCentavos'])}'),
      _cartao('Vendidos até hoje', '$vendidos un'),
    ]);

    final linhaDoTempo = Painel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Text('Linha do tempo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(width: 12),
          for (final (id, rotulo) in [('tudo', 'Tudo'), ('entradas', 'Entradas'), ('precos', 'Preços'), ('vendas', 'Vendas')])
            ChoiceChip(label: Text(rotulo), selected: _filtro == id, onSelected: (_) => setState(() => _filtro = id)),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: eventos.isEmpty
              ? const Center(child: Text('Nada por aqui ainda.'))
              : ListView.separated(
                  itemCount: eventos.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (_, i) {
                    final e = eventos[i];
                    final (titulo, detalhe) = descreverEvento(e);
                    final (rotulo, fundo, cor) = estiloEvento('${e['tipo']}');
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 96, child: Text(dataHora(e['quando']), style: mono.copyWith(fontSize: 12, color: Cores.texto2))),
                        SizedBox(width: 96, child: Align(alignment: Alignment.centerLeft, child: Pill(rotulo, fundo: fundo, cor: cor))),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(titulo, style: const TextStyle(fontWeight: FontWeight.w500)),
                            if (detalhe.isNotEmpty) Text(detalhe, style: const TextStyle(fontSize: 12, color: Cores.texto2)),
                          ]),
                        ),
                        SizedBox(
                          width: 140,
                          child: Text('${e['usuario'] ?? ''}${e['perfil'] != null ? ' · ${e['perfil']}' : ''}',
                              textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: Cores.texto3)),
                        ),
                      ]),
                    );
                  },
                ),
        ),
      ]),
    );

    final tabelaLotes = Painel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        const Text('Lotes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        DefaultTextStyle(
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Cores.texto3),
          child: Row(children: [
            celula(const Text('LOTE'), largura: 44),
            celula(const Text('ENTROU'), direita: true),
            celula(const Text('RESTA'), direita: true),
            if (verCusto)
              celula(
                const Row(mainAxisSize: MainAxisSize.min, children: [CadeadoCusto(tamanho: 14), SizedBox(width: 2), Text('CUSTO')]),
                direita: true,
              ),
            celula(const Text('VENDA'), direita: true),
            if (verCusto) celula(const Text('LUCRO/UN'), direita: true),
            if (_s.pode('alterar_preco')) const SizedBox(width: 40),
          ]),
        ),
        const Divider(height: 14),
        for (final l in lotes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: DefaultTextStyle(
              style: mono.copyWith(fontSize: 13, color: inteiro(l['resta']) == 0 ? Cores.texto2 : Cores.texto),
              child: Row(children: [
                celula(Text('L${l['numero']}', style: const TextStyle(fontWeight: FontWeight.w600, color: Cores.azulLote)), largura: 44),
                celula(Text('${l['entrou']}'), direita: true),
                celula(Text('${l['resta']}'), direita: true),
                if (verCusto) celula(Text(custoOuOculto(l['custoCentavos'], semRs: true)), direita: true),
                celula(Text(centavosParaCampo(l['vendaCentavos']), style: const TextStyle(fontWeight: FontWeight.w600)), direita: true),
                if (verCusto)
                  celula(Text(custoOuOculto(l['lucroUnitCentavos'], semRs: true), style: const TextStyle(color: Cores.verde)),
                      direita: true),
                if (_s.pode('alterar_preco'))
                  SizedBox(
                    width: 40,
                    child: IconButton(
                      tooltip: 'Alterar preço de venda',
                      iconSize: 18,
                      onPressed: () => _alterarPreco(l),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        const Text('Lote mais antigo sai primeiro. Mudança de preço pede motivo e fica registrada.',
            style: TextStyle(fontSize: 12, color: Cores.texto2)),
      ]),
    );

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        cartoes,
        const SizedBox(height: 16),
        Expanded(
          child: largo
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: linhaDoTempo),
                  const SizedBox(width: 16),
                  SizedBox(width: 470, child: SingleChildScrollView(child: tabelaLotes)),
                ])
              : Column(children: [
                  ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: SingleChildScrollView(child: tabelaLotes)),
                  const SizedBox(height: 12),
                  Expanded(child: linhaDoTempo),
                ]),
        ),
      ]),
    );
  }

  Widget _cartao(String rotulo, String valor) => Container(
        width: 280,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: Cores.borda), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rotulo, style: const TextStyle(fontSize: 12, color: Cores.texto2)),
          const SizedBox(height: 4),
          Text(valor, style: mono.copyWith(fontSize: 20, fontWeight: FontWeight.w600)),
        ]),
      );
}
