import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:scanner_core/scanner_core.dart';

import '../services/pairing_client.dart';
import '../state/mobile_controller.dart';
import '../widgets/bottom_padding.dart';
import '../widgets/pro_paywall_sheet.dart';

class ScanScreen extends StatefulWidget {
  const ScanScreen({
    super.key,
    required this.controller,
    required this.onRequestPairTab,
    this.enableLiveCamera = true,
  });

  final MobileController controller;
  final VoidCallback onRequestPairTab;
  final bool enableLiveCamera;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _manualCodeController = TextEditingController();
  MobileScannerController? _cameraController;
  bool _torchOn = false;
  bool _scanSuccessFlash = false;
  Offset? _focusTapOffset;

  @override
  void initState() {
    super.initState();
    if (widget.enableLiveCamera) {
      _cameraController = MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        returnImage: false,
      );
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _manualCodeController.dispose();
    _cameraController?.dispose();
    super.dispose();
  }

  ScannerBarcodeFormat _mapFormat(BarcodeFormat format) {
    switch (format) {
      case BarcodeFormat.ean13:
        return ScannerBarcodeFormat.ean13;
      case BarcodeFormat.ean8:
        return ScannerBarcodeFormat.ean8;
      case BarcodeFormat.upcA:
        return ScannerBarcodeFormat.upcA;
      case BarcodeFormat.upcE:
        return ScannerBarcodeFormat.upcE;
      case BarcodeFormat.code128:
        return ScannerBarcodeFormat.code128;
      case BarcodeFormat.code39:
        return ScannerBarcodeFormat.code39;
      case BarcodeFormat.code93:
        return ScannerBarcodeFormat.code93;
      case BarcodeFormat.codabar:
        return ScannerBarcodeFormat.codabar;
      case BarcodeFormat.itf2of5:
      case BarcodeFormat.itf14:
        return ScannerBarcodeFormat.itf;
      case BarcodeFormat.qrCode:
        return ScannerBarcodeFormat.qrCode;
      case BarcodeFormat.dataMatrix:
        return ScannerBarcodeFormat.dataMatrix;
      case BarcodeFormat.pdf417:
        return ScannerBarcodeFormat.pdf417;
      case BarcodeFormat.aztec:
        return ScannerBarcodeFormat.aztec;
      default:
        return ScannerBarcodeFormat.unknown;
    }
  }

  Barcode? _pickBarcode(BarcodeCapture capture) {
    final valid = capture.barcodes
        .where((b) => (b.rawValue ?? '').trim().isNotEmpty)
        .toList();
    if (valid.isEmpty) return null;
    if (!widget.controller.config.centrePickEnabled || valid.length == 1) {
      return valid.first;
    }

    // Centre Pick: select barcode whose corner centroid is closest to frame center
    final size = capture.size;
    final centerX = size.width > 0 ? size.width / 2 : 0.5;
    final centerY = size.height > 0 ? size.height / 2 : 0.5;

    Barcode best = valid.first;
    double bestDist = double.infinity;

    for (final barcode in valid) {
      final corners = barcode.corners;
      if (corners.isEmpty) continue;
      double sumX = 0;
      double sumY = 0;
      for (final point in corners) {
        sumX += point.dx;
        sumY += point.dy;
      }
      final cx = sumX / corners.length;
      final cy = sumY / corners.length;
      final dist = math.pow(cx - centerX, 2) + math.pow(cy - centerY, 2);
      if (dist < bestDist) {
        bestDist = dist.toDouble();
        best = barcode;
      }
    }
    return best;
  }

