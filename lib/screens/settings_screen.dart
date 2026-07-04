import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';
import '../models/fuel_type.dart';
import '../models/card_discount.dart';
import '../models/gas_station.dart';
import '../models/user_settings.dart';
import '../providers/settings_provider.dart';
import '../widgets/discount_editor.dart';
import '../widgets/tutorial_skip_bar.dart';

final _won = NumberFormat('#,###', 'ko_KR');

const String _settingsTutorialKey = 'tutorial_settings_v1';
const int _settingsTotalSteps = 7;
const String _settingsTutorialPendingKey = 'tutorial_settings_pending';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // ─── 튜토리얼 ────────────────────────────────────────────
  final _tutorialStep = ValueNotifier<int>(1);
  final _fuelEfficiencyKey = GlobalKey();
  final _fuelTypeKey = GlobalKey();
  final _fuelPlanKey = GlobalKey();
  final _naviKey = GlobalKey();
  final _brandFilterKey = GlobalKey();
  final _cardSectionKey = GlobalKey();
  final _addCardKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 300));
      if (mounted) await _checkAndStartTutorial();
    });
  }

  @override
  void dispose() {
    _tutorialStep.dispose();
    super.dispose();
  }

  Future<void> _checkAndStartTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    final pending = prefs.getBool(_settingsTutorialPendingKey) ?? false;
    if (pending) {
      // 홈 튜토리얼에서 연결된 경우 → 무조건 시작, 플래그 제거
      await prefs.remove(_settingsTutorialPendingKey);
      if (mounted) _startTutorial();
    } else {
      // 최초 방문 시에만 자동 시작
      final shown = prefs.getBool(_settingsTutorialKey) ?? false;
      if (!shown && mounted) _startTutorial();
    }
  }

  void _startTutorial() {
    _tutorialStep.value = 1;
    ShowcaseView.get().startShowCase([
      _fuelEfficiencyKey,
      _fuelTypeKey,
      _fuelPlanKey,
      _naviKey,
      _brandFilterKey,
      _cardSectionKey,
      _addCardKey,
    ]);
  }

  Future<void> _onTutorialFinish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_settingsTutorialKey, true);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return ShowCaseWidget(
      onFinish: _onTutorialFinish,
      blurValue: 0,
      onStart: (index, key) {
        _tutorialStep.value = (index ?? 0) + 1;
      },
      globalFloatingActionWidget: (context) => FloatingActionWidget(
        left: 16,
        right: 16,
        bottom: bottomInset + 16,
        child: TutorialSkipBar(
          prefKey: _settingsTutorialKey,
          totalSteps: _settingsTotalSteps,
          currentStepNotifier: _tutorialStep,
        ),
      ),
      builder: (ctx) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('설정'),
            actions: [
              IconButton(
                icon: const Icon(Icons.help_outline),
                tooltip: '도움말',
                onPressed: _startTutorial,
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            minimum: EdgeInsets.only(bottom: bottomInset),
            child: Consumer<SettingsProvider>(
            builder: (context, provider, _) {
              final s = provider.settings;
              return ListView(
                children: [
                  // ── 차량 정보 ──────────────────────────
                  _SectionHeader('차량 정보'),
                  tutorialCard(
                    key: _fuelEfficiencyKey,
                    title: '연비 설정',
                    description: '내 차의 연비(km/L)를 입력하세요.\n연비가 정확할수록 주유소까지 이동하는\n실제 연료 비용을 정밀하게 계산해\n총 비용 순위가 더 정확해져요.',
                    child: ListTile(
                      leading: const Icon(Icons.speed),
                      title: const Text('연비'),
                      subtitle: Text('${s.fuelEfficiency} km/L'),
                      trailing: const Icon(Icons.edit),
                      onTap: () => _editFuelEfficiency(context, provider),
                    ),
                  ),
                  tutorialCard(
                    key: _fuelTypeKey,
                    title: '선호 연료 종류',
                    description: '내 차에 맞는 연료를 선택하세요.\n• 휘발유 / 고급휘발유\n• 경유 (디젤)\n• LPG\n선택한 연료의 가격으로만\n주유소를 비교해요.',
                    child: ListTile(
                      leading: const Icon(Icons.local_gas_station),
                      title: const Text('선호 연료 종류'),
                      subtitle: Text(s.preferredFuel.label),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _editFuelType(context, provider),
                    ),
                  ),

                  // ── 주유 계획 ──────────────────────────
                  _SectionHeader('주유 계획'),
                  tutorialCard(
                    key: _fuelPlanKey,
                    title: '주유 계획 설정',
                    description: '이번에 주유할 양을 설정하세요.\n\n리터(L)로 입력: 넣을 양을 직접 지정\n금액(원)으로 입력: 얼마어치 넣을지 지정\n\n이 값으로 이동 비용 포함\n총 비용을 계산해 순위를 매겨요.',
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SwitchListTile(
                          secondary: const Icon(Icons.opacity),
                          title: const Text('리터로 입력'),
                          subtitle: Text(s.fillByLiters
                              ? '리터(L)로 주유량 설정'
                              : '금액(원)으로 주유량 설정'),
                          value: s.fillByLiters,
                          onChanged: (v) =>
                              provider.updatePlannedAmount(fillByLiters: v),
                        ),
                        if (s.fillByLiters)
                          ListTile(
                            leading: const Icon(Icons.water_drop),
                            title: const Text('주유 예정량'),
                            subtitle:
                                Text('${s.plannedLiters.toStringAsFixed(1)} L'),
                            trailing: const Icon(Icons.edit),
                            onTap: () => _editPlannedLiters(context, provider),
                          )
                        else
                          ListTile(
                            leading: const Icon(Icons.payments),
                            title: const Text('주유 예정 금액'),
                            subtitle:
                                Text('${_won.format(s.plannedAmountWon)}원'),
                            trailing: const Icon(Icons.edit),
                            onTap: () => _editPlannedAmount(context, provider),
                          ),
                      ],
                    ),
                  ),

                  // ── 네비게이션 ──────────────────────────
                  _SectionHeader('네비게이션'),
                  tutorialCard(
                    key: _naviKey,
                    title: '선호 네비게이션 앱',
                    description: '카카오맵, 네이버지도, T맵, 구글지도 중\n자주 사용하는 앱을 선택하세요.\n주유소 상세 화면에서 [길 안내]를 누르면\n이 앱으로 바로 연결됩니다.',
                    child: ListTile(
                      leading: const Icon(Icons.navigation),
                      title: const Text('선호 네비 앱'),
                      subtitle: Text(s.preferredNavi.label),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _editNaviApp(context, provider),
                    ),
                  ),

                  // ── 주유소 필터 ──────────────────────────
                  _SectionHeader('주유소 필터'),
                  tutorialCard(
                    key: _brandFilterKey,
                    title: '브랜드 필터',
                    description: '특정 주유소 브랜드만 검색하거나\n제외하고 싶을 때 설정하세요.\n\n기본값은 전체 브랜드 검색.\n• GS칼텍스, SK에너지, 현대오일뱅크\n• S-OIL, 알뜰주유소 등 선택 가능',
                    child: ListTile(
                      leading: const Icon(Icons.filter_list),
                      title: const Text('브랜드 필터'),
                      subtitle: Text(
                        s.selectedBrands.isEmpty
                            ? '전체'
                            : s.selectedBrands.length == 1
                                ? brandNames[s.selectedBrands.first] ??
                                    s.selectedBrands.first
                                : s.selectedBrands
                                    .map((c) => brandNames[c] ?? c)
                                    .join(', '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _editBrandFilter(context, provider),
                    ),
                  ),

                  // ── 카드 할인 ──────────────────────────
                  tutorialCard(
                    key: _cardSectionKey,
                    title: '카드 할인 설정',
                    description: '주유 할인 카드를 등록하면\n실제 할인 후 가격을 기준으로\n주유소 순위를 계산해요.\n카드별 할인액/할인율과 월 한도를\n정확하게 설정할수록 더 정확해져요!',
                    child: _SectionHeader('카드 할인'),
                  ),
                  if (s.discounts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      child: Text(
                        '등록된 카드 할인이 없습니다.\n아래 버튼을 눌러 할인 카드를 추가하세요.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  ...s.discounts.map((d) => _DiscountTile(
                        discount: d,
                        onEdit: () =>
                            _editDiscount(context, provider, d),
                        onDelete: () => provider.removeDiscount(d.id),
                      )),
                  tutorialCard(
                    key: _addCardKey,
                    title: '카드 추가하기',
                    description: '[카드 할인 추가]를 눌러\n할인 카드를 등록하세요.\n• 카드 이름\n• 대상 브랜드 (전체 또는 특정 브랜드)\n• 리터당 할인액 또는 할인율(%)\n• 월 한도 금액 (선택)',
                    child: ListTile(
                      leading:
                          const Icon(Icons.add_card, color: Colors.green),
                      title: const Text(
                        '카드 할인 추가',
                        style: TextStyle(color: Colors.green),
                      ),
                      onTap: () => _addDiscount(context, provider),
                    ),
                  ),
                  const SizedBox(height: 100), // 하단 오버레이 여백
                ],
              );
            },
          ),
        ),
        );
      },
    );
  }

  Future<void> _editFuelEfficiency(
      BuildContext context, SettingsProvider provider) async {
    final ctrl = TextEditingController(
        text: provider.settings.fuelEfficiency.toStringAsFixed(1));
    final result = await showDialog<double>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('연비 설정'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            suffixText: 'km/L',
            hintText: '예: 12.5',
          ),
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소')),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(ctrl.text);
              if (v != null && v > 0) Navigator.pop(context, v);
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
    if (result != null) await provider.updateFuelEfficiency(result);
  }

  Future<void> _editFuelType(
      BuildContext context, SettingsProvider provider) async {
    final result = await showDialog<FuelType>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('연료 종류 선택'),
        children: FuelType.values
            .map((f) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, f),
                  child: Text(f.label),
                ))
            .toList(),
      ),
    );
    if (result != null) await provider.updatePreferredFuel(result);
  }

  Future<void> _editPlannedLiters(
      BuildContext context, SettingsProvider provider) async {
    final ctrl = TextEditingController(
        text: provider.settings.plannedLiters.toStringAsFixed(1));
    final result = await showDialog<double>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('주유 예정량'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(suffixText: 'L'),
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소')),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(ctrl.text);
              if (v != null && v > 0) Navigator.pop(context, v);
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
    if (result != null) await provider.updatePlannedAmount(liters: result);
  }

  Future<void> _editPlannedAmount(
      BuildContext context, SettingsProvider provider) async {
    final ctrl = TextEditingController(
        text: provider.settings.plannedAmountWon.toStringAsFixed(0));
    final result = await showDialog<double>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('주유 예정 금액'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(suffixText: '원'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofocus: true,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소')),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(ctrl.text);
              if (v != null && v > 0) Navigator.pop(context, v);
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
    if (result != null) await provider.updatePlannedAmount(amountWon: result);
  }

  Future<void> _editBrandFilter(
      BuildContext context, SettingsProvider provider) async {
    final current = Set<String>.from(provider.settings.selectedBrands);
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
                          title: Text(name,
                              style: const TextStyle(fontSize: 14)),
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
                  child: const Text('취소')),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(ctx, Set<String>.from(current)),
                child: const Text('적용'),
              ),
            ],
          );
        },
      ),
    );
    if (result == null) return;
    await provider.updateSelectedBrands(result);
  }

  Future<void> _editNaviApp(
      BuildContext context, SettingsProvider provider) async {
    final result = await showDialog<NaviApp>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('네비 앱 선택'),
        children: NaviApp.values
            .map((n) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, n),
                  child: Row(
                    children: [
                      Icon(
                        n == provider.settings.preferredNavi
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: n == provider.settings.preferredNavi
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Text(n.label),
                    ],
                  ),
                ))
            .toList(),
      ),
    );
    if (result != null) await provider.updatePreferredNavi(result);
  }

  Future<void> _addDiscount(
      BuildContext context, SettingsProvider provider) async {
    final newId = provider.generateId();
    final result = await showModalBottomSheet<CardDiscount>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DiscountEditorSheet(newId: newId),
    );
    if (result != null) await provider.addDiscount(result);
  }

  Future<void> _editDiscount(
      BuildContext context, SettingsProvider provider, CardDiscount d) async {
    final result = await showModalBottomSheet<CardDiscount>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DiscountEditorSheet(existing: d, newId: d.id),
    );
    if (result != null) await provider.updateDiscount(result);
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(
          title,
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      );
}

class _DiscountTile extends StatelessWidget {
  final CardDiscount discount;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _DiscountTile({
    required this.discount,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final brandName = discount.isAllBrands
        ? '전체 주유소'
        : (brandNames[discount.stationBrand] ?? discount.stationBrand);

    String discountDesc;
    if (discount.perLiterDiscount != null) {
      discountDesc = '${_won.format(discount.perLiterDiscount)}원/L 할인';
    } else {
      discountDesc = '${discount.percentDiscount}% 할인';
    }
    if (discount.monthlyLimitWon != null) {
      discountDesc +=
          ' (월 ${_won.format(discount.monthlyLimitWon)}원 한도)';
    }

    return ListTile(
      leading: const Icon(Icons.credit_card, color: Colors.purple),
      title: Text(discount.cardName),
      subtitle: Text('$brandName · $discountDesc'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(icon: const Icon(Icons.edit), onPressed: onEdit),
          IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
