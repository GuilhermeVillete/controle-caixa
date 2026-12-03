import 'dart:async';

import 'package:flutter/material.dart';

import '../cadeado.dart';
import '../sessao.dart';
import '../tempo_real.dart';
import '../util.dart';
import '../widgets.dart';
import 'entrada.dart';
import 'historico.dart';

/// Tela 2: estoque com uma linha por lote (ID primeiro), e embaixo reposição, movimentações e caixa do dia.
class EstoqueTela extends StatefulWidget {
  const EstoqueTela({super.key});
  @override
  State<EstoqueTela> createState() => _EstoqueTelaState();
}

class _EstoqueTelaState extends State<EstoqueTela> {
  List<Map<String, dynamic>> _produtos = [];
  Map<String, dynamic>? _hoje;
  final _movimentos = <String>[];
  var _carregando = true;
  var _busca = '';
  StreamSubscription? _s1, _s2;
  Timer? _espera;

  final _s = Sessao.eu;

  @override
  void initState() {
    super.initState();
    _carregar();
    _carregarMovimentos();
    _s.cadeado.addListener(_aoMudarCadeado);
    _s1 = TempoReal.eu.estoqueAlterado.listen((_) {
      _espera?.cancel();
      _espera = Timer(const Duration(milliseconds: 300), _carregar);
    });
    _s2 = TempoReal.eu.movimentos.listen((m) {
      if (!mounted) return;
      setState(() {
        _movimentos.insert(0, '${hora(m['em'])}  ${m['texto']}');
        if (_movimentos.length > 40) _movimentos.removeLast();
      });
    });
  }

  void _aoMudarCadeado() {
    _carregar();
    _carregarMovimentos();
  }

  @override
  void dispose() {
    _s.cadeado.removeListener(_aoMudarCadeado);
    _s1?.cancel();
    _s2?.cancel();
    _espera?.cancel();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final r = await _s.api.get('/produtos');
      Map<String, dynamic>? hoje;
      if (_s.pode('ver_relatorios')) hoje = Map<String, dynamic>.from(await _s.api.get('/relatorios/hoje') as Map);
      if (!mounted) return;
      setState(() {
        _produtos = listaDeMapas(r);
        _hoje = hoje;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _carregando = false);
      avisar(context, '$e', erro: true);
    }
  }

  Future<void> _carregarMovimentos() async {
    try {
      final r = listaDeMapas(await _s.api.get('/movimentacoes', {'limite': '20'}));
      if (!mounted) return;
      setState(() {
        _movimentos
          ..clear()
          ..addAll(r.map((e) {
            final (titulo, _) = descreverEvento(e);
            return '${hora(e['criado_em'])}  ${e['codigo'] ?? ''} $titulo · ${e['usuario'] ?? ''}';
          }));
      });
    } catch (_) {}
  }

