import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'model_runtime.dart';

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
const dataRevision = '4';
const modelApiUrl = String.fromEnvironment('MODEL_API_BASE_URL');
typedef JsonLoader = Future<Map<String, dynamic>> Function(String path);
typedef PredictionRunner = Future<Map<String, dynamic>> Function(
  String station,
  int horizon,
  Map<String, dynamic> row,
);

final Map<int, PortableModel> _portableModels = {};

Future<PortableModel> _loadPortableModel(int horizon) async {
  final cached = _portableModels[horizon];
  if (cached != null) return cached;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(
      Uri.parse('$apiUrl/models/$horizon.json?v=$dataRevision'),
    );
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw const HttpException('Could not load the trained model.');
    }
    final body = await utf8.decoder.bind(response).join();
    final model = PortableModel(jsonDecode(body) as Map<String, dynamic>);
    _portableModels[horizon] = model;
    return model;
  } finally {
    client.close(force: true);
  }
}

Future<Map<String, dynamic>> requestPrediction(
  String station,
  int horizon,
  Map<String, dynamic> row,
) async {
  if (modelApiUrl.isEmpty) {
    final model = await _loadPortableModel(horizon);
    return model.predict(station: station, row: row);
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.postUrl(
      Uri.parse('$modelApiUrl/api/v1/predict'),
    );
    request.headers.contentType = ContentType.json;
    request.add(
      utf8.encode(
        jsonEncode({
          'dataset': 'cams_bd_test',
          'station': station,
          'horizon_hours': horizon,
          'observed_at': row['observed_at'],
        }),
      ),
    );
    final response = await request.close().timeout(const Duration(seconds: 90));
    final body = await utf8.decoder.bind(response).join();
    final result = jsonDecode(body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw HttpException(result['error']?.toString() ?? 'Model API error');
    }
    return result;
  } finally {
    client.close(force: true);
  }
}

void main() => runApp(const AirStudyApp());

