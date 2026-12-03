import 'package:flutter/material.dart';

import '../api.dart';
import '../sessao.dart';
import '../util.dart';
import '../widgets.dart';

enum _Modo { entrar, codigoAparelho, criar, verificarEmail, esqueci, novaSenha }

/// Login, criar conta, confirmar e-mail, aparelho novo e esqueci a senha.
class LoginTela extends StatefulWidget {
  const LoginTela({super.key});
  @override
  State<LoginTela> createState() => _LoginTelaState();
}

class _LoginTelaState extends State<LoginTela> {
  var _modo = _Modo.entrar;
  var _ocupado = false;
  String? _mensagem;
  final _email = TextEditingController();
  final _senha = TextEditingController();
  final _nome = TextEditingController();
  final _senha2 = TextEditingController();
  final _codigo = TextEditingController();

  Api get _api => Sessao.eu.api;

  void _ir(_Modo m, [String? mensagem]) => setState(() {
        _modo = m;
        _mensagem = mensagem;
        _codigo.clear();
      });

  Future<void> _fazer(Future<void> Function() acao) async {
    setState(() => _ocupado = true);
    try {
      await acao();
    } on ApiErro catch (e) {
      if (!mounted) return;
      if (e.codigo == 'EMAIL_NAO_VERIFICADO') {
        try {
          await _api.post('/auth/reenviar-codigo', {'email': _email.text, 'tipo': 'verificar_email'});
        } catch (_) {}
        _ir(_Modo.verificarEmail, 'Confirme seu e-mail: enviamos um código de 6 dígitos.');
      } else {
        avisar(context, e.mensagem, erro: true);
      }
    } catch (e) {
      if (mounted) avisar(context, '$e', erro: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Map<String, String> get _aparelho => {
        'dispositivoId': Sessao.eu.dispositivoId,
        'dispositivoNome': Sessao.eu.nomeAparelho,
      };

  Future<void> _entrar() => _fazer(() async {
        final r = await _api.post('/auth/entrar', {'email': _email.text, 'senha': _senha.text, ..._aparelho}) as Map;
        if (r['precisaCodigo'] == true) {
          _ir(_Modo.codigoAparelho, '${r['mensagem']}');
        } else {
          await Sessao.eu.entrouCom(r);
        }
      });

  Future<void> _confirmarAparelho() => _fazer(() async {
        final r = await _api.post('/auth/confirmar-dispositivo', {'email': _email.text, 'codigo': _codigo.text, ..._aparelho});
        await Sessao.eu.entrouCom(r as Map);
      });

  Future<void> _criar() => _fazer(() async {
        if (_senha.text != _senha2.text) throw ApiErro(0, 'SENHAS', 'As senhas não são iguais.');
        final r = await _api.post('/auth/registrar', {'nome': _nome.text, 'email': _email.text, 'senha': _senha.text}) as Map;
        _ir(_Modo.verificarEmail, '${r['mensagem']}');
      });

  Future<void> _verificar() => _fazer(() async {
        final r = await _api.post('/auth/verificar-email', {'email': _email.text, 'codigo': _codigo.text}) as Map;
        _ir(_Modo.entrar, '${r['mensagem']}');
      });

  Future<void> _esqueci() => _fazer(() async {
        final r = await _api.post('/auth/esqueci-senha', {'email': _email.text}) as Map;
        _senha.clear();
        _senha2.clear();
        _ir(_Modo.novaSenha, '${r['mensagem']}');
      });

  Future<void> _novaSenha() => _fazer(() async {
        if (_senha.text != _senha2.text) throw ApiErro(0, 'SENHAS', 'As senhas não são iguais.');
        final r = await _api.post('/auth/nova-senha', {'email': _email.text, 'codigo': _codigo.text, 'novaSenha': _senha.text}) as Map;
        _senha.clear();
        _ir(_Modo.entrar, '${r['mensagem']}');
      });

  Future<void> _reenviar() => _fazer(() async {
        if (_modo == _Modo.codigoAparelho) {
          await _entrar();
          return;
        }
        final tipo = _modo == _Modo.novaSenha ? 'recuperar_senha' : 'verificar_email';
        final r = await _api.post('/auth/reenviar-codigo', {'email': _email.text, 'tipo': tipo}) as Map;
        if (mounted) avisar(context, '${r['mensagem']}');
      });

  Future<void> _configurarServidor() async {
    final r = await pedirCampos(
      context,
      titulo: 'Endereço do servidor',
      explicacao: 'Servidor na nuvem: o endereço do Render (ex.: controle-caixa.onrender.com). '
          'Servidor no PC da loja: localhost:3000 nesse PC, ou o endereço "Celular (Wi-Fi)" da janela do servidor nos outros aparelhos.',
      campos: [CampoDialogo('Endereço', inicial: Sessao.eu.servidor)],
      botao: 'Salvar e testar',
    );
    if (r == null || !mounted) return;
    await Sessao.eu.definirServidor(r[0]);
    if (!mounted) return;
    await executar(context, () => _api.get('/saude'), sucesso: 'Servidor encontrado em ${Sessao.eu.servidor}');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final largo = MediaQuery.sizeOf(context).width > 820;
    return Scaffold(
      body: Row(children: [
        if (largo) const _LadoEscuro(),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: AutofillGroup(child: _formulario()),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _campo(TextEditingController c, String rotulo,
      {bool senha = false, String? dica, VoidCallback? enviar, bool foco = false, List<String>? autofill}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: c,
        obscureText: senha,
        autofocus: foco,
        autofillHints: autofill,
        decoration: InputDecoration(labelText: rotulo, hintText: dica),
        onSubmitted: enviar == null ? null : (_) => enviar(),
      ),
    );
  }

  Widget _botao(String texto, VoidCallback acao) => SizedBox(
        height: 48,
        child: FilledButton(
          onPressed: _ocupado ? null : acao,
          child: _ocupado
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(texto, style: const TextStyle(fontSize: 16)),
        ),
      );

  Widget _link(String texto, VoidCallback acao) =>
      TextButton(onPressed: _ocupado ? null : acao, child: Text(texto, style: const TextStyle(fontWeight: FontWeight.w600)));

  Widget _formulario() {
    final (titulo, subtitulo) = switch (_modo) {
      _Modo.entrar => ('Entrar', 'Use o e-mail cadastrado pela sua loja.'),
      _Modo.codigoAparelho => ('Aparelho novo', 'Digite o código de 6 dígitos que chegou no seu e-mail.'),
      _Modo.criar => ('Criar conta', 'Depois de confirmar o e-mail, um Adm libera seu acesso.'),
      _Modo.verificarEmail => ('Confirme seu e-mail', 'Digite o código de 6 dígitos que enviamos.'),
      _Modo.esqueci => ('Esqueci minha senha', 'Enviaremos um código para criar uma nova senha.'),
      _Modo.novaSenha => ('Nova senha', 'Digite o código do e-mail e a nova senha. Também serve para aceitar convite.'),
    };

    final campos = <Widget>[];
    switch (_modo) {
      case _Modo.entrar:
        campos.addAll([
          _campo(_email, 'E-mail', dica: 'voce@loja.com.br', foco: true, autofill: const [AutofillHints.email]),
          _campo(_senha, 'Senha', senha: true, enviar: _entrar, autofill: const [AutofillHints.password]),
          _botao('Entrar', _entrar),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _link('Esqueci minha senha', () => _ir(_Modo.esqueci)),
            _link('Criar conta', () {
              _senha.clear();
              _ir(_Modo.criar);
            }),
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Cores.verdeClaro, borderRadius: BorderRadius.circular(8)),
            child: const Text(
              'Primeiro acesso neste aparelho? Enviamos um código de 6 dígitos para o seu e-mail antes de liberar.',
              style: TextStyle(fontSize: 13, color: Color(0xFF1D4537)),
            ),
          ),
        ]);
      case _Modo.codigoAparelho:
      case _Modo.verificarEmail:
        campos.addAll([
          _campo(_codigo, 'Código', dica: '000 000', foco: true, enviar: _modo == _Modo.codigoAparelho ? _confirmarAparelho : _verificar),
          _botao('Confirmar', _modo == _Modo.codigoAparelho ? _confirmarAparelho : _verificar),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _link('Reenviar código', _reenviar),
            _link('Voltar', () => _ir(_Modo.entrar)),
          ]),
        ]);
      case _Modo.criar:
        campos.addAll([
          _campo(_nome, 'Nome completo', foco: true),
          _campo(_email, 'E-mail', dica: 'voce@loja.com.br'),
          _campo(_senha, 'Senha', senha: true, dica: 'mínimo 8 caracteres'),
          _campo(_senha2, 'Confirmar senha', senha: true, enviar: _criar),
          _botao('Criar conta', _criar),
          const SizedBox(height: 8),
          _link('Já tenho conta', () => _ir(_Modo.entrar)),
        ]);
      case _Modo.esqueci:
        campos.addAll([
          _campo(_email, 'E-mail da conta', foco: true, enviar: _esqueci),
          _botao('Enviar código', _esqueci),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _link('Já tenho um código', () => _ir(_Modo.novaSenha)),
            _link('Voltar', () => _ir(_Modo.entrar)),
          ]),
        ]);
      case _Modo.novaSenha:
        campos.addAll([
          _campo(_email, 'E-mail da conta'),
          _campo(_codigo, 'Código', dica: '000 000', foco: true),
          _campo(_senha, 'Nova senha', senha: true, dica: 'mínimo 8 caracteres'),
          _campo(_senha2, 'Repetir nova senha', senha: true, enviar: _novaSenha),
          _botao('Salvar e sair de todos os aparelhos', _novaSenha),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _link('Reenviar código', _reenviar),
            _link('Voltar', () => _ir(_Modo.entrar)),
          ]),
        ]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(titulo, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(subtitulo, style: const TextStyle(fontSize: 15, color: Cores.texto2)),
        const SizedBox(height: 22),
        if (_mensagem != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Cores.azulClaro, borderRadius: BorderRadius.circular(8)),
            child: Text(_mensagem!, style: const TextStyle(fontSize: 13, color: Color(0xFF2D3E66))),
          ),
          const SizedBox(height: 16),
        ],
        ...campos,
        const SizedBox(height: 20),
        Center(
          child: TextButton.icon(
            onPressed: _configurarServidor,
            icon: const Icon(Icons.dns_outlined, size: 18, color: Cores.texto2),
            label: Text('Servidor: ${Sessao.eu.servidor}', style: const TextStyle(color: Cores.texto2, fontSize: 13)),
          ),
        ),
      ],
    );
  }
}

