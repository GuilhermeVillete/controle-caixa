import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../api.dart';
import '../sessao.dart';
import '../tempo_real.dart';
import '../util.dart';
import '../widgets.dart';

/// Tela 3: caixa do vendedor. Abre o caixa, vende (sempre do lote mais antigo), sangria e fechamento.
class VendasTela extends StatefulWidget {
  const VendasTela({super.key});
  @override
  State<VendasTela> createState() => _VendasTelaState();
}

class _VendasTelaState extends State<VendasTela> {
  final _s = Sessao.eu;
  Map<String, dynamic>? _caixa;
  var _carregando = true;
  List<Map<String, dynamic>> _produtos = [];
  final _busca = TextEditingController();
  final _focoBusca = FocusNode();
  final _desconto = TextEditingController();
  final _recebido = TextEditingController();

  /// produtoId -> quantidade (na ordem em que entrou no carrinho)
  final _carrinho = <int, int>{};
  var _forma = 'pix';
  var _clienteUuid = const Uuid().v4();
  var _enviando = false;
  StreamSubscription? _sub;

  // Abrir caixa
  final _nomeCaixa = TextEditingController();
  final _troco = TextEditingController(text: '0,00');

  @override
  void initState() {
    super.initState();
    _nomeCaixa.text = _s.caixaPadrao;
    _carregarTudo();
    _sub = TempoReal.eu.estoqueAlterado.listen((_) => _carregarProdutos());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _focoBusca.dispose();
    super.dispose();
  }

  Future<void> _carregarTudo() async {
    await Future.wait([_carregarCaixa(), _carregarProdutos()]);
    if (mounted) setState(() => _carregando = false);
  }