  List<Map<String, dynamic>> get _filtrados {
    final b = _busca.trim().toLowerCase();
    if (b.isEmpty) return _produtos;
    return _produtos.where((p) {
      return '${p['nome']} ${p['cor'] ?? ''}'.toLowerCase().contains(b) ||
          '${p['codigo']}'.contains(b) ||
          '${p['barras'] ?? ''}' == b;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_carregando) return const Carregando();
    final verCusto = _s.pode('ver_custo');
    final filtrados = _filtrados;
    final linhas = <(Map<String, dynamic>, Map<String, dynamic>?)>[];
    for (final p in filtrados) {
      final lotes = listaDeMapas(p['lotes']);
      if (lotes.isEmpty) {
        linhas.add((p, null));
      } else {
        for (final l in lotes) {
          linhas.add((p, l));
        }
      }
    }
    final repor = _produtos.where((p) => p['status'] != 'ok').toList();
    final totalLotes = _produtos.fold<int>(0, (s, p) => s + (p['lotes'] as List).length);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('${_produtos.length} produtos · $totalLotes lotes · ${repor.length} precisam de reposição',
              style: const TextStyle(color: Cores.texto2)),
          SizedBox(
            width: 340,
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 18), hintText: 'Buscar por ID, nome ou código de barras'),
              onChanged: (t) => setState(() => _busca = t),
            ),
          ),
          if (_s.pode('entrada_mercadoria'))
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => Scaffold(appBar: AppBar(title: const Text('Entrada de mercadoria')), body: const EntradaTela()),
              )),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Entrada de mercadoria'),
            ),
          const Text('Clique numa linha para ver o histórico do produto.', style: TextStyle(fontSize: 12, color: Cores.texto2)),
        ]),
        const SizedBox(height: 12),
        Expanded(
          flex: 7,
          child: Painel(
            padding: EdgeInsets.zero,
            child: TabelaRolavel(
              larguraMinima: verCusto ? 1100 : 860,
              child: Column(children: [
              CabecalhoTabela([
                celula(const Text('ID'), largura: 86),
                celula(const Text('LOTE'), largura: 56),
                celula(const Text('PRODUTO')),
                celula(const Text('QTD'), largura: 56, direita: true),
                celula(const Text('MÍN.'), largura: 56, direita: true),
                if (verCusto)
                  celula(
                    const Row(mainAxisSize: MainAxisSize.min, children: [CadeadoCusto(), SizedBox(width: 4), Text('COMPRA')]),
                    largura: 120,
                    direita: true,
                  ),
                celula(const Text('VENDA LOTE'), largura: 110, direita: true),
                celula(const Tooltip(message: 'Dias desde a compra do lote', child: Text('DIAS PARADO')), largura: 104, direita: true),
                if (verCusto) celula(const Text('SUGERIDO'), largura: 120, direita: true),
                celula(const Text('STATUS'), largura: 100, direita: true),
              ]),
              Expanded(
                child: linhas.isEmpty
                    ? const Center(child: Text('Nenhum produto. Dê entrada de mercadoria para começar.'))
                    : ListView.builder(
                        itemCount: linhas.length,
                        itemExtent: 38,
                        itemBuilder: (_, i) {
                          final (p, l) = linhas[i];
                          return InkWell(
                            onTap: () => abrirHistorico(context, inteiro(p['id'])),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Cores.linha))),
                              child: Row(children: [
                                celula(textoCelula(p['codigo'], negrito: true, monoFonte: true), largura: 86),
                                celula(
                                    textoCelula(l == null ? '—' : 'L${l['numero']}',
                                        negrito: true, monoFonte: true, cor: Cores.azulLote),
                                    largura: 56),
                                celula(textoCelula(_nomeComCor(p))),
                                celula(textoCelula(l?['quantidade'] ?? 0, monoFonte: true), largura: 56, direita: true),
                                celula(textoCelula(p['estoqueMinimo'], monoFonte: true, cor: Cores.texto2), largura: 56, direita: true),
                                if (verCusto)
                                  celula(
                                    textoCelula(l == null ? '—' : custoOuOculto(l['custoCentavos']),
                                        monoFonte: true, cor: l?['custoCentavos'] == null ? Cores.texto2 : null),
                                    largura: 120,
                                    direita: true,
                                  ),
                                celula(textoCelula(brl(l?['vendaCentavos']), monoFonte: true, negrito: true), largura: 110, direita: true),
                                celula(_diasParado(l), largura: 104, direita: true),
                                if (verCusto)
                                  celula(
                                      textoCelula(brl(l?['sugeridoCentavos']), monoFonte: true, cor: Cores.verde),
                                      largura: 120,
                                      direita: true),
                                celula(pillStatus('${p['status']}'), largura: 100, direita: true),
                              ]),
                            ),
                          );
                        },
                      ),
              ),
            ]),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          flex: 3,
          child: TabelaRolavel(
            larguraMinima: _hoje != null ? 940 : 620,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Painel(
                titulo: 'Reposição urgente',
                child: repor.isEmpty
                    ? const Text('Tudo acima do mínimo.', style: TextStyle(color: Cores.texto2))
                    : ListView(children: [
                        for (final p in repor)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(children: [
                              Text('${p['codigo']}', style: mono.copyWith(fontWeight: FontWeight.w600, fontSize: 13)),
                              const SizedBox(width: 10),
                              Expanded(child: Text('${p['nome']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                              Text(
                                'restam ${inteiro(p['quantidadeTotal'])}',
                                style: TextStyle(
                                  color: inteiro(p['quantidadeTotal']) == 0 ? Cores.vermelho : Cores.laranja,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ]),
                          ),
                      ]),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Painel(
                titulo: 'Movimentações em tempo real',
                child: ListView(children: [
                  for (final m in _movimentos)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(m, style: mono.copyWith(fontSize: 12, color: Cores.texto3)),
                    ),
                ]),
              ),
            ),
            if (_hoje != null) ...[
              const SizedBox(width: 14),
              Expanded(
                child: Painel(
                  titulo: 'Caixa de hoje',
                  child: ListView(children: [
                    _linhaValor('Vendas (${_hoje!['vendas']})', brl(_hoje!['vendidoCentavos']), negrito: true),
                    _linhaValor('Custo das mercadorias', brl(_hoje!['custoCentavos'])),
                    const Divider(height: 16),
                    _linhaValor('Lucro bruto', brl(_hoje!['lucroBrutoCentavos']), negrito: true, cor: Cores.verde),
                  ]),
                ),
              ),
            ],
          ]),
          ),
        ),
      ]),
    );
  }

  /// Dias desde a compra do lote (ou desde que entrou no sistema, se não tiver data de compra).
  /// Laranja a partir de 60 dias, vermelho a partir de 120.
  Widget _diasParado(Map<String, dynamic>? l) {
    if (l == null) return textoCelula('—', cor: Cores.texto2);
    final data = DateTime.tryParse('${l['dataCompra'] ?? l['criadoEm'] ?? ''}');
    if (data == null) return textoCelula('—', cor: Cores.texto2);
    final hoje = DateTime.now();
    final dias = DateTime(hoje.year, hoje.month, hoje.day).difference(DateTime(data.year, data.month, data.day)).inDays;
    final cor = dias >= 120 ? Cores.vermelho : (dias >= 60 ? Cores.laranja : Cores.texto);
    return Tooltip(
      message: 'Compra em ${dataCurta(l['dataCompra'] ?? l['criadoEm'])}',
      child: textoCelula(dias <= 0 ? 'hoje' : '$dias ${dias == 1 ? 'dia' : 'dias'}',
          monoFonte: true, cor: cor, negrito: dias >= 60),
    );
  }

  String _nomeComCor(Map<String, dynamic> p) {
    final cor = '${p['cor'] ?? ''}'.trim();
    return cor.isEmpty ? '${p['nome']}' : '${p['nome']} · $cor';
  }

  Widget _linhaValor(String rotulo, String valor, {bool negrito = false, Color? cor}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Expanded(child: Text(rotulo, style: TextStyle(fontSize: 13, color: negrito ? Cores.texto : Cores.texto2))),
          Text(valor, style: mono.copyWith(fontSize: 14, fontWeight: negrito ? FontWeight.w600 : FontWeight.w400, color: cor)),
        ]),
      );
}
