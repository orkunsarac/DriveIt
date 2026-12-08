import 'package:flutter_test/flutter_test.dart';
import 'package:driveit_project/features/dev_acceptance/isolated_dev_sample_data.dart';

void main() {
  group('IsolatedDevSampleData.maySeed', () {
    test('allows one seed only for an empty profile', () {
      expect(
        IsolatedDevSampleData.maySeed(
          attempted: false,
          hasExistingLocalData: false,
        ),
        isTrue,
      );
    });
    test('does not overwrite existing local data', () {
      expect(
        IsolatedDevSampleData.maySeed(
          attempted: false,
          hasExistingLocalData: true,
        ),
        isFalse,
      );
    });
    test('does not repeat an attempted seed', () {
      expect(
        IsolatedDevSampleData.maySeed(
          attempted: true,
          hasExistingLocalData: false,
        ),
        isFalse,
      );
    });
  });
}
