import 'dart:math' as math;

/// Evaluates the selected scikit-learn pipelines exported by
/// api/export_portable_models.py. The exported trees have numerical splits only.
class PortableModel {
  PortableModel(this.bundle)
    : featureIndex = {
        for (var i = 0; i < (bundle['raw_feature_names'] as List).length; i++)
          bundle['raw_feature_names'][i] as String: i,
      };

  final Map<String, dynamic> bundle;
  final Map<String, int> featureIndex;

  double? _raw(List<dynamic> values, String name) {
    final value = values[featureIndex[name]!];
    return value is num ? value.toDouble() : null;
  }

  double _treeEnsemble(Map<String, dynamic> estimator, List<double?> values) {
    var result = (estimator['baseline'] as num).toDouble();
    for (final treeValue in estimator['trees'] as List) {
      final tree = treeValue as List;
      var index = 0;
      while (true) {
        final node = tree[index] as List;
        if (node[6] as bool) {
          result += (node[0] as num).toDouble();
          break;
        }
        final feature = values[(node[1] as num).toInt()];
        final goLeft = feature == null || feature.isNaN
            ? node[5] as bool
            : feature <= (node[2] as num).toDouble();
        index = (node[goLeft ? 3 : 4] as num).toInt();
      }
    }
    return result;
  }

  Map<String, dynamic> predict({
    required String station,
    required Map<String, dynamic> row,
  }) {
    final stopwatch = Stopwatch()..start();
    final values = row['feature_values'] as List;
    if (values.length != featureIndex.length) {
      throw const FormatException(
        'This test row does not contain all model features.',
      );
    }
    final columns = bundle['numeric_columns'] as List;
    final impute = bundle['impute'] as List;
    final mean = bundle['mean'] as List?;
    final scale = bundle['scale'] as List?;
    final prepared = <double?>[];
    for (var i = 0; i < columns.length; i++) {
      var value = _raw(values, columns[i] as String);
      if (value == null || !value.isFinite) {
        value = (impute[i] as num).toDouble();
      }
      if (scale != null && mean != null) {
        value =
            (value - (mean[i] as num).toDouble()) /
            (scale[i] as num).toDouble();
      }
      prepared.add(value);
    }
    for (final category in bundle['stations'] as List) {
      prepared.add(category == station ? 1.0 : 0.0);
    }
    final estimator = bundle['estimator'] as Map<String, dynamic>;
    double prediction;
    if (estimator['type'] == 'linear') {
      prediction = (estimator['intercept'] as num).toDouble();
      final coefficients = estimator['coefficients'] as List;
      for (var i = 0; i < prepared.length; i++) {
        prediction += prepared[i]! * (coefficients[i] as num).toDouble();
      }
    } else {
      prediction = _treeEnsemble(estimator, prepared);
    }
    prediction = math.max(0.0, prediction);

    final variability = _raw(values, 'PM25_std_24');
    final change = _raw(values, 'PM25_change_1');
    final current = _raw(values, 'PM25_current');
    final observedAt = row['observed_at'] as String;
    final hour = double.parse(observedAt.substring(11, 13));
    final interval = bundle['interval'] as Map<String, dynamic>;
    final scaleFeatures = <double?>[
      prediction,
      current,
      variability,
      change?.abs(),
      hour,
    ];
    final scalePrediction = _treeEnsemble(
      interval['scale_model'] as Map<String, dynamic>,
      scaleFeatures,
    );
    final sigma = math.max(
      (interval['floor'] as num).toDouble(),
      math.exp(scalePrediction) - 1,
    );
    final width = (interval['q'] as num).toDouble() * sigma;
    final lower = math.max(0.0, prediction - width);
    final upper = prediction + width;
    final actual = (row['actual'] as num).toDouble();
    stopwatch.stop();
    return {
      'source': 'on_device_model_inference',
      'dataset': 'cams_bd_test',
      'station': station,
      'horizon_hours': bundle['horizon_hours'],
      'observed_at': observedAt,
      'target_at': row['target_at'],
      'actual': actual,
      'predicted': prediction,
      'lower': lower,
      'upper': upper,
      'absolute_error': (prediction - actual).abs(),
      'inside_interval': actual >= lower && actual <= upper,
      'saved_prediction': row['predicted'],
      'model': bundle['name'],
      'inference_ms': stopwatch.elapsedMilliseconds,
      'unit': 'µg/m³',
    };
  }
}
