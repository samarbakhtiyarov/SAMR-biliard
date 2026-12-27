import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'api_service.dart';

class AppUpdaterService {
  AppUpdaterService._();

  /// Compares semantic versions like "1.2.0" vs "1.1.0" (ignores leading 'v' and '+build').
  static bool isNewerVersion(String remote, String current) {
    final rParts = _parseVersion(remote);
    final cParts = _parseVersion(current);
    for (int i = 0; i < 3; i++) {
      if (rParts[i] > cParts[i]) return true;
      if (rParts[i] < cParts[i]) return false;
    }
    return false;
  }

  static List<int> _parseVersion(String v) {
    final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
    final parts = clean.split('.');
    return [
      parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 0) : 0,
      parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
      parts.length > 2 ? (int.tryParse(parts[2]) ?? 0) : 0,
    ];
  }

  static Future<void> downloadAndApplyUpdate({
    required String downloadUrl,
    String? expectedSha256,
    required void Function(double progress, String status) onProgress,
  }) async {
    if (!Platform.isWindows) {
      throw Exception("Avtomatik o'rnatish faqat Windows uchun. Yangi versiyani yangi-versiya.samr.uz saytidan yuklab oling.");
    }
    var resolvedUrl = downloadUrl.trim();
    if (resolvedUrl.startsWith('/')) {
      resolvedUrl = '${ApiService.baseUrl}$resolvedUrl';
    }
    final uri = Uri.tryParse(resolvedUrl);
    if (uri == null || !uri.hasScheme || (!resolvedUrl.toLowerCase().endsWith('.zip') && !resolvedUrl.toLowerCase().endsWith('.exe'))) {
      throw Exception("Yangilash fayli havolasi noto'g'ri (.zip yoki .exe bo'lishi kerak)");
    }

    final updateDir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}samr_update');
    if (await updateDir.exists()) {
      await updateDir.delete(recursive: true);
    }
    await updateDir.create(recursive: true);

    final isExe = downloadUrl.toLowerCase().endsWith('.exe');
    final targetFile = File('${updateDir.path}${Platform.pathSeparator}${isExe ? 'billiard_cashier_setup.exe' : 'billiard_cashier_win.zip'}');

    onProgress(0.0, 'Serverga ulanilmoqda...');
    final client = http.Client();
    try {
      final request = http.Request('GET', uri);
      final response = await client.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw Exception('Yuklab olishda xatolik: HTTP ${response.statusCode}');
      }

      final totalBytes = response.contentLength ?? 0;
      int receivedBytes = 0;
      final sink = targetFile.openWrite();
      try {
        await for (final chunk in response.stream.timeout(const Duration(seconds: 60))) {
          sink.add(chunk);
          receivedBytes += chunk.length;
          if (totalBytes > 0) {
            final p = (receivedBytes / totalBytes).clamp(0.0, 1.0);
            final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
            final mbTotal = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
            onProgress(p, 'Yuklanmoqda: $mbDone / $mbTotal MB');
          } else {
            final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
            onProgress(0.3, 'Yuklanmoqda: $mbDone MB');
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }

      final fileLen = await targetFile.length();
      if (fileLen < 100 * 1024) {
        throw Exception('Yuklangan fayl buzilgan yoki juda kichik');
      }

      if (expectedSha256 != null && expectedSha256.trim().isNotEmpty) {
        onProgress(0.92, 'Fayl xavfsizligi tekshirilmoqda...');
        final hashRes = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          "(Get-FileHash -Path '${targetFile.path}' -Algorithm SHA256).Hash",
        ]);
        final actualHash = hashRes.stdout.toString().trim().toLowerCase();
        if (actualHash != expectedSha256.trim().toLowerCase()) {
          throw Exception('SHA-256 tekshiruvi mos kelmadi');
        }
      }

      if (isExe) {
        onProgress(1.0, 'O‘rnatuvchi ishga tushirilmoqda...');
        await Process.start(targetFile.path, ['/SILENT'], mode: ProcessStartMode.detached);
        exit(0);
      }

      onProgress(0.95, 'Fayllar ochilmoqda...');
      final extractDir = Directory('${updateDir.path}${Platform.pathSeparator}extracted');
      await extractDir.create(recursive: true);
      final unzipRes = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        "Expand-Archive -Path '${targetFile.path}' -DestinationPath '${extractDir.path}' -Force",
      ]);
      if (unzipRes.exitCode != 0) {
        throw Exception('Arxivni ochishda xatolik: ${unzipRes.stderr}');
      }

      // Locate folder containing billiard_cashier.exe
      String sourceDirPath = extractDir.path;
      final rootExe = File('$sourceDirPath${Platform.pathSeparator}billiard_cashier.exe');
      if (!await rootExe.exists()) {
        await for (final entity in extractDir.list(recursive: true)) {
          if (entity is File && entity.path.toLowerCase().endsWith('billiard_cashier.exe')) {
            sourceDirPath = entity.parent.path;
            break;
          }
        }
      }
      if (!await File('$sourceDirPath${Platform.pathSeparator}billiard_cashier.exe').exists()) {
        throw Exception('Yangilash arxivida billiard_cashier.exe topilmadi');
      }

      onProgress(1.0, 'Ilova yangilanib qayta ishga tushirilmoqda...');
      final currentExePath = Platform.resolvedExecutable;
      final appDir = File(currentExePath).parent.path;
      final scriptFile = File('${updateDir.path}${Platform.pathSeparator}apply_update.ps1');
      final psScript = '''
\$ErrorActionPreference = 'SilentlyContinue'
\$targetPid = $pid
for (\$i = 0; \$i -lt 30; \$i++) {
  if (-not (Get-Process -Id \$targetPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 300
}
Start-Sleep -Milliseconds 500
for (\$attempt = 0; \$attempt -lt 5; \$attempt++) {
  try {
    Copy-Item -Path '$sourceDirPath\\*' -Destination '$appDir' -Recurse -Force -ErrorAction Stop
    break
  } catch {
    Start-Sleep -Milliseconds 600
  }
}
Start-Process -FilePath '$currentExePath'
Remove-Item -Path '${updateDir.path}' -Recurse -Force -ErrorAction SilentlyContinue
''';
      await scriptFile.writeAsString(psScript);
      await Process.start(
        'powershell',
        ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', scriptFile.path],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    } finally {
      client.close();
    }
  }

  static Future<void> showUpdateDialog(
    BuildContext context, {
    required String currentVersion,
    required Map<String, dynamic> info,
  }) async {
    final newVersion = (info['version'] as String?) ?? currentVersion;
    final notes = (info['notes'] as String?) ?? '';
    final downloadUrl = (info['download_url'] as String?) ?? '';
    final sha256 = (info['sha256'] as String?) ?? '';
    final hasUpdate = isNewerVersion(newVersion, currentVersion);
    final releases = await ApiService.instance.fetchAppReleases();

    bool downloading = false;
    double progress = 0.0;
    String statusText = '';
    String errorText = '';

    Future<void> startInstall(StateSetter setDlgState, BuildContext ctx, String url, String sha) async {
      setDlgState(() {
        downloading = true;
        progress = 0;
        statusText = 'Boshlanmoqda...';
        errorText = '';
      });
      try {
        await downloadAndApplyUpdate(
          downloadUrl: url,
          expectedSha256: sha,
          onProgress: (p, msg) {
            if (ctx.mounted) {
              setDlgState(() {
                progress = p;
                statusText = msg;
              });
            }
          },
        );
      } catch (e) {
        if (ctx.mounted) {
          setDlgState(() {
            downloading = false;
            errorText = e.toString().replaceFirst('Exception: ', '');
          });
        }
      }
    }

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: !downloading,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: const Color(0xFF0F1814),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFF1D2C25)),
          ),
          title: Row(
            children: [
              Icon(
                hasUpdate ? Icons.system_update_alt : Icons.verified_outlined,
                color: const Color(0xFF22C55E),
                size: 22,
              ),
              const SizedBox(width: 8),
              Text(
                hasUpdate ? 'Yangi versiya: v$newVersion' : 'Ilova eng so‘nggi versiyada',
                style: const TextStyle(color: Colors.white, fontSize: 17),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Joriy versiya: v$currentVersion',
                  style: const TextStyle(color: Color(0xFF7E9489), fontSize: 12.5),
                ),
                if (hasUpdate && notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text('Yangiliklar:', style: TextStyle(color: Color(0xFF22C55E), fontWeight: FontWeight.bold, fontSize: 12.5)),
                  const SizedBox(height: 4),
                  Text(notes, style: const TextStyle(color: Color(0xFFEAF3EE), fontSize: 13, height: 1.4)),
                ],
                if (releases.isNotEmpty && !downloading) ...[
                  const Divider(height: 22, color: Color(0xFF1D2C25)),
                  const Text('Barcha versiyalar (eski versiyaga qaytish):', style: TextStyle(color: Color(0xFF9EB3A8), fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 170),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: releases.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final rel = releases[idx];
                        final rVer = (rel['version'] ?? '').toString();
                        final rUrl = (rel['download_url'] ?? '').toString();
                        final rSha = (rel['sha256'] ?? '').toString();
                        final isCurrent = rVer == currentVersion;
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0A110E),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF1D2C25)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'v$rVer${isCurrent ? ' (joriy)' : ''}',
                                  style: TextStyle(color: isCurrent ? const Color(0xFF22C55E) : Colors.white, fontWeight: FontWeight.w600, fontSize: 12.5),
                                ),
                              ),
                              if (rUrl.isNotEmpty)
                                TextButton(
                                  onPressed: () => startInstall(setDlgState, ctx, rUrl, rSha),
                                  child: Text(isCurrent ? 'Qayta o‘rnatish' : 'O‘rnatish', style: const TextStyle(color: Color(0xFF22C55E), fontSize: 12)),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
                if (downloading) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: progress > 0 ? progress : null,
                    backgroundColor: const Color(0xFF1D2C25),
                    color: const Color(0xFF22C55E),
                  ),
                  const SizedBox(height: 8),
                  Text(statusText, style: const TextStyle(color: Color(0xFF9EB3A8), fontSize: 12)),
                ],
                if (errorText.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(errorText, style: const TextStyle(color: Color(0xFFEF4444), fontSize: 12.5)),
                ],
              ],
            ),
          ),
          actions: [
            if (!downloading)
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(hasUpdate ? 'Keyinroq' : 'Yopish'),
              ),
            if (hasUpdate && downloadUrl.isNotEmpty && !downloading)
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF22C55E), foregroundColor: Colors.black),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Yangilash', style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () => startInstall(setDlgState, ctx, downloadUrl, sha256),
              ),
          ],
        ),
      ),
    );
  }
}
