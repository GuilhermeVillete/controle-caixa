import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'api.dart';
import 'tempo_real.dart';

/// Quem está logado, em qual servidor, e o que pode fazer.
class Sessao extends ChangeNotifier {
  Sessao._();
  static final eu = Sessao._();

  late SharedPreferences _prefs;
  late Api api;

  /// Identidade deste aparelho (o servidor pede código por e-mail na primeira vez).
  String dispositivoId = '';
  String nomeAparelho = '';
  Map<String, dynamic>? usuario;

  /// true = cadeado aberto (valores de compra visíveis). Fecha sozinho depois de 30 min.
  final cadeado = ValueNotifier<bool>(false);
  Timer? _fechaCadeado;

  void abrirCadeado(String custoToken, int minutos) {
    api.custoToken = custoToken;
    _fechaCadeado?.cancel();
    _fechaCadeado = Timer(Duration(minutes: minutos), fecharCadeado);
    cadeado.value = true;
  }

  void fecharCadeado() {
    _fechaCadeado?.cancel();
    api.custoToken = null;
    cadeado.value = false;
  }

  bool get logado => usuario != null && api.token != null;
  String get nome => '${usuario?['nome'] ?? ''}';
  String get perfil => '${usuario?['perfilNome'] ?? ''}';
  Map get _permissoes => (usuario?['permissoes'] as Map?) ?? const {};
  bool pode(String permissao) => _permissoes[permissao] == true;
  num get descontoMax => (_permissoes['desconto_max'] as num?) ?? 0;

  Future<void> iniciar() async {
    _prefs = await SharedPreferences.getInstance();
    api = Api(_prefs.getString('servidor') ?? _servidorDoArquivo() ?? 'http://localhost:3000');
    api.aoExpirar = sair;

    dispositivoId = _prefs.getString('dispositivoId') ?? const Uuid().v4();
    await _prefs.setString('dispositivoId', dispositivoId);
    final sistema = Platform.isAndroid ? 'Android' : (Platform.isWindows ? 'Windows' : Platform.operatingSystem);
    nomeAparelho = '$sistema · ${Platform.localHostname}';

    final token = _prefs.getString('token');
    if (token != null) {
      api.token = token;
      try {
        usuario = Map<String, dynamic>.from(await api.get('/auth/eu') as Map);
      } catch (_) {
        api.token = null;
        usuario = null;
        await _prefs.remove('token');
      }
    }
  }

  String get servidor => api.base;

  /// Lê "servidor.txt" ao lado do .exe (vem pronto no .zip / pen drive).
  String? _servidorDoArquivo() {
    try {
      final pasta = File(Platform.resolvedExecutable).parent.path;
      final f = File('$pasta${Platform.pathSeparator}servidor.txt');
      if (!f.existsSync()) return null;
      final linha = f.readAsLinesSync().map((l) => l.trim()).firstWhere((l) => l.isNotEmpty && !l.startsWith('#'), orElse: () => '');
      return linha.isEmpty ? null : normalizarEndereco(linha);
    } catch (_) {
      return null;
    }
  }

  /// "192.168.0.10" -> "http://192.168.0.10:3000"; "meuapp.onrender.com" -> "https://meuapp.onrender.com"
  static String normalizarEndereco(String endereco) {
    var u = endereco.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    final local = RegExp(r'^(https?://)?(localhost|\d{1,3}(\.\d{1,3}){3})(:\d+)?$').hasMatch(u);
    if (!u.startsWith('http')) u = local ? 'http://$u' : 'https://$u';
    if (local && !RegExp(r':\d+$').hasMatch(u)) u = '$u:3000';
    return u;
  }

  Future<void> definirServidor(String endereco) async {
    final u = normalizarEndereco(endereco);
    api.base = u;
    await _prefs.setString('servidor', u);
    notifyListeners();
  }

  /// Guarda o token recebido no login e carrega permissões.
  Future<void> entrouCom(Map resposta) async {
    api.token = '${resposta['token']}';
    await _prefs.setString('token', api.token!);
    usuario = Map<String, dynamic>.from(await api.get('/auth/eu') as Map);
    TempoReal.eu.conectar();
    notifyListeners();
  }

  void sair() {
    fecharCadeado();
    api.token = null;
    usuario = null;
    _prefs.remove('token');
    TempoReal.eu.desconectar();
    notifyListeners();
  }

  /// Nome do caixa lembrado neste aparelho (ex.: "Caixa 1").
  String get caixaPadrao => _prefs.getString('caixa') ?? 'Caixa 1';
  Future<void> lembrarCaixa(String nome) => _prefs.setString('caixa', nome);
}
