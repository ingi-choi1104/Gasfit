import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/card_discount.dart';

class DiscountEditorSheet extends StatefulWidget {
  final CardDiscount? existing; // null이면 새로 추가
  final String newId;

  const DiscountEditorSheet({super.key, this.existing, required this.newId});

  @override
  State<DiscountEditorSheet> createState() => _DiscountEditorSheetState();
}

class _DiscountEditorSheetState extends State<DiscountEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _cardNameCtrl;
  late TextEditingController _perLiterCtrl;
  late TextEditingController _percentCtrl;
  late TextEditingController _monthlyLimitCtrl;
  late TextEditingController _minAmountCtrl;

  String _stationBrand = 'ALL';
  bool _usePerLiter = true; // true = 리터당 할인, false = 퍼센트 할인

  @override
  void initState() {
    super.initState();
    final d = widget.existing;
    _cardNameCtrl = TextEditingController(text: d?.cardName ?? '');
    _perLiterCtrl = TextEditingController(
        text: d?.perLiterDiscount?.toStringAsFixed(0) ?? '');
    _percentCtrl = TextEditingController(
        text: d?.percentDiscount?.toStringAsFixed(1) ?? '');
    _monthlyLimitCtrl = TextEditingController(
        text: d?.monthlyLimitWon?.toStringAsFixed(0) ?? '');
    _minAmountCtrl = TextEditingController(
        text: d?.minFuelAmountWon?.toStringAsFixed(0) ?? '');
    _stationBrand = d?.stationBrand ?? 'ALL';
    _usePerLiter = d?.perLiterDiscount != null || d?.percentDiscount == null;
  }

  @override
  void dispose() {
    _cardNameCtrl.dispose();
    _perLiterCtrl.dispose();
    _percentCtrl.dispose();
    _monthlyLimitCtrl.dispose();
    _minAmountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: mq.viewInsets.bottom + mq.padding.bottom + 16,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.existing == null ? '카드 할인 추가' : '카드 할인 수정',
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),

              // 카드 이름
              TextFormField(
                controller: _cardNameCtrl,
                decoration: const InputDecoration(
                  labelText: '카드 이름',
                  hintText: '예: 신한카드 Deep Dream',
                  prefixIcon: Icon(Icons.credit_card),
                ),
                validator: (v) =>
                    (v == null || v.isEmpty) ? '카드 이름을 입력하세요' : null,
              ),
              const SizedBox(height: 12),

              // 적용 주유소 브랜드
              DropdownButtonFormField<String>(
                initialValue: _stationBrand,
                decoration: const InputDecoration(
                  labelText: '적용 주유소',
                  prefixIcon: Icon(Icons.local_gas_station),
                ),
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('전체 주유소')),
                  DropdownMenuItem(value: 'SKE', child: Text('SK에너지')),
                  DropdownMenuItem(value: 'GSC', child: Text('GS칼텍스')),
                  DropdownMenuItem(value: 'HDO', child: Text('현대오일뱅크')),
                  DropdownMenuItem(value: 'SOL', child: Text('S-OIL')),
                  DropdownMenuItem(value: 'NHO', child: Text('농협')),
                  DropdownMenuItem(value: 'ALT', child: Text('알뜰주유소')),
                ],
                onChanged: (v) => setState(() => _stationBrand = v!),
              ),
              const SizedBox(height: 12),

              // 할인 방식 선택
              const Text('할인 방식', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('리터당 할인 (원/L)')),
                  ButtonSegment(value: false, label: Text('퍼센트 할인 (%)')),
                ],
                selected: {_usePerLiter},
                onSelectionChanged: (s) =>
                    setState(() => _usePerLiter = s.first),
              ),
              const SizedBox(height: 12),

              // 할인 금액
              if (_usePerLiter)
                TextFormField(
                  controller: _perLiterCtrl,
                  decoration: const InputDecoration(
                    labelText: '리터당 할인 금액',
                    suffixText: '원/L',
                    hintText: '예: 60',
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (v) {
                    if (!_usePerLiter) return null;
                    if (v == null || v.isEmpty) return '할인 금액을 입력하세요';
                    return null;
                  },
                )
              else
                TextFormField(
                  controller: _percentCtrl,
                  decoration: const InputDecoration(
                    labelText: '퍼센트 할인',
                    suffixText: '%',
                    hintText: '예: 3.5',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    if (_usePerLiter) return null;
                    if (v == null || v.isEmpty) return '할인율을 입력하세요';
                    return null;
                  },
                ),
              const SizedBox(height: 12),

              // 월 한도
              TextFormField(
                controller: _monthlyLimitCtrl,
                decoration: const InputDecoration(
                  labelText: '월 최대 할인 한도 (선택)',
                  suffixText: '원',
                  hintText: '예: 6000 (한도 없으면 비워두세요)',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              const SizedBox(height: 12),

              // 최소 주유 금액
              TextFormField(
                controller: _minAmountCtrl,
                decoration: const InputDecoration(
                  labelText: '최소 주유 금액 조건 (선택)',
                  suffixText: '원',
                  hintText: '예: 30000 (조건 없으면 비워두세요)',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              const SizedBox(height: 20),

              // 저장 버튼
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _submit,
                  child: const Text('저장'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

    final discount = CardDiscount(
      id: widget.existing?.id ?? widget.newId,
      cardName: _cardNameCtrl.text.trim(),
      stationBrand: _stationBrand,
      perLiterDiscount:
          _usePerLiter ? double.tryParse(_perLiterCtrl.text) : null,
      percentDiscount:
          _usePerLiter ? null : double.tryParse(_percentCtrl.text),
      monthlyLimitWon: _monthlyLimitCtrl.text.isEmpty
          ? null
          : double.tryParse(_monthlyLimitCtrl.text),
      minFuelAmountWon: _minAmountCtrl.text.isEmpty
          ? null
          : double.tryParse(_minAmountCtrl.text),
    );

    Navigator.of(context).pop(discount);
  }
}