class _LadoEscuro extends StatelessWidget {
  const _LadoEscuro();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 480,
      color: Cores.escuro,
      padding: const EdgeInsets.all(52),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          LogoCaixa(),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Estoque e caixa com o mesmo número, em todo aparelho.',
                style: TextStyle(color: Colors.white, fontSize: 36, height: 1.15, fontWeight: FontWeight.w600)),
            SizedBox(height: 16),
            Text('Cada venda feita no Android ou no Windows baixa o estoque na hora. Ninguém vende o que já acabou.',
                style: TextStyle(color: Color(0xFFA9B3BC), fontSize: 16, height: 1.5)),
          ]),
          SizedBox(),
        ],
      ),
    );
  }
}

class LogoCaixa extends StatelessWidget {
  const LogoCaixa({super.key, this.tamanho = 40});
  final double tamanho;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: tamanho,
          height: tamanho,
          decoration: BoxDecoration(color: Cores.verdeVivo, borderRadius: BorderRadius.circular(tamanho / 4)),
          child: Icon(Icons.point_of_sale, color: Cores.escuro, size: tamanho * 0.55),
        ),
        const SizedBox(width: 12),
        Text('Controle de Caixa',
            style: TextStyle(color: Colors.white, fontSize: tamanho / 2.4, fontWeight: FontWeight.w600)),
      ]);
}
