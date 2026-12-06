import 'package:dio/dio.dart';
import 'package:zk_bridge/client.dart';

class Admin {
  const Admin({required this.id, required this.name, this.template});

  final String id;
  final String name;

  /// Base64 enrollment template, null until the admin enrolls.
  final String? template;

  bool get hasFingerprint => template != null;
}

/// Where admins and their fingerprint templates live. In a real app that is
/// your backend; templates are biometric data, so keep them server side,
/// encrypted, and send them only to logged-in staff pages that need them.
abstract interface class AdminRepository {
  Future<List<Admin>> admins();

  Future<void> saveFingerprint(String adminId, String template);
}

extension AdminCandidates on AdminRepository {
  Future<List<FingerprintCandidate>> fingerprintCandidates() async => [
    for (final admin in await admins())
      if (admin.template != null)
        FingerprintCandidate(id: admin.id, template: admin.template!),
  ];
}

/// Backend version. The endpoints are an example; map them to your API.
///
///   GET /admins                       -> [{id, name, fingerprintTemplate?}]
///   PUT /admins/{id}/fingerprint      <- {template}
class ApiAdminRepository implements AdminRepository {
  ApiAdminRepository(this._dio);

  /// Your normal API client, with its auth interceptor.
  final Dio _dio;

  @override
  Future<List<Admin>> admins() async {
    final response = await _dio.get<List<dynamic>>('/admins');
    return [
      for (final item in response.data ?? const [])
        Admin(
          id: '${item['id']}',
          name: item['name'] as String,
          template: item['fingerprintTemplate'] as String?,
        ),
    ];
  }

  @override
  Future<void> saveFingerprint(String adminId, String template) => _dio
      .put<void>('/admins/$adminId/fingerprint', data: {'template': template});
}

/// Demo version: two admins, kept in memory until the page reloads.
class InMemoryAdminRepository implements AdminRepository {
  final _admins = <String, Admin>{
    '1': const Admin(id: '1', name: 'Mona Adel (Finance manager)'),
    '2': const Admin(id: '2', name: 'Omar Said (Store admin)'),
  };

  @override
  Future<List<Admin>> admins() async => _admins.values.toList();

  @override
  Future<void> saveFingerprint(String adminId, String template) async {
    final admin = _admins[adminId]!;
    _admins[adminId] = Admin(
      id: admin.id,
      name: admin.name,
      template: template,
    );
  }
}
