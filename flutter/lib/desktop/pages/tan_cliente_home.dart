// TAN! Suporte: tela inicial do executavel do cliente (modo "so receber conexao").
// Substitui o painel esquerdo padrao quando bind.isIncomingOnly() (ver desktop_home_page.dart).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/desktop_home_page.dart';
import 'package:flutter_hbb/desktop/pages/tan_comum.dart';
import 'package:flutter_hbb/desktop/widgets/update_progress.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:window_manager/window_manager.dart';

const _tanUrlCodigoFonte = 'https://github.com/7RayNNer/TANSuporte';

class TanClienteHome extends StatefulWidget {
  const TanClienteHome(
      {Key? key,
      required this.contentKey,
      required this.block,
      required this.onLayoutChanged})
      : super(key: key);

  /// Chave do conteudo medido para ajustar o tamanho da janela.
  final GlobalKey contentKey;
  final RxBool block;
  final VoidCallback onLayoutChanged;

  @override
  State<TanClienteHome> createState() => _TanClienteHomeState();
}

class _TanClienteHomeState extends State<TanClienteHome>
    with TanStatusPolling {
  Timer? _erroTimer;
  String _systemError = '';
  bool _fechando = false;

  @override
  void initState() {
    super.initState();
    _erroTimer = periodic_immediate(const Duration(seconds: 1), () async {
      final error = await bind.mainGetError();
      if (mounted && _systemError != error) {
        setState(() => _systemError = error);
        WidgetsBinding.instance
            .addPostFrameCallback((_) => widget.onLayoutChanged());
      }
    });
    WidgetsBinding.instance
        .addPostFrameCallback((_) => widget.onLayoutChanged());
  }

  @override
  void dispose() {
    _erroTimer?.cancel();
    super.dispose();
  }

  // O X da janela do cliente encerra o programa (no tecnico ele so esconde, como no RustDesk).
  Future<void> _fechar() async {
    if (_fechando) return;
    _fechando = true;
    try {
      await rustDeskWinManager.closeAllSubWindows();
    } catch (_) {}
    try {
      await gFFI.close();
    } catch (_) {}
    try {
      await bind.mainOnMainWindowClose();
    } catch (_) {}
    try {
      await windowManager.setPreventClose(false);
      await windowManager.close();
    } catch (_) {}
    SystemNavigator.pop();
    // https://github.com/flutter/flutter/issues/66631
    if (isWindows) {
      exit(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = TanCores.of(context);
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Container(
        width: 384,
        color: c.fundo,
        child: SingleChildScrollView(
          child: Column(
            key: widget.contentKey,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TanBarraTitulo(maximizar: false, onFechar: _fechar),
              buildRemoteBlock(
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
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: TanPainel(
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                        child: Consumer<ServerModel>(
                          builder: (context, model, _) =>
                              _corpo(context, model),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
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

  Widget _corpo(BuildContext context, ServerModel model) {
    final c = TanCores.of(context);
    final mostraSenha = model.approveMode != 'click' &&
        model.verificationMethod != kUsePermanentPassword;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TanTitulo('Seu acesso'),
        const SizedBox(height: 8),
        Text('Passe o ID e a senha para o técnico da TAN!.',
            style: tanTexto(context, size: 12.5, cor: c.textoVar)),
        const SizedBox(height: 14),
        const TanRotulo('Seu ID'),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: model.serverId,
          builder: (context, id, _) => TanBloco(
            height: 46,
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(id.text.isEmpty ? '...' : id.text,
                      maxLines: 1,
                      style: tanTexto(context,
                          size: 22, peso: FontWeight.w700, cor: c.titulo)),
                ),
                TanLink('Copiar',
                    onTap: () =>
                        tanCopiar(tanSemEspacos(id.text), 'ID copiado')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const TanRotulo('Senha'),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: model.serverPasswd,
          builder: (context, senha, _) => TanBloco(
            height: 42,
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                      mostraSenha ? senha.text : 'Aceite no aviso que vai aparecer',
                      maxLines: 1,
                      style: tanTexto(context,
                          size: mostraSenha ? 18 : 12.5,
                          peso:
                              mostraSenha ? FontWeight.w600 : FontWeight.w400)),
                ),
                if (mostraSenha) ...[
                  TanLink('Nova senha',
                      onTap: () => bind.mainUpdateTemporaryPassword()),
                  const SizedBox(width: 14),
                  TanLink('Copiar',
                      onTap: () => tanCopiar(senha.text, 'Senha copiada')),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        TanBotao(
          texto: 'Copiar ID e senha',
          icone: Icons.copy_rounded,
          height: 38,
          onTap: () {
            final id = tanSemEspacos(model.serverId.text);
            tanCopiar(
                mostraSenha
                    ? 'ID: $id\nSenha: ${model.serverPasswd.text}'
                    : 'ID: $id',
                'Copiado. Cole na conversa com o técnico.');
          },
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.linha))),
          child: Row(
            children: [
              Expanded(
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: TanEstado(tanStatus, curto: true))),
              Obx(() => stateGlobal.updateUrl.value.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: TanLink('Atualizar',
                          onTap: () =>
                              handleUpdate(stateGlobal.updateUrl.value)),
                    )),
              _linkAcessoFixo(),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'Derivado do RustDesk · GNU AGPL-3.0 (sem garantia)',
                style: tanTexto(context, size: 10.5, cor: c.dica),
              ),
            ),
            TanToque(
              onTap: () => launchUrlString(_tanUrlCodigoFonte),
              builder: (ctx, sobre) => Text(
                'Código-fonte',
                style: tanTexto(ctx, size: 10.5, cor: c.textoVar).copyWith(
                  decoration: sobre ? TextDecoration.underline : null,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// TAN! Suporte: acesso fixo (instalar e senha fixa) fica num link discreto, para o cliente comum
// nao instalar sem querer. A instalacao ainda pede o aviso do Windows.
Widget _linkAcessoFixo() => bind.mainIsInstalled()
    ? TanLink('Senha fixa', onTap: () => setPasswordDialog())
    : TanLink('Instalar acesso fixo', onTap: () => bind.mainGotoInstall());