  Future<void> _carregarCaixa() async {
    try {
      final r = await _s.api.get('/caixa/atual');
      if (mounted) setState(() => _caixa = r == null ? null : Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (mounted) avisar(context, '$e', erro: true);
    }
  }

  Future<void> _carregarProdutos() async {
    try {
      final r = listaDeMapas(await _s.api.get('/produtos'));
      if (mounted) setState(() => _produtos = r);
    } catch (e) {
      if (mounted) avisar(context, '$e', erro: true);
    }
  }

  Map<String, dynamic>? _produto(int id) => _produtos.where((p) => inteiro(p['id']) == id).firstOrNull;

  int _disponivel(Map<String, dynamic> p) => inteiro(p['quantidadeTotal']) - (_carrinho[inteiro(p['id'])] ?? 0);

  /// Quanto custa levar [qtd] unidades: anda pelos lotes do mais antigo para o mais novo.
  (int, String) _precoFifo(Map<String, dynamic> p, int qtd) {
    var resta = qtd;
    var total = 0;
    final partes = <String>[];
    for (final l in listaDeMapas(p['lotes'])) {
      if (resta == 0) break;
      final tira = resta < inteiro(l['quantidade']) ? resta : inteiro(l['quantidade']);
      if (tira <= 0) continue;
      total += tira * inteiro(l['vendaCentavos']);
      partes.add('$tira× L${l['numero']} ${centavosParaCampo(l['vendaCentavos'])}');
      resta -= tira;
    }
    return (total, partes.join(' + '));
  }

  int get _subtotal {
    var s = 0;
    _carrinho.forEach((id, q) {
      final p = _produto(id);
      if (p != null) s += _precoFifo(p, q).$1;
    });
    return s;
  }

  void _mudouCarrinho() => _clienteUuid = const Uuid().v4();

  void _adicionar(Map<String, dynamic> p, [void Function(VoidCallback)? atualizar]) {
    if (_disponivel(p) <= 0) {
      avisar(context, 'Sem estoque de ${p['nome']}.', erro: true);
      return;
    }
    (atualizar ?? setState)(() {
      _carrinho[inteiro(p['id'])] = (_carrinho[inteiro(p['id'])] ?? 0) + 1;
      _mudouCarrinho();
    });
  }

  void _buscarEnter(String texto) {
    final t = texto.trim().toLowerCase();
    if (t.isEmpty) return;
    final exato = _produtos.where((p) =>
        '${p['barras'] ?? ''}'.toLowerCase() == t || '${p['codigo']}' == t.padLeft(6, '0') || '${p['id']}' == t);
    final lista = exato.isNotEmpty ? exato.toList() : _filtrados;
    if (lista.length == 1) {
      _adicionar(lista.first);
      _busca.clear();
      setState(() {});
    }
    _focoBusca.requestFocus();
  }

  List<Map<String, dynamic>> get _filtrados {
    final b = _busca.text.trim().toLowerCase();
    if (b.isEmpty) return _produtos;
    return _produtos
        .where((p) => '${p['codigo']} ${p['nome']} ${p['cor'] ?? ''} ${p['barras'] ?? ''}'.toLowerCase().contains(b))
        .toList();
  }

  // ---------- Ações de caixa ----------

  Future<void> _abrirCaixa() async {
    final troco = paraCentavos(_troco.text) ?? 0;
    final r = await executar(
      context,
      () => _s.api.post('/caixa/abrir', {'caixa': _nomeCaixa.text.trim(), 'trocoInicialCentavos': troco}),
      sucesso: '${_nomeCaixa.text.trim()} aberto.',
    );
    if (r is Map && mounted) {
      await _s.lembrarCaixa(_nomeCaixa.text.trim());
      setState(() => _caixa = Map<String, dynamic>.from(r));
    }
  }

  Future<void> _movimento(String tipo) async {
    final r = await pedirCampos(
      context,
      titulo: tipo == 'sangria' ? 'Sangria (tirar dinheiro da gaveta)' : 'Suprimento (colocar troco)',
      campos: const [CampoDialogo('Valor (R\$)', moeda: true), CampoDialogo('Motivo (obrigatório)')],
    );
    if (r == null || !mounted) return;
    final v = paraCentavos(r[0]);
    if (v == null || v <= 0) {
      avisar(context, 'Valor inválido.', erro: true);
      return;
    }
    final res = await executar(context,
        () => _s.api.post('/caixa/movimento', {'tipo': tipo, 'valorCentavos': v, 'motivo': r[1]}),
        sucesso: '${tipo == 'sangria' ? 'Sangria' : 'Suprimento'} de ${brl(v)} registrado.');
    if (res is Map && mounted) setState(() => _caixa = Map<String, dynamic>.from(res));
  }

  Future<void> _fecharCaixa() async {
    if (_carrinho.isNotEmpty) {
      avisar(context, 'Finalize ou limpe a venda aberta antes de fechar o caixa.', erro: true);
      return;
    }
    final r = await pedirCampos(
      context,
      titulo: 'Fechar ${_caixa?['caixa'] ?? 'caixa'}',
      explicacao: 'Conte o dinheiro da gaveta e informe o total. O sistema mostra se sobrou ou faltou.',
      campos: const [CampoDialogo('Dinheiro contado na gaveta (R\$)', moeda: true)],
      botao: 'Fechar caixa',
    );
    if (r == null || !mounted) return;
    final contado = paraCentavos(r[0]);
    if (contado == null) {
      avisar(context, 'Valor inválido.', erro: true);
      return;
    }
    final res = await executar(context, () => _s.api.post('/caixa/fechar', {'contadoCentavos': contado}));
    if (res is! Map || !mounted) return;
    final f = Map<String, dynamic>.from(res);
    final dif = inteiro(f['diferencaCentavos']);
    final porForma = Map<String, dynamic>.from((f['porForma'] as Map?) ?? const {});
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${f['caixa']} fechado'),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in rotulosPagamento.entries)
              _linha('${e.value} (${(porForma[e.key] as Map?)?['vendas'] ?? 0})', brl((porForma[e.key] as Map?)?['totalCentavos'] ?? 0)),
            const Divider(height: 20),
            _linha('Troco inicial', brl(f['trocoInicialCentavos'])),
            _linha('Suprimentos', brl(f['suprimentosCentavos'])),
            _linha('Sangrias', brl(f['sangriasCentavos'])),
            _linha('Dinheiro esperado', brl(f['dinheiroEsperadoCentavos']), negrito: true),
            _linha('Dinheiro contado', brl(f['contadoCentavos']), negrito: true),
            const Divider(height: 20),
            _linha(dif == 0 ? 'Sem diferença' : (dif > 0 ? 'Sobrou' : 'Faltou'), brl(dif.abs()),
                negrito: true, cor: dif == 0 ? Cores.verde : (dif > 0 ? Cores.azulLote : Cores.vermelho)),
          ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Ok'))],
      ),
    );
    if (mounted) setState(() => _caixa = null);
  }

  Future<void> _ultimasVendas() async {
    final hoje = DateTime.now();
    final d = '${hoje.year}-${hoje.month.toString().padLeft(2, '0')}-${hoje.day.toString().padLeft(2, '0')}';
    final r = await executar(context, () => _s.api.get('/vendas', {'de': d, 'ate': d}));
    if (r == null || !mounted) return;
    final vendas = listaDeMapas(r);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Vendas de hoje'),
        content: SizedBox(
          width: 560,
          height: 420,
          child: vendas.isEmpty
              ? const Center(child: Text('Nenhuma venda hoje.'))
              : ListView.separated(
                  itemCount: vendas.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (_, i) {
                    final v = vendas[i];
                    final cancelada = v['status'] == 'cancelada';
                    return ListTile(
                      dense: true,
                      title: Text('#${v['id']} · ${brl(v['total_centavos'])} · ${rotulosPagamento[v['forma_pagamento']] ?? ''}',
                          style: TextStyle(decoration: cancelada ? TextDecoration.lineThrough : null)),
                      subtitle: Text('${hora(v['criado_em'])} · ${v['vendedor']} · ${v['dispositivo'] ?? ''}'),
                      trailing: cancelada
                          ? const Pill('Cancelada', fundo: Cores.vermelhoClaro, cor: Cores.vermelho)
                          : _s.pode('cancelar_venda')
                              ? TextButton(
                                  style: TextButton.styleFrom(foregroundColor: Cores.vermelho),
                                  onPressed: () async {
                                    Navigator.pop(c);
                                    await _cancelarVenda(v);
                                  },
                                  child: const Text('Cancelar'),
                                )
                              : null,
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
      ),
    );
  }

  Future<void> _cancelarVenda(Map<String, dynamic> v) async {
    final r = await pedirCampos(
      context,
      titulo: 'Cancelar venda #${v['id']} (${brl(v['total_centavos'])})',
      explicacao: 'As unidades voltam para os mesmos lotes de onde saíram.',
      campos: const [CampoDialogo('Motivo (obrigatório)')],
      botao: 'Cancelar venda',
    );
    if (r == null || !mounted) return;
    await executar(context, () => _s.api.post('/vendas/${v['id']}/cancelar', {'motivo': r[0]}), sucesso: 'Venda cancelada.');
    _carregarCaixa();
  }

  // ---------- Finalizar ----------

  Future<void> _finalizar([void Function(VoidCallback)? atualizar]) async {
    if (_carrinho.isEmpty || _enviando) return;
    final desconto = paraCentavos(_desconto.text) ?? 0;
    final total = _subtotal - desconto;
    if (total < 0) {
      avisar(context, 'Desconto maior que a venda.', erro: true);
      return;
    }
    (atualizar ?? setState)(() => _enviando = true);
    try {
      final r = Map<String, dynamic>.from(await _s.api.post('/vendas', {
        'clienteUuid': _clienteUuid,
        'itens': [for (final e in _carrinho.entries) {'produtoId': e.key, 'quantidade': e.value}],
        'descontoCentavos': desconto,
        'formaPagamento': _forma,
        'dispositivo': _s.nomeAparelho,
      }) as Map);
      if (!mounted) return;
      final recebido = paraCentavos(_recebido.text);
      final troco = _forma == 'dinheiro' && recebido != null ? recebido - inteiro(r['totalCentavos']) : null;
      if (atualizar != null) Navigator.of(context).maybePop();
      setState(() {
        _carrinho.clear();
        _desconto.clear();
        _recebido.clear();
        _clienteUuid = const Uuid().v4();
      });
      avisar(
        context,
        '${r['repetida'] == true ? 'Esta venda já tinha sido registrada: ' : ''}Venda #${r['id']} · ${brl(r['totalCentavos'])}'
        '${troco != null && troco > 0 ? ' · troco ${brl(troco)}' : ''}',
      );
      _carregarCaixa();
      _carregarProdutos();
    } on ApiErro catch (e) {
      if (!mounted) return;
      if (e.codigo == 'ESTOQUE_INSUFICIENTE' && e.detalhes is List) {
        final faltas = listaDeMapas(e.detalhes).map((f) => '${f['codigo']} ${f['nome']}: pediu ${f['pedido']}, tem ${f['disponivel']}').join('\n');
        avisar(context, 'Estoque insuficiente (outro aparelho pode ter vendido):\n$faltas', erro: true);
        _carregarProdutos();
      } else {
        avisar(context, e.mensagem, erro: true);
        if (e.codigo == 'CAIXA_FECHADO') _carregarCaixa();
      }
    } finally {
      if (mounted) {
        setState(() => _enviando = false);
        if (atualizar != null) {
          try {
            atualizar(() {});
          } catch (_) {}
        }
      }
    }
  }

  // ---------- Telas ----------

  @override
  Widget build(BuildContext context) {
    if (_carregando) return const Carregando();
    if (_caixa == null) return _telaAbrirCaixa();
    final largo = MediaQuery.sizeOf(context).width >= 1000;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f12): () => _finalizar(),
        const SingleActivator(LogicalKeyboardKey.f2): () => _focoBusca.requestFocus(),
      },
      child: Focus(
        autofocus: true,
        child: Column(children: [
          _faixaCaixa(),
          Expanded(
            child: largo
                ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: _catalogo()),
                    Container(
                      width: 420,
                      decoration: const BoxDecoration(color: Colors.white, border: Border(left: BorderSide(color: Cores.borda))),
                      child: _carrinhoWidget(setState),
                    ),
                  ])
                : Column(children: [
                    Expanded(child: _catalogo()),
                    _barraCarrinhoCelular(),
                  ]),
          ),
        ]),
      ),
    );
  }

  Widget _telaAbrirCaixa() {
    if (!_s.pode('abrir_caixa')) {
      return const Center(child: Text('Seu perfil não pode abrir caixa. Fale com o gerente.'));
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 380,
          child: Painel(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.point_of_sale, size: 40, color: Cores.verde),
              const SizedBox(height: 12),
              const Text('Abrir caixa', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text('Informe o troco que está na gaveta agora.', textAlign: TextAlign.center, style: TextStyle(color: Cores.texto2)),
              const SizedBox(height: 18),
              TextField(controller: _nomeCaixa, decoration: const InputDecoration(labelText: 'Nome do caixa', hintText: 'Caixa 1')),
              const SizedBox(height: 12),
              TextField(
                controller: _troco,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [MoedaFormatter()],
                textAlign: TextAlign.right,
                decoration: const InputDecoration(labelText: 'Troco inicial (R\$)'),
                onSubmitted: (_) => _abrirCaixa(),
              ),
              const SizedBox(height: 18),
              FilledButton(onPressed: _abrirCaixa, child: const Text('Abrir caixa')),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _faixaCaixa() {
    final c = _caixa!;
    final porForma = Map<String, dynamic>.from((c['porForma'] as Map?) ?? const {});
    final vendido = porForma.values.fold<int>(0, (s, v) => s + inteiro((v as Map)['totalCentavos']));
    final qtd = porForma.values.fold<int>(0, (s, v) => s + inteiro((v as Map)['vendas']));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Cores.borda))),
      child: Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('${c['caixa']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        Text('aberto ${dataHora(c['abertoEm'])} · troco ${brl(c['trocoInicialCentavos'])} · $qtd venda(s) · ${brl(vendido)}',
            style: const TextStyle(color: Cores.texto2, fontSize: 13)),
        TextButton.icon(onPressed: _ultimasVendas, icon: const Icon(Icons.receipt_long, size: 18), label: const Text('Vendas de hoje')),
        if (_s.pode('sangria'))
          PopupMenuButton<String>(
            tooltip: 'Sangria / suprimento',
            onSelected: _movimento,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'sangria', child: Text('Sangria (tirar dinheiro)')),
              PopupMenuItem(value: 'suprimento', child: Text('Suprimento (colocar troco)')),
            ],
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.swap_vert, size: 18, color: Cores.verde),
                SizedBox(width: 6),
                Text('Sangria / suprimento', style: TextStyle(color: Cores.verde, fontWeight: FontWeight.w500)),
              ]),
            ),
          ),
        OutlinedButton(onPressed: _fecharCaixa, child: const Text('Fechar caixa')),
      ]),
    );
  }

  Widget _catalogo() {
    final lista = _filtrados;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _busca,
          focusNode: _focoBusca,
          autofocus: true,
          style: const TextStyle(fontSize: 17),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.qr_code_scanner, color: Cores.verde),
            hintText: 'Bipe o código de barras ou digite ID / nome  (F2)',
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: _buscarEnter,
        ),
        const SizedBox(height: 14),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisExtent: 124,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: lista.length,
            itemBuilder: (_, i) {
              final p = lista[i];
              final disp = _disponivel(p);
              final sem = disp <= 0;
              return Opacity(
                opacity: sem ? 0.5 : 1,
                child: Material(
                  color: sem ? Cores.cabecalho : Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Cores.borda)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: sem ? null : () => _adicionar(p),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${p['codigo']}', style: mono.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: Cores.texto2)),
                        const SizedBox(height: 4),
                        Text('${p['nome']}${'${p['cor'] ?? ''}'.isEmpty ? '' : ' · ${p['cor']}'}',
                            maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        const Spacer(),
                        Row(children: [
                          Expanded(
                            child: Text(brl(p['precoAtualCentavos']), style: mono.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                          ),
                          Text(
                            sem ? 'Sem estoque' : (disp <= 3 ? 'Últimas $disp' : '$disp em estoque'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: sem ? Cores.vermelho : (disp <= 3 ? Cores.laranja : Cores.texto2),
                            ),
                          ),
                        ]),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        const Text('O preço mostrado é o do lote mais antigo, que é o que sai primeiro.',
            style: TextStyle(fontSize: 12, color: Cores.texto2)),
      ]),
    );
  }

  Widget _barraCarrinhoCelular() {
    final qtd = _carrinho.values.fold<int>(0, (s, q) => s + q);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: FilledButton(
            onPressed: qtd == 0
                ? null
                : () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (c) => SizedBox(
                        height: MediaQuery.sizeOf(c).height * 0.85,
                        child: StatefulBuilder(
                          builder: (_, atualizarFolha) => _carrinhoWidget((fn) {
                            setState(fn);
                            atualizarFolha(() {});
                          }),
                        ),
                      ),
                    ),
            child: Row(children: [
              Text('$qtd itens'),
              const Spacer(),
              const Text('Ver carrinho', style: TextStyle(fontSize: 16)),
              const Spacer(),
              Text(brl(_subtotal), style: mono.copyWith(fontSize: 16, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _carrinhoWidget(void Function(VoidCallback) atualizar) {
    final desconto = paraCentavos(_desconto.text) ?? 0;
    final subtotal = _subtotal;
    final total = subtotal - desconto;
    final maxDesc = (subtotal * _s.descontoMax / 100).floor();
    final recebido = paraCentavos(_recebido.text);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Text('Venda atual', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
          const Spacer(),
          if (_carrinho.isNotEmpty)
            TextButton(
              onPressed: () => atualizar(() {
                _carrinho.clear();
                _mudouCarrinho();
              }),
              child: const Text('Limpar'),
            ),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: _carrinho.isEmpty
              ? const Center(child: Text('Toque num produto ou bipe o código.', style: TextStyle(color: Cores.texto2)))
              : ListView(children: [
                  for (final e in _carrinho.entries.toList())
                    Builder(builder: (_) {
                      final p = _produto(e.key);
                      if (p == null) return const SizedBox();
                      final (linha, detalhe) = _precoFifo(p, e.value);
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Cores.linha))),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${p['nome']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text('${p['codigo']} · $detalhe', style: mono.copyWith(fontSize: 11, color: Cores.texto2)),
                            ]),
                          ),
                          Container(
                            decoration: BoxDecoration(border: Border.all(color: Cores.bordaCampo), borderRadius: BorderRadius.circular(8)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Diminuir',
                                icon: const Icon(Icons.remove, size: 18),
                                onPressed: () => atualizar(() {
                                  if (e.value <= 1) {
                                    _carrinho.remove(e.key);
                                  } else {
                                    _carrinho[e.key] = e.value - 1;
                                  }
                                  _mudouCarrinho();
                                }),
                              ),
                              SizedBox(width: 26, child: Text('${e.value}', textAlign: TextAlign.center, style: mono)),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Aumentar',
                                icon: const Icon(Icons.add, size: 18),
                                onPressed: () => _adicionar(p, atualizar),
                              ),
                            ]),
                          ),
                          SizedBox(
                            width: 96,
                            child: Text(brl(linha), textAlign: TextAlign.right, style: mono.copyWith(fontWeight: FontWeight.w600)),
                          ),
                        ]),
                      );
                    }),
                ]),
        ),
        const SizedBox(height: 10),
        _linha('Subtotal', brl(subtotal)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Text('Desconto (máx. ${_s.descontoMax}% = ${brl(maxDesc)})', style: const TextStyle(color: Cores.texto2, fontSize: 13)),
          ),
          SizedBox(
            width: 120,
            child: TextField(
              controller: _desconto,
              textAlign: TextAlign.right,
              style: mono,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [MoedaFormatter()],
              decoration: const InputDecoration(hintText: '0,00'),
              onChanged: (_) => atualizar(() {}),
            ),
          ),
        ]),
        const Divider(height: 22),
        Row(children: [
          const Text('Total', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const Spacer(),
          Text(brl(total), style: mono.copyWith(fontSize: 28, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: [for (final e in rotulosPagamento.entries) ButtonSegment(value: e.key, label: Text(e.value))],
          selected: {_forma},
          showSelectedIcon: false,
          onSelectionChanged: (s) => atualizar(() => _forma = s.first),
        ),
        if (_forma == 'dinheiro') ...[
          const SizedBox(height: 10),
          Row(children: [
            const Expanded(child: Text('Valor recebido', style: TextStyle(color: Cores.texto2, fontSize: 13))),
            SizedBox(
              width: 120,
              child: TextField(
                controller: _recebido,
                textAlign: TextAlign.right,
                style: mono,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [MoedaFormatter()],
                decoration: const InputDecoration(hintText: '0,00'),
                onChanged: (_) => atualizar(() {}),
              ),
            ),
          ]),
          if (recebido != null && recebido >= total)
            Padding(padding: const EdgeInsets.only(top: 6), child: _linha('Troco', brl(recebido - total), negrito: true, cor: Cores.verde)),
        ],
        const SizedBox(height: 14),
        SizedBox(
          height: 56,
          child: FilledButton(
            onPressed: _carrinho.isEmpty || _enviando ? null : () => _finalizar(atualizar == setState ? null : atualizar),
            child: _enviando
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Finalizar venda · F12', style: TextStyle(fontSize: 17)),
          ),
        ),
      ]),
    );
  }

  Widget _linha(String rotulo, String valor, {bool negrito = false, Color? cor}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(rotulo, style: TextStyle(fontSize: 14, fontWeight: negrito ? FontWeight.w600 : FontWeight.w400))),
          Text(valor, style: mono.copyWith(fontSize: 14, fontWeight: negrito ? FontWeight.w600 : FontWeight.w400, color: cor)),
        ]),
      );
}
