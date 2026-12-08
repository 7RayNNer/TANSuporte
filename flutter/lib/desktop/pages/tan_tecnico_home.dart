// TAN! Suporte: janela principal do tecnico. Barra de titulo propria, rail fino lateral e
// tela operacional em 2 colunas (Acesso / Favoritos), alem de Configuracoes e Sobre.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/tan_comum.dart';
import 'package:flutter_hbb/desktop/pages/tan_configuracoes.dart';
import 'package:flutter_hbb/desktop/pages/tan_conectar.dart';
import 'package:flutter_hbb/desktop/pages/tan_sobre.dart';
import 'package:flutter_hbb/desktop/widgets/update_progress.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';

enum TanTela { acesso, favoritos, configuracoes, sobre }

class TanTecnicoHome extends StatefulWidget {
  const TanTecnicoHome({Key? key, required this.block}) : super(key: key);

  final RxBool block;

  @override
  State<TanTecnicoHome> createState() => _TanTecnicoHomeState();
}

class _TanTecnicoHomeState extends State<TanTecnicoHome>
    with TanStatusPolling {
  TanTela _tela = TanTela.acesso;
  TanAbaLista _abaLista = TanAbaLista.recentes;
  Timer? _erroTimer;
  String _systemError = '';

  String get _versao => bind.mainGetBuildinOption(key: 'tan-versao');

  @override
  void initState() {
    super.initState();
    _erroTimer = periodic_immediate(const Duration(seconds: 1), () async {
      final error = await bind.mainGetError();
      if (mounted && _systemError != error) {
        setState(() => _systemError = error);
      }
    });
  }

  @override
  void dispose() {
    _erroTimer?.cancel();
    super.dispose();
  }

  void _abrirTela(TanTela tela) {
    setState(() {
      _tela = tela;
      if (tela == TanTela.favoritos) {
        _abaLista = TanAbaLista.favoritos;
      } else if (tela == TanTela.acesso && _abaLista == TanAbaLista.favoritos) {
        _abaLista = TanAbaLista.recentes;
      }
    });
  }

  void _onAbaListaMudou(TanAbaLista aba) {
    setState(() {
      _abaLista = aba;
      if (_tela == TanTela.acesso || _tela == TanTela.favoritos) {
        _tela =
            aba == TanAbaLista.favoritos ? TanTela.favoritos : TanTela.acesso;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = TanCores.of(context);
    final mostraOperacional =
        _tela == TanTela.acesso || _tela == TanTela.favoritos;
    return Container(
      color: c.fundo,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TanBarraTitulo(
            complemento: 'Técnico · v$_versao',
            direita: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // versao nova nas releases da TAN (src/tan_update.rs)
                Obx(() => stateGlobal.updateUrl.value.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: TanToque(
                          dica: 'Baixar e instalar nova versão',
                          onTap: () =>
                              handleUpdate(stateGlobal.updateUrl.value),
                          builder: (context, sobre) => Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: sobre ? c.blocoSobre : c.bloco,
                              border: Border.all(color: c.linha),
                              borderRadius: kTanRaioPeca,
                            ),
                            child: Text(
                              'Atualizar',
                              style: tanTexto(context,
                                  size: 11.5,
                                  peso: FontWeight.w600,
                                  cor: kTanLaranja),
                            ),
                          ),
                        ),
                      )),
                TanEstado(tanStatus, curto: true),
              ],
            ),
          ),
          Expanded(
            child: buildRemoteBlock(
              block: widget.block,
              mask: true,
              use: canBeBlocked,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_systemError.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                      child: _bannerErro(context, _systemError),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: 46, child: _rail(context)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: mostraOperacional
                                ? TanConectar(
                                    aba: _abaLista,
                                    onAbaChanged: _onAbaListaMudou,
                                  )
                                : TanPainel(child: _conteudoSecundario()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bannerErro(BuildContext context, String erro) {
    final c = TanCores.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: c.painel,
        border: Border.all(color: c.bad),
        borderRadius: kTanRaioPeca,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded, size: 15, color: c.bad),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(translate(erro),
                style: tanTexto(context, size: 12, cor: c.bad)),
          ),
        ],
      ),
    );
  }

  Widget _conteudoSecundario() {
    return switch (_tela) {
      TanTela.configuracoes => const TanConfiguracoes(),
      TanTela.sobre => const TanSobre(),
      _ => const SizedBox.shrink(),
    };
  }

  Widget _rail(BuildContext context) {
    Widget item(TanTela tela, IconData icone, String dica) => _ItemRail(
          icone: icone,
          dica: dica,
          ativo: _tela == tela,
          onTap: () => _abrirTela(tela),
        );
    return TanPainel(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          item(TanTela.acesso, Icons.desktop_windows_outlined, 'Acesso remoto'),
          item(TanTela.favoritos, Icons.star_outline_rounded, 'Favoritos'),
          const Spacer(),
          item(TanTela.configuracoes, Icons.tune_rounded, 'Configurações'),
          item(TanTela.sobre, Icons.info_outline_rounded, 'Sobre'),
        ],
      ),
    );
  }
}

class _ItemRail extends StatelessWidget {
  const _ItemRail({
    required this.icone,
    required this.dica,
    required this.ativo,
    required this.onTap,
  });

  final IconData icone;
  final String dica;
  final bool ativo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = TanCores.of(context);
    return TanToque(
      dica: dica,
      onTap: onTap,
      builder: (context, sobre) => Container(
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: ativo || sobre ? c.selecionado : null,
          border: Border(
            left: BorderSide(
              color: ativo ? kTanLaranja : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Icon(icone, size: 18, color: ativo ? kTanLaranja : c.titulo),
      ),
    );
  }
}
