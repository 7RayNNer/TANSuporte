// TAN! Suporte: configuracoes do tecnico, so o que ele usa. As opcoes sao as mesmas do RustDesk
// (mesmas chaves), so a tela e nossa.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_home_page.dart';
import 'package:flutter_hbb/desktop/pages/tan_comum.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';

class TanConfiguracoes extends StatefulWidget {
  const TanConfiguracoes({Key? key}) : super(key: key);

  @override
  State<TanConfiguracoes> createState() => _TanConfiguracoesState();
}

class _TanConfiguracoesState extends State<TanConfiguracoes> {
  @override
  Widget build(BuildContext context) {
    final tema = MyTheme.getThemeModePreference().toShortString();
    final qualidade = bind.mainGetUserDefaultOption(key: kOptionImageQuality);
    final ajustar =
        bind.mainGetUserDefaultOption(key: kOptionViewStyle) == 'adaptive';
    final abas = mainGetLocalBoolOptionSync(kOptionOpenNewConnInTabs);
    final copiarEntreSessoes =
        mainGetLocalBoolOptionSync(kOptionAllowSyncClipboardBetweenSessions);
    final ocultarInicial = getTanHideHomeOnConnect();
    final multiMonitorMode = getTanMultiMonitorMode();
    final permitirConfigRemota =
        bind.mainGetOptionSync(key: kOptionAllowRemoteConfigModification) !=
            'N';

    Widget opcaoMultiMonitor(String valor, String titulo, String desc) {
      final c = TanCores.of(context);
      final selecionado = multiMonitorMode == valor;
      return TanToque(
        onTap: () async {
          await bind.setLocalFlutterOption(
              k: kOptionTanMultiMonitorMode, v: valor);
          setTanMultiMonitorModeLocal(valor);
          await rustDeskWinManager.broadcastTanMultiMonitorMode(valor);
          if (mounted) setState(() {});
        },
        builder: (context, sobre) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selecionado
                ? kTanLaranja.withOpacity(0.10)
                : (sobre ? c.bloco : c.painel),
            borderRadius: kTanRaioBloco,
            border: Border.all(
              color: selecionado ? kTanLaranja : c.linha,
              width: selecionado ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 15,
                height: 15,
                margin: const EdgeInsets.only(top: 1, right: 10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selecionado ? kTanLaranja : c.dica,
                    width: selecionado ? 4.5 : 1.5,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: tanTexto(
                        context,
                        size: 13,
                        peso: FontWeight.w600,
                        cor: c.texto,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      desc,
                      style: tanTexto(
                        context,
                        size: 12,
                        cor: c.textoVar,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    permissao(String rotulo, String chave, {bool ultima = false}) => TanLinha(
          rotulo: rotulo,
          ultima: ultima,
          direita: TanChave(
            valor: mainGetBoolOptionSync(chave),
            onChanged: (v) async {
              await mainSetBoolOption(chave, v);
              setState(() {});
            },
          ),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const TanTitulo('Configurações', size: 15),
            const SizedBox(height: 20),
            const TanSubtitulo('Aparência'),
            const SizedBox(height: 10),
            const TanRotulo('Tema'),
            Align(
              alignment: Alignment.centerLeft,
              child: TanSegmentado<String>(
                opcoes: const [
                  ('light', 'Claro'),
                  ('dark', 'Escuro'),
                  ('system', 'Do Windows'),
                ],
                valor: tema,
                onChanged: (v) async {
                  await MyTheme.changeDarkMode(MyTheme.themeModeFromString(v));
                  setState(() {});
                },
              ),
            ),
            const SizedBox(height: 26),
            const TanSubtitulo('Sessão remota'),
            const SizedBox(height: 10),
            const TanRotulo('Qualidade padrão da imagem'),
            Align(
              alignment: Alignment.centerLeft,
              child: TanSegmentado<String>(
                opcoes: const [
                  (kRemoteImageQualityBest, 'Melhor imagem'),
                  (kRemoteImageQualityBalanced, 'Balanceada'),
                  (kRemoteImageQualityLow, 'Mais rápida'),
                ],
                valor: qualidade,
                onChanged: (v) async {
                  await bind.mainSetUserDefaultOption(
                      key: kOptionImageQuality, value: v);
                  setState(() {});
                },
              ),
            ),
            const SizedBox(height: 10),
            TanLinha(
              rotulo: 'Ajustar a tela do cliente à janela',
              direita: TanChave(
                valor: ajustar,
                onChanged: (v) async {
                  await bind.mainSetUserDefaultOption(
                      key: kOptionViewStyle,
                      value: v ? kRemoteViewStyleAdaptive : kRemoteViewStyleOriginal);
                  setState(() {});
                },
              ),
            ),
            TanLinha(
              rotulo: 'Abrir as conexões em abas de uma janela só',
              direita: TanChave(
                valor: abas,
                onChanged: (v) async {
                  await mainSetLocalBoolOption(kOptionOpenNewConnInTabs, v);
                  setState(() {});
                },
              ),
            ),
            TanLinha(
              rotulo:
                  'Copiar e colar texto e imagens entre sessões conectadas',
              direita: TanChave(
                valor: copiarEntreSessoes,
                onChanged: (v) async {
                  await bind.mainSetLocalOption(
                      key: kOptionAllowSyncClipboardBetweenSessions,
                      value: v ? 'Y' : 'N');
                  setState(() {});
                },
              ),
            ),
            TanLinha(
              rotulo:
                  'Fechar a janela inicial ao conectar (volta ao fechar todas as sessões)',
              ultima: true,
              direita: TanChave(
                valor: ocultarInicial,
                onChanged: (v) async {
                  await bind.setLocalFlutterOption(
                      k: kOptionTanHideHomeOnConnect, v: v ? 'Y' : '');
                  setState(() {});
                },
              ),
            ),
            const SizedBox(height: 18),
            const TanRotulo('Quando o cliente tiver 2 ou mais monitores'),
            const SizedBox(height: 4),
            opcaoMultiMonitor(
              kTanMultiMonitorSingleExtend,
              '1 janela + botão "2ª tela" (Padrão)',
              'Conecta sempre em 1 janela trocando 1 | 2. Quando quiser ver os dois monitores ao mesmo tempo, 1 clique abre a outra tela no seu 2º monitor.',
            ),
            opcaoMultiMonitor(
              kTanMultiMonitorSingleOnly,
              'Sempre em 1 janela (não ocupa seu 2º monitor)',
              'Mantém tudo em 1 janela com 1 | 2 | 1+2 e uma miniatura (PiP) ao vivo da outra tela no canto.',
            ),
            opcaoMultiMonitor(
              kTanMultiMonitorAutoExtend,
              'Abrir direto nos seus 2 monitores',
              'Ao conectar (se você também tiver 2 monitores), já abre Tela 1 no seu Monitor 1 e Tela 2 no seu Monitor 2 em janelas maximizadas.',
            ),
            const SizedBox(height: 26),
            const TanSubtitulo('Quando alguém acessar este computador'),
            const SizedBox(height: 6),
            if (!bind.mainIsInstalled())
              TanLinha(
                rotulo: 'Serviço do Windows (acesso fixo e admin)',
                direita: TanLink('Instalar',
                    onTap: () => bind.mainGotoInstall()),
              )
            else
              TanLinha(
                rotulo: 'Serviço do Windows',
                direita: Text('Instalado',
                    style: tanTexto(context,
                        size: 12.5,
                        peso: FontWeight.w600,
                        cor: TanCores.of(context).ok)),
              ),
            TanLinha(
              rotulo: 'Senha fixa',
              direita: TanLink('Definir', onTap: () => setPasswordDialog()),
            ),
            permissao('Permitir controle do teclado e do mouse',
                kOptionEnableKeyboard),
            permissao('Permitir transferência de arquivos',
                kOptionEnableFileTransfer),
            permissao('Permitir área de transferência (copiar e colar)',
                kOptionEnableClipboard),
            permissao('Permitir áudio', kOptionEnableAudio),
            TanLinha(
              rotulo: 'Permitir alterar configurações durante acesso remoto',
              ultima: true,
              direita: TanChave(
                valor: permitirConfigRemota,
                onChanged: (v) async {
                  await mainSetBoolOption(
                      kOptionAllowRemoteConfigModification, v);
                  setState(() {});
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
