import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../state/providers.dart';
import 'common.dart';

/// Pick files, upload them, show what was taken.
///
/// Uploading happens on selection rather than at submit: a slow upload should
/// not sit between pressing Post and the job existing, and a file the server
/// refuses should say so while there is still a screen to fix it on. The
/// parent is handed [Media], of which only the ids are ever submitted.
///
/// Camera first, gallery second, because most of these photographs are of
/// something in front of the person at the time — a leak, a wall, an ID card.
class MediaPicker extends ConsumerStatefulWidget {
  const MediaPicker({
    super.key,
    required this.kind,
    required this.value,
    required this.onChanged,
    this.max = 6,
    this.label,
    this.hint,
  });

  final String kind;
  final List<Media> value;
  final ValueChanged<List<Media>> onChanged;
  final int max;
  final String? label;
  final String? hint;

  @override
  ConsumerState<MediaPicker> createState() => _MediaPickerState();
}

class _MediaPickerState extends ConsumerState<MediaPicker> {
  final _picker = ImagePicker();
  bool _busy = false;
  String? _error;

  Future<void> _add(ImageSource source) async {
    final lang = ref.read(langProvider);
    final room = widget.max - widget.value.length;
    if (room <= 0) return;

    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      // The camera hands back one shot; the gallery can hand back several,
      // trimmed here to whatever room is left rather than refused wholesale.
      final files = source == ImageSource.camera
          ? [await _picker.pickImage(source: source, imageQuality: 88)]
          : (await _picker.pickMultiImage(
              imageQuality: 88,
            )).take(room).toList();

      final added = <Media>[];
      for (final file in files) {
        if (file == null) continue;
        added.add(await ref.read(apiProvider).uploadMedia(file, widget.kind));
      }
      if (added.isEmpty) return;
      widget.onChanged([
        ...widget.value,
        ...added.where((a) => !widget.value.any((v) => v.id == a.id)),
      ]);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = S.uploadFailed(lang));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(Media item) async {
    widget.onChanged(widget.value.where((v) => v.id != item.id).toList());
    // Best effort: an asset nothing references is litter, but failing to bin
    // it must not fail the screen the person is still filling in.
    try {
      await ref.read(apiProvider).deleteMedia(item.id);
    } catch (_) {
      /* left for the sweep */
    }
  }

  Future<void> _choose() async {
    final lang = ref.read(langProvider);
    // A floating card, like an iOS action sheet: no grabber, it is two
    // choices, dismissed by a tap outside.
    final source = await showModalBottomSheet<ImageSource>(
      // Over the whole app, so the tab bar never covers it.
      useRootNavigator: true,
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final c = sheetContext.kazi;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            // Material, not a coloured box: the rows paint their press
            // highlight on the nearest Material, which a plain decorated box
            // would cover.
            child: Material(
              color: c.surface,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: Icon(Icons.photo_camera_rounded, color: c.ink2),
                    title: Text(
                      S.takePhoto(lang),
                      style: sans(15, weight: 700),
                    ),
                    onTap: () =>
                        Navigator.pop(sheetContext, ImageSource.camera),
                  ),
                  Divider(height: 1, color: c.line),
                  ListTile(
                    leading: Icon(Icons.photo_library_rounded, color: c.ink2),
                    title: Text(
                      S.chooseFromGallery(lang),
                      style: sans(15, weight: 700),
                    ),
                    onTap: () =>
                        Navigator.pop(sheetContext, ImageSource.gallery),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (source != null) await _add(source);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final api = ref.watch(apiProvider);
    final full = widget.value.length >= widget.max;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in widget.value)
              Stack(
                children: [
                  Container(
                    width: 86,
                    height: 86,
                    alignment: Alignment.center,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: c.surface2,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: c.line),
                    ),
                    child: item.isPdf
                        ? Text(
                            'PDF',
                            style: sans(12, weight: 700, color: c.ink2),
                          )
                        : Image.network(
                            api.mediaUrl(item.url),
                            width: 86,
                            height: 86,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.broken_image_outlined,
                              color: c.ink3,
                            ),
                          ),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: GestureDetector(
                      onTap: () => _remove(item),
                      child: Container(
                        width: 26,
                        height: 26,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          // Opaque, not translucent: this sits on a photograph
                          // whose colours are not ours to predict.
                          color: c.ink,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.close_rounded, size: 15, color: c.bg),
                      ),
                    ),
                  ),
                ],
              ),
            if (!full)
              GestureDetector(
                onTap: _busy ? null : _choose,
                child: Container(
                  width: 86,
                  height: 86,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.surface2,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.line, style: BorderStyle.solid),
                  ),
                  child: _busy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: c.ink3,
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add_rounded, color: c.ink2, size: 22),
                            const SizedBox(height: 2),
                            Text(
                              widget.label ?? S.photo(lang),
                              style: sans(11.5, weight: 700, color: c.ink2),
                            ),
                          ],
                        ),
                ),
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          ErrorNote(_error!),
        ] else if (widget.hint != null) ...[
          const SizedBox(height: 8),
          Text(widget.hint!, style: sans(11.5, weight: 500, color: c.ink3)),
        ],
      ],
    );
  }
}
