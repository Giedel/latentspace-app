import 'dart:io';

/// Resolves a host name to IP addresses for the research fetch service.
///
/// The fetch service checks every resolved address before it sends a request.
/// Tests inject a fake so no test touches DNS or the network.
abstract interface class HostResolver {
  Future<List<InternetAddress>> resolve(String host);
}

/// [HostResolver] backed by the operating system through `dart:io`.
class IoHostResolver implements HostResolver {
  const IoHostResolver();

  @override
  Future<List<InternetAddress>> resolve(String host) =>
      InternetAddress.lookup(host);
}
