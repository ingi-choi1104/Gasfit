import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../providers/station_provider.dart';
import '../providers/settings_provider.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';
import '../widgets/station_list_tile.dart';
import '../widgets/banner_ad_widget.dart';
import '../screens/station_detail_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/route_screen.dart';
import '../screens/favorites_screen.dart';
import '../models/gas_station.dart';
import '../utils/calculator.dart';

final _won = NumberFormat('#,###', 'ko_KR');
final _dec = NumberFormat('#,###.##', 'ko_KR');

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _showMap = false;
  bool _searching = false;
  bool _initialLoadDone = false;
  SettingsProvider? _settingsProv;
  StreamSubscription<Position>? _positionSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _settingsProv = context.read<SettingsProvider>();
      _settingsProv!.addListener(_onSettingsChanged);
      await _initialSearch();
      // 초기 검색 완료 후 위치 스트림 구독 시작
      _positionSub = LocationService.positionStream().listen(_onPositionUpdate);
    });
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _settingsProv?.removeListener(_onSettingsChanged);
    super.dispose();
  }

  /// 위치 업데이트 수신 시 500m 이상이면 자동 재검색
  void _onPositionUpdate(Position pos) {
    if (!mounted) return;
    final stationProv = context.read<StationProvider>();
    if (stationProv.needsRefetch(pos)) {
      stationProv.updateCurrentPosition(pos);
      _doSearch();
    }
  }

  /// 설정이 바뀔 때마다 자동 재계산 (API는 캐시 조건에 따라 결정)
  void _onSettingsChanged() {
    if (!_initialLoadDone) return;
    _doSearch();
  }

  Future<void> _initialSearch() async {
    final settingsProv = context.read<SettingsProvider>();
    final stationProv = context.read<StationProvider>();
    if (!settingsProv.loaded) await settingsProv.load();
    await stationProv.refreshLocation();
    await _doSearch();
    _initialLoadDone = true;
  }

  Future<void> _doSearch() async {
    if (_searching) return;
    setState(() => _searching = true);

    final stationProv = context.read<StationProvider>();
    final settingsProv = context.read<SettingsProvider>();

    await stationProv.searchNearby(settingsProv.settings);

    if (mounted) setState(() => _searching = false);
  }

  Future<void> _editBrandFilter() async {
    final settingsProv = context.read<SettingsProvider>();
    final current = Set<String>.from(settingsProv.settings.selectedBrands);

    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final allCodes = brandNames.keys.toList();
          final allSelected = current.isEmpty;
          return AlertDialog(
            title: const Text('브랜드 필터'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CheckboxListTile(
                    title: const Text('전체'),
                    value: allSelected,
                    onChanged: (_) {
                      setDlgState(() => current.clear());
                    },
                    dense: true,
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: allCodes.length,
                      itemBuilder: (_, i) {
                        final code = allCodes[i];
                        final name = brandNames[code]!;
                        final selected = current.contains(code);
                        return CheckboxListTile(
                          title: Text(name, style: const TextStyle(fontSize: 14)),
                          value: selected,
                          onChanged: (v) {
                            setDlgState(() {
                              if (v == true) {
                                current.add(code);
                              } else {
                                current.remove(code);
                              }
                            });
                          },
                          dense: true,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, Set<String>.from(current)),
                child: const Text('적용'),
              ),
            ],
          );
        },
      ),
    );

    if (result == null || !mounted) return;
    await settingsProv.updateSelectedBrands(result);
  }

  Future<void> _editPlannedAmount() async {
    final settingsProv = context.read<SettingsProvider>();
    final s = settingsProv.settings;

    // 다이얼로그 내부 상태를 위한 변수
    bool byLiters = s.fillByLiters;
    final ctrl = TextEditingController(
      text: byLiters
          ? s.plannedLiters.toStringAsFixed(1)
          : s.plannedAmountWon.toStringAsFixed(0),
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('주유량 설정'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 리터 / 금액 토글
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('리터(L)')),
                  ButtonSegment(value: false, label: Text('금액(원)')),
                ],
                selected: {byLiters},
                onSelectionChanged: (v) {
                  setDlgState(() {
                    byLiters = v.first;
                    ctrl.text = byLiters
                        ? s.plannedLiters.toStringAsFixed(1)
                        : s.plannedAmountWon.toStringAsFixed(0);
                  });
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: byLiters
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.number,
                inputFormatters: byLiters
                    ? []
                    : [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  suffixText: byLiters ? 'L' : '원',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    final v = double.tryParse(ctrl.text);
    if (v == null || v <= 0) return;

    await settingsProv.updatePlannedAmount(
      fillByLiters: byLiters,
      liters: byLiters ? v : null,
      amountWon: byLiters ? null : v,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<StationProvider, SettingsProvider>(
      builder: (context, stationProv, settingsProv, _) {
        final state = stationProv.nearbyState;
        final results = stationProv.nearbyResults;
        final s = settingsProv.settings;

        return Scaffold(
          appBar: AppBar(
            title: const Text('주유핏'),
            actions: [
              // 지도/리스트 전환
              IconButton(
                icon: Icon(_showMap ? Icons.list : Icons.map),
                onPressed: () => setState(() => _showMap = !_showMap),
                tooltip: _showMap ? '목록 보기' : '지도 보기',
              ),
              // 즐겨찾기
              IconButton(
                icon: const Icon(Icons.star),
                tooltip: '즐겨찾기',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const FavoritesScreen()),
                ),
              ),
              // 설정
              IconButton(
                icon: const Icon(Icons.settings),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
            children: [
              // 상단 옵션 바
              _OptionsBar(
                fuelLabel: s.preferredFuel.label,
                plannedDesc: s.fillByLiters
                    ? '${s.plannedLiters.toStringAsFixed(0)}L'
                    : '${_won.format(s.plannedAmountWon)}원',
                sortMode: stationProv.nearbySortMode,
                onSortChanged: stationProv.setNearbySortMode,
                onSearch: _doSearch,
                onPlannedTap: _editPlannedAmount,
                onBrandFilterTap: _editBrandFilter,
                selectedBrands: s.selectedBrands,
                isLoading: state == LoadState.loading,
              ),

              // 결과 요약 배너
              if (results.isNotEmpty)
                _SummaryBanner(results: results, settings: s),

              // 본문
              Expanded(
                child: _buildBody(context, stationProv, state, results),
              ),

              // 경로 탐색 버튼
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const RouteScreen()),
                    ),
                    icon: const Icon(Icons.route),
                    label: const Text('경로 탐색'),
                  ),
                ),
              ),

              // 배너 광고
              const BannerAdWidget(),
            ],
          ),
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, StationProvider prov,
      LoadState state, List<OptimizationResult> results) {
    if (state == LoadState.loading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('주유소 정보를 불러오는 중...'),
          ],
        ),
      );
    }

    if (state == LoadState.error) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                prov.nearbyError ?? '오류가 발생했습니다.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _doSearch,
                icon: const Icon(Icons.refresh),
                label: const Text('다시 시도'),
              ),
            ],
          ),
        ),
      );
    }

    if (results.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off, size: 64, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              '반경 5km 내 주유소가 없습니다.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }

    if (_showMap && prov.currentPosition != null) {
      return _MapWithList(
        results: results,
        currentLat: prov.currentPosition!.latitude,
        currentLng: prov.currentPosition!.longitude,
        onStationTap: (r) => _openDetail(context, r),
        onMapCreated: null,
      );
    }

    return RefreshIndicator(
      onRefresh: _doSearch,
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        itemCount: results.length,
        itemBuilder: (_, i) => StationListTile(
          result: results[i],
          rank: i + 1,
          onTap: () => _openDetail(context, results[i]),
        ),
      ),
    );
  }

  void _openDetail(BuildContext context, OptimizationResult r) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => StationDetailScreen(result: r)),
    );
  }
}

