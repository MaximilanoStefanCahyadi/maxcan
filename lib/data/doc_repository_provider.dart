import 'doc_repository.dart';
import 'json_doc_repository.dart';

class DocRepositoryProvider {
  DocRepositoryProvider._();

  static final DocRepository instance = JsonDocRepository();
}
