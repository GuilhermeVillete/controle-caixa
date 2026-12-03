import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../cadeado.dart';
import '../categorias.dart';
import '../sessao.dart';
import '../tempo_real.dart';
import '../util.dart';
import '../widgets.dart';
import 'historico.dart';

/// 2.1 Gerência: cadastrar, editar, desativar/excluir produtos e mexer nos lotes (preço, ajuste).
class GerenciaTela extends StatefulWidget {
  const GerenciaTela({super.key});
  @override
  State<GerenciaTela> createState() => _GerenciaTelaState();
}

class _GerenciaTelaState extends State<GerenciaTela> {
  List<Map<String, dynamic>> _produtos = [];
  int? _selecionado;
  var _busca = '';
  var _inativos = false;
  var _carregando = true;
  StreamSubscription? _sub;
  final _s = Sessao.eu;

  final _nome = TextEditingController();
  final _barras = TextEditingController();
  final _categoria = TextEditingController();
  final _cor = TextEditingController();
  final _minimo = TextEditingController();
  final _margem = TextEditingController();

  @override
  void initState() {
    super.initState();
    _carregar();
    _sub = TempoReal.eu.estoqueAlterado.listen((_) => _carregar(manterCampos: true));
    _s.cadeado.addListener(_aoMudarCadeado);
  }

  void _aoMudarCadeado() => _carregar(manterCampos: true);

  @override
  void dispose() {
    _s.cadeado.removeListener(_aoMudarCadeado);
    _sub?.cancel();
    super.dispose();
  }

  Map<String, dynamic>? get _produto =>
      _produtos.where((p) => inteiro(p['id']) == _selecionado).firstOrNull;

  Future<void> _carregar({bool manterCampos = false}) async {
    try {
      final r = listaDeMapas(await _s.api.get('/produtos', _inativos ? {'inativos': '1'} : null));
      if (!mounted) return;
      setState(() {
        _produtos = r;
        _carregando = false;
        if (_selecionado != null && _produto == null) _selecionado = null;
      });
      if (!manterCampos) _preencher();
    } catch (e) {
      if (!mounted) return;
      setState(() => _carregando = false);
      avisar(context, '$e', erro: true);
    }
  }

  void _selecionar(int id) {
    setState(() => _selecionado = id);
    _preencher();
  }

  void _preencher() {
    final p = _produto;
    _nome.text = '${p?['nome'] ?? ''}';
    _barras.text = '${p?['barras'] ?? ''}';
    _categoria.text = '${p?['categoria'] ?? ''}';
    _cor.text = '${p?['cor'] ?? ''}';
    _minimo.text = '${p?['estoqueMinimo'] ?? ''}';
    _margem.text = p == null ? '' : '${p['margemPadrao']}'.replaceAll('.', ',');
  }

  Future<void> _salvar() async {
    final p = _produto;
    if (p == null) return;
    final margem = double.tryParse(_margem.text.replaceAll(',', '.'));
    final ok = await executar(
      context,
      () => _s.api.patch('/produtos/${p['id']}', {
        'nome': _nome.text.trim(),
        'barras': _barras.text.trim().isEmpty ? null : _barras.text.trim(),
        'categoria': _categoria.text.trim().isEmpty ? null : _categoria.text.trim(),
        'cor': _cor.text.trim().isEmpty ? null : _cor.text.trim(),
        if (int.tryParse(_minimo.text) != null) 'estoqueMinimo': int.parse(_minimo.text),
        if (margem != null) 'margemPadrao': margem,
      }),
      sucesso: 'Produto salvo.',
    );
    if (ok != null) _carregar();
  }

  Future<void> _novo() async {
    final r = await pedirCampos(
      context,
      titulo: 'Novo produto',
      explicacao: 'O ID é gerado sozinho. A categoria (tag) você escolhe logo depois, no painel do produto. '
          'O estoque entra pela Entrada de mercadoria (cada entrada vira um lote).',
      campos: const [
        CampoDialogo('Nome'),
        CampoDialogo('Cor (opcional)'),
        CampoDialogo('Código de barras (opcional)'),
        CampoDialogo('Estoque mínimo', dica: '0', numerico: true),
      ],
      botao: 'Cadastrar',
    );
    if (r == null || !mounted) return;
    final criado = await executar(
      context,
      () => _s.api.post('/produtos', {
        'nome': r[0],
        if (r[1].isNotEmpty) 'cor': r[1],
        if (r[2].isNotEmpty) 'barras': r[2],
        'estoqueMinimo': int.tryParse(r[3]) ?? 0,
      }),
    );
    if (criado is Map && mounted) {
      avisar(context, 'Produto ${criado['codigo']} cadastrado.');
      _selecionado = inteiro(criado['id']);
      _carregar();
    }
  }

