import 'package:air_quality_dashboard/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('dashboard shows station and horizon controls', (tester) async {
    await tester.pumpWidget(const AirStudyApp());
    expect(find.text('Forecast\nresults'), findsOneWidget);
    expect(find.text('MONITORING STATION'), findsOneWidget);
    expect(find.text('FORECAST HORIZON'), findsOneWidget);
    expect(find.text('1 hour'), findsOneWidget);
    expect(find.text('6 hours'), findsOneWidget);
    expect(find.text('24 hours'), findsOneWidget);
  });
}
