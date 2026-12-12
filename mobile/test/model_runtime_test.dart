import 'dart:convert';
import 'dart:io';

import 'package:air_quality_dashboard/model_runtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('portable models reproduce held-out predictions across stations', () {
    for (final horizon in [1, 6, 24]) {
      final bundle = jsonDecode(
        File('../public_api/models/$horizon.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final model = PortableModel(bundle);
      for (final station in ['BARC', 'Barishal', 'TV Sation']) {
        final path = '../public_api/api/v1/rows/$station/$horizon/1.json';
        final page =
            jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
        for (final value in (page['rows'] as List).take(10)) {
          final row = value as Map<String, dynamic>;
          final result = model.predict(station: station, row: row);
          expect(
            result['predicted'],
            closeTo(row['predicted'] as num, 1e-7),
            reason: '$station $horizon ${row['observed_at']}',
          );
        }
      }
    }
  });

  test('on-device adaptive intervals match Python inference', () {
    const expected = {
      1: [125.0361228968202, 101.69960561461495, 148.37264017902547],
      6: [140.18345687857627, 75.49326800725872, 204.8736457498938],
      24: [147.25945315136283, 0.0, 401.4974945943038],
    };
    for (final horizon in [1, 6, 24]) {
      final bundle = jsonDecode(
        File('../public_api/models/$horizon.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final page = jsonDecode(
        File('../public_api/api/v1/rows/BARC/$horizon/1.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final row = (page['rows'] as List).first as Map<String, dynamic>;
      final result = PortableModel(bundle).predict(station: 'BARC', row: row);
      expect(result['predicted'], closeTo(expected[horizon]![0], 1e-7));
      expect(result['lower'], closeTo(expected[horizon]![1], 1e-7));
      expect(result['upper'], closeTo(expected[horizon]![2], 1e-7));
    }
  });
}
