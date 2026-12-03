import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../categorias.dart';
import '../sessao.dart';
import '../util.dart';
import '../widgets.dart';

/// 2.3 Entrada de mercadoria: importar o XML da NF-e ou lançar à mão. Cada item vira um lote novo.
class EntradaTela extends StatefulWidget {
  const EntradaTela({super.key});
  @override
  State<EntradaTela> createState() => _EntradaTelaState();
}

class _EntradaTelaState extends State<EntradaTela> {
  final _s = Sessao.eu;
  List<Map<String, dynamic>> _produtos = [];

  // XML
  Map<String, dynamic>? _nota;
  List<Map<String, dynamic>> _itens = [];
  var _enviando = false;

  // Manual
  var _produtoNovo = false;
  Map<String, dynamic>? _produtoManual;
  var _chaveAutocomplete = 0;
  final _nomeNovo = TextEditingController();
  final _corNova = TextEditingController();
  final _barrasNovo = TextEditingController();
  final _categoriaNova = TextEditingController();
  final _minimoNovo = TextEditingController();
  final _qtd = TextEditingController();
  final _custo = TextEditingController();
  final _venda = TextEditingController();
  final _fornecedor = TextEditingController();
  var _dataCompra = DateTime.now();
  var _lancando = false;

  @override
  void initState() {
    super.initState();
    _carregarProdutos();
  }

  Future<void> _carregarProdutos() async {
    final r = await executar(context, () => _s.api.get('/produtos'));
    if (r != null && mounted) setState(() => _produtos = listaDeMapas(r));
  }

  // ---------- XML ----------

