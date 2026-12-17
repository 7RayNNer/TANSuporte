// TAN! Suporte: tela "Sobre". Mantem o aviso da licenca AGPL-3.0 com o link do codigo-fonte,
// como a licenca exige, sem citar o projeto de origem na interface.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/tan_comum.dart';
import 'package:flutter_hbb/desktop/widgets/update_progress.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher_string.dart';

const _servidorPadrao = 'suporteremoto.tansistemas.com.br';
const _urlCodigoFonte = 'https://github.com/7RayNNer/TANSuporte';
const _urlLicenca = 'https://github.com/7RayNNer/TANSuporte/blob/tan/LICENCE';
const _sobreHandlerKey = 'tan_sobre';

String _tanServidorAtual() {
  final configurado =
      bind.mainGetOptionSync(key: 'custom-rendezvous-server').trim();
  return configurado.isNotEmpty ? configurado : _servidorPadrao;
}

/// Modal compacto "Sobre" para o executavel do cliente (sem barra lateral).
Future<void> mostrarTanSobreCliente(BuildContext context) {
  final versao = bind.mainGetBuildinOption(key: 'tan-versao');
  final servidor = _tanServidorAtual();
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black26,
    builder: (ctx) {
      final c = TanCores.of(ctx);
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 344),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            decoration: BoxDecoration(
              color: c.painel,
              borderRadius: kTanRaioBloco,
              border: Border.all(color: c.linha),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ClipRRect(
                        borderRadius: kTanRaioPeca,
                        child:
                            SizedBox(width: 30, height: 30, child: loadIcon(30))),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('TAN! Suporte',
                              style: tanTexto(ctx,
                                  size: 14,
                                  peso: FontWeight.w700,
                                  cor: c.titulo)),
                          Text('Acesso remoto da TAN!',
                              style: tanTexto(ctx,
                                  size: 11.5, cor: c.textoVar)),
                        ],
                      ),
                    ),
                    TanIcone(Icons.close_rounded,
                        dica: 'Fechar',
                        tamanho: 16,
                        largura: 28,
                        altura: 28,
                        onTap: () => Navigator.of(ctx).pop()),
                  ],
                ),
                const SizedBox(height: 12),
                TanLinha(
                    rotulo: 'Versão',
                    direita: Text(versao, style: tanTexto(ctx, size: 12.5))),
                TanLinha(
                    rotulo: 'Servidor',
                    ultima: true,
                    direita: Text(servidor,
                        style: tanTexto(ctx, size: 12, cor: c.textoVar))),
                const SizedBox(height: 14),
                const _TanRodapeLicenca(),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _TanRodapeLicenca extends StatelessWidget {
  const _TanRodapeLicenca();

  @override
  Widget build(BuildContext context) {
    final c = TanCores.of(context);
    final cor = Color.lerp(c.dica, c.painel, 0.42)!;
    final estilo = tanTexto(context, size: 9.5, cor: cor);

    Widget link(String texto, String url) => TanToque(
          onTap: () => launchUrlString(url),
          builder: (ctx, sobre) => Text(
            texto,
            style: tanTexto(ctx, size: 9.5, cor: sobre ? c.dica : cor).copyWith(
              decoration: sobre ? TextDecoration.underline : null,
              decorationColor: c.dica,
            ),
          ),
        );

    return Wrap(
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Derivado do RustDesk · ', style: estilo),
        link('GNU AGPL-3.0', _urlLicenca),
        Text(' (sem garantia) · ', style: estilo),
        link('Código-fonte', _urlCodigoFonte),
      ],
    );
  }
}

class TanSobre extends StatefulWidget {
  const TanSobre({Key? key}) : super(key: key);

  @override
  State<TanSobre> createState() => _TanSobreState();
}

class _TanSobreState extends State<TanSobre> {
  bool _procurando = false;
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    platformFFI.registerEventHandler(
        kCheckSoftwareUpdateFinish, _sobreHandlerKey, _onUpdateEvent,
        replace: true);
  }

  @override
  void dispose() {
    _timeout?.cancel();
    platformFFI.unregisterEventHandler(
        kCheckSoftwareUpdateFinish, _sobreHandlerKey);
    super.dispose();
  }

  Future<void> _onUpdateEvent(Map<String, dynamic> evt) async {
    if (!mounted || !_procurando) return;
    _timeout?.cancel();
    _timeout = null;
    setState(() => _procurando = false);
    final url = (evt['url'] as String?) ?? '';
    final status = (evt['status'] as String?) ?? '';
    final error = (evt['error'] as String?) ?? '';
    if (error.isNotEmpty) {
      debugPrint('TAN update check error: $error');
      showToast('Não foi possível verificar atualizações.');
    } else if (status == 'dev') {
      showToast('Build de desenvolvimento (sem atualização automática).');
    } else if (url.isEmpty) {
      showToast('Você já está na versão mais nova.');
    }
  }

  String get _servidor => _tanServidorAtual();

  Future<void> _procurar() async {
    _timeout?.cancel();
    setState(() => _procurando = true);
    _timeout = Timer(const Duration(seconds: 20), () {
      if (!mounted || !_procurando) return;
      setState(() => _procurando = false);
      showToast('Não foi possível verificar atualizações.');
    });
    bind.mainGetSoftwareUpdateUrl();
  }

  @override
  Widget build(BuildContext context) {
    final c = TanCores.of(context);
    final versao = bind.mainGetBuildinOption(key: 'tan-versao');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                    borderRadius: kTanRaioBloco,
                    child: SizedBox(width: 52, height: 52, child: loadIcon(52))),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TAN! Suporte',
                        style: tanTexto(context,
                            size: 18, peso: FontWeight.w700, cor: c.titulo)),
                    const SizedBox(height: 2),
                    Text('Acesso remoto da TAN!',
                        style: tanTexto(context, size: 12.5, cor: c.textoVar)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 22),
            TanLinha(
                rotulo: 'Versão',
                direita: Text(versao, style: tanTexto(context, size: 13))),
            TanLinha(
                rotulo: 'Servidor',
                direita: Text(_servidor,
                    style: tanTexto(context, size: 13, cor: c.textoVar))),
            TanLinha(
                rotulo: 'Este computador',
                direita: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: gFFI.serverModel.serverId,
                  builder: (context, id, _) => SelectableText(
                      id.text.isEmpty ? '...' : formatID(id.text),
                      style: tanTexto(context, size: 13)),
                )),
            TanLinha(
              rotulo: 'Atualizações',
              ultima: true,
              direita: Obx(() => stateGlobal.updateUrl.value.isNotEmpty
                  ? TanLink('Atualizar agora',
                      onTap: () => handleUpdate(stateGlobal.updateUrl.value))
                  : _procurando
                      ? Text('Procurando...',
                          style: tanTexto(context, size: 12, cor: c.dica))
                      : TanLink('Procurar agora', onTap: _procurar)),
            ),
            const SizedBox(height: 28),
            const _TanRodapeLicenca(),
          ],
        ),
      ),
    );
  }
}
