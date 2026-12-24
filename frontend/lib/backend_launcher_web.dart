class BackendHandle {
  BackendHandle({
    required this.baseUrl,
    required this.token,
    this.process,
  });
  final String baseUrl;
  final String token;
  final Object? process;
}

class BackendLauncher {
  Future<BackendHandle> start() async {
    throw UnsupportedError('The desktop backend launcher is unavailable on web.');
  }

  Future<void> stop() async {}
}

String findBackendBinary() => '';
