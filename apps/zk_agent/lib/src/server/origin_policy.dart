/// Which web pages may use the agent.
///
/// Patterns are exact origins (`https://erp.example.com`) or an origin with a
/// wildcard port (`http://localhost:*`).
class OriginPolicy {
  OriginPolicy(Iterable<String> patterns)
    : _patterns = patterns.map(_normalize).toList();

  final List<String> _patterns;

  bool allows(String origin) {
    final normalized = _normalize(origin);
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty) return false;
    final withoutPort = '${uri.scheme}://${uri.host}';

    for (final pattern in _patterns) {
      if (pattern == normalized) return true;
      if (pattern.endsWith(':*') &&
          pattern.substring(0, pattern.length - 2) == withoutPort) {
        return true;
      }
    }
    return false;
  }

  static String _normalize(String origin) {
    final trimmed = origin.trim().toLowerCase();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