class _OptionsBar extends StatelessWidget {
  final String fuelLabel;
  final String plannedDesc;
  final NearbySortMode sortMode;
  final ValueChanged<NearbySortMode> onSortChanged;
  final VoidCallback onSearch;
  final VoidCallback onPlannedTap;
  final VoidCallback onBrandFilterTap;
  final Set<String> selectedBrands;
  final bool isLoading;

  const _OptionsBar({
    required this.fuelLabel,
    required this.plannedDesc,
    required this.sortMode,
    required this.onSortChanged,
    required this.onSearch,
    required this.onPlannedTap,
    required this.onBrandFilterTap,
    required this.selectedBrands,
    required this.isLoading,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      child: Row(
        children: [
          // 정렬 모드 토글
          SegmentedButton<NearbySortMode>(
            segments: const [
              ButtonSegment(
                value: NearbySortMode.optimal,
                label: Text('최적화', style: TextStyle(fontSize: 11)),
              ),
              ButtonSegment(
                value: NearbySortMode.lowestPrice,
                label: Text('최저가', style: TextStyle(fontSize: 11)),
              ),
            ],
            selected: {sortMode},
            onSelectionChanged: (v) => onSortChanged(v.first),
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          const SizedBox(width: 8),
          // 브랜드 필터
          ActionChip(
            avatar: Icon(
              Icons.filter_list,
              size: 16,
              color: selectedBrands.isNotEmpty ? Colors.blue : null,
            ),
            label: Text(
              selectedBrands.isEmpty
                  ? '전체'
                  : selectedBrands.length == 1
                      ? brandNames[selectedBrands.first] ?? selectedBrands.first
                      : '${selectedBrands.length}개',
              style: TextStyle(
                fontSize: 12,
                color: selectedBrands.isNotEmpty ? Colors.blue : null,
              ),
            ),
            visualDensity: VisualDensity.compact,
            onPressed: onBrandFilterTap,
          ),
          const SizedBox(width: 4),
          // 연료 + 주유량 (탭하면 수정)
          Flexible(
            child: ActionChip(
              avatar: const Icon(Icons.local_gas_station, size: 16),
              label: Text(
                '$fuelLabel · $plannedDesc',
                style: const TextStyle(fontSize: 12),
                overflow: TextOverflow.ellipsis,
              ),
              visualDensity: VisualDensity.compact,
              onPressed: onPlannedTap,
            ),
          ),
          const SizedBox(width: 4),
          // 새로고침
          IconButton(
            icon: isLoading
                ? const SizedBox(
                    width: 18, height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed: isLoading ? null : onSearch,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _SummaryBanner extends StatelessWidget {
  final List<OptimizationResult> results;
  final dynamic settings;

  const _SummaryBanner({required this.results, required this.settings});

  @override
  Widget build(BuildContext context) {
    final best = results.first;
    final amountMode = best.isAmountMode;

    final badgeText = amountMode
        ? (best.extraLiters != null && best.extraLiters! > 0.01
            ? '최대 +${_dec.format(best.extraLiters!)}L 더'
            : null)
        : (best.savingsWon != null && best.savingsWon! > 0
            ? '최대 ${_won.format(best.savingsWon!)}원 절약'
            : null);

    final subText = amountMode
        ? '${_dec.format(best.liters)}L 주유 가능 · 총 ${results.length}개 발견'
        : '총 비용 ${_won.format(best.totalCostWon)}원 · 총 ${results.length}개 발견';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: AppTheme.bestValue.withValues(alpha: 0.1),
      child: Row(
        children: [
          const Icon(Icons.emoji_events, color: AppTheme.bestValue, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '최적: ${best.station.name}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                Text(
                  subText,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
          if (badgeText != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.saving,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                badgeText,
                style: const TextStyle(
                    color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}

class _MapWithList extends StatelessWidget {
  final List<OptimizationResult> results;
  final double currentLat;
  final double currentLng;
  final Function(OptimizationResult) onStationTap;
  final VoidCallback? onMapCreated;

  const _MapWithList({
    required this.results,
    required this.currentLat,
    required this.currentLng,
    required this.onStationTap,
    this.onMapCreated,
  });

  @override
  Widget build(BuildContext context) {
    final markers = results.asMap().entries.map((e) {
      final r = e.value;
      final s = r.station;
      Color pinColor;
      if (e.key == 0) {
        pinColor = Colors.green;
      } else if (e.key <= 2) {
        pinColor = Colors.orange;
      } else {
        pinColor = Colors.red;
      }
      return Marker(
        point: LatLng(s.latitude, s.longitude),
        width: 44,
        height: 56,
        child: GestureDetector(
          onTap: () => onStationTap(r),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: pinColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${e.key + 1}위',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
              Icon(Icons.location_pin, color: pinColor, size: 28),
            ],
          ),
        ),
      );
    }).toList();

    return FlutterMap(
      options: MapOptions(
        initialCenter: LatLng(currentLat, currentLng),
        initialZoom: 13,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.gasfit.app',
        ),
        MarkerLayer(markers: markers),
        // 현재 위치 마커
        MarkerLayer(markers: [
          Marker(
            point: LatLng(currentLat, currentLng),
            width: 20,
            height: 20,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.blue,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ]),
        const SimpleAttributionWidget(
          source: Text('© OpenStreetMap contributors'),
        ),
      ],
    );
  }
}
