import 'package:flutter_bloc/flutter_bloc.dart';

import 'admin_repository.dart';

class AdminsCubit extends Cubit<List<Admin>> {
  AdminsCubit(this._repository) : super(const []);

  final AdminRepository _repository;

  Future<void> load() async => emit(await _repository.admins());

  Future<void> saveFingerprint(String adminId, String template) async {
    await _repository.saveFingerprint(adminId, template);
    await load();
  }
}
