import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class OtpCodeInput extends StatefulWidget {
  final TextEditingController controller;
  final bool enabled;
  const OtpCodeInput({
    super.key,
    required this.controller,
    this.enabled = true,
  });
  @override
  State<OtpCodeInput> createState() => _OtpCodeInputState();
}

class _OtpCodeInputState extends State<OtpCodeInput> {
  late final digits = List.generate(6, (_) => TextEditingController());
  late final nodes = List.generate(6, (_) => FocusNode());
  bool editing = false;
  @override
  void initState() {
    super.initState();
    _sync();
    widget.controller.addListener(_sync);
  }

  void _sync() {
    if (editing) return;
    for (var i = 0; i < 6; i++) {
      digits[i].text = i < widget.controller.text.length
          ? widget.controller.text[i]
          : '';
    }
  }

  void _changed(String value, int index) {
    if (value.length > 1) {
      final start = value.length == 6 ? 0 : index;
      for (var i = start; i < 6; i++) {
        digits[i].text = i - start < value.length ? value[i - start] : '';
      }
      nodes[(start + value.length).clamp(0, 5)].requestFocus();
    } else if (value.isNotEmpty && index < 5) {
      nodes[index + 1].requestFocus();
    }
    editing = true;
    widget.controller.text = digits.map((c) => c.text).join();
    editing = false;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    for (final c in digits) {
      c.dispose();
    }
    for (final n in nodes) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormField<String>(
    validator: (_) => RegExp(r'^[0-9]{6}$').hasMatch(widget.controller.text)
        ? null
        : 'Nhập đủ 6 chữ số OTP.',
    builder: (field) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Mã xác thực email'),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < 6; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Focus(
                  onKeyEvent: (_, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.backspace &&
                        digits[i].text.isEmpty &&
                        i > 0) {
                      nodes[i - 1].requestFocus();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    controller: digits[i],
                    focusNode: nodes[i],
                    enabled: widget.enabled,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    autofillHints: i == 0
                        ? const [AutofillHints.oneTimeCode]
                        : null,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      semanticCounterText: 'Chữ số ${i + 1} trên 6',
                    ),
                    onTap: () => digits[i].selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: digits[i].text.length,
                    ),
                    onChanged: (value) => _changed(value, i),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (field.hasError)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              field.errorText!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
  );
}
