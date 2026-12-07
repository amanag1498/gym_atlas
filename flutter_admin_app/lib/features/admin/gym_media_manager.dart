import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';

/// Picks and compresses photos for upload. Kept small so it can be faked in tests.
class AdminPhotoPicker {
  AdminPhotoPicker({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  Future<Uint8List?> pickOne({
    ImageSource source = ImageSource.gallery,
    double maxDimension = 1600,
  }) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: maxDimension,
      maxHeight: maxDimension,
      imageQuality: 82,
    );
    return picked?.readAsBytes();
  }

  Future<List<Uint8List>> pickMany({int limit = 10}) async {
    final picked = await _picker.pickMultiImage(
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 82,
      limit: limit,
    );
    final result = <Uint8List>[];
    for (final file in picked.take(limit)) {
      result.add(await file.readAsBytes());
    }
    return result;
  }
}

Future<ImageSource?> _chooseSource(BuildContext context) {
  return showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
          ),
        ],
      ),
    ),
  );
}

/// Logo, cover and gallery manager for the Gym Profile page.
class GymMediaManager extends StatefulWidget {
  const GymMediaManager({
    super.key,
    required this.repository,
    required this.profile,
    required this.canEdit,
    required this.onUpdated,
    this.picker,
  });

  final AdminRepository repository;
  final Map<String, dynamic> profile;
  final bool canEdit;
  final ValueChanged<Map<String, dynamic>> onUpdated;
  final AdminPhotoPicker? picker;

  @override
  State<GymMediaManager> createState() => _GymMediaManagerState();
}

class _GymMediaManagerState extends State<GymMediaManager> {
  late final AdminPhotoPicker _picker = widget.picker ?? AdminPhotoPicker();
  bool _busy = false;

  String? get _logoUrl => _nonEmpty(widget.profile['logo_url']);
  String? get _coverUrl => _nonEmpty(widget.profile['cover_image_url']);

