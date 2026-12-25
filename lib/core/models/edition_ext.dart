import '../../src/rust/api/project.dart';

extension RustEditionExt on RustEdition {
  String get displayName {
    switch (this) {
      case RustEdition.e2015:
        return '2015';
      case RustEdition.e2018:
        return '2018';
      case RustEdition.e2021:
        return '2021';
      case RustEdition.e2024:
        return '2024';
    }
  }
}