  Future<void> _onCameraDetect(BarcodeCapture capture) async {
    final selected = _pickBarcode(capture);
    if (selected == null) return;
    final raw = selected.rawValue?.trim() ?? '';
    if (raw.isEmpty) return;

    final accepted = await widget.controller.handleScannedCode(
      rawValue: raw,
      format: _mapFormat(selected.format),
    );
    if (!accepted) {
      if (widget.controller.lastScanBlockedByQuota && mounted) {
        await showProPaywallSheet(
          context,
          widget.controller,
          reason:
              'You used all ${widget.controller.entitlement.effectiveDailyCap} free scans today. Upgrade to Pro for unlimited scans & zero ads.',
        );
      }
      return;
    }

    if (widget.controller.config.vibrateEnabled) {
      HapticFeedback.mediumImpact();
    }

    if (mounted) {
      setState(() => _scanSuccessFlash = true);
      Future<void>.delayed(const Duration(milliseconds: 280), () {
        if (mounted) setState(() => _scanSuccessFlash = false);
      });
    }
  }

  Future<void> _submitManualBarcode() async {
    final value = _manualCodeController.text.trim();
    if (value.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final ok = await widget.controller.handleScannedCode(
      rawValue: value,
      format: ScannerBarcodeFormat.code128,
      bypassCooldown: true,
    );
    if (!ok && widget.controller.lastScanBlockedByQuota && mounted) {
      await showProPaywallSheet(
        context,
        widget.controller,
        reason:
            'You reached today\'s ${widget.controller.entitlement.effectiveDailyCap}-scan free limit. Unlock Pro for unlimited scans.',
      );
      return;
    }
    _manualCodeController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final theme = Theme.of(context);
    final isPaired = c.connectionState == PairingConnectionState.connected;
    final isReconnecting =
        c.connectionState == PairingConnectionState.reconnecting ||
        c.connectionState == PairingConnectionState.connecting;

    return PrimaryScrollController(
      controller: _scrollController,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Scanner Pro'),
          actions: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showProPaywallSheet(context, c),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    c.isPro
                        ? Icons.workspace_premium_rounded
                        : Icons.bolt_rounded,
                    size: 15,
                    color: c.isPro ? Colors.amberAccent : Colors.cyanAccent,
                  ),
                  label: Text(
                    c.isPro ? 'PRO' : '${c.entitlement.remainingToday} left',
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onRequestPairTab,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    Icons.circle,
                    size: 10,
                    color: isPaired
                        ? Colors.greenAccent
                        : isReconnecting
                        ? Colors.amberAccent
                        : Colors.orangeAccent,
                  ),
                  label: Text(
                    isPaired
                        ? c.pairedDesktopName.orPlaceholder('Desktop')
                        : isReconnecting
                        ? 'Reconnecting'
                        : 'Pair PC',
                  ),
                ),
              ),
            ),
          ],
        ),
        body: Scrollbar(
          controller: _scrollController,
          child: SingleChildScrollView(
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            // No horizontal padding on the page scroll view because it contains horizontal lists
            padding: EdgeInsets.only(
              top: 12,
              bottom: BottomPadding.of(context, minimum: 24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Horizontal destination strip (edge-to-edge)
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: ScanTargetDestination.values.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final dest = ScanTargetDestination.values[index];
                      return ChoiceChip(
                        label: Text(dest.label),
                        selected: c.destination == dest,
                        onSelected: (_) => c.setDestination(dest),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),

                // Live Camera Viewport
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: AspectRatio(
                      aspectRatio: 4 / 3,
                      child: _cameraController != null
                          ? _buildCameraViewport(theme, c)
                          : _buildCameraUnavailablePlaceholder(theme),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Quick scanner control strip (edge-to-edge horizontal list)
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      FilterChip(
                        avatar: Icon(
                          c.config.scanMode == ScanMode.continuous
                              ? Icons.burst_mode_rounded
                              : Icons.center_focus_strong_rounded,
                          size: 18,
                        ),
                        label: Text(c.config.scanMode.label),
                        selected: c.config.scanMode == ScanMode.continuous,
                        onSelected: (batch) {
                          if (batch && !c.entitlement.canBatchScan) {
                            showProPaywallSheet(
                              context,
                              c,
                              reason:
                                  'Batch / Continuous rapid scanning is a Pro feature.',
                            );
                            return;
                          }
                          c.updateConfig(
                            c.config.copyWith(
                              scanMode: batch
                                  ? ScanMode.continuous
                                  : ScanMode.single,
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        avatar: const Icon(Icons.my_location_rounded, size: 18),
                        label: const Text('Centre Pick'),
                        selected: c.config.centrePickEnabled,
                        onSelected: (v) => c.updateConfig(
                          c.config.copyWith(centrePickEnabled: v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        avatar: const Icon(Icons.shield_outlined, size: 18),
                        label: const Text('Dup Guard'),
                        selected: c.config.duplicateGuardEnabled,
                        onSelected: (v) => c.updateConfig(
                          c.config.copyWith(duplicateGuardEnabled: v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilterChip(
                        avatar: Icon(
                          c.config.beepEnabled
                              ? Icons.volume_up_rounded
                              : Icons.volume_off_rounded,
                          size: 18,
                        ),
                        label: const Text('Beep'),
                        selected: c.config.beepEnabled,
                        onSelected: (v) async {
                          await c.updateConfig(
                            c.config.copyWith(beepEnabled: v),
                          );
                          if (v) {
                            await c.imeBridge.playScanBeep();
                          }
                        },
                      ),
                    ],
                  ),
                ),

                if (c.statusBanner.isUsable) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: c.duplicateBlockedFlash
                            ? Colors.orange.withValues(alpha: 0.22)
                            : theme.colorScheme.primaryContainer.withValues(
                                alpha: 0.35,
                              ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            c.duplicateBlockedFlash
                                ? Icons.block_rounded
                                : Icons.check_circle_outline_rounded,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.statusBanner.orPlaceholder(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                // Manual / Keyboard Wedge quick entry
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _manualCodeController,
                          autocorrect: false,
                          keyboardType: TextInputType.text,
                          autofillHints: const [],
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _submitManualBarcode(),
                          decoration: const InputDecoration(
                            labelText: 'Manual / Test Barcode or Pair URI',
                            hintText: 'e.g., 0012345678905',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _submitManualBarcode,
                        child: const Text('Send'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCameraViewport(ThemeData theme, MobileController c) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) {
        setState(() => _focusTapOffset = details.localPosition);
        Future<void>.delayed(const Duration(milliseconds: 650), () {
          if (mounted) setState(() => _focusTapOffset = null);
        });
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _cameraController!,
            onDetect: _onCameraDetect,
          ),
          // Centre Pick Reticle Overlay
          Center(
            child: Container(
              width: 220,
              height: 110,
              decoration: BoxDecoration(
                border: Border.all(
                  color: _scanSuccessFlash
                      ? Colors.greenAccent
                      : c.config.centrePickEnabled
                      ? Colors.cyanAccent
                      : Colors.white70,
                  width: 2.5,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: c.config.centrePickEnabled
                  ? const Center(
                      child: Icon(
                        Icons.add,
                        color: Colors.cyanAccent,
                        size: 24,
                      ),
                    )
                  : null,
            ),
          ),
          if (_focusTapOffset != null)
            Positioned(
              left: _focusTapOffset!.dx - 24,
              top: _focusTapOffset!.dy - 24,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.amberAccent, width: 2),
                ),
              ),
            ),
          // Torch control
          Positioned(
            top: 10,
            right: 10,
            child: Row(
              children: [
                IconButton.filledTonal(
                  onPressed: () async {
                    await _cameraController?.toggleTorch();
                    setState(() => _torchOn = !_torchOn);
                  },
                  icon: Icon(
                    _torchOn
                        ? Icons.flashlight_on_rounded
                        : Icons.flashlight_off_rounded,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraUnavailablePlaceholder(ThemeData theme) {
    return Container(
      color: theme.colorScheme.surfaceContainerHigh,
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.videocam_off_rounded,
              size: 36,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            Text(
              'Camera preview unavailable',
              style: theme.textTheme.titleSmall,
            ),
          ],
        ),
      ),
    );
  }
}
