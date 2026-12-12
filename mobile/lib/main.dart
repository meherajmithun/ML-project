import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

const ink = Color(0xFF0A1828);
const panel = Color(0xFF14283B);
const line = Color(0xFF294156);
const mint = Color(0xFF76E2D0);
const gold = Color(0xFFFFC46B);
const muted = Color(0xFF9FB3C2);
const apiUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://raw.githubusercontent.com/meherajmithun/ML-project/main/public_api',
);

void main() => runApp(const AirStudyApp());

class AirStudyApp extends StatelessWidget {
  const AirStudyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Air Study',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: ink,
      colorScheme: ColorScheme.fromSeed(
        seedColor: mint,
        brightness: Brightness.dark,
        surface: panel,
      ),
    ),
    home: const DashboardPage(),
  );
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  List<String> stations = [];
  String station = 'BARC';
  int horizon = 1;
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<Map<String, dynamic>> get(String path) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(Uri.parse('$apiUrl$path'));
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      final body = await utf8.decoder.bind(response).join();
      final result = jsonDecode(body) as Map<String, dynamic>;
      if (response.statusCode != 200) {
        throw HttpException(result['error']?.toString() ?? 'API error');
      }
      return result;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (stations.isEmpty) {
        final response = await get('/api/v1/stations.json');
        stations = List<String>.from(response['stations'] as List);
        if (!stations.contains(station)) station = stations.first;
      }
      final result = await get(
        '/api/v1/dashboard/${Uri.encodeComponent(station)}/$horizon.json',
      );
      if (mounted) setState(() => data = result);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: load,
        color: mint,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 36),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AIR / STUDY',
                        style: TextStyle(
                          color: mint,
                          fontSize: 11,
                          letterSpacing: 3,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Forecast\nresults',
                        style: TextStyle(
                          fontSize: 38,
                          height: 1.05,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh results',
                  onPressed: loading ? null : load,
                  icon: const Icon(Icons.refresh_rounded, color: mint),
                ),
              ],
            ),
            const SizedBox(height: 28),
            const SectionLabel('MONITORING STATION'),
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 15),
              decoration: BoxDecoration(
                color: panel,
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(15),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: stations.contains(station) ? station : null,
                  isExpanded: true,
                  hint: const Text('Loading stations'),
                  items: stations
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: loading
                      ? null
                      : (s) {
                          if (s != null) {
                            station = s;
                            load();
                          }
                        },
                ),
              ),
            ),
            const SizedBox(height: 21),
            const SectionLabel('FORECAST HORIZON'),
            const SizedBox(height: 9),
            Row(
              children: [1, 6, 24]
                  .map(
                    (h) => Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: h == 24 ? 0 : 8),
                        child: InkWell(
                          onTap: loading
                              ? null
                              : () {
                                  horizon = h;
                                  load();
                                },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: horizon == h ? mint : panel,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: horizon == h ? mint : line,
                              ),
                            ),
                            child: Text(
                              '$h ${h == 1 ? 'hour' : 'hours'}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: horizon == h ? ink : Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 22),
            if (loading && data == null)
              const Padding(
                padding: EdgeInsets.only(top: 90),
                child: Center(child: CircularProgressIndicator(color: mint)),
              )
            else if (error != null)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.wifi_off_rounded, color: gold, size: 30),
                    const SizedBox(height: 12),
                    const Text(
                      'Cannot reach the results API',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Start the API server, then check API_BASE_URL.\n$error',
                      style: const TextStyle(color: muted),
                    ),
                    TextButton(onPressed: load, child: const Text('Try again')),
                  ],
                ),
              )
            else if (data != null) ...[
              forecastCard(),
              const SizedBox(height: 18),
              chartCard(),
              const SizedBox(height: 18),
              metricsCard(),
              const SizedBox(height: 22),
              const Text(
                'These are saved 2024 test results. They are not live sensor readings or current forecasts.',
                style: TextStyle(color: muted, fontSize: 12, height: 1.5),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget forecastCard() {
    final latest = data!['latest'] as Map<String, dynamic>;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history_rounded, size: 17, color: mint),
              const SizedBox(width: 7),
              const Text(
                'LATEST TEST SAMPLE',
                style: TextStyle(
                  color: mint,
                  fontSize: 11,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '${data!['horizon_hours']}H',
                style: const TextStyle(
                  color: muted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 25),
          Text(
            (latest['predicted'] as num).toStringAsFixed(1),
            style: const TextStyle(
              fontSize: 62,
              height: 0.95,
              fontWeight: FontWeight.w700,
              letterSpacing: -2,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Predicted PM2.5  ·  µg/m³',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 24),
          Container(height: 1, color: line),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: SmallValue(
                  'OBSERVED',
                  (latest['actual'] as num).toStringAsFixed(1),
                  gold,
                ),
              ),
              Expanded(
                child: SmallValue(
                  'PREDICTION RANGE',
                  '${(latest['lower'] as num).toStringAsFixed(0)}–${(latest['upper'] as num).toStringAsFixed(0)}',
                  mint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Target: ${latest['target_at']}',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget chartCard() {
    final rows = List<Map<String, dynamic>>.from(data!['series'] as List);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Prediction vs observed',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(
            'Last ${rows.length} test samples · ${data!['station']}',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 17),
          SizedBox(
            height: 184,
            width: double.infinity,
            child: CustomPaint(painter: SeriesPainter(rows)),
          ),
          const SizedBox(height: 10),
          const Row(
            children: [
              Legend(mint, 'Predicted'),
              SizedBox(width: 20),
              Legend(gold, 'Observed'),
            ],
          ),
        ],
      ),
    );
  }

  Widget metricsCard() {
    final model = data!['model'] as Map<String, dynamic>;
    final interval = data!['interval'] as Map<String, dynamic>;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Model performance',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(model['name'].toString(), style: const TextStyle(color: muted)),
          const SizedBox(height: 19),
          Row(
            children: [
              Expanded(
                child: Metric(
                  'MAE',
                  (model['mae'] as num).toStringAsFixed(1),
                  'µg/m³',
                ),
              ),
              Expanded(
                child: Metric(
                  'RMSE',
                  (model['rmse'] as num).toStringAsFixed(1),
                  'µg/m³',
                ),
              ),
              Expanded(
                child: Metric(
                  'R²',
                  (model['r2'] as num).toStringAsFixed(2),
                  'score',
                ),
              ),
            ],
          ),
          const SizedBox(height: 19),
          Container(height: 1, color: line),
          const SizedBox(height: 15),
          Text(
            '90% target interval · ${(100 * (interval['observed_coverage'] as num)).toStringAsFixed(1)}% observed coverage',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: panel,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(20),
    ),
    child: child,
  );
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: muted,
      letterSpacing: 1.5,
      fontSize: 11,
      fontWeight: FontWeight.w700,
    ),
  );
}

