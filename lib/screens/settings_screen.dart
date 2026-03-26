import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/fuel_type.dart';
import '../models/card_discount.dart';
import '../models/gas_station.dart';
import '../models/user_settings.dart';
import '../providers/settings_provider.dart';
import '../widgets/discount_editor.dart';

final _won = NumberFormat('#,###', 'ko_KR');

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: Consumer<SettingsProvider>(
        builder: (context, provider, _) {
          final s = provider.settings;
          return ListView(
            children: [
              // ── 차량 정보 ──────────────────────────
              _SectionHeader('차량 정보'),

              // 연비
              ListTile(
                leading: const Icon(Icons.speed),
                title: const Text('연비'),
                subtitle: Text('${s.fuelEfficiency} km/L'),
                trailing: const Icon(Icons.edit),
                onTap: () => _editFuelEfficiency(context, provider),
              ),

              // 선호 연료
              ListTile(
                leading: const Icon(Icons.local_gas_station),
                title: const Text('선호 연료 종류'),
                subtitle: Text(s.preferredFuel.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editFuelType(context, provider),
              ),

              // ── 주유 계획 ──────────────────────────
              _SectionHeader('주유 계획'),

              // 주유 방식
              SwitchListTile(
                secondary: const Icon(Icons.opacity),
                title: const Text('리터로 입력'),
                subtitle: Text(s.fillByLiters ? '리터(L)로 주유량 설정' : '금액(원)으로 주유량 설정'),
                value: s.fillByLiters,
                onChanged: (v) => provider.updatePlannedAmount(fillByLiters: v),
              ),

              // 주유량/금액
              if (s.fillByLiters)
                ListTile(
                  leading: const Icon(Icons.water_drop),
                  title: const Text('주유 예정량'),
                  subtitle: Text('${s.plannedLiters.toStringAsFixed(1)} L'),
                  trailing: const Icon(Icons.edit),
                  onTap: () => _editPlannedLiters(context, provider),
                )
              else
                ListTile(
                  leading: const Icon(Icons.payments),
                  title: const Text('주유 예정 금액'),
                  subtitle: Text('${_won.format(s.plannedAmountWon)}원'),
                  trailing: const Icon(Icons.edit),
                  onTap: () => _editPlannedAmount(context, provider),
                ),

              // ── 네비게이션 ──────────────────────────
              _SectionHeader('네비게이션'),

              ListTile(
                leading: const Icon(Icons.navigation),
                title: const Text('선호 네비 앱'),
                subtitle: Text(s.preferredNavi.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editNaviApp(context, provider),
              ),

              // ── 카드 할인 ──────────────────────────
              _SectionHeader('카드 할인'),

              if (s.discounts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    '등록된 카드 할인이 없습니다.\n아래 버튼을 눌러 할인 카드를 추가하세요.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),

              ...s.discounts.map((d) => _DiscountTile(
                    discount: d,
                    onEdit: () => _editDiscount(context, provider, d),
                    onDelete: () => provider.removeDiscount(d.id),
                  )),

              ListTile(
                leading: const Icon(Icons.add_card, color: Colors.green),
                title: const Text(
                  '카드 할인 추가',
                  style: TextStyle(color: Colors.green),
                ),
                onTap: () => _addDiscount(context, provider),
              ),

              const SizedBox(height: 24),
            ],
          );
        },
      ),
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
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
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
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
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
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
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
      discountDesc += ' (월 ${_won.format(discount.monthlyLimitWon)}원 한도)';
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
