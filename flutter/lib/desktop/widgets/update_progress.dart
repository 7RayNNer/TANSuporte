import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/tan_comum.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

final _isExtracting = false.obs;

String _formatBytesMB(int bytes) {
  final mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(1).replaceAll('.', ',')} MB';
}

void handleUpdate(String releasePageUrl) {
  _isExtracting.value = false;
  String downloadUrl =
      releasePageUrl.replaceFirst('/releases/tag/', '/releases/download/');
  String version = downloadUrl.substring(downloadUrl.lastIndexOf('/') + 1);
  final displayVersion = version.replaceFirst(RegExp(r'^tan-v?'), '');
  final String downloadFile =
      bind.mainGetCommonSync(key: 'download-file-$version');
  if (downloadFile.startsWith('error:')) {
    gFFI.dialogManager.dismissAll();
    gFFI.dialogManager.show((setState, close, context) {
      return CustomAlertDialog(
        title: const TanTitulo('Erro na atualização'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Text(
            'Não foi possível preparar a atualização. Tente novamente mais tarde.',
            style: tanTexto(context, size: 13),
          ),
        ),
        actions: [
          dialogButton('Fechar', onPressed: () => close(), isOutline: true),
        ],
      );
    });
    return;
  }
  downloadUrl = '$downloadUrl/$downloadFile';

  SimpleWrapper downloadId = SimpleWrapper('');
  SimpleWrapper<VoidCallback> onCanceled = SimpleWrapper(() {});
  gFFI.dialogManager.dismissAll();
  gFFI.dialogManager.show((setState, close, context) {
    return CustomAlertDialog(
        title: Obx(() => TanTitulo(_isExtracting.isTrue
            ? 'Preparando atualização...'
            : 'Atualizando TAN! Suporte')),
        content: SizedBox(
          width: 360,
          child: UpdateProgress(
            releasePageUrl,
            downloadUrl,
            downloadId,
            onCanceled,
            displayVersion: displayVersion,
          ),
        ).paddingOnly(top: 10),
        actions: [
          Obx(() => _isExtracting.isTrue
              ? const SizedBox.shrink()
              : dialogButton('Cancelar', onPressed: () async {
                  onCanceled.value();
                  await bind.mainSetCommon(
                      key: 'cancel-downloader', value: downloadId.value);
                  // Wait for the downloader to be removed.
                  for (int i = 0; i < 10; i++) {
                    await Future.delayed(const Duration(milliseconds: 300));
                    final isCanceled = 'error:Downloader not found' ==
                        await bind.mainGetCommon(
                            key: 'download-data-${downloadId.value}');
                    if (isCanceled) {
                      break;
                    }
                  }
                  close();
                }, isOutline: true)),
        ]);
  });
}

class UpdateProgress extends StatefulWidget {
  final String releasePageUrl;
  final String downloadUrl;
  final SimpleWrapper downloadId;
  final SimpleWrapper onCanceled;
  final String displayVersion;
  UpdateProgress(
      this.releasePageUrl, this.downloadUrl, this.downloadId, this.onCanceled,
      {Key? key, this.displayVersion = ''})
      : super(key: key);

  @override
  State<UpdateProgress> createState() => UpdateProgressState();
}

class UpdateProgressState extends State<UpdateProgress> {
  Timer? _timer;
  int? _totalSize;
  int _downloadedSize = 0;
  int _getDataFailedCount = 0;
  final String _eventKeyDownloadNewVersion = 'download-new-version';
  final String _eventKeyExtractUpdateDmg = 'extract-update-dmg';

  @override
  void initState() {
    super.initState();
    widget.onCanceled.value = () {
      cancelQueryTimer();
    };
    platformFFI.registerEventHandler(_eventKeyDownloadNewVersion,
        _eventKeyDownloadNewVersion, handleDownloadNewVersion,
        replace: true);
    bind.mainSetCommon(key: 'download-new-version', value: widget.downloadUrl);
    if (isMacOS) {
      platformFFI.registerEventHandler(_eventKeyExtractUpdateDmg,
          _eventKeyExtractUpdateDmg, handleExtractUpdateDmg,
          replace: true);
    }
  }

  @override
  void dispose() {
    cancelQueryTimer();
    platformFFI.unregisterEventHandler(
        _eventKeyDownloadNewVersion, _eventKeyDownloadNewVersion);
    if (isMacOS) {
      platformFFI.unregisterEventHandler(
          _eventKeyExtractUpdateDmg, _eventKeyExtractUpdateDmg);
    }
    super.dispose();
  }

  void cancelQueryTimer() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> handleDownloadNewVersion(Map<String, dynamic> evt) async {
    if (evt.containsKey('id')) {
      widget.downloadId.value = evt['id'] as String;
      _timer = Timer.periodic(const Duration(milliseconds: 300), (timer) {
        _updateDownloadData();
      });
    } else {
      if (evt.containsKey('error')) {
        _onError(evt['error'] as String);
      } else {
        // unreachable
        _onError('$evt');
      }
    }
  }

  // `isExtractDmg` is true when handling extract-update-dmg event.
  // It's a rare case that the dmg file is corrupted and cannot be extracted.
  void _onError(String error, {bool isExtractDmg = false}) {
    cancelQueryTimer();

    debugPrint(
        '${isExtractDmg ? "Extract" : "Download"} new version error: $error');
    final dialogManager = gFFI.dialogManager;

    close() {
      dialogManager.dismissAll();
    }

    retry() {
      dialogManager.dismissAll();
      handleUpdate(widget.releasePageUrl);
    }

    dialogManager.dismissAll();
    dialogManager.show(
      (setState, closeDialog, context) => CustomAlertDialog(
        title: const TanTitulo('Não foi possível atualizar'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Text(
            'Falha ao baixar a nova versão. Verifique sua conexão com a internet e tente novamente.',
            style: tanTexto(context, size: 13),
          ),
        ),
        actions: [
          if (!isExtractDmg)
            dialogButton('Tentar novamente', onPressed: retry),
          dialogButton('Fechar', onPressed: close, isOutline: true),
        ],
      ),
    );
  }

