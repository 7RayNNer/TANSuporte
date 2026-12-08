// TAN! Suporte: salva e carrega miniaturas locais (estilo AnyDesk) da última tela de cada cliente.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

/// Incrementado na janela principal quando qualquer sessão salva uma nova miniatura.
final RxInt tanPreviewVersion = 0.obs;

String? _tanPreviewDirPath;

Future<String?> _ensurePreviewDir() async {
  if (_tanPreviewDirPath != null) return _tanPreviewDirPath;
  try {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}tan_previews');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _tanPreviewDirPath = dir.path;
    return _tanPreviewDirPath;
  } catch (e) {
    debugPrint('tan_preview_cache: failed to prepare dir: $e');
    return null;
  }
}

String _sanitizePeerId(String id) =>
    id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');

Future<File?> tanPreviewFileFor(String peerId) async {
  final clean = _sanitizePeerId(peerId);
  if (clean.isEmpty) return null;
  final dir = await _ensurePreviewDir();
  if (dir == null) return null;
  return File('$dir${Platform.pathSeparator}$clean.png');
}

Future<File?> tanLoadExistingPreview(String peerId) async {
  try {
    final file = await tanPreviewFileFor(peerId);
    if (file != null && await file.exists() && await file.length() > 0) {
      return file;
    }
  } catch (e) {
    debugPrint('tan_preview_cache: load failed for $peerId: $e');
  }
  return null;
}

Future<void> tanNotifyPreviewUpdated(String peerId) async {
  try {
    final file = await tanPreviewFileFor(peerId);
    if (file != null) {
      await FileImage(file).evict();
    }
  } catch (_) {}
  tanPreviewVersion.value++;
}

Future<void> tanSavePreviewFromBoundary(
    GlobalKey boundaryKey, String peerId) async {
  try {
    final ctx = boundaryKey.currentContext;
    if (ctx == null) return;
    final renderObj = ctx.findRenderObject();
    if (renderObj is! RenderRepaintBoundary) return;
    final size = renderObj.size;
    if (size.width < 100 || size.height < 60) return;

    final ratio = (360.0 / size.width).clamp(0.15, 1.0);
    final image = await renderObj.toImage(pixelRatio: ratio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final file = await tanPreviewFileFor(peerId);
      if (file == null) return;
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(data.buffer.asUint8List(), flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    } finally {
      image.dispose();
    }

    try {
      await DesktopMultiWindow.invokeMethod(
          kMainWindowId, kWindowEventTanPreviewUpdated, peerId);
    } catch (_) {}
  } catch (e) {
    debugPrint('tan_preview_cache: capture failed for $peerId: $e');
  }
}

/// Widget de miniatura da última tela salva para um peer.
class TanPeerPreviewImage extends StatelessWidget {
  const TanPeerPreviewImage({
    Key? key,
    required this.peerId,
    required this.fallback,
    this.fit = BoxFit.cover,
  }) : super(key: key);

  final String peerId;
  final Widget fallback;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final version = tanPreviewVersion.value;
      return FutureBuilder<File?>(
        key: ValueKey('tan_prev_${peerId}_$version'),
        future: tanLoadExistingPreview(peerId),
        builder: (context, snap) {
          final file = snap.data;
          if (file == null) return fallback;
          return Image.file(
            file,
            key: ValueKey('tan_img_${peerId}_$version'),
            fit: fit,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => fallback,
          );
        },
      );
    });
  }
}
