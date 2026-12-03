import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../sessao.dart';
import '../util.dart';
import '../widgets.dart';

/// 2.2 Usuários e perfis espelho (Adm, Gerente, Vendedor...).
class UsuariosTela extends StatefulWidget {
  const UsuariosTela({super.key});
  @override
  State<UsuariosTela> createState() => _UsuariosTelaState();
}

class _UsuariosTelaState extends State<UsuariosTela> {
  final _s = Sessao.eu;
  List<Map<String, dynamic>> _usuarios = [];
  List<Map<String, dynamic>> _perfis = [];

  /// Cópia editável das permissões de cada perfil, e quais foram mexidos.
  final _edicao = <int, Map<String, dynamic>>{};
  final _mexidos = <int>{};
  var _carregando = true;

  // Novo usuário
  final _nome = TextEditingController();
  final _email = TextEditingController();
  int? _perfilNovo;
  var _convite = true;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final u = listaDeMapas(await _s.api.get('/usuarios'));
      final p = listaDeMapas(await _s.api.get('/perfis'));
      if (!mounted) return;
      setState(() {
        _usuarios = u;
        _perfis = p;
        _edicao
          ..clear()
          ..addEntries(p.map((x) => MapEntry(inteiro(x['id']), Map<String, dynamic>.from(x['permissoes'] as Map))));
        _mexidos.clear();
        _perfilNovo ??= p.where((x) => x['nome'] == 'Vendedor').map((x) => inteiro(x['id'])).firstOrNull;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _carregando = false);
      avisar(context, '$e', erro: true);
    }
  }

  Future<void> _patchUsuario(Map<String, dynamic> u, Map<String, dynamic> dados, String sucesso) async {
    final ok = await executar(context, () => _s.api.patch('/usuarios/${u['id']}', dados), sucesso: sucesso);
    if (ok != null) _carregar();
  }

  Future<void> _criarUsuario() async {
    if (_perfilNovo == null) return;
    final ok = await executar(
      context,
      () => _s.api.post('/usuarios', {
        'nome': _nome.text.trim(),
        'email': _email.text.trim(),
        'perfilId': _perfilNovo,
        'enviarConvite': _convite,
      }),
      sucesso: _convite ? 'Usuário criado. Convite enviado por e-mail.' : 'Usuário criado.',
    );
    if (ok != null) {
      _nome.clear();
      _email.clear();
      _carregar();
    }
  }

  Future<void> _salvarPerfil(Map<String, dynamic> perfil) async {
    final id = inteiro(perfil['id']);
    final ok = await executar(context, () => _s.api.patch('/perfis/$id', {'permissoes': _edicao[id]}),
        sucesso: 'Perfil ${perfil['nome']} salvo. Vale para todos que usam ele.');
    if (ok != null) _carregar();
  }

  Future<void> _duplicar(Map<String, dynamic> origem) async {
    final r = await pedirCampos(
      context,
      titulo: 'Duplicar perfil ${origem['nome']}',
      explicacao: 'Cria um perfil novo com as mesmas permissões. Depois é só ajustar.',
      campos: [CampoDialogo('Nome do novo perfil', inicial: '${origem['nome']} 2')],
      botao: 'Duplicar',
    );
    if (r == null || !mounted) return;
    final ok = await executar(context, () => _s.api.post('/perfis', {'nome': r[0], 'copiarDe': origem['id']}),
        sucesso: 'Perfil ${r[0]} criado.');
    if (ok != null) _carregar();
  }

  bool _protegido(Map<String, dynamic> p) => p['sistema'] == true && p['nome'] == 'Adm';

  @override
  Widget build(BuildContext context) {
    if (_carregando) return const Carregando();
    return LayoutBuilder(builder: (context, c) {
      final ladoALado = c.maxWidth >= 1400;
      final larguraMatriz = 300.0 + 86 * _perfis.length;
      if (ladoALado) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: _tabelaUsuarios()),
                const SizedBox(height: 16),
                _novoUsuario(),
              ]),
            ),
            const SizedBox(width: 20),
            SizedBox(width: larguraMatriz.clamp(460.0, 680.0), child: _matriz()),
          ]),
        );
      }
      // Janela menor: uma coisa embaixo da outra, com rolagem.
      final alturaTabela = (64.0 * _usuarios.length + 70).clamp(200.0, 460.0);
      return ListView(padding: const EdgeInsets.all(20), children: [
        SizedBox(height: alturaTabela, child: _tabelaUsuarios()),
        const SizedBox(height: 16),
        _novoUsuario(),
        const SizedBox(height: 16),
        SizedBox(height: 820, child: _matriz()),
      ]);
    });
  }

  Widget _tabelaUsuarios() {
    return Painel(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(builder: (context, c) {
        final compacto = c.maxWidth < 820;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (compacto)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              decoration: const BoxDecoration(color: Cores.cabecalho, border: Border(bottom: BorderSide(color: Cores.borda))),
              child: Text('USUÁRIOS (${_usuarios.length})',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Cores.texto3, letterSpacing: 0.4)),
            )
          else
            CabecalhoTabela([
              celula(const Text('USUÁRIO')),
              celula(const Text('PERFIL'), largura: 170),
              celula(const Text('STATUS'), largura: 110),
              celula(const Text('ÚLTIMO ACESSO'), largura: 120),
              celula(const Text(''), largura: 150),
            ]),
          Expanded(
            child: ListView.builder(
              itemCount: _usuarios.length,
              itemBuilder: (_, i) => compacto ? _linhaCompacta(_usuarios[i]) : _linhaLarga(_usuarios[i]),
            ),
          ),
        ]);
      }),
    );
  }

  bool _souEu(Map<String, dynamic> u) => inteiro(u['id']) == inteiro(_s.usuario?['id']);
  int? _perfilDe(Map<String, dynamic> u) => u['perfil_id'] == null ? null : inteiro(u['perfil_id']);

  Widget _nomeEmail(Map<String, dynamic> u) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${u['nome']}${_souEu(u) ? ' (você)' : ''}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text('${u['email']}${u['email_verificado'] == true ? '' : ' · e-mail não confirmado'}',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Cores.texto2)),
      ]);

  Widget _seletorPerfil(Map<String, dynamic> u) {
    final atual = _perfilDe(u);
    return DropdownButton<int?>(
      value: atual,
      isExpanded: true,
      hint: const Text('Escolher perfil', style: TextStyle(color: Cores.laranja)),
      underline: const SizedBox(),
      items: [for (final p in _perfis) DropdownMenuItem(value: inteiro(p['id']), child: Text('${p['nome']}'))],
      onChanged: _souEu(u)
          ? null
          : (v) {
              if (v != null && v != atual) _patchUsuario(u, {'perfilId': v}, 'Perfil alterado.');
            },
    );
  }

  Widget _status(Map<String, dynamic> u) => switch ('${u['status']}') {
        'ativo' => const Pill('Ativo'),
        'bloqueado' => const Pill('Bloqueado', fundo: Cores.vermelhoClaro, cor: Cores.vermelho),
        _ => const Pill('Pendente', fundo: Cores.laranjaClaro, cor: Cores.laranja),
      };

  Widget _acao(Map<String, dynamic> u) {
    if (_souEu(u)) return _menuCadeado(u);
    final principal = switch ('${u['status']}') {
      'pendente' => TextButton(
          onPressed: _perfilDe(u) == null
              ? () => avisar(context, 'Escolha o perfil antes de liberar.', erro: true)
              : () => _patchUsuario(u, {'status': 'ativo'}, 'Acesso liberado.'),
          child: const Text('Liberar'),
        ),
      'ativo' => TextButton(
          style: TextButton.styleFrom(foregroundColor: Cores.vermelho),
          onPressed: () async {
            if (await confirmar(context, 'Bloquear ${u['nome']}?', 'Ele sai na hora de todos os aparelhos.',
                botao: 'Bloquear', perigo: true)) {
              _patchUsuario(u, {'status': 'bloqueado'}, 'Usuário bloqueado.');
            }
          },
          child: const Text('Bloquear'),
        ),
      _ => TextButton(
          onPressed: () => _patchUsuario(u, {'status': 'ativo'}, 'Usuário desbloqueado.'),
          child: const Text('Desbloquear'),
        ),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [principal, _menuCadeado(u)]);
  }

  /// "⋮" com a opção de zerar a senha do cadeado (quem esqueceu cria outra no próximo clique).
  Widget _menuCadeado(Map<String, dynamic> u) {
    if (u['tem_senha_cadeado'] != true) return const SizedBox(width: 32);
    return SizedBox(
      width: 32,
      child: PopupMenuButton<String>(
        tooltip: 'Mais opções',
        padding: EdgeInsets.zero,
        iconSize: 18,
        onSelected: (_) async {
          if (await confirmar(context, 'Zerar senha do cadeado de ${u['nome']}?',
              'No próximo clique no cadeado, ele cria uma senha nova de 4 números.', botao: 'Zerar')) {
            _patchUsuario(u, {'zerarSenhaCadeado': true}, 'Senha do cadeado zerada.');
          }
        },
        itemBuilder: (_) => const [PopupMenuItem(value: 'zerar', child: Text('Zerar senha do cadeado'))],
      ),
    );
  }

  Widget _linhaLarga(Map<String, dynamic> u) => Container(
        height: 60,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Cores.linha))),
        child: Row(children: [
          Expanded(child: _nomeEmail(u)),
          const SizedBox(width: 12),
          SizedBox(width: 170, child: _seletorPerfil(u)),
          SizedBox(width: 110, child: Align(alignment: Alignment.centerLeft, child: _status(u))),
          SizedBox(
            width: 120,
            child: Text(dataHora(u['ultimo_acesso']), style: const TextStyle(fontSize: 12, color: Cores.texto2)),
          ),
          SizedBox(width: 150, child: Align(alignment: Alignment.centerRight, child: _acao(u))),
        ]),
      );

  Widget _linhaCompacta(Map<String, dynamic> u) => Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Cores.linha))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: _nomeEmail(u)),
            const SizedBox(width: 8),
            _status(u),
          ]),
          Row(children: [
            Expanded(child: _seletorPerfil(u)),
            const SizedBox(width: 8),
            _acao(u),
          ]),
        ]),
      );

  Widget _novoUsuario() {
    return Painel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        const Text('Novo usuário', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(width: 220, child: TextField(controller: _nome, decoration: const InputDecoration(labelText: 'Nome'))),
          SizedBox(width: 240, child: TextField(controller: _email, decoration: const InputDecoration(labelText: 'E-mail'))),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<int>(
              value: _perfilNovo,
              decoration: const InputDecoration(labelText: 'Copiar permissões de'),
              items: [for (final p in _perfis) DropdownMenuItem(value: inteiro(p['id']), child: Text('${p['nome']} (espelho)'))],
              onChanged: (v) => setState(() => _perfilNovo = v),
            ),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Checkbox(value: _convite, onChanged: (v) => setState(() => _convite = v ?? true)),
            const Text('Enviar convite por e-mail'),
          ]),
          FilledButton(onPressed: _criarUsuario, child: const Text('Criar usuário')),
        ]),
      ]),
    );
  }

  Widget _matriz() {
    const larguraPerfil = 86.0;
    return Painel(
      child: TabelaRolavel(
        larguraMinima: 260 + larguraPerfil * _perfis.length,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: Text('Perfis espelho', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
          PopupMenuButton<Map<String, dynamic>>(
            tooltip: 'Duplicar perfil',
            onSelected: _duplicar,
            itemBuilder: (_) => [for (final p in _perfis) PopupMenuItem(value: p, child: Text('Copiar de ${p['nome']}'))],
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.copy, size: 16),
                SizedBox(width: 6),
                Text('Duplicar perfil'),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 4),
        const Text('Mudou o espelho, muda para todos que usam ele. O Adm não pode ser alterado.',
            style: TextStyle(fontSize: 12, color: Cores.texto2)),
        const SizedBox(height: 12),
        DefaultTextStyle(
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Cores.texto3),
          child: Row(children: [
            const Expanded(child: Text('PERMISSÃO')),
            for (final p in _perfis)
              SizedBox(
                width: larguraPerfil,
                child: Text('${p['nome']}\n${p['usuarios']} usuário(s)', textAlign: TextAlign.center),
              ),
          ]),
        ),
        const Divider(height: 16),
        Expanded(
          child: ListView(children: [
            for (final entrada in rotulosPermissoes.entries)
              SizedBox(
                height: 40,
                child: Row(children: [
                  Expanded(child: Text(entrada.value, style: const TextStyle(fontSize: 14))),
                  for (final p in _perfis)
                    SizedBox(
                      width: larguraPerfil,
                      child: Checkbox(
                        value: _edicao[inteiro(p['id'])]?[entrada.key] == true,
                        onChanged: _protegido(p)
                            ? null
                            : (v) => setState(() {
                                  _edicao[inteiro(p['id'])]![entrada.key] = v == true;
                                  _mexidos.add(inteiro(p['id']));
                                }),
                      ),
                    ),
                ]),
              ),
            SizedBox(
              height: 52,
              child: Row(children: [
                const Expanded(child: Text('Desconto máximo (%)', style: TextStyle(fontSize: 14))),
                for (final p in _perfis)
                  SizedBox(
                    width: larguraPerfil,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: TextFormField(
                        key: ValueKey('desc-${p['id']}-${p['permissoes']}'),
                        initialValue: '${_edicao[inteiro(p['id'])]?['desconto_max'] ?? 0}',
                        enabled: !_protegido(p),
                        textAlign: TextAlign.center,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (t) => setState(() {
                          _edicao[inteiro(p['id'])]!['desconto_max'] = int.tryParse(t) ?? 0;
                          _mexidos.add(inteiro(p['id']));
                        }),
                      ),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
        const Divider(height: 16),
        Row(children: [
          const Expanded(child: SizedBox()),
          for (final p in _perfis)
            SizedBox(
              width: larguraPerfil,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FilledButton(
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 36)),
                  onPressed: _mexidos.contains(inteiro(p['id'])) ? () => _salvarPerfil(p) : null,
                  child: const Text('Salvar', style: TextStyle(fontSize: 13)),
                ),
              ),
            ),
        ]),
      ]),
      ),
    );
  }
}