class SmallValue extends StatelessWidget {
  const SmallValue(this.label, this.value, this.color, {super.key});
  final String label, value;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          color: muted,
          fontSize: 10,
          letterSpacing: 1.2,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 7),
      Text(
        value,
        style: TextStyle(
          color: color,
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class Metric extends StatelessWidget {
  const Metric(this.label, this.value, this.unit, {super.key});
  final String label, value, unit;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: muted, fontSize: 11)),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      ),
      Text(unit, style: const TextStyle(color: muted, fontSize: 11)),
    ],
  );
}

class Legend extends StatelessWidget {
  const Legend(this.color, this.label, {super.key});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 7),
      Text(label, style: const TextStyle(color: muted, fontSize: 12)),
    ],
  );
}

class SeriesPainter extends CustomPainter {
  SeriesPainter(this.rows);
  final List<Map<String, dynamic>> rows;
  @override
  void paint(Canvas canvas, Size size) {
    if (rows.length < 2) return;
    final values = rows
        .expand(
          (r) => [
            (r['predicted'] as num).toDouble(),
            (r['actual'] as num).toDouble(),
          ],
        )
        .toList();
    final top = math.max(10.0, values.reduce(math.max) * 1.12);
    final bottom = math.max(0.0, values.reduce(math.min) * 0.85);
    final range = math.max(1.0, top - bottom);
    final chart = Rect.fromLTWH(0, 8, size.width, size.height - 24);
    final grid = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var i = 0; i < 4; i++) {
      final y = chart.top + chart.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    void draw(String key, Color color) {
      final path = Path();
      for (var i = 0; i < rows.length; i++) {
        final x = chart.left + chart.width * i / (rows.length - 1);
        final y =
            chart.bottom -
            ((rows[i][key] as num).toDouble() - bottom) / range * chart.height;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 2.3
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }

    draw('actual', gold);
    draw('predicted', mint);
  }

  @override
  bool shouldRepaint(covariant SeriesPainter oldDelegate) =>
      oldDelegate.rows != rows;
}