  Future<void> _alterarPreco(Map<String, dynamic> lote) async {
    final r = await pedirCampos(
      context,
      titulo: 'Alterar preço do ${lote['codigo']}',
      explicacao: 'Preço atual: ${brl(lote['vendaCentavos'])}. O preço antigo fica no histórico.',
      campos: [
        CampoDialogo('Novo preço de venda (R\$)', inicial: centavosParaCampo(lote['vendaCentavos']), moeda: true),
        const CampoDialogo('Motivo (obrigatório)', dica: 'Ex.: fornecedor reajustou'),
      ],
    );
    if (r == null || !mounted) return;
    final c = paraCentavos(r[0]);
    if (c == null || c <= 0) {
      avisar(context, 'Preço inválido.', erro: true);
      return;
    }
    final ok = await executar(context, () => _s.api.patch('/lotes/${lote['id']}/preco', {'vendaCentavos': c, 'motivo': r[1]}),
        sucesso: 'Preço alterado.');
    if (ok != null) _carregar(manterCampos: true);
  }

  Future<void> _ajustar(Map<String, dynamic> lote) async {
    final r = await pedirCampos(
      context,
      titulo: 'Ajustar quantidade do ${lote['codigo']}',
      explicacao: 'Use quando a contagem na prateleira não bate com o sistema. Hoje: ${lote['quantidade']} un.',
      campos: [
        CampoDialogo('Quantidade contada', inicial: '${lote['quantidade']}', numerico: true),
        const CampoDialogo('Motivo (obrigatório)', dica: 'Ex.: inventário, avaria'),
      ],
    );
    if (r == null || !mounted) return;
    final q = int.tryParse(r[0]);
    if (q == null || q < 0) {
      avisar(context, 'Quantidade inválida.', erro: true);
      return;
    }
    final ok = await executar(context, () => _s.api.post('/lotes/${lote['id']}/ajuste', {'quantidade': q, 'motivo': r[1]}),
        sucesso: 'Ajuste registrado no histórico.');
    if (ok != null) _carregar(manterCampos: true);
  }

  Future<void> _excluirLote(Map<String, dynamic> lote) async {
    if (!await confirmar(context, 'Excluir o lote ${lote['codigo']}?',
        'Use quando a entrada foi lançada errada. Só funciona se nenhuma unidade desse lote foi vendida. Fica registrado no histórico.',
        botao: 'Excluir lote', perigo: true)) {
      return;
    }
    if (!mounted) return;
    final ok = await executar(context, () => _s.api.delete('/lotes/${lote['id']}'), sucesso: 'Lote excluído.');
    if (ok != null) _carregar(manterCampos: true);
  }

  Future<void> _ativar(bool ativo) async {
    final p = _produto!;
    final ok = await executar(context, () => _s.api.post('/produtos/${p['id']}/${ativo ? 'reativar' : 'desativar'}'),
        sucesso: ativo ? 'Produto reativado.' : 'Produto desativado (some da venda, fica no histórico).');
    if (ok != null) _carregar();
  }

