import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Cores do esboço.
class Cores {
  static const verde = Color(0xFF0B6E51);
  static const verdeVivo = Color(0xFF12A37A);
  static const verdeClaro = Color(0xFFE7F3EE);
  static const verdeTexto = Color(0xFF0B5A43);
  static const escuro = Color(0xFF101418);
  static const escuro2 = Color(0xFF1F2830);
  static const fundo = Color(0xFFF4F5F7);
  static const cabecalho = Color(0xFFF0F2F4);
  static const borda = Color(0xFFDDE1E6);
  static const bordaCampo = Color(0xFFC9CFD6);
  static const linha = Color(0xFFEEF0F2);
  static const texto = Color(0xFF14181F);
  static const texto2 = Color(0xFF56606A);
  static const texto3 = Color(0xFF3A434C);
  static const laranja = Color(0xFF93370D);
  static const laranjaClaro = Color(0xFFFEF0E1);
  static const vermelho = Color(0xFFA0180E);
  static const vermelhoClaro = Color(0xFFFDECEA);
  static const azulLote = Color(0xFF3A5BA8);
  static const azulClaro = Color(0xFFEEF2FA);
}

/// Fonte de números/IDs (alinhada, fácil de ler).
const mono = TextStyle(fontFamily: 'Consolas', fontFamilyFallback: ['Courier New', 'monospace']);

/// 31299 -> "R$ 312,99"
String brl(num? centavos) {
  if (centavos == null) return '—';
  final negativo = centavos < 0;
  final c = centavos.abs().round();
  final reais = (c ~/ 100).toString();
  final cents = (c % 100).toString().padLeft(2, '0');
  final buf = StringBuffer();
  for (var i = 0; i < reais.length; i++) {
    if (i > 0 && (reais.length - i) % 3 == 0) buf.write('.');
    buf.write(reais[i]);
  }
  return '${negativo ? '−' : ''}R\$ $buf,$cents';
}

/// "312,99", "R$ 1.234,50" ou "12.49" -> centavos. Vazio/inválido -> null.
int? paraCentavos(String texto) {
  var s = texto.replaceAll('R\$', '').replaceAll(' ', '').trim();
  if (s.isEmpty) return null;
  if (s.contains(',')) s = s.replaceAll('.', '').replaceAll(',', '.');
  final v = double.tryParse(s);
  if (v == null || v < 0) return null;
  return (v * 100).round();
}

/// Centavos -> texto para colocar num campo ("312,99").
String centavosParaCampo(num? c) => c == null ? '' : brl(c).replaceAll('R\$ ', '');

String _dois(int n) => n.toString().padLeft(2, '0');

/// Máscara de dinheiro: digitar 5, 0, 0 vira 0,05 → 0,50 → 5,00. Sempre com vírgula e 2 casas.
class MoedaFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue antigo, TextEditingValue novo) {
    var digitos = novo.text.replaceAll(RegExp(r'\D'), '');
    if (digitos.isEmpty) return const TextEditingValue(text: '');
    if (digitos.length > 12) digitos = digitos.substring(0, 12);
    final texto = centavosParaCampo(int.parse(digitos));
    return TextEditingValue(text: texto, selection: TextSelection.collapsed(offset: texto.length));
  }
}

/// "2026-11-30" -> "30/11/2026"
String dataCurta(Object? valor) {
  final d = DateTime.tryParse('${valor ?? ''}');
  if (d == null) return '—';
  return '${_dois(d.day)}/${_dois(d.month)}/${d.year}';
}

/// DateTime -> "2026-11-30" (para o servidor)
String dataIso(DateTime d) => '${d.year}-${_dois(d.month)}-${_dois(d.day)}';

/// ISO -> "02/12 14:32"
String dataHora(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (d == null) return '—';
  return '${_dois(d.day)}/${_dois(d.month)} ${_dois(d.hour)}:${_dois(d.minute)}';
}

/// ISO -> "14:32:08"
String hora(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (d == null) return '';
  return '${_dois(d.hour)}:${_dois(d.minute)}:${_dois(d.second)}';
}

String idProduto(Object? id) => '${id ?? ''}'.padLeft(6, '0');

