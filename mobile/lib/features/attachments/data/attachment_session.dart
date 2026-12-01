import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'attachment_cache.dart';

/// Ties the attachment requests and files to the signed-in session, so that
/// nothing started by one user is finished with another's token.
class AttachmentSession {
  AttachmentSession(this._cache);

  final AttachmentCache _cache;
  final Set<CancelToken> _tokens = {};

  /// For one upload or download. [release] it when done.
  CancelToken newToken() {
    final token = CancelToken();
    _tokens.add(token);
    return token;
  }

  void release(CancelToken token) => _tokens.remove(token);

  /// Called when the session ends, before anyone else can sign in.
  void end() {
    for (final token in _tokens.toList()) {
      token.cancel();
    }
    _tokens.clear();
    unawaited(_cache.clear());
  }
}

final attachmentSessionProvider = Provider<AttachmentSession>(
  (ref) => AttachmentSession(ref.watch(attachmentCacheProvider)),
);
