import 'package:flutter/material.dart';

import '../../core/services/update_service.dart';
import '../../core/theme/app_theme.dart';

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.release});

  final ReleaseInfo release;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  String? _statusText;
  String? _error;

  Future<void> _downloadAndOpen() async {
    final asset = widget.release.matchedAsset;
    if (asset == null) {
      await UpdateService.openPathOrUrl(widget.release.htmlUrl);
      if (mounted) Navigator.of(context).pop();
      return;
    }

    setState(() {
      _downloading = true;
      _progress = 0;
      _error = null;
      _statusText = '正在下载 ${asset.name}...';
    });

    try {
      final path = await UpdateService.downloadAsset(
        asset,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _statusText = '下载完成：$path，正在打开安装包...';
      });
      await UpdateService.openPathOrUrl(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = '下载失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final asset = widget.release.matchedAsset;

    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.border),
      ),
      child: SizedBox(
        width: 460,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.system_update_alt, size: 18, color: p.accent),
                  const SizedBox(width: 8),
                  Text(
                    '发现新版本 v${widget.release.version}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '当前 v${UpdateService.currentVersion}',
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 200),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.canvas,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    widget.release.notes,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ),
              if (_downloading || _statusText != null || _error != null) ...[
                const SizedBox(height: 12),
                if (_downloading)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: _progress > 0 ? _progress : null,
                      minHeight: 4,
                    ),
                  ),
                if (_statusText != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _downloading
                        ? '$_statusText ${(100 * _progress).toStringAsFixed(0)}%'
                        : _statusText!,
                    style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _error!,
                    style: TextStyle(fontSize: 11.5, color: p.danger),
                  ),
                ],
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  TextButton(
                    onPressed: () =>
                        UpdateService.openPathOrUrl(widget.release.htmlUrl),
                    child: const Text('前往 GitHub 查看'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _downloading
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('稍后'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _downloading ? null : _downloadAndOpen,
                    icon: const Icon(Icons.download_rounded, size: 15),
                    label: Text(
                      asset != null ? '下载并安装' : '前往下载',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