class AirStudyApp extends StatelessWidget {
  const AirStudyApp({super.key, this.fetchJson, this.runPrediction});
  final JsonLoader? fetchJson;
  final PredictionRunner? runPrediction;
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
    home: DashboardPage(fetchJson: fetchJson, runPrediction: runPrediction),
  );
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, this.fetchJson, this.runPrediction});
  final JsonLoader? fetchJson;
  final PredictionRunner? runPrediction;
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final ScrollController scrollController = ScrollController();
  List<String> stations = [];
  String station = 'BARC';
  int horizon = 1;
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;
  int tab = 0;
  int generation = 0;
  List<Map<String, dynamic>> testRows = [];
  int rowPage = 0;
  int rowPageCount = 0;
  int rowCount = 0;
  int pendingPage = 1;
  bool pageLoading = false;
  String? rowsError;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> get(String path) async {
    if (widget.fetchJson != null) return widget.fetchJson!(path);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('$apiUrl$path');
      final request = await client.getUrl(
        uri.replace(
          queryParameters: {...uri.queryParameters, 'v': dataRevision},
        ),
      );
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
    final request = ++generation;
    setState(() {
      loading = true;
      error = null;
      data = null;
      testRows = [];
      rowPage = 0;
      rowPageCount = 0;
      rowCount = 0;
      pageLoading = false;
      rowsError = null;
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
      if (!mounted || request != generation) return;
      setState(() => data = result);
      if (tab == 1) await loadRows(1);
    } catch (e) {
      if (mounted && request == generation) {
        setState(() => error = e.toString());
      }
    } finally {
      if (mounted && request == generation) setState(() => loading = false);
    }
  }

  Future<void> loadRows(int targetPage) async {
    if (pageLoading || data == null) return;
    final request = generation;
    final requestedStation = station;
    final requestedHorizon = horizon;
    setState(() {
      pageLoading = true;
      rowsError = null;
      pendingPage = targetPage;
    });
    try {
      final response = await get(
        '/api/v1/rows/${Uri.encodeComponent(requestedStation)}/$requestedHorizon/$targetPage.json',
      );
      if (!mounted || request != generation) return;
      setState(() {
        testRows = List<Map<String, dynamic>>.from(response['rows'] as List);
        rowPage = response['page'] as int;
        rowPageCount = response['page_count'] as int;
        rowCount = response['total'] as int;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scrollController.hasClients) {
          scrollController.jumpTo(0);
        }
      });
    } catch (e) {
      if (mounted && request == generation) {
        setState(() => rowsError = e.toString());
      }
    } finally {
      if (mounted && request == generation) setState(() => pageLoading = false);
    }
  }

  void selectTab(int index) {
    setState(() => tab = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scrollController.hasClients) {
        scrollController.jumpTo(0);
      }
    });
    if (index == 1 && data != null && testRows.isEmpty && !pageLoading) {
      loadRows(1);
    }
  }

  void showDatasetSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: panel,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Select dataset',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 7),
              const Text(
                'Choose a dataset compatible with the trained PM2.5 models.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 19),
              ListTile(
                onTap: () => Navigator.pop(sheetContext),
                tileColor: ink,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: const Icon(Icons.dataset_rounded, color: mint),
                title: const Text('CAMS-BD held-out test'),
                subtitle: const Text('Built-in 2024 test rows · selected'),
                trailing: const Icon(Icons.check_circle_rounded, color: mint),
              ),
              const SizedBox(height: 13),
              const Text(
                'This is the dataset used to evaluate the saved models. Other project datasets need their own trained model before they can be tested here.',
                style: TextStyle(color: muted, fontSize: 12, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: selectTab,
      backgroundColor: panel,
      indicatorColor: mint.withValues(alpha: 0.2),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard_rounded),
          label: 'Overview',
        ),
        NavigationDestination(
          icon: Icon(Icons.table_rows_outlined),
          selectedIcon: Icon(Icons.table_rows_rounded),
          label: 'Test data',
        ),
      ],
    ),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: load,
        color: mint,
        child: ListView(
          controller: scrollController,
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
            const SectionLabel('DATASET'),
            const SizedBox(height: 9),
            Material(
              color: panel,
              borderRadius: BorderRadius.circular(15),
              child: InkWell(
                onTap: showDatasetSheet,
                borderRadius: BorderRadius.circular(15),
                child: Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    border: Border.all(color: line),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.dataset_rounded, color: mint),
                      SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          'CAMS-BD held-out test',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Icon(Icons.expand_more_rounded, color: muted),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 21),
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
                      'Check your internet connection and try again.\n$error',
                      style: const TextStyle(color: muted),
                    ),
                    TextButton(onPressed: load, child: const Text('Try again')),
                  ],
                ),
              )
            else if (data != null && tab == 0) ...[
              AppCard(
                child: Row(
                  children: [
                    const Icon(Icons.science_outlined, color: mint),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${data!['test_row_count']} held-out test rows for $station · ${horizon}h',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              forecastCard(),
              const SizedBox(height: 18),
              chartCard(),
              const SizedBox(height: 18),
              metricsCard(),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () => selectTab(1),
                icon: const Icon(Icons.table_rows_rounded),
                label: const Text('Select a row to test'),
                style: FilledButton.styleFrom(
                  backgroundColor: mint,
                  foregroundColor: ink,
                  padding: const EdgeInsets.symmetric(vertical: 17),
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'These are saved 2024 test results. They are not live sensor readings or current forecasts.',
                style: TextStyle(color: muted, fontSize: 12, height: 1.5),
              ),
            ] else if (data != null)
              ...testDataContent(),
          ],
        ),
      ),
    ),
  );

  List<Widget> testDataContent() {
    final total = rowCount == 0
        ? (data!['test_row_count'] as int? ?? 0)
        : rowCount;
    return [
      const SectionLabel('HELD-OUT TEST SET'),
      const SizedBox(height: 8),
      const Text(
        'Choose a measured row',
        style: TextStyle(fontSize: 27, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 7),
      const Text(
        'Tap any row to run the trained model and compare its prediction with the recorded PM2.5 value.',
        style: TextStyle(color: muted, height: 1.4),
      ),
      const SizedBox(height: 17),
      AppCard(
        child: Row(
          children: [
            const Icon(Icons.dataset_outlined, color: mint),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '$total test rows · $station · ${horizon}h horizon',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (pageLoading)
        const LinearProgressIndicator(color: mint, backgroundColor: line),
      if (pageLoading) const SizedBox(height: 12),
      if (rowsError != null) ...[
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Could not load test rows',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 7),
              Text(rowsError!, style: const TextStyle(color: muted)),
              TextButton(
                onPressed: () => loadRows(pendingPage),
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
      if (testRows.isEmpty && pageLoading)
        const Padding(
          padding: EdgeInsets.all(30),
          child: Center(child: Text('Loading 100 test rows…')),
        ),
      if (testRows.isNotEmpty) ...[
        Text(
          'Page $rowPage of $rowPageCount · newest first',
          style: const TextStyle(color: muted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        paginationControls(),
        const SizedBox(height: 12),
        for (var index = 0; index < testRows.length; index++) ...[
          testRowTile(testRows[index], (rowPage - 1) * 100 + index + 1),
          const SizedBox(height: 9),
        ],
        const SizedBox(height: 8),
        paginationControls(),
        const SizedBox(height: 16),
        const Text(
          'The model runs when you open a row. Actual values come from the held-out test split.',
          style: TextStyle(color: muted, fontSize: 12),
        ),
      ],
    ];
  }

  Widget paginationControls() => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          onPressed: rowPage > 1 && !pageLoading
              ? () => loadRows(rowPage - 1)
              : null,
          icon: const Icon(Icons.arrow_back_rounded, size: 17),
          label: const Text('Previous'),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: FilledButton.icon(
          onPressed: rowPage < rowPageCount && !pageLoading
              ? () => loadRows(rowPage + 1)
              : null,
          icon: const Icon(Icons.arrow_forward_rounded, size: 17),
          label: const Text('Next 100'),
          style: FilledButton.styleFrom(
            backgroundColor: mint,
            foregroundColor: ink,
          ),
        ),
      ),
    ],
  );

  Widget testRowTile(Map<String, dynamic> row, int number) {
    final inputs = row['inputs'] as Map<String, dynamic>;
    return Material(
      color: panel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TestRowDetailPage(
              row: row,
              number: number,
              station: station,
              horizon: horizon,
              model: data!['model'] as Map<String, dynamic>,
              runPrediction: widget.runPrediction,
            ),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: mint.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '#$number',
                  style: const TextStyle(
                    color: mint,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (row['observed_at'] as String).substring(0, 16),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'PM2.5 now ${formatNumber(row['current'])}  ·  PM10 ${formatNumber(inputs['PM10'])}',
                      style: const TextStyle(color: muted, fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: mint),
            ],
          ),
        ),
      ),
    );
  }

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
                'SAVED TEST SAMPLE',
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

String formatNumber(Object? value) =>
    value is num ? value.toStringAsFixed(1) : 'Missing';

class TestRowDetailPage extends StatefulWidget {
  const TestRowDetailPage({
    super.key,
    required this.row,
    required this.number,
    required this.station,
    required this.horizon,
    required this.model,
    this.runPrediction,
  });

  final Map<String, dynamic> row;
  final int number;
  final String station;
  final int horizon;
  final Map<String, dynamic> model;
  final PredictionRunner? runPrediction;

  @override
  State<TestRowDetailPage> createState() => _TestRowDetailPageState();
}

class _TestRowDetailPageState extends State<TestRowDetailPage> {
  Map<String, dynamic>? result;
  String? error;
  bool running = false;
  int runCount = 0;

  Future<void> runModel() async {
    if (running) return;
    final rerun = result != null;
    setState(() {
      running = true;
      error = null;
    });
    try {
      final response = await (widget.runPrediction ?? requestPrediction)(
        widget.station,
        widget.horizon,
        widget.row,
      );
      if (!mounted) return;
      setState(() {
        result = response;
        runCount += 1;
      });
      if (rerun) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Model run #$runCount complete · result updated'),
            backgroundColor: const Color(0xFF1B4B51),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (failure) {
      if (!mounted) return;
      if (rerun) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Model run failed: $failure'),
            backgroundColor: const Color(0xFF5A382D),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        setState(() => error = failure.toString());
      }
    } finally {
      if (mounted) setState(() => running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inputs = widget.row['inputs'] as Map<String, dynamic>;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ink,
        title: Text('Test row #${widget.number}'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
          children: [
            const SectionLabel('CAMS-BD · HELD-OUT TEST DATASET'),
            const SizedBox(height: 8),
            Text(
              '${widget.station} · ${widget.horizon}h forecast',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 7),
            Text(
              'Input time ${widget.row['observed_at']}\nTarget time ${widget.row['target_at']}',
              style: const TextStyle(color: muted, height: 1.5),
            ),
            const SizedBox(height: 20),
            if (!running && result == null && error == null) readyCard(),
            if (running && result == null) runningCard(),
            if (error != null)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.cloud_off_rounded, color: gold, size: 29),
                    const SizedBox(height: 10),
                    const Text(
                      'Prediction could not run',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      error!,
                      style: const TextStyle(color: muted, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: runModel,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Try model again'),
                      style: FilledButton.styleFrom(
                        backgroundColor: mint,
                        foregroundColor: ink,
                      ),
                    ),
                  ],
                ),
              ),
            if (result != null) ...resultContent(result!),
            const SizedBox(height: 22),
            const SectionLabel('INPUT MEASUREMENTS'),
            const SizedBox(height: 7),
            const Text(
              'Selected measurements from this preprocessed test row.',
              style: TextStyle(color: muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                children: [
                  for (final entry in inputs.entries) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.key,
                            style: const TextStyle(color: muted),
                          ),
                        ),
                        Text(
                          formatNumber(entry.value),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    if (entry.key != inputs.keys.last) ...[
                      const SizedBox(height: 11),
                      Container(height: 1, color: line),
                      const SizedBox(height: 11),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 17),
            const Text(
              'The actual value is the recorded held-out test target, not a current sensor reading.',
              style: TextStyle(color: muted, fontSize: 12, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget readyCard() => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1B4351), Color(0xFF122B3D), Color(0xFF14283B)],
      ),
      border: Border.all(color: mint.withValues(alpha: 0.36)),
      borderRadius: BorderRadius.circular(24),
      boxShadow: [
        BoxShadow(
          color: mint.withValues(alpha: 0.08),
          blurRadius: 28,
          offset: const Offset(0, 10),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: mint.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(15),
          ),
          child: const Icon(Icons.auto_graph_rounded, color: mint, size: 28),
        ),
        const SizedBox(height: 20),
        const Text(
          'Ready to predict',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text(
          'Run the trained model on this row to reveal the PM2.5 forecast and compare it with the recorded result.',
          style: TextStyle(color: muted, height: 1.5),
        ),
        const SizedBox(height: 22),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton.icon(
            onPressed: runModel,
            icon: const Icon(Icons.play_arrow_rounded, size: 25),
            label: const Text(
              'Run model',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: mint,
              foregroundColor: ink,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget runningCard() => Container(
    padding: const EdgeInsets.all(23),
    decoration: BoxDecoration(
      color: const Color(0xFF163543),
      border: Border.all(color: mint.withValues(alpha: 0.5)),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            SizedBox(
              width: 29,
              height: 29,
              child: CircularProgressIndicator(strokeWidth: 3, color: mint),
            ),
            SizedBox(width: 15),
            Expanded(
              child: Text(
                'Running the trained model…',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'Calculating a prediction from this row’s prepared measurements.',
          style: TextStyle(color: muted, height: 1.5),
        ),
        const SizedBox(height: 20),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: const LinearProgressIndicator(
            minHeight: 5,
            color: mint,
            backgroundColor: line,
          ),
        ),
      ],
    ),
  );

  List<Widget> resultContent(Map<String, dynamic> output) {
    final predicted = (output['predicted'] as num).toDouble();
    final actual = (output['actual'] as num).toDouble();
    final lower = (output['lower'] as num).toDouble();
    final upper = (output['upper'] as num).toDouble();
    final errorValue = (predicted - actual).abs();
    final covered = actual >= lower && actual <= upper;
    final scale = math.max(1.0, math.max(predicted, actual) * 1.08);
    final difference = predicted - actual;
    return [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: panel,
          border: Border.all(color: mint.withValues(alpha: 0.38)),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: mint.withValues(alpha: 0.06),
              blurRadius: 25,
              offset: const Offset(0, 9),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: mint.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.check_circle_rounded, color: mint, size: 16),
                  const SizedBox(width: 7),
                  Text(
                    output['source'] == 'on_device_model_inference'
                        ? runCount == 1
                              ? 'MODEL RUN COMPLETE'
                              : 'MODEL RUN #$runCount COMPLETE'
                        : 'API RUN COMPLETE',
                    style: const TextStyle(
                      color: mint,
                      fontSize: 10,
                      letterSpacing: 1,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 17),
            const Text(
              'PM2.5 comparison',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            const Text(
              'Fresh model output vs recorded test value',
              style: TextStyle(color: muted, fontSize: 12),
            ),
            const SizedBox(height: 19),
            Row(
              children: [
                Expanded(
                  child: resultValue(
                    'PREDICTED',
                    predicted,
                    mint,
                    const Color(0xFF1B4B51),
                    Icons.auto_graph_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: resultValue(
                    'ACTUAL',
                    actual,
                    gold,
                    const Color(0xFF4B382C),
                    Icons.science_outlined,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Prediction',
                  style: TextStyle(
                    color: mint,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  predicted.toStringAsFixed(1),
                  style: const TextStyle(
                    color: mint,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            LinearProgressIndicator(
              value: (predicted / scale).clamp(0, 1),
              minHeight: 9,
              backgroundColor: line,
              color: mint,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Actual',
                  style: TextStyle(
                    color: gold,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  actual.toStringAsFixed(1),
                  style: const TextStyle(
                    color: gold,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            LinearProgressIndicator(
              value: (actual / scale).clamp(0, 1),
              minHeight: 9,
              backgroundColor: line,
              color: gold,
              borderRadius: BorderRadius.circular(8),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('RESULT INSIGHTS'),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionLabel('ABSOLUTE ERROR'),
                      const SizedBox(height: 7),
                      Text(
                        errorValue.toStringAsFixed(1),
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'µg/m³',
                        style: TextStyle(color: muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionLabel('ACTUAL IN RANGE'),
                      const SizedBox(height: 7),
                      Text(
                        covered ? 'Yes' : 'No',
                        style: TextStyle(
                          color: covered ? mint : gold,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 17),
            Container(height: 1, color: line),
            const SizedBox(height: 15),
            Text(
              difference >= 0
                  ? 'Prediction is ${difference.abs().toStringAsFixed(1)} µg/m³ above actual'
                  : 'Prediction is ${difference.abs().toStringAsFixed(1)} µg/m³ below actual',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Prediction interval: ${lower.toStringAsFixed(1)}–${upper.toStringAsFixed(1)} µg/m³',
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 8),
            Text(
              'Model: ${output['model']} · ${output['inference_ms'] == 0 ? '<1' : output['inference_ms']} ms',
              style: const TextStyle(color: muted, fontSize: 12),
            ),
          ],
        ),
      ),
      const SizedBox(height: 13),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: panel,
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('MODEL EVALUATION'),
            const SizedBox(height: 7),
            Text(
              'Held-out test set · ${widget.horizon}h forecast · all stations',
              style: const TextStyle(color: muted, fontSize: 12),
            ),
            const SizedBox(height: 17),
            Row(
              children: [
                Expanded(
                  child: evaluationValue(
                    'R²',
                    (widget.model['r2'] as num).toStringAsFixed(2),
                    'score',
                    mint,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: evaluationValue(
                    'MAE',
                    (widget.model['mae'] as num).toStringAsFixed(1),
                    'µg/m³',
                    gold,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: evaluationValue(
                    'RMSE',
                    (widget.model['rmse'] as num).toStringAsFixed(1),
                    'µg/m³',
                    const Color(0xFF9FC5FF),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 13),
            const Text(
              'These scores summarize the selected model across the test dataset. The absolute error above is for this row.',
              style: TextStyle(color: muted, fontSize: 11, height: 1.4),
            ),
          ],
        ),
      ),
      const SizedBox(height: 13),
      SizedBox(
        width: double.infinity,
        height: 52,
        child: OutlinedButton.icon(
          onPressed: running ? null : runModel,
          icon: running
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: mint),
                )
              : const Icon(Icons.refresh_rounded),
          label: Text(
            running ? 'Running model again…' : 'Run model again',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: mint,
            side: BorderSide(color: mint.withValues(alpha: 0.5)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
          ),
        ),
      ),
      const SizedBox(height: 9),
      const Center(
        child: Text(
          'Same test row + same model = same prediction',
          style: TextStyle(color: muted, fontSize: 11),
        ),
      ),
    ];
  }

  Widget evaluationValue(
    String label,
    String value,
    String unit,
    Color accent,
  ) => Container(
    padding: const EdgeInsets.fromLTRB(10, 12, 8, 11),
    decoration: BoxDecoration(
      color: accent.withValues(alpha: 0.08),
      border: Border.all(color: accent.withValues(alpha: 0.20)),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: accent,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 7),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
          ),
        ),
        Text(unit, style: const TextStyle(color: muted, fontSize: 10)),
      ],
    ),
  );

  Widget resultValue(
    String label,
    double value,
    Color accent,
    Color background,
    IconData icon,
  ) => Container(
    padding: const EdgeInsets.fromLTRB(13, 13, 13, 15),
    decoration: BoxDecoration(
      color: background,
      border: Border.all(color: accent.withValues(alpha: 0.28)),
      borderRadius: BorderRadius.circular(17),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: accent, size: 20),
        const SizedBox(height: 13),
        Text(
          label,
          style: TextStyle(
            color: accent,
            fontSize: 10,
            letterSpacing: 1.1,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value.toStringAsFixed(1),
            style: TextStyle(
              color: accent,
              fontSize: 32,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const Text('µg/m³', style: TextStyle(color: muted, fontSize: 11)),
      ],
    ),
  );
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
