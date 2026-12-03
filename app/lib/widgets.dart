import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'util.dart';

/// Caixa branca com borda (os "cards" do esboço).
class Painel extends StatelessWidget {
  const Painel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.titulo, this.acao});
  final Widget child;
  final EdgeInsets padding;
  final String? titulo;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Cores.borda),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: padding,
      child: titulo == null
          ? child
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: Text(titulo!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  if (acao != null) acao!,
                ]),
                const SizedBox(height: 10),
                Expanded(child: child),
              ],
            ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.texto, {super.key, this.fundo = Cores.verdeClaro, this.cor = Cores.verdeTexto});
  final String texto;
  final Color fundo;
  final Color cor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(999)),
        child: Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cor)),
      );
}

/// OK / Repor / Esgotado
Widget pillStatus(String? status) => switch (status) {
      'esgotado' => const Pill('Esgotado', fundo: Cores.vermelhoClaro, cor: Cores.vermelho),
      'repor' => const Pill('Repor', fundo: Cores.laranjaClaro, cor: Cores.laranja),
      _ => const Pill('OK'),
    };

/// Cabeçalho cinza de tabela.
class CabecalhoTabela extends StatelessWidget {
  const CabecalhoTabela(this.colunas, {super.key});
  final List<Widget> colunas;

  @override
  Widget build(BuildContext context) => Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: const BoxDecoration(
          color: Cores.cabecalho,
          border: Border(bottom: BorderSide(color: Cores.borda)),
        ),
        child: DefaultTextStyle(
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Cores.texto3, letterSpacing: 0.4),
          child: Row(children: colunas),
        ),
      );
}

/// Célula de largura fixa (ou flexível se largura == null).
Widget celula(Widget filho, {double? largura, bool direita = false}) {
  final w = Align(alignment: direita ? Alignment.centerRight : Alignment.centerLeft, child: filho);
  return largura == null ? Expanded(child: w) : SizedBox(width: largura, child: w);
}

Text textoCelula(Object? t, {bool negrito = false, bool monoFonte = false, Color? cor}) => Text(
      '${t ?? ''}',
      overflow: TextOverflow.ellipsis,
      style: (monoFonte ? mono : const TextStyle()).copyWith(
        fontSize: 14,
        fontWeight: negrito ? FontWeight.w600 : FontWeight.w400,
        color: cor ?? Cores.texto,
      ),
    );

/// Mostra mensagem curta embaixo da tela.
void avisar(BuildContext context, String mensagem, {bool erro = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(mensagem),
      backgroundColor: erro ? Cores.vermelho : Cores.escuro,
      behavior: SnackBarBehavior.floating,
      width: 520,
      duration: Duration(seconds: erro ? 6 : 3),
    ));
}

/// Roda uma ação do servidor mostrando o erro (se houver). Devolve null se falhou.
Future<T?> executar<T>(BuildContext context, Future<T> Function() acao, {String? sucesso}) async {
  try {
    final r = await acao();
    if (sucesso != null && context.mounted) avisar(context, sucesso);
    return r;
  } catch (e) {
    if (context.mounted) avisar(context, '$e', erro: true);
    return null;
  }
}

Future<bool> confirmar(BuildContext context, String titulo, String texto, {String botao = 'Confirmar', bool perigo = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titulo),
      content: Text(texto),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Voltar')),
        FilledButton(
          style: perigo ? FilledButton.styleFrom(backgroundColor: Cores.vermelho) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(botao),
        ),
      ],
    ),
  );
  return r == true;
}

/// Caixa de diálogo com campos; devolve os textos digitados ou null se cancelou.
Future<List<String>?> pedirCampos(
  BuildContext context, {
  required String titulo,
  required List<CampoDialogo> campos,
  String botao = 'Salvar',
  String? explicacao,
}) {
  final ctrls = [for (final c in campos) TextEditingController(text: c.inicial)];
  return showDialog<List<String>>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titulo),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (explicacao != null) ...[
              Text(explicacao, style: const TextStyle(color: Cores.texto2, fontSize: 13)),
              const SizedBox(height: 12),
            ],
            for (var i = 0; i < campos.length; i++) ...[
              TextField(
                controller: ctrls[i],
                autofocus: i == 0,
                keyboardType: campos[i].moeda || campos[i].numerico ? const TextInputType.numberWithOptions(decimal: true) : null,
                inputFormatters: campos[i].moeda
                    ? [MoedaFormatter()]
                    : campos[i].numerico
                        ? [FilteringTextInputFormatter.digitsOnly]
                        : null,
                textAlign: campos[i].moeda ? TextAlign.right : TextAlign.start,
                decoration: InputDecoration(labelText: campos[i].rotulo, hintText: campos[i].dica),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, [for (final t in ctrls) t.text.trim()]), child: Text(botao)),
      ],
    ),
  );
}

class CampoDialogo {
  const CampoDialogo(this.rotulo, {this.inicial = '', this.dica, this.numerico = false, this.moeda = false});
  final String rotulo;
  final String inicial;
  final String? dica;

  /// Só números inteiros (quantidade, %).
  final bool numerico;

  /// Dinheiro com máscara 0,00.
  final bool moeda;
}

/// Tabela que, se a janela ficar estreita, rola para o lado em vez de espremer as colunas.
/// A barra de rolagem fica sempre visível embaixo (dá para arrastar ou usar Shift + roda do mouse).
class TabelaRolavel extends StatefulWidget {
  const TabelaRolavel({super.key, required this.larguraMinima, required this.child});
  final double larguraMinima;
  final Widget child;

  @override
  State<TabelaRolavel> createState() => _TabelaRolavelState();
}

class _TabelaRolavelState extends State<TabelaRolavel> {
  final _rolagem = ScrollController();

  @override
  void dispose() {
    _rolagem.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= widget.larguraMinima) return widget.child;
      return Scrollbar(
        controller: _rolagem,
        thumbVisibility: true,
        trackVisibility: true,
        thickness: 10,
        radius: const Radius.circular(5),
        interactive: true,
        child: SingleChildScrollView(
          controller: _rolagem,
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: widget.larguraMinima, height: c.maxHeight - 12, child: widget.child),
        ),
      );
    });
  }
}

/// Bolinha verde/amarela de "sincronizado".
class IndicadorAoVivo extends StatelessWidget {
  const IndicadorAoVivo({super.key, required this.conectado});
  final bool conectado;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: conectado ? Cores.verdeClaro : Cores.laranjaClaro,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: conectado ? Cores.verdeVivo : const Color(0xFFE0A030)),
          ),
          const SizedBox(width: 8),
          Text(conectado ? 'Ao vivo' : 'Reconectando…',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: conectado ? Cores.verdeTexto : Cores.laranja)),
        ]),
      );
}

class Carregando extends StatelessWidget {
  const Carregando({super.key});
  @override
  Widget build(BuildContext context) => const Center(child: CircularProgressIndicator());
}
