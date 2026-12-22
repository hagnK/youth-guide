import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MaxLengthEnforcement;

import '../controllers/app_controller.dart';
import 'app_dropdown.dart';
import 'birth_date_field.dart';

class ProfileForm extends StatefulWidget {
  const ProfileForm({
    super.key,
    required this.appController,
    this.isEditing = false,
    this.onSaved,
    this.onBrowseAll,
  });

  final AppController appController;
  final bool isEditing;
  final VoidCallback? onSaved;
  final VoidCallback? onBrowseAll;

  @override
  State<ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<ProfileForm> {
  final _formKey = GlobalKey<FormState>();
  DateTime? _birthDate;
  late final TextEditingController _annualIncome;
  String? _provinceCode;
  String? _districtCode;
  ActivityStatus? _activityStatus;

  @override
  void initState() {
    super.initState();
    final profile = widget.isEditing ? widget.appController.profile : null;
    _birthDate = profile?.birthDate;
    _annualIncome = TextEditingController(
      text: profile?.annualIncomeManwon?.toString() ?? '',
    );
    // An older region not found in the official list keeps only its province.
    _provinceCode = profile?.provinceCode;
    _districtCode = profile?.hasRegion == true ? profile!.districtCode : null;
    _activityStatus = profile?.activityStatus;
  }

  @override
  void dispose() {
    _annualIncome.dispose();
    super.dispose();
  }

  /// A saved region that was not found in the official list.
  bool get _needsRegionAgain {
    final profile = widget.appController.profile;
    return widget.isEditing && profile != null && !profile.hasRegion;
  }

  Future<void> _save() async {
    if (widget.appController.isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final succeeded = await widget.appController.saveProfile(
      UserProfile.inDistrict(
        districtByCode(_districtCode)!,
        birthDate: _birthDate!,
        activityStatus: _activityStatus,
        annualIncomeManwon: _annualIncome.text.trim().isEmpty
            ? null
            : int.parse(_annualIncome.text.trim()),
      ),
    );
    if (mounted && succeeded) widget.onSaved?.call();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.appController,
    builder: (context, _) {
      final busy = widget.appController.isSaving;
      return Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _FieldLabel('생년월일'),
            const SizedBox(height: 10),
            BirthDateField(
              value: _birthDate,
              enabled: !busy,
              onChanged: (value) => setState(() => _birthDate = value),
            ),
            const SizedBox(height: 8),
            Text(
              _birthDate != null
                  ? '현재 만 ${UserProfile(birthDate: _birthDate, province: '', district: '').age}세 · 생일에 맞춰 자동 계산돼요.'
                  : widget.isEditing && widget.appController.profile != null
                  ? '기존에 저장한 만 ${widget.appController.profile!.age}세는 유지돼요. 수정하려면 생년월일을 선택해 주세요.'
                  : '생년월일을 선택하면 만 나이를 자동으로 계산해요.',
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF687386),
                height: 1.5,
              ),
            ),
            const SizedBox(height: 26),
            const _FieldLabel('거주 지역'),
            if (_needsRegionAgain) ...[
              const SizedBox(height: 10),
              _RegionNotice(
                previous: widget.appController.profile!.previousRegion,
              ),
            ],
            const SizedBox(height: 14),
            const _SubLabel('시·도'),
            const SizedBox(height: 8),
            AppDropdownField<String>(
              fieldKey: const ValueKey('profileProvince'),
              initialValue: _provinceCode,
              hint: const _Hint('시·도 선택'),
              items: [
                for (final province in provinces)
                  DropdownMenuItem(
                    value: province.code,
                    child: Text(province.name),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (value) {
                      if (_provinceCode == value) return;
                      setState(() {
                        _provinceCode = value;
                        _districtCode = null;
                      });
                    },
              validator: (value) => value == null ? '시·도를 선택해 주세요.' : null,
            ),
            const SizedBox(height: 16),
            const _SubLabel('시·군·구'),
            const SizedBox(height: 8),
            AppDropdownField<String>(
              // A new field for each province clears the previous choice.
              fieldKey: ValueKey('profileDistrict-$_provinceCode'),
              initialValue: _districtCode,
              hint: _Hint(
                _provinceCode == null ? '시·도를 먼저 선택해 주세요' : '시·군·구 선택',
              ),
              items: [
                if (_provinceCode case final code?)
                  for (final district in districtsIn(code))
                    DropdownMenuItem(
                      value: district.code,
                      child: Text(district.name),
                    ),
              ],
              onChanged: busy || _provinceCode == null
                  ? null
                  : (value) => setState(() => _districtCode = value),
              validator: (value) => _provinceCode != null && value == null
                  ? '시·군·구를 선택해 주세요.'
                  : null,
            ),
            const SizedBox(height: 26),
            const _FieldLabel('활동과 소득'),
            const SizedBox(height: 8),
            const Text(
              '선택 항목이에요. 현재 상황에 가장 가까운 내용을 알려주세요.',
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF687386),
                height: 1.5,
              ),
            ),
            const SizedBox(height: 10),
            AppDropdownField<ActivityStatus>(
              fieldKey: const ValueKey('profileActivityStatus'),
              initialValue: _activityStatus,
              menuMaxHeight: 420,
              labelText: '현재 활동 상태 (선택)',
              hint: const Text('선택해 주세요'),
              items: [
                const DropdownMenuItem<ActivityStatus>(
                  value: null,
                  child: Text('선택 안 함'),
                ),
                ...ActivityStatus.values.map(
                  (status) => DropdownMenuItem(
                    value: status,
                    child: Text(status.label),
                  ),
                ),
              ],
              onChanged: busy
                  ? null
                  : (value) => setState(() => _activityStatus = value),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('profileAnnualIncome'),
              controller: _annualIncome,
              enabled: !busy,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              maxLength: 9,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              decoration: const InputDecoration(
                labelText: '연간 소득 (선택)',
                hintText: '예: 3500',
                suffixText: '만원',
                counterText: '',
              ),
              validator: (value) {
                final text = value?.trim() ?? '';
                if (text.isEmpty) return null;
                final income = int.tryParse(text);
                if (!RegExp(r'^\d{1,9}$').hasMatch(text) ||
                    income == null ||
                    income > UserProfile.maxAnnualIncomeManwon) {
                  return '0 이상의 정수를 만원 단위로 입력해 주세요.';
                }
                return null;
              },
              onFieldSubmitted: (_) {
                if (!busy) _save();
              },
            ),
            const SizedBox(height: 8),
            const Text(
              '본인의 세전 1년 소득을 만원 단위로 입력해 주세요. '
              '예: 3,500만원 → 3500. 소득이 없으면 0을 입력하고, '
              '정확히 모르거나 입력을 원하지 않으면 비워 두세요.',
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF687386),
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              '개인 조건은 이 기기에 저장돼요. 정책 추천 AI에 질문하면 나이와 시·군·구만 우리 서버로 보내고, Google AI에는 보내지 않아요.',
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF687386),
                height: 1.5,
              ),
            ),
            if (widget.appController.storageError != null) ...[
              const SizedBox(height: 12),
              Text(
                widget.appController.storageError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              key: const ValueKey('saveProfile'),
              onPressed: busy ? null : _save,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  busy
                      ? '저장 중…'
                      : widget.isEditing
                      ? '변경 사항 저장'
                      : '맞춤 정책 보기',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            if (!widget.isEditing && widget.onBrowseAll != null) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: busy ? null : widget.onBrowseAll,
                child: const Text(
                  '전체 정책 둘러보기',
                  style: TextStyle(decoration: TextDecoration.underline),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
  );
}

class _SubLabel extends StatelessWidget {
  const _SubLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: Color(0xFF3D4452),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(color: Color(0xFF8A93A3)));
}

class _RegionNotice extends StatelessWidget {
  const _RegionNotice({required this.previous});
  final String previous;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('regionReselectNotice'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        previous.isEmpty
            ? '거주지역을 다시 선택해 주세요. 공식 지역 목록으로 바뀌었어요.'
            : '이전에 입력한 "$previous"을(를) 공식 지역 목록에서 정확히 찾지 못했어요. '
                  '시·도와 시·군·구를 다시 선택해 주세요. 다른 정보는 그대로 유지돼요.',
        style: const TextStyle(fontSize: 13, height: 1.5),
      ),
    );
  }
}
