import 'package:dio/dio.dart';

import '../remote/media_repository.dart';

/// Maps download/job failures to short, user-facing messages.
/// Never includes stack traces, secrets, or full signed URLs.
String userFacingDownloadError(Object error) {
  if (error is DioException) {
    if (CancelToken.isCancel(error)) {
      return 'Download cancelled.';
    }

    final status = error.response?.statusCode;
    switch (status) {
      case 401:
      case 403:
        return 'This download link is no longer valid. Try again.';
      case 404:
        return 'The audio file was not found. Try again.';
      case 410:
        return 'This download link has expired. Try again.';
      default:
        break;
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'Download timed out. Check your connection and try again.';
      case DioExceptionType.connectionError:
        return 'Could not connect. Check your connection and try again.';
      case DioExceptionType.badResponse:
        if (status != null && status >= 500) {
          return 'The download server failed. Try again later.';
        }
        return 'Download failed. Try again.';
      case DioExceptionType.cancel:
        return 'Download cancelled.';
      default:
        return 'Download failed. Try again.';
    }
  }

  if (error is MediaApiException) {
    switch (error.code) {
      case 'not_downloadable':
        return 'This title is not authorized for download.';
      case 'unauthorized':
        return 'Sign in to download audio.';
      case 'job_not_found':
        return 'Download job was not found. Try again.';
      case 'extraction_failed':
      case 'conversion_failed':
      case 'upstream':
        return 'Audio preparation failed. Try again.';
      default:
        if (error.message.trim().isNotEmpty) {
          // Keep API messages that are already user-safe.
          return error.message;
        }
        return 'Download failed. Try again.';
    }
  }

  if (error is StateError) {
    final message = error.message;
    if (message.contains('not authorized')) {
      return 'This title is not authorized for download.';
    }
    if (message.contains('without a download URL') ||
        message.contains('download URL')) {
      return 'Audio is not ready for download yet.';
    }
    if (message.contains('already in progress')) {
      return 'Download already in progress.';
    }
    if (message.contains('incomplete') || message.contains('empty')) {
      return 'Download was incomplete. Try again.';
    }
    return 'Download failed. Try again.';
  }

  return 'Download failed. Try again.';
}
