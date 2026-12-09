// TAN! Suporte: tela operacional do tecnico em 2 colunas:
// esquerda = barra de ID com autocomplete + abas (Recentes / Favoritos / Online) + lista com miniaturas;
// direita  = painel continuo com preview 16:9 do PC selecionado, detalhes, acoes e "Este computador".
import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/tan_comum.dart';
import 'package:flutter_hbb/desktop/pages/tan_preview_cache.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:provider/provider.dart';

enum TanAbaLista { recentes, favoritos, online }

class TanConectar extends StatefulWidget {
  const TanConectar({Key? key, required this.aba, required this.onAbaChanged})
    : super(key: key);

  final TanAbaLista aba;
  final ValueChanged<TanAbaLista> onAbaChanged;

  @override
  State<TanConectar> createState() => _TanConectarState();
}

class _TanConectarState extends State<TanConectar> with WidgetsBindingObserver {
  final _idCtrl = TextEditingController();
  final _filtroCtrl = TextEditingController();
  late final FocusNode _idFoco;
  final LayerLink _acLink = LayerLink();
  final GlobalKey _idFieldKey = GlobalKey();

  OverlayEntry? _acOverlay;
  Timer? _timerOnline;
  late final Listenable _peersListenable;
  List<String> _favoritos = [];
  String _selectedId = '';
  String _buscaLista = '';
  bool _acAberto = false;
  int _acIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _peersListenable = Listenable.merge([
      gFFI.recentPeersModel,
      gFFI.favoritePeersModel,
    ]);
    _idFoco = FocusNode(onKeyEvent: _handleIdKeyEvent);
    _idFoco.addListener(_onIdFocusChange);
    _carregar();
    _timerOnline = Timer.periodic(const Duration(seconds: 20), (_) {
      _perguntarOnline();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _removerOverlay();
    _timerOnline?.cancel();
    _idFoco.removeListener(_onIdFocusChange);
    _idFoco.dispose();
    _idCtrl.dispose();
    _filtroCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (_acAberto) {
      _fecharAutocomplete();
    }
  }

  void _onIdFocusChange() {
    if (!_idFoco.hasFocus) {
      // Pequeno atraso para permitir clique no item do dropdown antes de fechar.
      Future.delayed(const Duration(milliseconds: 140), () {
        if (mounted && !_idFoco.hasFocus) {
          _fecharAutocomplete();
        }
      });
    } else if (_idCtrl.text.trim().isNotEmpty) {
      _abrirAutocomplete();
    }
  }

  Future<void> _carregar() async {
    await bind.mainLoadRecentPeers();
    await bind.mainLoadFavPeers();
    _favoritos = (await bind.mainGetFav()).toList();
    if (mounted) {
      _garantirSelecionado();
      setState(() {});
      _atualizarOverlay();
    }
    Future.delayed(const Duration(milliseconds: 600), _perguntarOnline);
  }

  List<Peer> _todosPeers() {
    final mapa = <String, Peer>{};
    for (final p in gFFI.recentPeersModel.peers) {
      mapa[p.id] = p;
    }
    for (final p in gFFI.favoritePeersModel.peers) {
      mapa.putIfAbsent(p.id, () => p);
    }
    return mapa.values.toList();
  }

  void _perguntarOnline() {
    final ids = _todosPeers().map((p) => p.id).toList();
    if (ids.isNotEmpty) bind.queryOnlines(ids: ids);
  }

  void _garantirSelecionado() {
    final todos = _todosPeers();
    if (todos.isEmpty) {
      _selectedId = '';
      return;
    }
    if (_selectedId.isEmpty || !todos.any((p) => p.id == _selectedId)) {
      _selectedId = todos.first.id;
    }
  }

  Peer? _peerSelecionado(List<Peer> todos) {
    if (todos.isEmpty) return null;
    for (final p in todos) {
      if (p.id == _selectedId) return p;
    }
    return todos.first;
  }

  bool _eIdNumerico(String s) {
    final limpo = tanSemEspacos(s.trim());
    return RegExp(r'^\d{6,12}$').hasMatch(limpo);
  }

  List<Peer> _sugestoesAutocomplete() {
    final raw = _idCtrl.text.trim();
    final compact = tanSemEspacos(raw).toLowerCase();
    if (compact.isEmpty) return const [];
    final rawLower = raw.toLowerCase();
    final todos = _todosPeers();
    final matches = todos.where((p) {
      return p.id.toLowerCase().contains(compact) ||
          p.alias.toLowerCase().contains(rawLower) ||
          p.hostname.toLowerCase().contains(rawLower) ||
          p.username.toLowerCase().contains(rawLower);
    }).toList();
    matches.sort((a, b) {
      final onlineDiff = (b.online ? 1 : 0) - (a.online ? 1 : 0);
      if (onlineDiff != 0) return onlineDiff;
      final favA = _favoritos.contains(a.id) ? 1 : 0;
      final favB = _favoritos.contains(b.id) ? 1 : 0;
      return favB - favA;
    });
    return matches.take(6).toList();
  }

  KeyEventResult _handleIdKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final sugestoes = _sugestoesAutocomplete();
    final limpo = tanSemEspacos(_idCtrl.text.trim());
    final mostraDireto =
        _eIdNumerico(_idCtrl.text) && !sugestoes.any((p) => p.id == limpo);
    final total = sugestoes.length + (mostraDireto ? 1 : 0);

    if (key == LogicalKeyboardKey.arrowDown && _acAberto && total > 0) {
      setState(() => _acIndex = (_acIndex + 1) % total);
      _atualizarOverlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp && _acAberto && total > 0) {
      setState(() => _acIndex = (_acIndex - 1 + total) % total);
      _atualizarOverlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _acAberto) {
      _fecharAutocomplete();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _abrirAutocomplete() {
    if (!_acAberto) {
      _acAberto = true;
      _acIndex = 0;
    }
    _atualizarOverlay();
  }

  void _fecharAutocomplete() {
    if (!_acAberto && _acOverlay == null) return;
    _acAberto = false;
    _removerOverlay();
  }

  void _removerOverlay() {
    _acOverlay?.remove();
    _acOverlay = null;
  }

  void _atualizarOverlay() {
    if (!mounted || !_acAberto || _idCtrl.text.trim().isEmpty) {
      _removerOverlay();
      return;
    }
    if (_acOverlay == null) {
      final overlay = Overlay.maybeOf(context);
      if (overlay == null) return;
      _acOverlay = OverlayEntry(builder: _buildAutocompleteOverlay);
      overlay.insert(_acOverlay!);
    } else {
      _acOverlay!.markNeedsBuild();
    }
  }

  void _conectarPorBarra({bool arquivos = false}) {
    final texto = _idCtrl.text.trim();
    if (texto.isEmpty) {
      final sel = _peerSelecionado(_todosPeers());
      if (sel != null) {
        _conectarPeer(sel.id, arquivos: arquivos);
      } else {
        _idFoco.requestFocus();
      }
      return;
    }
    final sugestoes = _sugestoesAutocomplete();
    final limpo = tanSemEspacos(texto);
    if (_acAberto && sugestoes.isNotEmpty && _acIndex < sugestoes.length) {
      _selecionarSugestao(sugestoes[_acIndex], arquivos: arquivos);
      return;
    }
    if (_eIdNumerico(texto)) {
      _fecharAutocomplete();
      connect(context, limpo, isFileTransfer: arquivos);
      return;
    }
    if (sugestoes.isNotEmpty) {
      _selecionarSugestao(sugestoes.first, arquivos: arquivos);
      return;
    }
    // Se nao casou com nada salvo, tenta conectar com o texto sem espacos (ex: ID curto/alias).
    _fecharAutocomplete();
    connect(context, limpo, isFileTransfer: arquivos);
  }

  void _selecionarSugestao(Peer peer, {bool arquivos = false}) {
    setState(() {
      _selectedId = peer.id;
      _idCtrl.text = formatID(peer.id);
      _idCtrl.selection = TextSelection.collapsed(offset: _idCtrl.text.length);
    });
    _fecharAutocomplete();
    connect(context, peer.id, isFileTransfer: arquivos);
  }

  void _conectarPeer(
    String id, {
    bool arquivos = false,
    bool forceRelay = false,
  }) {
    _fecharAutocomplete();
    connect(context, id, isFileTransfer: arquivos, forceRelay: forceRelay);
  }

  Future<void> _alternarFavorito(String id) async {
    final favs = (await bind.mainGetFav()).toList();
    if (!favs.remove(id)) favs.add(id);
    await bind.mainStoreFav(favs: favs);
    _favoritos = favs;
    await bind.mainLoadFavPeers();
    if (mounted) setState(() {});
  }

  Future<void> _remover(Peer p) async {
    if (widget.aba == TanAbaLista.favoritos) {
      await _alternarFavorito(p.id);
    } else {
      await bind.mainRemovePeer(id: p.id);
      await bind.mainLoadRecentPeers();
      if (mounted) {
        _garantirSelecionado();
        setState(() {});
      }
    }
  }

  void _renomear(Peer p) {
    renameDialog(
      oldName: p.alias,
      onSubmit: (nome) async {
        await bind.mainSetPeerAlias(id: p.id, alias: nome.trim());
        await _carregar();
      },
    );
  }

  String _nomePeer(Peer p) {
    if (p.alias.isNotEmpty) return p.alias;
    if (p.hostname.isNotEmpty) return p.hostname;
    return formatID(p.id);
  }

  String _detalhePeer(Peer p) {
    final partes = <String>[
      if (p.username.isNotEmpty) p.username,
      if (p.alias.isNotEmpty && p.hostname.isNotEmpty) p.hostname,
      if (p.platform.isNotEmpty) p.platform,
    ];
    return partes.join(' · ');
  }

  bool _combinaBuscaLista(Peer p) {
    final b = tanSemEspacos(_buscaLista).toLowerCase();
    if (b.isEmpty) return true;
    final raw = _buscaLista.trim().toLowerCase();
    return p.id.toLowerCase().contains(b) ||
        p.alias.toLowerCase().contains(raw) ||
        p.hostname.toLowerCase().contains(raw) ||
        p.username.toLowerCase().contains(raw);
  }

  Widget _buildAutocompleteOverlay(BuildContext ctx) {
    final c = TanCores.of(context);
    final escuro = Theme.of(context).brightness == Brightness.dark;
    final matchBg = escuro ? const Color(0xFF3C281E) : const Color(0xFFFCE1D2);
    final matchFg = escuro ? const Color(0xFFFF9A68) : const Color(0xFFB8420B);

    final box = _idFieldKey.currentContext?.findRenderObject() as RenderBox?;
    final width = box?.size.width ?? 360.0;

    final query = _idCtrl.text.trim();
    final limpo = tanSemEspacos(query);
    final sugestoes = _sugestoesAutocomplete();
    final mostraDireto =
        _eIdNumerico(query) && !sugestoes.any((p) => p.id == limpo);

    Widget textoDestacado(String texto, TextStyle base) {
      if (query.isEmpty) {
        return Text(
          texto,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: base,
        );
      }
      final idx = texto.toLowerCase().indexOf(query.toLowerCase());
      if (idx < 0) {
        return Text(
          texto,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: base,
        );
      }
      return RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: base,
          children: [
            TextSpan(text: texto.substring(0, idx)),
            TextSpan(
              text: texto.substring(idx, idx + query.length),
              style: base.copyWith(backgroundColor: matchBg, color: matchFg),
            ),
            TextSpan(text: texto.substring(idx + query.length)),
          ],
        ),
      );
    }

    return Positioned(
      width: width,
      child: CompositedTransformFollower(
        link: _acLink,
        showWhenUnlinked: false,
        offset: const Offset(0, 40),
        child: TextFieldTapRegion(
          child: Material(
            color: c.painel,
            elevation: 8,
            borderRadius: kTanRaioBloco,
            child: Container(
              decoration: BoxDecoration(
                color: c.painel,
                borderRadius: kTanRaioBloco,
                border: Border.all(color: c.linha),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (sugestoes.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: c.bloco,
                        border: Border(bottom: BorderSide(color: c.linha)),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Computadores sugeridos (${sugestoes.length})',
                              style: tanTexto(
                                context,
                                size: 11.5,
                                cor: c.textoVar,
                              ),
                            ),
                          ),
                          Text(
                            'Enter para conectar',
                            style: tanTexto(context, size: 11.5, cor: c.dica),
                          ),
                        ],
                      ),
                    ),
                    ...List.generate(sugestoes.length, (i) {
                      final p = sugestoes[i];
                      final ativo = i == _acIndex;
                      return TanToque(
                        onTap: () => _selecionarSugestao(p),
                        builder: (context, sobre) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: (ativo || sobre) ? c.selecionado : c.painel,
                            border: Border(
                              left: BorderSide(
                                color: (ativo || sobre)
                                    ? kTanLaranja
                                    : Colors.transparent,
                                width: 3,
                              ),
                              bottom: BorderSide(color: c.linha),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: p.online ? c.ok : c.dica,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    textoDestacado(
                                      _nomePeer(p),
                                      tanTexto(
                                        context,
                                        size: 12.5,
                                        peso: FontWeight.w600,
                                        cor: p.online ? c.texto : c.textoVar,
                                      ),
                                    ),
                                    if (_detalhePeer(p).isNotEmpty)
                                      textoDestacado(
                                        _detalhePeer(p),
                                        tanTexto(
                                          context,
                                          size: 11.5,
                                          cor: c.dica,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                formatID(p.id),
                                style:
                                    tanTexto(
                                      context,
                                      size: 11.5,
                                      cor: c.textoVar,
                                    ).copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                              const SizedBox(width: 8),
                              TanToque(
                                onTap: () =>
                                    _selecionarSugestao(p, arquivos: true),
                                builder: (context, sobreBtn) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: sobreBtn ? c.blocoSobre : c.bloco,
                                    borderRadius: kTanRaioPeca,
                                  ),
                                  child: Text(
                                    'Arquivos',
                                    style: tanTexto(
                                      context,
                                      size: 11.5,
                                      peso: FontWeight.w600,
                                      cor: c.textoVar,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                  if (mostraDireto)
                    TanToque(
                      onTap: () => _conectarPeer(limpo),
                      builder: (context, sobre) {
                        final ativo = _acIndex == sugestoes.length;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: (ativo || sobre) ? c.selecionado : c.painel,
                            border: Border(
                              left: BorderSide(
                                color: (ativo || sobre)
                                    ? kTanLaranja
                                    : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Conectar ao ID ${formatID(limpo)}',
                                  style: tanTexto(
                                    context,
                                    size: 12.5,
                                    peso: FontWeight.w600,
                                    cor: c.texto,
                                  ),
                                ),
                              ),
                              Text(
                                'Enter',
                                style: tanTexto(
                                  context,
                                  size: 11.5,
                                  peso: FontWeight.w600,
                                  cor: kTanLaranja,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  if (sugestoes.isEmpty && !mostraDireto)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Text(
                        'Nenhum computador salvo corresponde a "$query". Continue digitando o ID para conectar.',
                        style: tanTexto(context, size: 12, cor: c.dica),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _peersListenable,
      builder: (context, _) {
        final recentes = gFFI.recentPeersModel.peers;
        final favoritos = gFFI.favoritePeersModel.peers;
        final todos = _todosPeers();
        final onlineCount = todos.where((p) => p.online).length;

        final baseLista = switch (widget.aba) {
          TanAbaLista.recentes => recentes,
          TanAbaLista.favoritos => favoritos,
          TanAbaLista.online => todos.where((p) => p.online).toList(),
        };
        final filtrados = baseLista.where(_combinaBuscaLista).toList();
        final selecionado = _peerSelecionado(todos);

        return LayoutBuilder(
          builder: (context, constraints) {
            final estreita = constraints.maxWidth < 780;
            final larguraDireita = estreita ? 236.0 : 260.0;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: TanPainel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _barraConexao(context),
                        _barraFiltros(
                          context,
                          totalRecentes: recentes.length,
                          totalFavoritos: favoritos.length,
                          totalOnline: onlineCount,
                          estreita: estreita,
                        ),
                        Expanded(
                          child: filtrados.isEmpty
                              ? _listaVazia(context)
                              : ListView.builder(
                                  itemCount: filtrados.length,
                                  itemBuilder: (context, i) {
                                    final p = filtrados[i];
                                    return _LinhaComputador(
                                      peer: p,
                                      nome: _nomePeer(p),
                                      detalhe: _detalhePeer(p),
                                      selecionado: selecionado?.id == p.id,
                                      favorito: _favoritos.contains(p.id),
                                      onSelecionar: () {
                                        _fecharAutocomplete();
                                        setState(() => _selectedId = p.id);
                                      },
                                      onConectar: () => _conectarPeer(p.id),
                                      onConectarRelay: () =>
                                          _conectarPeer(p.id, forceRelay: true),
                                      onArquivos: () =>
                                          _conectarPeer(p.id, arquivos: true),
                                      onFavorito: () => _alternarFavorito(p.id),
                                      onRenomear: () => _renomear(p),
                                      onRemover: () => _remover(p),
                                      textoRemover:
                                          widget.aba == TanAbaLista.favoritos
                                          ? 'Tirar dos favoritos'
                                          : 'Remover dos recentes',
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: larguraDireita,
                  child: TanPainel(
                    padding: const EdgeInsets.all(13),
                    child: _painelDireito(context, selecionado),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _barraConexao(BuildContext context) {
    final c = TanCores.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.linha)),
      ),
      child: Row(
        children: [
          Expanded(
            child: CompositedTransformTarget(
              link: _acLink,
              child: SizedBox(
                key: _idFieldKey,
                height: 36,
                child: TextField(
                  controller: _idCtrl,
                  focusNode: _idFoco,
                  autofocus: true,
                  textAlignVertical: TextAlignVertical.center,
                  onChanged: (v) {
                    setState(() {
                      _acIndex = 0;
                      _acAberto = v.trim().isNotEmpty;
                    });
                    _atualizarOverlay();
                  },
                  onSubmitted: (_) => _conectarPorBarra(),
                  style:
                      tanTexto(
                        context,
                        size: 13,
                        peso: FontWeight.w600,
                        cor: c.titulo,
                      ).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Digite o ID ou nome do cliente',
                    hintStyle: tanTexto(context, size: 13, cor: c.dica),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          TanBotao(
            texto: 'Conectar',
            height: 36,
            onTap: () => _conectarPorBarra(),
          ),
          const SizedBox(width: 6),
          TanToque(
            dica: 'Abrir só a transferência de arquivos',
            onTap: () => _conectarPorBarra(arquivos: true),
            builder: (context, sobre) => Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sobre ? c.blocoSobre : c.bloco,
                borderRadius: kTanRaioPeca,
              ),
              child: Text(
                'Arquivos',
                style: tanTexto(
                  context,
                  size: 13,
                  peso: FontWeight.w600,
                  cor: c.titulo,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _barraFiltros(
    BuildContext context, {
    required int totalRecentes,
    required int totalFavoritos,
    required int totalOnline,
    required bool estreita,
  }) {
    final c = TanCores.of(context);
    Widget abaBtn(TanAbaLista aba, String texto) {
      final ativa = widget.aba == aba;
      return TanToque(
        onTap: () => widget.onAbaChanged(aba),
        builder: (context, sobre) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: ativa ? c.bloco : (sobre ? c.selecionado : null),
            borderRadius: kTanRaioPeca,
          ),
          child: Text(
            texto,
            style: tanTexto(
              context,
              size: 12.5,
              peso: FontWeight.w600,
              cor: ativa ? c.titulo : c.textoVar,
            ),
          ),
        ),
      );
    }

    final filtroCampo = SizedBox(
      width: estreita ? 136 : 172,
      height: 30,
      child: TextField(
        controller: _filtroCtrl,
        textAlignVertical: TextAlignVertical.center,
        onChanged: (v) => setState(() => _buscaLista = v),
        style: tanTexto(context, size: 12),
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Filtrar lista',
          hintStyle: tanTexto(context, size: 12, cor: c.dica),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 7,
          ),
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.linha)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  abaBtn(TanAbaLista.recentes, 'Recentes ($totalRecentes)'),
                  const SizedBox(width: 4),
                  abaBtn(TanAbaLista.favoritos, 'Favoritos ($totalFavoritos)'),
                  const SizedBox(width: 4),
                  abaBtn(TanAbaLista.online, 'Online ($totalOnline)'),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          filtroCampo,
        ],
      ),
    );
  }

  Widget _listaVazia(BuildContext context) {
    final c = TanCores.of(context);
    final texto = _buscaLista.trim().isNotEmpty
        ? 'Nenhum computador encontrado.'
        : switch (widget.aba) {
            TanAbaLista.recentes =>
              'Os computadores que você acessar aparecem aqui.',
            TanAbaLista.favoritos =>
              'Marque a estrela de um computador para ele aparecer aqui.',
            TanAbaLista.online => 'Nenhum computador salvo está online agora.',
          };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          texto,
          textAlign: TextAlign.center,
          style: tanTexto(context, size: 12.5, cor: c.dica),
        ),
      ),
    );
  }

  Widget _painelDireito(BuildContext context, Peer? peer) {
    final c = TanCores.of(context);
    final fav = peer != null && _favoritos.contains(peer.id);

    Widget metaLinha(String k, Widget v) => Container(
      height: 29,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.linha)),
      ),
      child: Row(
        children: [
          Text(k, style: tanTexto(context, size: 12, cor: c.textoVar)),
          const SizedBox(width: 8),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: v),
          ),
        ],
      ),
    );

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (peer != null) ...[
            // Mini preview 16:9 estilo AnyDesk
            TanToque(
              dica: 'Clique para conectar',
              onTap: () => _conectarPeer(peer.id),
              builder: (context, sobre) => AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  decoration: BoxDecoration(
                    color: c.fundo,
                    borderRadius: kTanRaioPeca,
                    border: Border.all(color: sobre ? kTanLaranja : c.linha),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TanPeerPreviewImage(
                        peerId: peer.id,
                        fallback: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.desktop_windows_outlined,
                              size: 22,
                              color: c.dica,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'Sem miniatura ainda',
                              style: tanTexto(context, size: 11.5, cor: c.dica),
                            ),
                            Text(
                              'Salva automaticamente ao conectar',
                              style: tanTexto(context, size: 11, cor: c.dica),
                            ),
                          ],
                        ),
                      ),
                      if (sobre)
                        Container(
                          color: const Color(0x94111317),
                          alignment: Alignment.center,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: c.botao,
                              borderRadius: kTanRaioPeca,
                            ),
                            child: Text(
                              'Conectar',
                              style: tanTexto(
                                context,
                                size: 12,
                                peso: FontWeight.w600,
                                cor: c.botaoTexto,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _nomePeer(peer),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tanTexto(
                          context,
                          size: 14,
                          peso: FontWeight.w600,
                          cor: c.titulo,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: peer.online ? c.ok : c.dica,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            peer.online ? 'Online' : 'Offline',
                            style: tanTexto(
                              context,
                              size: 11.5,
                              cor: peer.online ? c.ok : c.dica,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                TanIcone(
                  fav ? Icons.star_rounded : Icons.star_outline_rounded,
                  dica: fav ? 'Tirar dos favoritos' : 'Favoritar',
                  cor: fav ? kTanLaranja : null,
                  onTap: () => _alternarFavorito(peer.id),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.linha)),
              ),
              child: Column(
                children: [
                  metaLinha(
                    'ID',
                    TanLink(
                      formatID(peer.id),
                      onTap: () => tanCopiar(peer.id, 'ID copiado'),
                    ),
                  ),
                  metaLinha(
                    'Computador',
                    Text(
                      peer.hostname.isEmpty ? '—' : peer.hostname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tanTexto(context, size: 12),
                    ),
                  ),
                  metaLinha(
                    'Usuário',
                    Text(
                      peer.username.isEmpty ? '—' : peer.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tanTexto(context, size: 12),
                    ),
                  ),
                  metaLinha(
                    'Sistema',
                    Text(
                      peer.platform.isEmpty ? '—' : peer.platform,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tanTexto(context, size: 12),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TanBotao(
              texto: 'Conectar',
              height: 34,
              onTap: () => _conectarPeer(peer.id),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TanToque(
                    onTap: () => _conectarPeer(peer.id, arquivos: true),
                    builder: (context, sobre) => Container(
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sobre ? c.blocoSobre : c.bloco,
                        borderRadius: kTanRaioPeca,
                      ),
                      child: Text(
                        'Arquivos',
                        style: tanTexto(
                          context,
                          size: 12.5,
                          peso: FontWeight.w600,
                          cor: c.titulo,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TanToque(
                    onTap: () => _renomear(peer),
                    builder: (context, sobre) => Container(
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sobre ? c.blocoSobre : c.bloco,
                        borderRadius: kTanRaioPeca,
                      ),
                      child: Text(
                        'Renomear',
                        style: tanTexto(
                          context,
                          size: 12.5,
                          peso: FontWeight.w600,
                          cor: c.titulo,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ] else ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Selecione um computador na lista ou digite um ID ao lado para começar.',
                style: tanTexto(context, size: 12, cor: c.dica),
              ),
            ),
          ],
          ChangeNotifierProvider.value(
            value: gFFI.serverModel,
            child: Consumer<ServerModel>(
              builder: (context, model, _) => _esteComputador(context, model),
            ),
          ),
        ],
      ),
    );
  }

  Widget _esteComputador(BuildContext context, ServerModel model) {
    final c = TanCores.of(context);
    final mostraSenha =
        model.approveMode != 'click' &&
        model.verificationMethod != kUsePermanentPassword;
    return Container(
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.linha)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const TanRotulo('Este computador'),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: model.serverId,
            builder: (context, id, _) => Row(
              children: [
                Expanded(
                  child: SelectableText(
                    id.text.isEmpty ? '...' : id.text,
                    maxLines: 1,
                    style:
                        tanTexto(
                          context,
                          size: 14,
                          peso: FontWeight.w600,
                          cor: c.titulo,
                        ).copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ),
                TanLink(
                  'Copiar',
                  onTap: () => tanCopiar(tanSemEspacos(id.text), 'ID copiado'),
                ),
              ],
            ),
          ),
          if (mostraSenha) ...[
            const SizedBox(height: 4),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: model.serverPasswd,
              builder: (context, senha, _) => Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      senha.text,
                      maxLines: 1,
                      style: tanTexto(context, size: 12.5, cor: c.textoVar)
                          .copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ),
                  TanLink(
                    'Nova senha',
                    onTap: () => bind.mainUpdateTemporaryPassword(),
                  ),
                ],
              ),
            ),
          ],
          if (!bind.mainIsInstalled()) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TanLink(
                'Instalar neste computador',
                onTap: () => bind.mainGotoInstall(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LinhaComputador extends StatelessWidget {
  const _LinhaComputador({
    required this.peer,
    required this.nome,
    required this.detalhe,
    required this.selecionado,
    required this.favorito,
    required this.onSelecionar,
    required this.onConectar,
    required this.onConectarRelay,
    required this.onArquivos,
    required this.onFavorito,
    required this.onRenomear,
    required this.onRemover,
    required this.textoRemover,
  });

  final Peer peer;
  final String nome;
  final String detalhe;
  final bool selecionado;
  final bool favorito;
  final VoidCallback onSelecionar;
  final VoidCallback onConectar;
  final VoidCallback onConectarRelay;
  final VoidCallback onArquivos;
  final VoidCallback onFavorito;
  final VoidCallback onRenomear;
  final VoidCallback onRemover;
  final String textoRemover;

  @override
  Widget build(BuildContext context) {
    final c = TanCores.of(context);
    return GestureDetector(
      onDoubleTap: onConectar,
      child: TanToque(
        onTap: onSelecionar,
        builder: (context, sobre) => Container(
          height: 50,
          padding: const EdgeInsets.only(left: 11, right: 10),
          decoration: BoxDecoration(
            color: (selecionado || sobre) ? c.selecionado : null,
            border: Border(
              left: BorderSide(
                color: selecionado ? kTanLaranja : Colors.transparent,
                width: 3,
              ),
              bottom: BorderSide(color: c.linha),
            ),
          ),
          child: Row(
            children: [
              // Miniatura 48x28 do desktop + ponto de status no canto
              SizedBox(
                width: 48,
                height: 28,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 48,
                      height: 28,
                      decoration: BoxDecoration(
                        color: c.fundo,
                        borderRadius: kTanRaioPeca,
                        border: Border.all(color: c.linha),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: TanPeerPreviewImage(
                        peerId: peer.id,
                        fallback: Center(
                          child: Icon(
                            peer.online
                                ? Icons.desktop_windows_outlined
                                : Icons.desktop_access_disabled_outlined,
                            size: 15,
                            color: peer.online ? c.textoVar : c.dica,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: peer.online ? c.ok : c.dica,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.fundo, width: 1.2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nome,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tanTexto(
                        context,
                        size: 13,
                        peso: FontWeight.w600,
                        cor: peer.online ? c.texto : c.textoVar,
                      ),
                    ),
                    if (detalhe.isNotEmpty)
                      Text(
                        detalhe,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tanTexto(context, size: 11.5, cor: c.dica),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                formatID(peer.id),
                style: tanTexto(
                  context,
                  size: 12,
                  cor: c.textoVar,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(width: 6),
              TanIcone(
                favorito ? Icons.star_rounded : Icons.star_outline_rounded,
                dica: favorito ? 'Tirar dos favoritos' : 'Favoritar',
                cor: favorito ? kTanLaranja : null,
                onTap: onFavorito,
              ),
              Builder(
                builder: (context) => TanIcone(
                  Icons.more_horiz_rounded,
                  dica: 'Mais opções',
                  onTap: () => _menu(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _menu(BuildContext context) {
    final c = TanCores.of(context);
    final caixa = context.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final pos = caixa.localToGlobal(Offset.zero, ancestor: overlay);
    final rect = pos & caixa.size;
    PopupMenuItem<VoidCallback> item(
      String texto,
      VoidCallback acao, {
      bool perigo = false,
    }) => PopupMenuItem<VoidCallback>(
      value: acao,
      height: 36,
      child: Text(
        texto,
        style: tanTexto(context, size: 12.5, cor: perigo ? c.bad : c.texto),
      ),
    );
    showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
      items: [
        item('Conectar', onConectar),
        item('Conectar via relay', onConectarRelay),
        item('Transferir arquivos', onArquivos),
        item('Renomear', onRenomear),
        item(textoRemover, onRemover, perigo: true),
      ],
    ).then((acao) => acao?.call());
  }
}