  List<Map<String, dynamic>> get _gallery =>
      (widget.profile['gallery_photos'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

  static String? _nonEmpty(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  String get _name => widget.profile['name']?.toString() ?? '';
  String get _city =>
      widget.profile['city']?.toString() ??
      (widget.profile['city_record'] as Map?)?['name']?.toString() ??
      '';

  Future<void> _upload({
    Uint8List? logo,
    Uint8List? cover,
    List<Uint8List> gallery = const [],
    bool removeLogo = false,
    bool removeCover = false,
    List<int> removeGalleryIds = const [],
    required String success,
  }) async {
    if (_name.isEmpty || _city.isEmpty) {
      _snack('Add the gym name and city in Edit profile before uploading photos.');
      return;
    }
    setState(() => _busy = true);
    try {
      final updated = await widget.repository.uploadGymProfileMedia(
        name: _name,
        city: _city,
        logoBytes: logo,
        coverBytes: cover,
        galleryBytes: gallery,
        removeLogo: removeLogo,
        removeCover: removeCover,
        removeGalleryPhotoIds: removeGalleryIds,
      );
      if (!mounted) return;
      widget.onUpdated(updated);
      _snack(success);
    } catch (error) {
      if (mounted) _snack(userFacingError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _changeSingle({required bool logo}) async {
    final source = await _chooseSource(context);
    if (source == null) return;
    final bytes = await _picker.pickOne(
      source: source,
      maxDimension: logo ? 800 : 1800,
    );
    if (bytes == null) return;
    await _upload(
      logo: logo ? bytes : null,
      cover: logo ? null : bytes,
      success: logo ? 'Logo updated.' : 'Cover photo updated.',
    );
  }

  Future<void> _removeSingle({required bool logo}) async {
    final ok = await _confirm(
      logo ? 'Remove logo?' : 'Remove cover photo?',
      'This removes it from the app and your public gym page.',
    );
    if (!ok) return;
    await _upload(
      removeLogo: logo,
      removeCover: !logo,
      success: logo ? 'Logo removed.' : 'Cover photo removed.',
    );
  }

  Future<void> _addGallery() async {
    final remaining = 10 - _gallery.length;
    if (remaining <= 0) {
      _snack('The gallery holds up to 10 photos. Remove one first.');
      return;
    }
    final photos = await _picker.pickMany(limit: remaining);
    if (photos.isEmpty) return;
    await _upload(
      gallery: photos,
      success: photos.length == 1
          ? 'Photo added to the gallery.'
          : '${photos.length} photos added to the gallery.',
    );
  }

  Future<void> _removeGallery(Map<String, dynamic> photo) async {
    final id = (photo['id'] as num?)?.toInt();
    if (id == null) return;
    final ok = await _confirm(
      'Remove this photo?',
      'It will no longer appear on your public gym page.',
    );
    if (!ok) return;
    await _upload(removeGalleryIds: [id], success: 'Photo removed.');
  }

  Future<bool> _confirm(String title, String message) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    return result == true;
  }

  Widget _imageBox(String? url, {required double height, IconData? icon}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: height,
        width: double.infinity,
        color: AppColors.surfaceMuted,
        child: url == null
            ? Icon(icon ?? Icons.image_outlined, size: 32, color: AppColors.textSecondary)
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) =>
                    const Icon(Icons.broken_image_outlined),
              ),
      ),
    );
  }

  Widget _singleSlot({
    required String title,
    required String? url,
    required bool logo,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        _imageBox(url, height: logo ? 96 : 140, icon: logo ? Icons.storefront_outlined : null),
        if (widget.canEdit) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: _busy ? null : () => _changeSingle(logo: logo),
                icon: const Icon(Icons.upload_rounded, size: 18),
                label: Text(url == null ? 'Upload' : 'Change'),
              ),
              if (url != null)
                TextButton.icon(
                  onPressed: _busy ? null : () => _removeSingle(logo: logo),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Remove'),
                ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final gallery = _gallery;
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Photos',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (_busy)
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'These appear on your public gym page and in the member app.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final logo = _singleSlot(title: 'Logo', url: _logoUrl, logo: true);
              final cover = _singleSlot(title: 'Cover photo', url: _coverUrl, logo: false);
              if (constraints.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [logo, const SizedBox(height: 16), cover],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 160, child: logo),
                  const SizedBox(width: 16),
                  Expanded(child: cover),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Gallery (${gallery.length}/10)',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (widget.canEdit)
                TextButton.icon(
                  onPressed: _busy || gallery.length >= 10 ? null : _addGallery,
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                  label: const Text('Add photos'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (gallery.isEmpty)
            Text(
              'No gallery photos yet. Add photos of your floor, equipment and facilities.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 140,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: gallery.length,
              itemBuilder: (context, index) {
                final photo = gallery[index];
                final url = _nonEmpty(photo['thumbnail_url']) ?? _nonEmpty(photo['image_url']);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    _imageBox(url, height: 140),
                    if (widget.canEdit)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Material(
                          color: Colors.black54,
                          shape: const CircleBorder(),
                          child: IconButton(
                            tooltip: 'Remove photo',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            color: Colors.white,
                            onPressed: _busy ? null : () => _removeGallery(photo),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Branch gallery photo uploader & viewer for Branch Detail sheets.
class BranchMediaManager extends StatefulWidget {
  const BranchMediaManager({
    super.key,
    required this.repository,
    required this.branch,
    required this.canEdit,
    required this.onUpdated,
    this.picker,
  });

  final AdminRepository repository;
  final Map<String, dynamic> branch;
  final bool canEdit;
  final ValueChanged<Map<String, dynamic>> onUpdated;
  final AdminPhotoPicker? picker;

  @override
  State<BranchMediaManager> createState() => _BranchMediaManagerState();
}

class _BranchMediaManagerState extends State<BranchMediaManager> {
  late final AdminPhotoPicker _picker = widget.picker ?? AdminPhotoPicker();
  bool _busy = false;
  late Map<String, dynamic> _branch = Map<String, dynamic>.from(widget.branch);

  int? get _branchId {
    final id = _branch['id'];
    return id is num ? id.toInt() : int.tryParse(id?.toString() ?? '');
  }

  List<String> get _photoUrls => (_branch['photo_urls'] as List? ?? const [])
      .map((e) => e?.toString().trim() ?? '')
      .where((e) => e.isNotEmpty)
      .toList();

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _addPhotos() async {
    final branchId = _branchId;
    if (branchId == null || _busy) return;
    final remaining = 10 - _photoUrls.length;
    if (remaining <= 0) {
      _snack('Up to 10 branch photos are supported. Remove one first.');
      return;
    }
    setState(() => _busy = true);
    try {
      final picked = await _picker.pickMany(limit: remaining);
      if (!mounted || picked.isEmpty) return;
      final updated = await widget.repository.uploadBranchPhotos(
        branchId: branchId,
        branch: _branch,
        galleryBytes: picked,
      );
      if (!mounted) return;
      setState(() => _branch = {..._branch, ...updated});
      widget.onUpdated(_branch);
      _snack('Branch photos uploaded.');
    } catch (error) {
      if (mounted) _snack(userFacingError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removePhoto(int index) async {
    final branchId = _branchId;
    if (branchId == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove branch photo?'),
        content: const Text('This removes the photo from the branch gallery.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      final updated = await widget.repository.uploadBranchPhotos(
        branchId: branchId,
        branch: _branch,
        removePhotoIndexes: [index],
      );
      if (!mounted) return;
      setState(() => _branch = {..._branch, ...updated});
      widget.onUpdated(_branch);
      _snack('Branch photo removed.');
    } catch (error) {
      if (mounted) _snack(userFacingError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final urls = _photoUrls;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.canEdit
                    ? '${urls.length} of 10 photos'
                    : '${urls.length} photo${urls.length == 1 ? '' : 's'}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    semanticsLabel: 'Updating branch photos',
                  ),
                ),
              )
            else if (widget.canEdit)
              TextButton.icon(
                onPressed: urls.length >= 10 ? null : _addPhotos,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: const Text('Add photos'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (urls.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              spacing: 8,
              children: [
                const Icon(
                  Icons.photo_library_outlined,
                  color: AppColors.primary,
                ),
                Text(
                  'No branch photos yet',
                  style: Theme.of(context).textTheme.titleSmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 120,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: urls.length,
            itemBuilder: (context, index) => Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CachedNetworkImage(
                    imageUrl: urls[index],
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) =>
                        const Icon(Icons.broken_image_outlined),
                  ),
                ),
                if (widget.canEdit)
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: 'Remove branch photo ${index + 1}',
                        iconSize: 16,
                        color: Colors.white,
                        onPressed: _busy ? null : () => _removePhoto(index),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Reusable profile photo / avatar picker field for Member, Trainer & Staff forms.
class AdminProfilePhotoField extends StatelessWidget {
  const AdminProfilePhotoField({
    super.key,
    required this.label,
    required this.selectedBytes,
    required this.existingUrl,
    required this.onPicked,
    this.picker,
  });

  final String label;
  final Uint8List? selectedBytes;
  final String? existingUrl;
  final ValueChanged<Uint8List?> onPicked;
  final AdminPhotoPicker? picker;

  Future<void> _pick(BuildContext context) async {
    final source = await _chooseSource(context);
    if (source == null) return;
    final resolvedPicker = picker ?? AdminPhotoPicker();
    final bytes = await resolvedPicker.pickOne(
      source: source,
      maxDimension: 900,
    );
    if (bytes != null && context.mounted) {
      onPicked(bytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = existingUrl?.trim() ?? '';
    final ImageProvider? photo = selectedBytes != null
        ? MemoryImage(selectedBytes!)
        : (url.isNotEmpty ? CachedNetworkImageProvider(url) : null);
    return Row(
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: AppColors.surfaceMuted,
          foregroundImage: photo,
          onForegroundImageError: photo == null ? null : (_, _) {},
          child: const Icon(Icons.person_outline_rounded),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              OutlinedButton.icon(
                onPressed: () => _pick(context),
                icon: const Icon(Icons.upload_rounded, size: 18),
                label: Text(
                  selectedBytes != null || url.isNotEmpty
                      ? 'Change $label'
                      : 'Upload $label',
                ),
              ),
              if (selectedBytes != null)
                TextButton(
                  onPressed: () => onPicked(null),
                  child: const Text('Clear'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
