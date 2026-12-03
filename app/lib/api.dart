import 'dart:convert';

import 'package:http/http.dart' as http;

/// Erro vindo do servidor, já com a mensagem em português para mostrar na tela.
class ApiErro implements Exception {
  ApiErro(this.status, this.codigo, this.mensagem, [this.detalhes]);
  final int status;
  final String codigo;
  final String mensagem;
  final dynamic detalhes;

  @override
  String toString() => mensagem;
}

/// Conversa com o servidor (HTTP + JSON).
class Api {
  Api(this.base);

  String base;
  String? token;

  /// Token do cadeado (valores de compra liberados por 30 min).
  String? custoToken;

  /// Chamado quando o servidor diz que o login expirou.
  void Function()? aoExpirar;

  Uri _uri(String caminho, [Map<String, String>? query]) {
    final u = Uri.parse('$base$caminho');
    return query == null ? u : u.replace(queryParameters: query);
  }

  Map<String, String> _cabecalhos([String tipo = 'application/json']) => {
        'Content-Type': tipo,
        if (token != null) 'Authorization': 'Bearer $token',
        if (custoToken != null) 'X-Custo': custoToken!,
      };

  Future<dynamic> get(String caminho, [Map<String, String>? query]) =>
      _enviar(() => http.get(_uri(caminho, query), headers: _cabecalhos()));

  Future<dynamic> post(String caminho, [Object? corpo]) =>
      _enviar(() => http.post(_uri(caminho), headers: _cabecalhos(), body: jsonEncode(corpo ?? const {})));

  Future<dynamic> patch(String caminho, [Object? corpo]) =>
      _enviar(() => http.patch(_uri(caminho), headers: _cabecalhos(), body: jsonEncode(corpo ?? const {})));

  Future<dynamic> delete(String caminho) => _enviar(() => http.delete(_uri(caminho), headers: _cabecalhos()));

  /// Envia texto puro (ex.: o XML da nota).
  Future<dynamic> postTexto(String caminho, String texto, String tipo) =>
      _enviar(() => http.post(_uri(caminho), headers: _cabecalhos(tipo), body: utf8.encode(texto)));

  Future<dynamic> _enviar(Future<http.Response> Function() fazer) async {
    http.Response r;
    try {
      r = await fazer().timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiErro(0, 'SEM_CONEXAO', 'Não consegui falar com o servidor ($base). Ele está ligado?');
    }
    dynamic corpo;
    if (r.bodyBytes.isNotEmpty) {
      try {
        corpo = jsonDecode(utf8.decode(r.bodyBytes));
      } catch (_) {
        corpo = null;
      }
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return corpo;
    final m = corpo is Map ? corpo : const {};
    final erro = ApiErro(
      r.statusCode,
      '${m['erro'] ?? 'ERRO'}',
      '${m['mensagem'] ?? 'Erro ${r.statusCode} no servidor.'}',
      m['detalhes'],
    );
    if (r.statusCode == 401 && token != null) aoExpirar?.call();
    throw erro;
  }
}