  Future<void> _escolherXml() async {
    final arquivo = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'NF-e (XML)', extensions: ['xml', 'XML'], mimeTypes: ['text/xml', 'application/xml']),
    ]);
    if (arquivo == null || !mounted) return;
    final xml = await arquivo.readAsString();
    if (!mounted) return;
    final r = await executar(context, () => _s.api.postTexto('/entradas/ler-xml', xml, 'application/xml'));
    if (r is! Map || !mounted) return;
    setState(() {
      _nota = Map<String, dynamic>.from(r);
      _itens = listaDeMapas(r['itens']).map((i) => {...i, 'vinculo': i['produtoId'] ?? -1}).toList();
    });
    if (r['jaImportada'] == true) avisar(context, 'Atenção: esta nota já foi lançada antes.', erro: true);
  }

  Future<void> _confirmarXml() async {
    final nota = _nota!;
    if (_itens.any((i) => inteiro(i['quantidade']) <= 0)) {
      avisar(context, 'Algum item está com quantidade zero. Confira a nota.', erro: true);
      return;
    }
    final novos = _itens.where((i) => i['vinculo'] == -1).length;
    if (novos > 0 &&
        !await confirmar(context, 'Criar $novos produto(s) novo(s)?',
            'Itens sem vínculo vão virar produtos novos com o nome da nota. Se algum já existe, escolha ele na lista antes.',
            botao: 'Criar e lançar')) {
      return;
    }
    final fornecedor = Map<String, dynamic>.from((nota['fornecedor'] as Map?) ?? const {});
    final corpo = {
      'tipo': 'xml',
      if (fornecedor['nome'] != null) 'fornecedorNome': fornecedor['nome'],
      if (fornecedor['cnpj'] != null) 'fornecedorCnpj': fornecedor['cnpj'],
      if ('${nota['numero'] ?? ''}'.isNotEmpty) 'nfNumero': '${nota['numero']}',
      if ('${nota['serie'] ?? ''}'.isNotEmpty) 'nfSerie': '${nota['serie']}',
      if (nota['chave'] != null) 'nfChave': nota['chave'],
      if ('${nota['emissao'] ?? ''}'.length >= 10) 'dataCompra': '${nota['emissao']}'.substring(0, 10),
      'itens': [
        for (final i in _itens)
          {
            if (i['vinculo'] != -1) 'produtoId': i['vinculo'] else 'novoProduto': {'nome': i['descricao'], if (i['ean'] != null) 'barras': i['ean']},
            'quantidade': inteiro(i['quantidade']),
            'custoCentavos': inteiro(i['custoCentavos']),
            if ('${i['codigoFornecedor'] ?? ''}'.isNotEmpty) 'codigoFornecedor': i['codigoFornecedor'],
          }
      ],
    };
    setState(() => _enviando = true);
    final r = await executar(context, () => _s.api.post('/entradas', corpo));
    if (!mounted) return;
    setState(() => _enviando = false);
    if (r is Map) {
      final lotes = listaDeMapas(r['lotesCriados']).map((l) => l['codigo']).join(', ');
      avisar(context, 'Entrada lançada: $lotes');
      setState(() {
        _nota = null;
        _itens = [];
      });
      _carregarProdutos();
    }
  }

  // ---------- Manual ----------

  int? get _sugeridoManual {
    final c = paraCentavos(_custo.text);
    if (c == null) return null;
    final margem = _produtoNovo ? 20 : ((_produtoManual?['margemPadrao'] as num?) ?? 20);
    return (c * (1 + margem / 100)).round();
  }

  Future<void> _escolherData() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _dataCompra,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: 'Data da compra',
      locale: const Locale('pt', 'BR'),
      cancelText: 'Cancelar',
      confirmText: 'Ok',
    );
    if (d != null) setState(() => _dataCompra = d);
  }

  Future<void> _lancarManual() async {
    final q = int.tryParse(_qtd.text);
    final c = paraCentavos(_custo.text);
    final v = paraCentavos(_venda.text);
    final problema = !_produtoNovo && _produtoManual == null
        ? 'Escolha o produto pelo ID ou nome.'
        : _produtoNovo && _nomeNovo.text.trim().length < 2
            ? 'Informe o nome do produto novo.'
            : (q == null || q <= 0)
                ? 'Informe a quantidade.'
                : (c == null || c <= 0)
                    ? 'Informe o custo de compra.'
                    : null;
    if (problema != null) {
      avisar(context, problema, erro: true);
      return;
    }
    final quantidade = q!;
    final custo = c!;
    final item = <String, dynamic>{
      if (_produtoNovo)
        'novoProduto': {
          'nome': _nomeNovo.text.trim(),
          if (_corNova.text.trim().isNotEmpty) 'cor': _corNova.text.trim(),
          if (_barrasNovo.text.trim().isNotEmpty) 'barras': _barrasNovo.text.trim(),
          if (_categoriaNova.text.trim().isNotEmpty) 'categoria': _categoriaNova.text.trim(),
          'estoqueMinimo': int.tryParse(_minimoNovo.text) ?? 0,
        }
      else
        'produtoId': _produtoManual!['id'],
      'quantidade': quantidade,
      'custoCentavos': custo,
      if (v != null && v > 0) 'vendaCentavos': v,
    };
    setState(() => _lancando = true);
    final r = await executar(
      context,
      () => _s.api.post('/entradas', {
        'tipo': 'manual',
        if (_fornecedor.text.trim().isNotEmpty) 'fornecedorNome': _fornecedor.text.trim(),
        'dataCompra': dataIso(_dataCompra),
        'itens': [item],
      }),
    );
    if (!mounted) return;
    setState(() => _lancando = false);
    if (r is Map) {
      final l = listaDeMapas(r['lotesCriados']).first;
      avisar(context, '${_produtoNovo ? 'Produto ${idProduto(l['produtoId'])} cadastrado. ' : ''}'
          'Lote ${l['codigo']}: $quantidade un, venda ${brl(l['vendaCentavos'])}.');
      setState(() {
        _produtoManual = null;
        _chaveAutocomplete++;
        for (final ctrl in [_nomeNovo, _corNova, _barrasNovo, _categoriaNova, _qtd, _custo, _venda]) {
          ctrl.clear();
        }
        _minimoNovo.clear();
      });
      _carregarProdutos();
    }
  }

  @override
  Widget build(BuildContext context) {
    final largo = MediaQuery.sizeOf(context).width > 1250;
    final xml = _painelXml();
    final manual = _painelManual();
    return Padding(
      padding: const EdgeInsets.all(20),
      child: largo
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: xml),
              const SizedBox(width: 20),
              SizedBox(width: 420, child: SingleChildScrollView(child: manual)),
            ])
          : ListView(children: [manual, const SizedBox(height: 20), SizedBox(height: 640, child: xml)]),
    );
  }

  Widget _painelXml() {
    final nota = _nota;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: _escolherXml,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFFF7FBF9),
            border: Border.all(color: const Color(0xFF9FB7AC), width: 2),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Row(children: [
            Icon(Icons.upload_file, color: Cores.verde, size: 30),
            SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Importar XML da NF-e', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                Text('Custo, quantidade e fornecedor vêm da nota. Você só confere e vincula.',
                    style: TextStyle(fontSize: 13, color: Cores.texto2)),
              ]),
            ),
            Text('Escolher arquivo', style: TextStyle(color: Cores.verde, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
      const SizedBox(height: 14),
      if (nota == null)
        const Expanded(
          child: Painel(
            child: Center(
              child: Text('Nenhuma nota carregada.\nO XML é o arquivo que o fornecedor manda por e-mail junto com a nota.',
                  textAlign: TextAlign.center, style: TextStyle(color: Cores.texto2)),
            ),
          ),
        )
      else ...[
        Painel(
          child: Wrap(spacing: 32, runSpacing: 10, children: [
            _info('Fornecedor', '${(nota['fornecedor'] as Map?)?['nome'] ?? '—'}'),
            _info('Nota fiscal', 'NF ${nota['numero']} · série ${nota['serie']}'),
            _info('Emissão', dataHora(nota['emissao'])),
            _info('Situação', inteiro(nota['semVinculo']) > 0 ? '${_itens.where((i) => i['vinculo'] == -1).length} sem vínculo' : 'tudo vinculado',
                cor: _itens.any((i) => i['vinculo'] == -1) ? Cores.laranja : Cores.verde),
          ]),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Painel(
            padding: EdgeInsets.zero,
            child: TabelaRolavel(
              larguraMinima: 820,
              child: Column(children: [
              CabecalhoTabela([
                celula(const Text('ITEM NA NOTA')),
                celula(const Text('VINCULAR AO PRODUTO'), largura: 250),
                celula(const Text('QTD'), largura: 56, direita: true),
                celula(const Text('CUSTO UN.'), largura: 104, direita: true),
                celula(const Text('SUG.'), largura: 104, direita: true),
              ]),
              Expanded(
                child: ListView.builder(
                  itemCount: _itens.length,
                  itemBuilder: (_, i) => _linhaItem(_itens[i]),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(12),
                color: const Color(0xFFFAFBFC),
                child: Row(children: [
                  Text('${_itens.fold<int>(0, (s, i) => s + inteiro(i['quantidade']))} unidades · ${_itens.length} lotes novos',
                      style: const TextStyle(color: Cores.texto2, fontSize: 13)),
                  const Spacer(),
                  Text(
                    'Total ${brl(_itens.fold<int>(0, (s, i) => s + inteiro(i['quantidade']) * inteiro(i['custoCentavos'])))}',
                    style: mono.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 16),
                  TextButton(onPressed: () => setState(() => _nota = null), child: const Text('Descartar')),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _enviando ? null : _confirmarXml, child: const Text('Confirmar entrada')),
                ]),
              ),
            ]),
            ),
          ),
        ),
      ],
    ]);
  }

  Widget _linhaItem(Map<String, dynamic> i) {
    final semVinculo = i['vinculo'] == -1;
    final vinculado = _produtos.where((p) => inteiro(p['id']) == i['vinculo']).firstOrNull;
    final margem = (vinculado?['margemPadrao'] as num?) ?? 20;
    final sugerido = (inteiro(i['custoCentavos']) * (1 + margem / 100)).round();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: semVinculo ? const Color(0xFFFFF8F0) : null,
        border: const Border(bottom: BorderSide(color: Cores.linha)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${i['descricao']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            Text('cód. forn. ${i['codigoFornecedor']}${i['ean'] != null ? ' · EAN ${i['ean']}' : ''}',
                style: mono.copyWith(fontSize: 11, color: Cores.texto2)),
            if (i['quantidadeFracionada'] == true)
              const Text('Quantidade fracionada na nota: arredondada.', style: TextStyle(fontSize: 11, color: Cores.laranja)),
          ]),
        ),
        SizedBox(
          width: 250,
          child: DropdownButtonFormField<int>(
            value: i['vinculo'] as int,
            isExpanded: true,
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide(color: semVinculo ? const Color(0xFFE0A030) : Cores.bordaCampo),
              ),
            ),
            items: [
              const DropdownMenuItem(value: -1, child: Text('+ Criar produto novo', style: TextStyle(color: Cores.verde))),
              if (!semVinculo && vinculado == null)
                DropdownMenuItem(
                  value: i['vinculo'] as int,
                  child: Text('${idProduto(i['vinculo'])} · ${i['produtoNome'] ?? ''}', overflow: TextOverflow.ellipsis),
                ),
              for (final p in _produtos)
                DropdownMenuItem(value: inteiro(p['id']), child: Text('${p['codigo']} · ${p['nome']}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => i['vinculo'] = v ?? -1),
          ),
        ),
        SizedBox(width: 56, child: Text('${i['quantidade']}', textAlign: TextAlign.right, style: mono)),
        SizedBox(width: 104, child: Text(centavosParaCampo(i['custoCentavos']), textAlign: TextAlign.right, style: mono)),
        SizedBox(
          width: 104,
          child: Text(centavosParaCampo(sugerido), textAlign: TextAlign.right, style: mono.copyWith(color: Cores.verde)),
        ),
      ]),
    );
  }

  Widget _info(String rotulo, String valor, {Color? cor}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(rotulo, style: const TextStyle(fontSize: 12, color: Cores.texto2)),
        Text(valor, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: cor)),
      ]);

  Widget _painelManual() {
    final sug = _sugeridoManual;
    Widget campo(TextEditingController c, String rotulo,
            {String? dica, bool moeda = false, bool inteiro = false, ValueChanged<String>? mudou}) =>
        TextField(
          controller: c,
          keyboardType: moeda || inteiro ? const TextInputType.numberWithOptions(decimal: true) : null,
          inputFormatters: moeda
              ? [MoedaFormatter()]
              : inteiro
                  ? [FilteringTextInputFormatter.digitsOnly]
                  : null,
          textAlign: moeda ? TextAlign.right : TextAlign.start,
          decoration: InputDecoration(labelText: rotulo, hintText: dica),
          onChanged: mudou,
        );
    const titulo = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Cores.texto3);
    const espaco = SizedBox(height: 12);

    return Painel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        const Text('Entrada manual', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        const Text('Sem nota? Lance aqui. Cada entrada vira um lote novo.', style: TextStyle(fontSize: 13, color: Cores.texto2)),
        const SizedBox(height: 14),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Já cadastrado'), icon: Icon(Icons.search, size: 16)),
            ButtonSegment(value: true, label: Text('Produto novo'), icon: Icon(Icons.add, size: 16)),
          ],
          selected: {_produtoNovo},
          onSelectionChanged: (v) => setState(() => _produtoNovo = v.first),
        ),
        const SizedBox(height: 16),
        const Text('PRODUTO', style: titulo),
        const SizedBox(height: 8),
        if (!_produtoNovo) ...[
          Autocomplete<Map<String, dynamic>>(
            key: ValueKey(_chaveAutocomplete),
            displayStringForOption: (p) => '${p['codigo']} · ${p['nome']}',
            optionsBuilder: (t) {
              final b = t.text.toLowerCase().trim();
              if (b.isEmpty) return _produtos.take(30);
              return _produtos
                  .where((p) => '${p['codigo']} ${p['nome']} ${p['cor'] ?? ''} ${p['barras'] ?? ''}'.toLowerCase().contains(b))
                  .take(30);
            },
            onSelected: (p) => setState(() => _produtoManual = p),
            fieldViewBuilder: (context, ctrl, foco, aoEnviar) => TextField(
              controller: ctrl,
              focusNode: foco,
              decoration: const InputDecoration(labelText: 'ID ou nome do produto', prefixIcon: Icon(Icons.search, size: 18)),
              onSubmitted: (_) => aoEnviar(),
            ),
          ),
          if (_produtoManual != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Cores.cabecalho, borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                Text('${_produtoManual!['codigo']}', style: mono.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${_produtoManual!['nome']}${'${_produtoManual!['cor'] ?? ''}'.isEmpty ? '' : ' · ${_produtoManual!['cor']}'}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text('${_produtoManual!['quantidadeTotal']} em estoque', style: const TextStyle(fontSize: 12, color: Cores.texto2)),
              ]),
            ),
          ],
        ] else ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: Cores.cabecalho, borderRadius: BorderRadius.circular(8)),
            child: const Text('ID: gerado automaticamente ao lançar (próximo número livre).',
                style: TextStyle(fontSize: 12, color: Cores.texto2)),
          ),
          espaco,
          campo(_nomeNovo, 'Nome do produto *'),
          espaco,
          Row(children: [
            Expanded(child: campo(_corNova, 'Cor', dica: 'Ex.: Branco')),
            const SizedBox(width: 12),
            Expanded(
              child: SeletorCategoria(
                valor: _categoriaNova.text,
                aoMudar: (v) => setState(() => _categoriaNova.text = v ?? ''),
              ),
            ),
          ]),
          espaco,
          Row(children: [
            Expanded(flex: 3, child: campo(_barrasNovo, 'Código de barras')),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: campo(_minimoNovo, 'Estoque mínimo', dica: '0', inteiro: true)),
          ]),
        ],
        const SizedBox(height: 18),
        const Text('COMPRA', style: titulo),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: campo(_qtd, 'Quantidade *', inteiro: true)),
          const SizedBox(width: 12),
          Expanded(child: campo(_custo, 'Custo unitário (R\$) *', dica: '0,00', moeda: true, mudou: (_) => setState(() {}))),
        ]),
        espaco,
        campo(_venda, 'Preço de venda do lote (R\$)',
            dica: sug == null ? 'vazio = sugerido' : 'vazio = ${centavosParaCampo(sug)} (sugerido)', moeda: true),
        espaco,
        campo(_fornecedor, 'Fornecedor'),
        espaco,
        InkWell(
          onTap: _escolherData,
          borderRadius: BorderRadius.circular(8),
          child: InputDecorator(
            decoration: const InputDecoration(labelText: 'Data da compra', suffixIcon: Icon(Icons.calendar_today, size: 18)),
            child: Text(dataCurta(dataIso(_dataCompra))),
          ),
        ),
        espaco,
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Cores.azulClaro, borderRadius: BorderRadius.circular(8)),
          child: Column(children: [
            Row(children: [
              const Expanded(child: Text('Sugerido (custo + 20%)', style: TextStyle(fontSize: 13, color: Color(0xFF2D3E66)))),
              Text(brl(sug), style: mono.copyWith(fontWeight: FontWeight.w600, color: Cores.verde)),
            ]),
            if (paraCentavos(_custo.text) != null && int.tryParse(_qtd.text) != null) ...[
              const SizedBox(height: 4),
              Row(children: [
                const Expanded(child: Text('Total da compra', style: TextStyle(fontSize: 13, color: Color(0xFF2D3E66)))),
                Text(brl(paraCentavos(_custo.text)! * int.parse(_qtd.text)), style: mono.copyWith(fontWeight: FontWeight.w600)),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        FilledButton(onPressed: _lancando ? null : _lancarManual, child: const Text('Lançar entrada')),
      ]),
    );
  }
}
