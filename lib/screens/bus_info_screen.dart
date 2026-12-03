import '../widgets/ios_controls.dart';
import 'package:flutter/cupertino.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/bus_service.dart';
import '../services/weather_location.dart';

class BusInfoScreen extends StatefulWidget {
  const BusInfoScreen({super.key, this.service, this.locate});
  final BusService? service;
  final Future<(double, double)> Function()? locate;
  @override
  State<BusInfoScreen> createState() => _BusInfoScreenState();
}

class _BusInfoScreenState extends State<BusInfoScreen> {
  late final service = widget.service ?? BusService();
  BusInfo? stops, arrivals;
  Map<String, dynamic>? selected;
  bool busy = false;
  String? error;
  Future<void> nearby() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      stops = null;
      arrivals = null;
      selected = null;
    });
    try {
      (double, double) point;
      try {
        point = await (widget.locate ?? weatherLocation)();
      } catch (_) {
        if (mounted) setState(() => error = '위치를 확인하지 못했어요. 위치 권한을 확인해 주세요.');
        return;
      }
      final data = await service.nearby(point.$1, point.$2);
      if (mounted) setState(() => stops = data);
    } on BusFailure catch (e) {
      if (mounted) setState(() => error = '${e.message} [${e.code}]');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load(Map<String, dynamic> stop) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      selected = stop;
      arrivals = null;
    });
    try {
      final data = await service.arrivals(
          stop['cityCode'] as String, stop['nodeId'] as String);
      if (mounted) setState(() => arrivals = data);
    } on BusFailure catch (e) {
      if (mounted) setState(() => error = '${e.message} [${e.code}]');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    if (widget.service == null) service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: const CupertinoNavigationBar(
            transitionBetweenRoutes: false, middle: Text('주변 버스 정보')),
        child: DefaultTextStyle(
            style: CupertinoTheme.of(context).textTheme.textStyle,
            child: SafeArea(
                child: ListView(padding: const EdgeInsets.all(20), children: [
              const Text('출근 전·퇴근 후에도 이용할 수 있어요.',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              const Text(
                  '버튼을 누르면 현재 위치를 요청해 주변 정류장을 조회합니다. 조회에 필요한 좌표는 서버와 공공 API에 전송되며 앱에는 저장하지 않습니다. 지역별 제공 범위와 실제 도착 시각은 다를 수 있어요.'),
              const SizedBox(height: 16),
              CupertinoButton.filled(
                  onPressed: busy ? null : nearby,
                  child: const Text('내 주변 정류장 찾기')),
              if (busy)
                const Padding(
                    padding: EdgeInsets.all(16),
                    child: CupertinoActivityIndicator()),
              if (error != null)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(error!)),
              if (stops != null && stops!.items.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('제공 범위 내 주변 정류장이 없습니다. 지역 미지원일 수도 있습니다.')),
              if (stops != null) ...[
                const SizedBox(height: 16),
                const Text('정류장을 선택해 주세요'),
                for (final stop in stops!.items)
                  CupertinoButton(
                      onPressed: busy ? null : () => load(stop),
                      child: Row(children: [
                        Expanded(
                            child: Text('${stop['name']} · ${stop['number']}')),
                        const AppSymbol(CupertinoIcons.chevron_right, size: 16)
                      ])),
                if (stops!.truncated) const Text('정류장이 많아 일부만 표시합니다.'),
              ],
              if (selected != null) ...[
                const SizedBox(height: 20),
                Text('${selected!['name']} · 조회 당시 도착 예정',
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold)),
                CupertinoButton(
                    onPressed: busy ? null : () => load(selected!),
                    child: const Text('도착정보 새로고침')),
                if (arrivals != null) ...[
                  Text(
                      '${arrivals!.at.toLocal().toString().split('.').first} 조회 · 자동 갱신 아님',
                      style: const TextStyle(fontSize: 12)),
                  if (arrivals!.items.isEmpty)
                    const Padding(
                        padding: EdgeInsets.all(16),
                        child:
                            Text('현재 제공된 도착 예정 정보가 없습니다. 운행 종료를 뜻하지는 않습니다.')),
                  for (final item in arrivals!.items)
                    CupertinoListSection.insetGrouped(
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        children: [
                          CupertinoListTile(
                              title:
                                  Text('${item['route']}번 · ${item['type']}'),
                              subtitle: Text(item['stopsAway'] == null
                                  ? '남은 정류장 수 미제공'
                                  : '${item['stopsAway']}개 정류장 전'),
                              additionalInfo: Text(
                                  BusService.arrivalLabel(item['seconds']))),
                        ]),
                  if (arrivals!.truncated) const Text('도착 정보가 많아 일부만 표시합니다.'),
                ],
              ],
              const SizedBox(height: 24),
              CupertinoButton(
                  onPressed: () => launchUrl(
                      Uri.parse(
                          'https://www.data.go.kr/data/15098530/openapi.do'),
                      mode: LaunchMode.externalApplication),
                  child: const Text('출처 · 국토교통부 TAGO ↗')),
            ]))),
      );
}
