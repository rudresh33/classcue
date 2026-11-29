import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

/// Tactile editorial input field with top-aligned label, warm stone resting
/// fill (r14, min height 52, zero border at rest), animated white + goldDeep
/// focus state, and danger validation helper.
class KField extends StatefulWidget {
  const KField({
    super.key,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.label,
    this.hintText,
    this.helperText,
    this.errorText,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.textCapitalization = TextCapitalization.none,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.readOnly = false,
    this.enabled = true,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.validator,
  });

  final TextEditingController? controller;
  final String? initialValue;
  final FocusNode? focusNode;
  final String? label;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final TextCapitalization textCapitalization;
  final bool autocorrect;
  final bool enableSuggestions;
  final int? maxLines;
  final int? minLines;
  final int? maxLength;
  final bool readOnly;
  final bool enabled;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;
  final FormFieldValidator<String>? validator;

  @override
  State<KField> createState() => _KFieldState();
}

class _KFieldState extends State<KField> {
  FocusNode? _ownedFocusNode;
  TextEditingController? _ownedController;
  bool _focused = false;

  FocusNode get _effectiveFocusNode => widget.focusNode ?? _ownedFocusNode!;
  TextEditingController get _effectiveController =>
      widget.controller ?? _ownedController!;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode == null) {
      _ownedFocusNode = FocusNode();
    }
    if (widget.controller == null) {
      _ownedController = TextEditingController(text: widget.initialValue ?? '');
    }
    _effectiveFocusNode.addListener(_handleFocusChange);
    _focused = _effectiveFocusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant KField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownedFocusNode)?.removeListener(
        _handleFocusChange,
      );
      if (widget.focusNode == null) {
        _ownedFocusNode ??= FocusNode();
      } else {
        _ownedFocusNode?.dispose();
        _ownedFocusNode = null;
      }
      _effectiveFocusNode.addListener(_handleFocusChange);
      _focused = _effectiveFocusNode.hasFocus;
    }
    if (oldWidget.controller != widget.controller) {
      if (widget.controller == null) {
        _ownedController ??= TextEditingController(
          text: widget.initialValue ?? '',
        );
      } else {
        _ownedController?.dispose();
        _ownedController = null;
      }
    }
  }

  void _handleFocusChange() {
    final next = _effectiveFocusNode.hasFocus;
    if (next != _focused && mounted) {
      setState(() => _focused = next);
    }
  }

  @override
  void dispose() {
    _effectiveFocusNode.removeListener(_handleFocusChange);
    _ownedFocusNode?.dispose();
    _ownedController?.dispose();
    super.dispose();
  }

  Widget _buildField(
    BuildContext context, {
    String? formError,
    ValueChanged<String>? onFormChanged,
  }) {
    final activeError =
        (widget.errorText != null && widget.errorText!.isNotEmpty)
        ? widget.errorText
        : formError;
    final hasError = activeError != null && activeError.isNotEmpty;
    final isFocused = _focused && widget.enabled && !widget.readOnly;

    final fillColor = isFocused ? AppTokens.surface : AppTokens.stone;
    final borderColor = hasError
        ? AppTokens.danger
        : isFocused
        ? AppTokens.goldDeep
        : Colors.transparent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null) ...[
          Text(
            widget.label!,
            style: AppTokens.label.copyWith(
              color: widget.enabled ? AppTokens.ink : AppTokens.inkSoft,
            ),
          ),
          const SizedBox(height: AppTokens.s8),
        ],
        AnimatedContainer(
          duration: AppMotion.duration(context, AppMotion.fast),
          curve: AppMotion.fastCurve,
          constraints: const BoxConstraints(minHeight: AppTokens.inputHeight),
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(AppTokens.rInput),
            border: Border.all(
              color: borderColor,
              width: AppTokens.focusBorderWidth,
            ),
          ),
          alignment: Alignment.center,
          child: TextField(
            controller: _effectiveController,
            focusNode: _effectiveFocusNode,
            obscureText: widget.obscureText,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            autofillHints: widget.autofillHints,
            textCapitalization: widget.textCapitalization,
            autocorrect: widget.autocorrect,
            enableSuggestions: widget.enableSuggestions,
            maxLines: widget.obscureText ? 1 : widget.maxLines,
            minLines: widget.obscureText ? 1 : widget.minLines,
            maxLength: widget.maxLength,
            readOnly: widget.readOnly,
            enabled: widget.enabled,
            inputFormatters: widget.inputFormatters,
            cursorColor: AppTokens.goldDeep,
            style: AppTokens.body.copyWith(
              color: widget.enabled ? AppTokens.ink : AppTokens.inkSoft,
            ),
            onTap: widget.onTap,
            onSubmitted: widget.onSubmitted,
            onChanged: (value) {
              onFormChanged?.call(value);
              widget.onChanged?.call(value);
            },
            decoration: InputDecoration(
              filled: false,
              isDense: true,
              counterText: '',
              hintText: widget.hintText,
              hintStyle: AppTokens.body.copyWith(color: AppTokens.inkSoft),
              prefixIcon: widget.prefixIcon,
              suffixIcon: widget.suffixIcon,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                horizontal: widget.prefixIcon != null
                    ? AppTokens.s8
                    : AppTokens.s16,
                vertical: AppTokens.s12 + 2,
              ),
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: AppTokens.s6),
          Text(
            activeError,
            style: AppTokens.caption.copyWith(color: AppTokens.danger),
          ),
        ] else if (widget.helperText != null &&
            widget.helperText!.isNotEmpty) ...[
          const SizedBox(height: AppTokens.s6),
          Text(widget.helperText!, style: AppTokens.caption),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.validator == null) {
      return _buildField(context);
    }

    return FormField<String>(
      initialValue: _effectiveController.text,
      validator: (_) => widget.validator?.call(_effectiveController.text),
      builder: (state) {
        return _buildField(
          context,
          formError: state.errorText,
          onFormChanged: state.didChange,
        );
      },
    );
  }
}
