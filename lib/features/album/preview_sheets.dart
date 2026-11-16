part of 'photo_preview_page.dart';

class _PhotoInfo extends StatelessWidget {
  const _PhotoInfo({required this.photo, required this.controller});
  final AlbumPhoto photo;
  final CameraController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller.photoMeta,
    builder: (context, _) {
      final preview = photo.preview;
      final exif = preview == null
          ? null
          : controller.photoMeta.exifFor('${photo.id}|${preview.profile}');
      final rows = <String, String>{
        '文件': photo.filename,
        '日期': exif?.takenAt?.toString() ?? photo.dateLabel,
        '分辨率': photo.resolutionLabel,
        '大小': photo.sizeLabel,
        if (photoExifCameraLine(exif, includeTime: false)
            case final String value)
          '拍摄参数': value,
        if (photoExifLensLine(exif) case final String value) '镜头': value,
        if (exif?.cameraModel case final String value) '机身': value,
      };
      return SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '照片信息',
                      style: TextStyle(color: AppColors.ink, fontSize: 20),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: '关闭照片信息',
                    icon: const GlyphIcon(AppGlyph.close, color: AppColors.ink),
                  ),
                ],
              ),
              for (final row in rows.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.key,
                        style: const TextStyle(
                          color: AppColors.ink3,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        row.value,
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _PhotoPicker extends StatefulWidget {
  const _PhotoPicker({required this.photos, required this.index});
  final List<AlbumPhoto> photos;
  final int index;
  @override
  State<_PhotoPicker> createState() => _PhotoPickerState();
}

class _PhotoPickerState extends State<_PhotoPicker> {
  final ScrollController _scroll = ScrollController();
  bool _positioned = false;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.7,
    child: SafeArea(
      top: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '快速选择 · ${widget.index + 1} / ${widget.photos.length}',
                    style: const TextStyle(color: AppColors.ink, fontSize: 18),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: '关闭快速选择',
                  icon: const GlyphIcon(AppGlyph.close, color: AppColors.ink),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final tile = (constraints.maxWidth - 48 - 16) / 3;
                if (!_positioned) {
                  _positioned = true;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted || !_scroll.hasClients) return;
                    _scroll.jumpTo(
                      ((widget.index ~/ 3) * (tile + 8)).clamp(
                        0.0,
                        _scroll.position.maxScrollExtent,
                      ),
                    );
                  });
                }
                return GridView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(24),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: widget.photos.length,
                  itemBuilder: (context, index) {
                    final photo = widget.photos[index];
                    final preview = photo.preview;
                    return Semantics(
                      key: ValueKey('photo-picker-$index'),
                      button: true,
                      selected: index == widget.index,
                      label: '第 ${index + 1} 张，${photo.filename}',
                      child: InkWell(
                        onTap: () => Navigator.of(context).pop(index),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: index == widget.index
                                  ? AppColors.warn
                                  : Colors.transparent,
                              width: 3,
                            ),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (preview != null)
                                Image(
                                  image: thumbImageFor(
                                    id: photo.id,
                                    profile: preview.profile,
                                    url: preview.url,
                                  ),
                                  fit: BoxFit.cover,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) => const GlyphIcon(
                                    AppGlyph.imageOff,
                                    color: AppColors.ink3,
                                  ),
                                )
                              else
                                const GlyphIcon(
                                  AppGlyph.album,
                                  color: AppColors.ink3,
                                ),
                              Positioned(
                                bottom: 4,
                                right: 4,
                                child: Container(
                                  color: Colors.black54,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                  ),
                                  child: Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      color: AppColors.ink,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
