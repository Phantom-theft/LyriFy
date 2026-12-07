// Audio extract job models — Flutter contract for M3.5/M3.6 signed MP3 downloads.

enum AudioJobStatus {
  queued,
  processing,
  ready,
  failed,
  cancelled,
}

class AudioJobResult {
  const AudioJobResult({
    required this.downloadUrl,
    required this.expiresAt,
    required this.fileName,
    required this.contentType,
    required this.byteSize,
  });

  final String downloadUrl;
  final DateTime expiresAt;
  final String fileName;
  final String contentType;
  final int byteSize;

  factory AudioJobResult.fromJson(Map<String, dynamic> json) {
    return AudioJobResult(
      downloadUrl: json['downloadUrl'] as String,
      expiresAt: DateTime.parse(json['expiresAt'] as String),
      fileName: (json['fileName'] as String?) ?? 'audio.mp3',
      contentType: (json['contentType'] as String?) ?? 'audio/mpeg',
      byteSize: json['byteSize'] as int? ?? 0,
    );
  }
}

class AudioJob {
  const AudioJob({
    required this.jobId,
    required this.mediaId,
    required this.status,
    this.progress = 0,
    this.error,
    this.result,
  });

  final String jobId;
  final String mediaId;
  final AudioJobStatus status;
  final double progress;
  final String? error;
  final AudioJobResult? result;

  factory AudioJob.fromJson(Map<String, dynamic> json) {
    final statusRaw = (json['status'] as String?) ?? 'queued';
    final resultJson = json['result'];

    return AudioJob(
      jobId: json['jobId'] as String,
      mediaId: json['mediaId'] as String,
      status: _parseStatus(statusRaw),
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      error: json['error'] as String?,
      result: resultJson is Map<String, dynamic>
          ? AudioJobResult.fromJson(resultJson)
          : null,
    );
  }

  static AudioJobStatus _parseStatus(String raw) {
    switch (raw) {
      case 'processing':
        return AudioJobStatus.processing;
      case 'ready':
        return AudioJobStatus.ready;
      case 'failed':
        return AudioJobStatus.failed;
      case 'cancelled':
        return AudioJobStatus.cancelled;
      case 'queued':
      default:
        return AudioJobStatus.queued;
    }
  }
}
