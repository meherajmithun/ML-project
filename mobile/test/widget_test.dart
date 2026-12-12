import 'dart:async';

import 'package:air_quality_dashboard/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('dashboard shows station and horizon controls', (tester) async {
    await tester.pumpWidget(const AirStudyApp());
    expect(find.text('Forecast\nresults'), findsOneWidget);
    expect(find.text('DATASET'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('FORECAST HORIZON'), 220);
    expect(find.text('MONITORING STATION'), findsOneWidget);
    expect(find.text('FORECAST HORIZON'), findsOneWidget);
    expect(find.text('1 hour'), findsOneWidget);
    expect(find.text('6 hours'), findsOneWidget);
    expect(find.text('24 hours'), findsOneWidget);
    expect(find.text('Test data'), findsOneWidget);
  });

  testWidgets('test row detail displays a fresh model prediction', (
    tester,
  ) async {
    final firstRun = Completer<Map<String, dynamic>>();
    final secondRun = Completer<Map<String, dynamic>>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: TestRowDetailPage(
          row: {
            'observed_at': '2024-12-31 21:00:00',
            'target_at': '2024-12-31 22:00:00',
            'predicted': 42.0,
            'actual': 40.0,
            'lower': 35.0,
            'upper': 48.0,
            'inputs': {'PM2.5 now': 38.0, 'PM10': 54.0},
          },
          number: 7,
          station: 'BARC',
          horizon: 1,
          model: const {
            'name': 'HistGradientBoosting',
            'r2': 0.87,
            'mae': 24.0,
            'rmse': 61.0,
          },
          runPrediction: (station, horizon, row) {
            calls += 1;
            return calls == 1 ? firstRun.future : secondRun.future;
          },
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Ready to predict'), findsOneWidget);
    expect(find.text('Run model'), findsOneWidget);
    expect(find.text('40.0'), findsNothing);
    expect(find.text('42.0'), findsNothing);
    expect(find.text('MODEL EVALUATION'), findsNothing);
    await tester.tap(find.text('Run model'));
    await tester.pump();
    expect(find.text('Running the trained model…'), findsOneWidget);
    expect(find.text('40.0'), findsNothing);
    firstRun.complete({
      'source': 'on_device_model_inference',
      'predicted': 44.2,
      'actual': 40.0,
      'lower': 35.0,
      'upper': 48.0,
      'model': 'HistGradientBoosting',
      'inference_ms': 12,
    });
    await tester.pumpAndSettle();
    expect(find.text('Test row #7'), findsOneWidget);
    expect(find.text('44.2'), findsWidgets);
    expect(find.text('42.0'), findsNothing);
    expect(find.text('40.0'), findsWidgets);
    expect(find.text('MODEL RUN COMPLETE'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('ABSOLUTE ERROR'), 220);
    expect(find.text('4.2'), findsOneWidget);
    expect(find.text('Yes'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('MODEL EVALUATION'), 220);
    expect(find.text('R²'), findsOneWidget);
    expect(find.text('0.87'), findsOneWidget);
    expect(find.text('MAE'), findsOneWidget);
    expect(find.text('24.0'), findsOneWidget);
    expect(find.text('RMSE'), findsOneWidget);
    expect(find.text('61.0'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Run model again'), 220);
    expect(find.text('Run model again'), findsOneWidget);
    await tester.tap(find.text('Run model again'));
    await tester.pump();
    expect(calls, 2);
    expect(find.text('Running model again…'), findsOneWidget);
    expect(find.text('Run model again'), findsNothing);
    secondRun.complete({
      'source': 'on_device_model_inference',
      'predicted': 45.0,
      'actual': 40.0,
      'lower': 35.0,
      'upper': 48.0,
      'model': 'HistGradientBoosting',
      'inference_ms': 11,
    });
    await tester.pumpAndSettle();
    expect(find.text('Model run #2 complete · result updated'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(find.text('45.0'), findsWidgets);
    expect(find.text('MODEL RUN #2 COMPLETE'), findsOneWidget);
  });

  testWidgets('faculty can page through rows and open a prediction', (
    tester,
  ) async {
    Map<String, dynamic> row(int number) => {
      'observed_at': '2024-12-31 21:00:00',
      'target_at': '2024-12-31 22:00:00',
      'current': 38.0,
      'predicted': number == 101 ? 47.0 : 42.0,
      'actual': number == 101 ? 44.0 : 40.0,
      'lower': 35.0,
      'upper': 49.0,
      'inputs': {'PM2.5 now': 38.0, 'PM10': 54.0},
    };
    Future<Map<String, dynamic>> fetch(String path) async {
      if (path.endsWith('/stations.json')) {
        return {
          'stations': ['BARC'],
          'horizons': [1, 6, 24],
        };
      }
      if (path.contains('/dashboard/')) {
        return {
          'test_row_count': 101,
          'latest': row(1),
          'series': [row(1), row(2)],
          'model': {
            'name': 'HistGradientBoosting',
            'mae': 24.0,
            'rmse': 61.0,
            'r2': 0.87,
          },
          'interval': {'observed_coverage': 0.92},
          'horizon_hours': 1,
          'station': 'BARC',
        };
      }
      if (path.endsWith('/1/1.json')) {
        return {
          'page': 1,
          'page_count': 2,
          'total': 101,
          'rows': List.generate(100, (index) => row(index + 1)),
        };
      }
      if (path.endsWith('/1/2.json')) {
        return {
          'page': 2,
          'page_count': 2,
          'total': 101,
          'rows': [row(101)],
        };
      }
      throw StateError('Unexpected request: $path');
    }

    await tester.pumpWidget(
      AirStudyApp(
        fetchJson: fetch,
        runPrediction: (station, horizon, observedAt) async => {
          'predicted': 47.0,
          'actual': 44.0,
          'lower': 35.0,
          'upper': 49.0,
          'model': 'HistGradientBoosting',
          'inference_ms': 9,
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test data'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Page 1 of 2 · newest first'),
      250,
    );
    expect(find.text('Page 1 of 2 · newest first'), findsOneWidget);
    await tester.tap(find.text('Next 100').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Page 2 of 2 · newest first'),
      250,
    );
    expect(find.text('Page 2 of 2 · newest first'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('#101'), 250);
    await tester.drag(find.byType(ListView).first, const Offset(0, -220));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#101'));
    await tester.pumpAndSettle();
    expect(find.text('Test row #101'), findsOneWidget);
    expect(find.text('47.0'), findsNothing);
    expect(find.text('44.0'), findsNothing);
    await tester.tap(find.text('Run model'));
    await tester.pumpAndSettle();
    expect(find.text('47.0'), findsWidgets);
    expect(find.text('44.0'), findsWidgets);
  });
}
