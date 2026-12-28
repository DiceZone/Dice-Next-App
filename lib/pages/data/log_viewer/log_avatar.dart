import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_tokens.dart';
import '../../../widgets/entity_avatar.dart';
import '../../../widgets/v2_ui.dart';

final _nameStart = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Avatar of a character: the uploaded one, else that of the QQ account, else
/// the first letter of the name in the character's colour.
class LogAvatar extends StatelessWidget {
  const LogAvatar({
    super.key,
    required this.name,
    required this.account,
    required this.color,
    this.uploaded,
    this.size = 36,
  });

  final String name;
  final String account;
  final Color color;
  final Uint8List? uploaded;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = _nameStart.firstMatch(name)?[0] ?? '?';
    final initial = Center(
      child: Text(
        letter,
        style: TextStyle(
          fontSize: size * 0.39,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
    final split = account.indexOf(':');
    final url = entityAvatarUrl(
      group: false,
      id: account.substring(split + 1),
      platform: split < 0 ? 'qq' : account.substring(0, split),
    );
    final image = switch ((uploaded, url)) {
      (final bytes?, _) => MemoryImage(bytes),
      (_, final url?) => NetworkImage(url),
      _ => null,
    };
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipOval(
          child: ColoredBox(
            color: color.withValues(alpha: 0.16),
            child: image == null
                ? initial
                : Image(
                    image: image as ImageProvider,
                    fit: BoxFit.cover,
                    frameBuilder: (_, child, frame, sync) =>
                        frame == null && !sync ? initial : child,
                    errorBuilder: (_, _, _) => initial,
                  ),
          ),
        ),
      ),
    );
  }
}

/// Side of a saved avatar in pixels.
const _avatarSize = 128;

/// Lets the user place [image] in the avatar circle. PNG bytes, or null when
/// cancelled.
Future<Uint8List?> showAvatarCropper(BuildContext context, ui.Image image) =>
    showDialog<Uint8List>(
      context: context,
      builder: (_) => _AvatarCropper(image: image),
    );

class _AvatarCropper extends StatefulWidget {
  const _AvatarCropper({required this.image});

  final ui.Image image;

  @override
  State<_AvatarCropper> createState() => _AvatarCropperState();
}

class _AvatarCropperState extends State<_AvatarCropper> {
  static const _side = 240.0;
  static const _maxZoom = 4.0;

  double _zoom = 1;

  /// Centre of the circle on the image, in image pixels.
  late Offset _center = Offset(widget.image.width / 2, widget.image.height / 2);
  double _zoomAtStart = 1;

  /// Image pixels across the circle.
  double get _span => math.min(widget.image.width, widget.image.height) / _zoom;

  void _move(Offset center, double zoom) => setState(() {
    _zoom = zoom.clamp(1, _maxZoom);
    final half = _span / 2;
    _center = Offset(
      center.dx.clamp(half, widget.image.width - half),
      center.dy.clamp(half, widget.image.height - half),
    );
  });

  Future<void> _use() async {
    final recorder = ui.PictureRecorder();
    const size = Size.square(_avatarSize * 1.0);
    _CropPainter(widget.image, _center, _span).paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    final cropped = await picture.toImage(_avatarSize, _avatarSize);
    final png = await cropped.toByteData(format: ui.ImageByteFormat.png);
    cropped.dispose();
    picture.dispose();
    if (mounted) Navigator.of(context).pop(png?.buffer.asUint8List());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return StudioAlertDialog(
      title: Text(context.tr('log_viewer.crop_title')),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                context.tr('log_viewer.crop_hint'),
                style: TextStyle(fontSize: 12.5, color: tokens.mutedForeground),
              ),
            ),
            const SizedBox(height: 14),
            Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  _move(_center, _zoom * math.exp(-event.scrollDelta.dy / 500));
                }
              },
              child: GestureDetector(
                onScaleStart: (_) => _zoomAtStart = _zoom,
                onScaleUpdate: (details) => _move(
                  _center - details.focalPointDelta * (_span / _side),
                  _zoomAtStart * details.scale,
                ),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: tokens.border),
                  ),
                  child: ClipOval(
                    child: CustomPaint(
                      size: const Size.square(_side),
                      painter: _CropPainter(widget.image, _center, _span),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Slider(
              value: _zoom,
              min: 1,
              max: _maxZoom,
              label: context.tr('log_viewer.crop_zoom'),
              onChanged: (zoom) => _move(_center, zoom),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('common.cancel')),
        ),
        V2Button(label: context.tr('log_viewer.crop_use'), onPressed: _use),
      ],
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.image, this.center, this.span);

  final ui.Image image;
  final Offset center;
  final double span;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    image,
    Rect.fromCenter(center: center, width: span, height: span),
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.medium,
  );

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.center != center || old.span != span || old.image != image;
}