/// Converte o que veio do servidor em lista de mapas.
List<Map<String, dynamic>> listaDeMapas(Object? v) =>
    (v as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

int inteiro(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// Texto de um evento do histórico: (título, detalhe).
(String, String) descreverEvento(Map<String, dynamic> e) {
  final d = Map<String, dynamic>.from((e['dados'] as Map?) ?? const {});
  final tipo = '${e['tipo']}';
  switch (tipo) {
    case 'cadastro':
      return ('Produto criado', '${d['nome'] ?? ''}');
    case 'entrada':
      final custo = d['custoCentavos'] != null ? ' · custo ${brl(d['custoCentavos'])}' : '';
      final compra = d['dataCompra'] != null ? ' · compra ${dataCurta(d['dataCompra'])}' : '';
      return (
        'Lote L${d['lote']} · ${d['quantidade']} un$custo',
        '${d['origem'] ?? ''}${d['fornecedor'] != null ? ' · ${d['fornecedor']}' : ''}$compra · venda ${brl(d['vendaCentavos'])}'
      );
    case 'preco_alterado':
      return ('L${d['lote']}: venda ${brl(d['deCentavos'])} → ${brl(d['paraCentavos'])}', 'Motivo: ${d['motivo'] ?? ''}');
    case 'venda':
      final lotes = listaDeMapas(d['lotes'])
          .map((l) => '${l['quantidade']} un do L${l['lote']} a ${brl(l['precoCentavos'])}')
          .join(', ');
      return ('Venda #${d['vendaId']} · $lotes', '${d['dispositivo'] ?? ''}');
    case 'venda_cancelada':
      return ('Venda #${d['vendaId']} cancelada', 'Motivo: ${d['motivo'] ?? ''}');
    case 'ajuste_estoque':
      return ('Ajuste do L${d['lote']}: ${d['de']} → ${d['para']} un', 'Motivo: ${d['motivo'] ?? ''}');
    case 'produto_editado':
      final m = Map<String, dynamic>.from((d['mudancas'] as Map?) ?? const {});
      return ('Dados alterados', m.entries.map((x) => '${x.key}: ${(x.value as Map)['de']} → ${(x.value as Map)['para']}').join(' · '));
    case 'lote_excluido':
      return ('Lote L${d['lote']} excluído (${d['quantidade']} un)', 'Lançado errado, sem vendas');
    case 'produto_desativado':
      return ('Produto desativado', '');
    case 'produto_reativado':
      return ('Produto reativado', '');
    case 'produto_excluido':
      return ('Produto excluído', '${d['nome'] ?? ''}');
    default:
      return (tipo, '');
  }
}

/// Rótulo e cores do tipo de evento.
(String, Color, Color) estiloEvento(String tipo) => switch (tipo) {
      'preco_alterado' => ('Preço', Cores.laranjaClaro, Cores.laranja),
      'entrada' => ('Entrada', Cores.azulClaro, Cores.azulLote),
      'venda' => ('Venda', Cores.verdeClaro, Cores.verdeTexto),
      'venda_cancelada' => ('Cancelada', Cores.vermelhoClaro, Cores.vermelho),
      'lote_excluido' || 'produto_excluido' => ('Excluído', Cores.vermelhoClaro, Cores.vermelho),
      'ajuste_estoque' => ('Ajuste', Cores.laranjaClaro, Cores.laranja),
      _ => ('Cadastro', Cores.cabecalho, Cores.texto3),
    };

const rotulosPermissoes = <String, String>{
  'ver_estoque': 'Ver estoque',
  'ver_custo': 'Valor de compra (cadeado)',
  'editar_produto': 'Cadastrar / editar produto',
  'excluir_produto': 'Excluir produto',
  'alterar_preco': 'Alterar preço de venda',
  'entrada_mercadoria': 'Entrada de mercadoria',
  'registrar_venda': 'Registrar venda',
  'cancelar_venda': 'Cancelar venda',
  'abrir_caixa': 'Abrir o próprio caixa',
  'fechar_qualquer_caixa': 'Fechar caixa de outros',
  'sangria': 'Sangria e suprimento',
  'ver_relatorios': 'Ver relatórios',
  'gerenciar_usuarios': 'Gerenciar usuários',
};

const rotulosPagamento = <String, String>{
  'pix': 'Pix',
  'dinheiro': 'Dinheiro',
  'debito': 'Débito',
  'credito': 'Crédito',
};