  Future<void> _excluir() async {
    final p = _produto!;
    if (!await confirmar(context, 'Excluir ${p['codigo']}?',
        'Só é possível excluir produto que nunca vendeu. Se já vendeu, use "Desativar".',
        botao: 'Excluir', perigo: true)) {
      return;
    }
    if (!mounted) return;
    final ok = await executar(context, () => _s.api.delete('/produtos/${p['id']}'), sucesso: 'Produto excluído.');
    if (ok != null) {
      _selecionado = null;
      _carregar();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_carregando) return const Carregando();
    final b = _busca.toLowerCase();
    final lista = _produtos
        .where((p) => b.isEmpty || '${p['nome']} ${p['cor'] ?? ''}'.toLowerCase().contains(b) || '${p['codigo']}'.contains(b))
        .toList();
    final largo = MediaQuery.sizeOf(context).width > 1100;

    final esquerda = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        FilledButton.icon(onPressed: _novo, icon: const Icon(Icons.add, size: 18), label: const Text('Novo produto')),
        SizedBox(
          width: 260,
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 18), hintText: 'Buscar'),
            onChanged: (t) => setState(() => _busca = t),
          ),
        ),
        FilterChip(
          label: const Text('Mostrar desativados'),
          selected: _inativos,
          onSelected: (v) {
            setState(() => _inativos = v);
            _carregar();
          },
        ),
      ]),
      const SizedBox(height: 12),
      Expanded(
        child: Painel(
          padding: EdgeInsets.zero,
          child: TabelaRolavel(
            larguraMinima: 430,
            child: Column(children: [
            CabecalhoTabela([
              celula(const Text('ID'), largura: 86),
              celula(const Text('PRODUTO')),
              celula(const Text('QTD'), largura: 56, direita: true),
              celula(const Text('VENDA ATUAL'), largura: 120, direita: true),
            ]),
            Expanded(
              child: ListView.builder(
                itemCount: lista.length,
                itemExtent: 42,
                itemBuilder: (_, i) {
                  final p = lista[i];
                  final sel = inteiro(p['id']) == _selecionado;
                  return InkWell(
                    onTap: () => _selecionar(inteiro(p['id'])),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: sel ? const Color(0xFFEEF6F2) : null,
                        border: const Border(bottom: BorderSide(color: Cores.linha)),
                      ),
                      child: Row(children: [
                        celula(textoCelula(p['codigo'], negrito: true, monoFonte: true), largura: 86),
                        celula(textoCelula(
                          '${p['nome']}${'${p['cor'] ?? ''}'.isEmpty ? '' : ' · ${p['cor']}'}',
                          cor: p['ativo'] == false ? Cores.texto2 : null,
                        )),
                        celula(textoCelula(p['quantidadeTotal'], monoFonte: true), largura: 56, direita: true),
                        celula(textoCelula(brl(p['precoAtualCentavos']), monoFonte: true), largura: 120, direita: true),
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
    ]);

    final direita = _produto == null
        ? const Painel(child: Center(child: Text('Escolha um produto na lista para editar.', style: TextStyle(color: Cores.texto2))))
        : _painelEdicao(_produto!);

    return Padding(
      padding: const EdgeInsets.all(20),
      child: largo
          ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: esquerda),
              const SizedBox(width: 20),
              SizedBox(width: (MediaQuery.sizeOf(context).width * 0.34).clamp(430.0, 560.0), child: direita),
            ])
          : _produto == null
              ? esquerda
              : Column(children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _selecionado = null),
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Voltar à lista'),
                    ),
                  ),
                  Expanded(child: direita),
                ]),
    );
  }

  Widget _painelEdicao(Map<String, dynamic> p) {
    final lotes = listaDeMapas(p['lotes']);
    final verCusto = _s.pode('ver_custo');
    Widget campo(TextEditingController c, String rotulo, {bool numero = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: c,
            decoration: InputDecoration(labelText: rotulo),
            inputFormatters: numero ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))] : null,
          ),
        );

    return Painel(
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text('${p['codigo']}', style: mono.copyWith(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(width: 10),
            if (p['ativo'] == false) const Pill('Desativado', fundo: Cores.cabecalho, cor: Cores.texto3),
            const Spacer(),
            TextButton.icon(
              onPressed: () => abrirHistorico(context, inteiro(p['id'])),
              icon: const Icon(Icons.history, size: 18),
              label: const Text('Histórico'),
            ),
          ]),
          const SizedBox(height: 12),
          campo(_nome, 'Nome'),
          Row(children: [
            Expanded(child: campo(_barras, 'Código de barras')),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SeletorCategoria(
                  valor: _categoria.text,
                  aoMudar: (v) => setState(() => _categoria.text = v ?? ''),
                ),
              ),
            ),
          ]),
          Row(children: [
            Expanded(child: campo(_cor, 'Cor')),
            const SizedBox(width: 12),
            Expanded(child: campo(_minimo, 'Estoque mínimo', numero: true)),
            const SizedBox(width: 12),
            Expanded(child: campo(_margem, 'Margem (%)', numero: true)),
          ]),
          FilledButton(onPressed: _salvar, child: const Text('Salvar dados')),
          const SizedBox(height: 18),
          Row(children: [
            const Expanded(child: Text('Lotes em estoque', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
            if (verCusto) ...[
              const CadeadoCusto(),
              const SizedBox(width: 4),
              ValueListenableBuilder<bool>(
                valueListenable: _s.cadeado,
                builder: (_, aberto, __) => Text(aberto ? 'custo visível' : 'custo oculto',
                    style: const TextStyle(fontSize: 12, color: Cores.texto2)),
              ),
            ],
          ]),
          const SizedBox(height: 4),
          const Text('Cada lote tem custo e preço próprios. A venda baixa sempre o mais antigo primeiro.',
              style: TextStyle(fontSize: 12, color: Cores.texto2)),
          const SizedBox(height: 10),
          if (lotes.isEmpty)
            const Text('Sem estoque. Dê entrada de mercadoria para criar um lote.', style: TextStyle(color: Cores.texto2))
          else
            Container(
              decoration: BoxDecoration(border: Border.all(color: Cores.borda), borderRadius: BorderRadius.circular(8)),
              child: Column(children: [
                CabecalhoTabela([
                  celula(const Text('LOTE'), largura: 44),
                  celula(const Text('QTD'), largura: 40, direita: true),
                  if (verCusto) celula(const Text('CUSTO'), direita: true),
                  if (verCusto) celula(const Text('SUG.'), direita: true),
                  celula(const Text('VENDA'), direita: true),
                  const SizedBox(width: 124),
                ]),
                for (final l in lotes)
                  Container(
                    height: 44,
                    padding: const EdgeInsets.only(left: 14),
                    decoration: const BoxDecoration(border: Border(top: BorderSide(color: Cores.linha))),
                    child: Row(children: [
                      celula(textoCelula('L${l['numero']}', negrito: true, monoFonte: true, cor: Cores.azulLote), largura: 44),
                      celula(textoCelula(l['quantidade'], monoFonte: true), largura: 40, direita: true),
                      if (verCusto) celula(textoCelula(custoOuOculto(l['custoCentavos'], semRs: true), monoFonte: true), direita: true),
                      if (verCusto)
                        celula(
                          textoCelula(centavosParaCampo(l['sugeridoCentavos']), monoFonte: true, cor: Cores.verde),
                          direita: true,
                        ),
                      celula(textoCelula(centavosParaCampo(l['vendaCentavos']), monoFonte: true, negrito: true), direita: true),
                      SizedBox(
                        width: 124,
                        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          if (_s.pode('alterar_preco'))
                            IconButton(
                              tooltip: 'Alterar preço de venda',
                              iconSize: 18,
                              visualDensity: const VisualDensity(horizontal: -4, vertical: -2),
                              onPressed: () => _alterarPreco(l),
                              icon: const Icon(Icons.sell_outlined),
                            ),
                          IconButton(
                            tooltip: 'Ajustar quantidade (inventário)',
                            iconSize: 18,
                            visualDensity: const VisualDensity(horizontal: -4, vertical: -2),
                            onPressed: () => _ajustar(l),
                            icon: const Icon(Icons.inventory_outlined),
                          ),
                          if (_s.pode('excluir_produto'))
                            IconButton(
                              tooltip: 'Excluir lote lançado errado',
                              iconSize: 18,
                              visualDensity: const VisualDensity(horizontal: -4, vertical: -2),
                              color: Cores.vermelho,
                              onPressed: () => _excluirLote(l),
                              icon: const Icon(Icons.delete_outline),
                            ),
                        ]),
                      ),
                    ]),
                  ),
              ]),
            ),
          const SizedBox(height: 18),
          Wrap(spacing: 10, runSpacing: 10, children: [
            OutlinedButton(
              onPressed: () => _ativar(p['ativo'] == false),
              child: Text(p['ativo'] == false ? 'Reativar' : 'Desativar'),
            ),
            if (_s.pode('excluir_produto'))
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Cores.vermelho, side: const BorderSide(color: Color(0xFFE5B4AE))),
                onPressed: _excluir,
                child: const Text('Excluir'),
              ),
          ]),
          const SizedBox(height: 8),
          const Text('Produto que já vendeu não é apagado: fica desativado, para não quebrar relatórios.',
              style: TextStyle(fontSize: 12, color: Cores.texto2)),
        ]),
      ),
    );
  }
}
