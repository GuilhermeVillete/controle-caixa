import 'package:flutter/material.dart';

import 'sessao.dart';
import 'util.dart';
import 'widgets.dart';

/// Campo de categoria em forma de tag: clica e escolhe na lista (ou cria uma nova).
class SeletorCategoria extends StatelessWidget {
  const SeletorCategoria({super.key, required this.valor, required this.aoMudar, this.rotulo = 'Categoria'});
  final String? valor;
  final ValueChanged<String?> aoMudar;
  final String rotulo;

  @override
  Widget build(BuildContext context) {
    final vazio = valor == null || valor!.trim().isEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        final r = await escolherCategoria(context, valor);
        if (r != null) aoMudar(r.isEmpty ? null : r);
      },
      child: InputDecorator(
        isEmpty: vazio,
        decoration: InputDecoration(
          labelText: rotulo,
          suffixIcon: const Icon(Icons.sell_outlined, size: 18),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        ),
        child: vazio
            ? null
            : Align(
                alignment: Alignment.centerLeft,
                child: Pill(valor!, fundo: Cores.azulClaro, cor: Cores.azulLote),
              ),
      ),
    );
  }
}

/// Abre a lista de tags. Devolve o nome escolhido, '' para "sem categoria" ou null se cancelou.
Future<String?> escolherCategoria(BuildContext context, String? atual) =>
    showDialog<String>(context: context, builder: (_) => _DialogoCategorias(atual: atual));

class _DialogoCategorias extends StatefulWidget {
  const _DialogoCategorias({this.atual});
  final String? atual;
  @override
  State<_DialogoCategorias> createState() => _DialogoCategoriasState();
}

class _DialogoCategoriasState extends State<_DialogoCategorias> {
  final _s = Sessao.eu;
  final _busca = TextEditingController();
  List<Map<String, dynamic>> _tags = [];
  var _carregando = true;
  var _gerenciar = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final r = await executar(context, () => _s.api.get('/categorias'));
    if (!mounted) return;
    setState(() {
      _tags = r == null ? [] : listaDeMapas(r);
      _carregando = false;
    });
  }

  Future<void> _criar(String nome) async {
    final r = await executar(context, () => _s.api.post('/categorias', {'nome': nome.trim()}), sucesso: 'Tag "$nome" criada.');
    if (r is Map && mounted) Navigator.pop(context, '${r['nome']}');
  }

  Future<void> _apagar(Map<String, dynamic> t) async {
    final usados = inteiro(t['produtos']);
    if (!await confirmar(
      context,
      'Apagar a tag "${t['nome']}"?',
      usados == 0
          ? 'Ela sai da lista de opções.'
          : 'Ela sai da lista de opções. Os $usados produto(s) que usam essa tag continuam com ela escrita.',
      botao: 'Apagar',
      perigo: true,
    )) {
      return;
    }
    if (!mounted) return;
    final ok = await executar(context, () => _s.api.delete('/categorias/${t['id']}'));
    if (ok != null) _carregar();
  }

  /// Agrupa pela primeira palavra: Peça, Jogo, Controle, Outros.
  Map<String, List<Map<String, dynamic>>> _grupos(List<Map<String, dynamic>> tags) {
    final g = <String, List<Map<String, dynamic>>>{};
    for (final t in tags) {
      final primeira = '${t['nome']}'.split(' ').first;
      final grupo = switch (primeira) {
        'Peça' => 'Peças',
        'Jogo' => 'Jogos',
        'Controle' || 'Joy-Con' => 'Controles',
        _ => 'Outros',
      };
      g.putIfAbsent(grupo, () => []).add(t);
    }
    const ordem = ['Peças', 'Jogos', 'Controles', 'Outros'];
    return {for (final k in ordem) if (g.containsKey(k)) k: g[k]!};
  }

  @override
  Widget build(BuildContext context) {
    final b = _busca.text.trim().toLowerCase();
    final filtradas = _tags.where((t) => b.isEmpty || '${t['nome']}'.toLowerCase().contains(b)).toList();
    final existeIgual = _tags.any((t) => '${t['nome']}'.toLowerCase() == b);
    final podeEditar = _s.pode('editar_produto');

    return AlertDialog(
      title: Row(children: [
        const Expanded(child: Text('Categoria')),
        if (podeEditar)
          TextButton.icon(
            onPressed: () => setState(() => _gerenciar = !_gerenciar),
            icon: Icon(_gerenciar ? Icons.check : Icons.edit_outlined, size: 18),
            label: Text(_gerenciar ? 'Pronto' : 'Gerenciar tags'),
          ),
      ]),
      content: SizedBox(
        width: 620,
        height: 480,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _busca,
            autofocus: true,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 18), hintText: 'Buscar ou digitar uma tag nova'),
            onChanged: (_) => setState(() {}),
            onSubmitted: (t) {
              if (filtradas.length == 1 && !_gerenciar) {
                Navigator.pop(context, '${filtradas.first['nome']}');
              } else if (t.trim().length >= 2 && !existeIgual && podeEditar) {
                _criar(t);
              }
            },
          ),
          const SizedBox(height: 10),
          if (b.length >= 2 && !existeIgual && podeEditar)
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Icon(Icons.add, size: 16, color: Cores.verde),
                label: Text('Criar tag "${_busca.text.trim()}"'),
                onPressed: () => _criar(_busca.text),
              ),
            ),
          if (_gerenciar)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Toque no X para apagar uma tag da lista.', style: TextStyle(fontSize: 12, color: Cores.texto2)),
            ),
          const SizedBox(height: 6),
          Expanded(
            child: _carregando
                ? const Carregando()
                : ListView(children: [
                    for (final grupo in _grupos(filtradas).entries) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 6),
                        child: Text(grupo.key.toUpperCase(),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Cores.texto3, letterSpacing: 0.4)),
                      ),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final t in grupo.value)
                          _gerenciar
                              ? InputChip(
                                  label: Text('${t['nome']}'),
                                  onDeleted: () => _apagar(t),
                                  deleteIcon: const Icon(Icons.close, size: 16),
                                )
                              : ChoiceChip(
                                  label: Text('${t['nome']}'),
                                  selected: t['nome'] == widget.atual,
                                  onSelected: (_) => Navigator.pop(context, '${t['nome']}'),
                                ),
                      ]),
                    ],
                    if (filtradas.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Nenhuma tag com esse nome.', textAlign: TextAlign.center, style: TextStyle(color: Cores.texto2)),
                      ),
                  ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Sem categoria')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      ],
    );
  }
}
