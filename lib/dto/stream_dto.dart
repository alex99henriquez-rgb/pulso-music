// Audio stream DTOs (ported from ytm-rs/src/innertube.rs & backend.rs).

enum AudioSourceType {
  localFile,
  visionOsProgressive,
  visionOsHls,
}

class ResolvedAudioDto {
  final AudioSourceType sourceType;
  final String urlOrPath;
  final Map<String, String> headers;
  final int sizeBytes;
  final int durationMs;
  final double? loudnessDb;
  final bool isOpus;
  final int? itag;

  /// InnerTube client that resolved this stream (VISIONOS, IOS, ANDROID_VR).
  final String? client;

  const ResolvedAudioDto({
    required this.sourceType,
    required this.urlOrPath,
    this.headers = const {},
    this.sizeBytes = 0,
    this.durationMs = 0,
    this.loudnessDb,
    this.isOpus = false,
    this.itag,
    this.client,
  });

  bool get isLocal => sourceType == AudioSourceType.localFile;
  bool get isHls => sourceType == AudioSourceType.visionOsHls;
}

class StreamRefusedException implements Exception {
  final String status;
  final String reason;

  const StreamRefusedException(this.status, this.reason);

  /// YouTube's "Sign in to confirm you're not a bot" check. Usually tied to
  /// the client + visitorData pair, so another client often still works.
  bool get isBotCheck => status == 'LOGIN_REQUIRED';

  @override
  String toString() => '$status: $reason';
}
