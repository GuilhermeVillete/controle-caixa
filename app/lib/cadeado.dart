import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'sessao.dart';
import 'util.dart';
import 'widgets.dart';

/// Texto mostrado no lugar do valor de compra enquanto o cadeado está fechado.
const valorOculto = 'R\$ ••••';

/// Mostra o valor em reais, ou •••• se o servidor não mandou (cadeado fechado).
String custoOuOculto(Object? centavos, {bool semRs = false}) {
  if (centavos == null) return semRs ? '••••' : valorOculto;
  return semRs ? centavosParaCampo(centavos as num) : brl(centavos as num);
}

/// Botão de cadeado dos valores de compra.
/// Fechado: valores escondidos. Clicou: pede a senha de 4 dígitos (na 1ª vez, cria a senha).
class CadeadoCusto extends StatelessWidget {
  const CadeadoCusto({super.key, this.tamanho = 16});
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final s = Sessao.eu;
    return ValueListenableBuilder<bool>(
      valueListenable: s.cadeado,
      builder: (context, aberto, _) => InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => aberto ? s.fecharCadeado() : abrirCadeado(context),
        child: Tooltip(
          message: aberto ? 'Esconder valores de compra' : 'Mostrar valores de compra (senha)',
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(
              aberto ? Icons.lock_open : Icons.lock_outline,
              size: tamanho,
              color: aberto ? Cores.verde : Cores.laranja,
            ),
          ),
        ),
      ),
    );
  }
}

/// Fluxo do cadeado: confere permissão, cria a senha na 1ª vez ou pede a senha.
Future<void> abrirCadeado(BuildContext context) async {
  final s = Sessao.eu;
  if (!s.pode('ver_custo')) {
    avisar(context, 'Seu perfil não tem a permissão "Valor de compra (cadeado)". Fale com o Adm.', erro: true);
    return;
  }
  final info = await executar(context, () => s.api.get('/auth/pin'));
  if (info is! Map || !context.mounted) return;
  final temPin = info['temPin'] == true;

  final pin = await showDialog<String>(
    context: context,
    builder: (_) => _DialogoPin(criar: !temPin),
  );
  if (pin == null || !context.mounted) return;

  final r = await executar(
    context,
    () => temPin ? s.api.post('/auth/pin/verificar', {'pin': pin}) : s.api.post('/auth/pin', {'pin': pin}),
  );
  if (r is Map && context.mounted) {
    s.abrirCadeado('${r['custoToken']}', inteiro(r['validadeMinutos']));
    avisar(context, temPin
        ? 'Valores de compra liberados por ${r['validadeMinutos']} min.'
        : 'Senha do cadeado criada. Valores liberados por ${r['validadeMinutos']} min.');
  }
}

class _DialogoPin extends StatefulWidget {
  const _DialogoPin({required this.criar});
  final bool criar;
  @override
  State<_DialogoPin> createState() => _DialogoPinState();
}

class _DialogoPinState extends State<_DialogoPin> {
  final _pin = TextEditingController();
  final _confirma = TextEditingController();
  String? _erro;

  void _ok() {
    if (!RegExp(r'^\d{4}$').hasMatch(_pin.text)) {
      setState(() => _erro = 'A senha tem exatamente 4 números.');
      return;
    }
    if (widget.criar && _pin.text != _confirma.text) {
      setState(() => _erro = 'As duas senhas não são iguais.');
      return;
    }
    Navigator.pop(context, _pin.text);
  }

  Widget _campo(TextEditingController c, String rotulo, {bool foco = false}) => TextField(
        controller: c,
        autofocus: foco,
        obscureText: true,
        maxLength: 4,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: mono.copyWith(fontSize: 26, letterSpacing: 14),
        decoration: InputDecoration(labelText: rotulo, counterText: ''),
        onSubmitted: (_) => _ok(),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.lock_outline, color: Cores.laranja),
        const SizedBox(width: 10),
        Text(widget.criar ? 'Criar senha do cadeado' : 'Senha do cadeado'),
      ]),
      content: SizedBox(
        width: 320,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            widget.criar
                ? 'Primeira vez: escolha uma senha de 4 números. Ela vai ser pedida sempre que você quiser ver os valores de compra.'
                : 'Digite sua senha de 4 números para ver os valores de compra.',
            style: const TextStyle(fontSize: 13, color: Cores.texto2),
          ),
          const SizedBox(height: 16),
          _campo(_pin, widget.criar ? 'Nova senha' : 'Senha', foco: true),
          if (widget.criar) ...[
            const SizedBox(height: 12),
            _campo(_confirma, 'Repita a senha'),
          ],
          if (_erro != null) ...[
            const SizedBox(height: 8),
            Text(_erro!, style: const TextStyle(color: Cores.vermelho, fontSize: 13)),
          ],
          if (!widget.criar) ...[
            const SizedBox(height: 8),
            const Text('Esqueceu? Peça ao Adm para zerar sua senha do cadeado em Usuários.',
                style: TextStyle(fontSize: 12, color: Cores.texto2)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _ok, child: Text(widget.criar ? 'Criar e liberar' : 'Liberar')),
      ],
    );
  }
}
