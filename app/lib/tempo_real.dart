import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'sessao.dart';

/// Conexão ao vivo com o servidor: avisa na hora quando outro aparelho vende,
/// dá entrada ou muda preço.
class TempoReal extends ChangeNotifier {
  TempoReal._();
  static final eu = TempoReal._();

  io.Socket? _socket;
  bool conectado = false;
  List<Map<String, dynamic>> aparelhos = [];

  final _estoque = StreamController<Map<String, dynamic>>.broadcast();
  final _movimentos = StreamController<Map<String, dynamic>>.broadcast();

  /// { produtoIds: [...], motivo, em } — recarregar esses produtos.
  Stream<Map<String, dynamic>> get estoqueAlterado => _estoque.stream;

  /// { texto, em } — linha para "Movimentações em tempo real".
  Stream<Map<String, dynamic>> get movimentos => _movimentos.stream;

  void conectar() {
    desconectar();
    final s = Sessao.eu;
    final socket = io.io(
      s.api.base,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': s.api.token, 'dispositivo': s.nomeAparelho})
          .enableReconnection()
          .disableAutoConnect()
          .build(),
    );
    socket.onConnect((_) {
      conectado = true;
      notifyListeners();
    });
    socket.onDisconnect((_) {
      conectado = false;
      notifyListeners();
    });
    socket.on('estoque_alterado', (d) {
      if (d is Map) _estoque.add(Map<String, dynamic>.from(d));
    });
    socket.on('movimento', (d) {
      if (d is Map) _movimentos.add(Map<String, dynamic>.from(d));
    });
    socket.on('aparelhos', (d) {
      if (d is List) {
        aparelhos = d.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        notifyListeners();
      }
    });
    socket.connect();
    _socket = socket;
  }

  void desconectar() {
    _socket?.dispose();
    _socket = null;
    conectado = false;
    aparelhos = [];
    notifyListeners();
  }
}
