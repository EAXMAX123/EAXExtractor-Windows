enum EaxWebResourceKind { video, audio, hls, dash, file }

class EaxWebResource {
  const EaxWebResource(this.uri, this.kind, {this.height, this.suggestedName});

  final Uri uri;
  final EaxWebResourceKind kind;
  final int? height;
  final String? suggestedName;

  String get name =>
      suggestedName ??
      (uri.pathSegments.lastOrNull?.isNotEmpty == true
          ? uri.pathSegments.last
          : uri.host);

  static Uri? httpUri(String value) {
    if (value.length > 16384) return null;
    final uri = Uri.tryParse(value);
    return uri != null &&
            const {'http', 'https'}.contains(uri.scheme) &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }

  static EaxWebResource? recognize(
    String value, {
    String? mimeType,
    String? media,
    int? height,
    bool attachment = false,
    String? suggestedName,
  }) {
    final uri = httpUri(value)?.removeFragment();
    if (uri == null) return null;
    final ext = uri.path.toLowerCase().split('.').last;
    final mime = mimeType?.split(';').first.trim().toLowerCase() ?? '';
    final kind = switch (ext) {
      'm3u8' => EaxWebResourceKind.hls,
      'mpd' => EaxWebResourceKind.dash,
      'mp4' ||
      'm4v' ||
      'mov' ||
      'webm' ||
      'mkv' ||
      'flv' => EaxWebResourceKind.video,
      'mp3' ||
      'm4a' ||
      'aac' ||
      'flac' ||
      'opus' ||
      'wav' ||
      'ogg' => EaxWebResourceKind.audio,
      'vtt' || 'srt' => EaxWebResourceKind.file,
      'ts' ||
      'm4s' ||
      'm4f' ||
      'cmfv' ||
      'cmfa' => attachment ? EaxWebResourceKind.file : null,
      _ when mime.contains('mpegurl') => EaxWebResourceKind.hls,
      _ when mime == 'application/dash+xml' => EaxWebResourceKind.dash,
      _
          when mime.startsWith('video/') &&
              mime != 'video/mp2t' &&
              mime != 'video/iso.segment' =>
        EaxWebResourceKind.video,
      _ when mime.startsWith('audio/') => EaxWebResourceKind.audio,
      _ when attachment => EaxWebResourceKind.file,
      _ => switch (media) {
        'video' => EaxWebResourceKind.video,
        'audio' => EaxWebResourceKind.audio,
        _ => null,
      },
    };
    if (kind == null) return null;
    return EaxWebResource(
      uri,
      kind,
      height: kind == EaxWebResourceKind.video && height != null && height > 0
          ? height
          : null,
      suggestedName: suggestedName?.trim().isNotEmpty == true
          ? suggestedName!.trim()
          : null,
    );
  }
}
