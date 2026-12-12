import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';

/// The account's picture, changed by tapping it.
///
/// The avatar is the whole control: a "Change photo" button beside it would be
/// a second thing to explain for the same action. The upload commits
/// immediately, because there is nothing else on this header to save.
class AvatarPicker extends ConsumerStatefulWidget {
  const AvatarPicker({super.key, required this.user, this.size = 66});

  final User user;
  final double size;

  @override
  ConsumerState<AvatarPicker> createState() => _AvatarPickerState();
}

class _AvatarPickerState extends ConsumerState<AvatarPicker> {
  bool _busy = false;

  Future<void> _pick() async {
    final lang = ref.read(langProvider);
    final messenger = ScaffoldMessenger.of(context);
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
    if (source == null) return;

    setState(() => _busy = true);
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        imageQuality: 88,
      );
      if (file == null) return;
      final api = ref.read(apiProvider);
      final asset = await api.uploadMedia(file, 'avatar');
      await api.updateMe({'avatar_media_id': asset.id});
      // The header reads the picture off the session, so the session is what
      // has to be refreshed — not this widget.
      await ref.read(sessionProvider.notifier).refreshUser();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(S.uploadFailed(lang))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final url = widget.user.avatarUrl;
    final letters = Text(
      widget.user.initials,
      style: display(widget.size * 0.36, weight: 800, color: c.brand),
    );

    return Semantics(
      label: S.changePicture(lang),
      button: true,
      child: GestureDetector(
        onTap: _busy ? null : _pick,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: widget.size,
              height: widget.size,
              alignment: Alignment.center,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: c.brandSoft,
                shape: BoxShape.circle,
              ),
              child: _busy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: c.brand,
                      ),
                    )
                  : url == null
                  ? letters
                  : Image.network(
                      ref.read(apiProvider).mediaUrl(url),
                      width: widget.size,
                      height: widget.size,
                      fit: BoxFit.cover,
                      loadingBuilder: (_, child, progress) =>
                          progress == null ? child : letters,
                      errorBuilder: (_, __, ___) => letters,
                    ),
            ),
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.ink,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bg, width: 2),
                ),
                child: Icon(Icons.add_rounded, size: 14, color: c.bg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