  void _updateDownloadData() {
    String err = '';
    String downloadData =
        bind.mainGetCommonSync(key: 'download-data-${widget.downloadId.value}');
    if (downloadData.startsWith('error:')) {
      err = downloadData.substring('error:'.length);
    } else {
      try {
        jsonDecode(downloadData).forEach((key, value) {
          if (key == 'total_size') {
            if (value != null && value is int) {
              _totalSize = value;
            }
          } else if (key == 'downloaded_size') {
            _downloadedSize = value as int;
          } else if (key == 'error') {
            if (value != null) {
              err = value.toString();
            }
          }
        });
      } catch (e) {
        _getDataFailedCount += 1;
        debugPrint(
            'Failed to get download data ${widget.downloadUrl}, error $e');
        if (_getDataFailedCount > 3) {
          err = e.toString();
        }
      }
    }
    if (err != '') {
      _onError(err);
    } else {
      if (_totalSize != null && _downloadedSize >= _totalSize!) {
        cancelQueryTimer();
        bind.mainSetCommon(
            key: 'remove-downloader', value: widget.downloadId.value);
        if (_totalSize == 0) {
          _onError('The download file size is 0.');
        } else {
          setState(() {});
          if (isMacOS) {
            bind.mainSetCommon(
                key: 'extract-update-dmg', value: widget.downloadUrl);
            _isExtracting.value = true;
          } else {
            updateMsgBox();
          }
        }
      } else {
        setState(() {});
      }
    }
  }

  void updateMsgBox() {
    var triggered = false;
    void applyUpdate() {
      if (triggered) return;
      triggered = true;
      debugPrint('Downloaded, update to new version now');
      gFFI.dialogManager.dismissAll();
      bind.mainSetCommon(key: 'update-me', value: widget.downloadUrl);
    }

    gFFI.dialogManager.dismissAll();
    gFFI.dialogManager.show((setState, close, context) {
      return CustomAlertDialog(
        title: const TanTitulo('Atualização pronta'),
        content: _TanUpdateReadyContent(
          displayVersion: widget.displayVersion,
          onTimeout: applyUpdate,
        ),
        actions: [
          dialogButton('Cancelar', onPressed: () => close(), isOutline: true),
          dialogButton('Atualizar agora', onPressed: applyUpdate),
        ],
      );
    });
  }

  Future<void> handleExtractUpdateDmg(Map<String, dynamic> evt) async {
    _isExtracting.value = false;
    if (evt.containsKey('err') && (evt['err'] as String).isNotEmpty) {
      _onError(evt['err'] as String, isExtractDmg: true);
    } else {
      updateMsgBox();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = TanCores.of(context);
    final double progress = _totalSize == null
        ? 0.0
        : (_totalSize == 0
            ? 1.0
            : (_downloadedSize / _totalSize!).clamp(0.0, 1.0));
    final versionLabel = widget.displayVersion.isNotEmpty
        ? 'Baixando versão v${widget.displayVersion}...'
        : 'Baixando nova versão...';
    final statusText = _isExtracting.isTrue
        ? 'Preparando arquivos de instalação...'
        : (_totalSize == null || _totalSize == 0)
            ? 'Conectando ao servidor...'
            : '${_formatBytesMB(_downloadedSize)} de ${_formatBytesMB(_totalSize!)}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _isExtracting.isTrue ? 'Preparando atualização...' : versionLabel,
                style: tanTexto(context, size: 12.5, cor: c.texto),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (!_isExtracting.isTrue && _totalSize != null && _totalSize! > 0)
              Text(
                '${(progress * 100).round()}%',
                style: tanTexto(context,
                    size: 12.5, peso: FontWeight.w700, cor: kTanLaranja),
              ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: kTanRaioPeca,
          child: LinearProgressIndicator(
            value: _isExtracting.isTrue ? null : progress,
            minHeight: 8,
            backgroundColor: c.bloco,
            valueColor: const AlwaysStoppedAnimation<Color>(kTanLaranja),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          statusText,
          style: tanTexto(context, size: 11.5, cor: c.textoVar),
        ),
      ],
    );
  }
}

class _TanUpdateReadyContent extends StatefulWidget {
  final String displayVersion;
  final VoidCallback onTimeout;

  const _TanUpdateReadyContent({
    required this.displayVersion,
    required this.onTimeout,
  });

  @override
  State<_TanUpdateReadyContent> createState() => _TanUpdateReadyContentState();
}

class _TanUpdateReadyContentState extends State<_TanUpdateReadyContent> {
  int _secondsLeft = 5;
  Timer? _countdown;

  @override
  void initState() {
    super.initState();
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        widget.onTimeout();
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  @override
  void dispose() {
    _countdown?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = TanCores.of(context);
    final ver = widget.displayVersion.isNotEmpty
        ? 'v${widget.displayVersion} '
        : '';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'A versão ${ver}do TAN! Suporte foi baixada e está pronta para instalar.',
            style: tanTexto(context, size: 13),
          ),
          const SizedBox(height: 8),
          Text(
            'O aplicativo será atualizado e reiniciado em $_secondsLeft s.',
            style: tanTexto(context, size: 12, cor: c.textoVar),
          ),
        ],
      ),
    );
  }
}
