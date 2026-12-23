import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:merchant_app/core/theme/app_colors.dart';
import 'package:merchant_app/core/theme/app_typography.dart';
import 'package:merchant_app/core/utils/clock_text.dart';
import 'package:merchant_app/features/orders/models/order.dart';
import 'package:merchant_app/features/orders/models/order_ending.dart';

/// What the restaurant answered. [pause] is how long to take no new orders.
typedef Refusal = ({RejectReason reason, String? note, Duration? pause});

/// Asks why an order is refused, and whether to stop new ones for a while. Pops
/// with a [Refusal], or null when the restaurant thinks better of it.
class RejectOrderPage extends StatefulWidget {
  const RejectOrderPage({
    super.key,
    required this.order,
    required this.canPause,
  });

  final Order order;

  /// Whether the shop is open, so that there is something to pause.
  final bool canPause;

  static Future<Refusal?> show(
    BuildContext context,
    Order order, {
    required bool canPause,
  }) => Navigator.of(context, rootNavigator: true).push<Refusal>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => RejectOrderPage(order: order, canPause: canPause),
    ),
  );

  @override
  State<RejectOrderPage> createState() => _RejectOrderPageState();
}

class _RejectOrderPageState extends State<RejectOrderPage> {
  static final _pauses = {
    Duration(minutes: 15): '15 นาที',
    Duration(minutes: 30): '30 นาที',
    Duration(hours: 1): '1 ชม.',
  };

  final _note = TextEditingController();
  RejectReason? _reason;
  bool _pausing = false;
  Duration _pause = const Duration(minutes: 30);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final note = _note.text.trim();
    Navigator.pop<Refusal>(context, (
      reason: _reason!,
      note: note.isEmpty ? null : note,
      pause: _pausing ? _pause : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final reason in RejectReason.values)
                      _buildReason(reason),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _note,
                      minLines: 2,
                      maxLines: 4,
                      inputFormatters: const [_NoteLimit()],
                      decoration: InputDecoration(
                        labelText: 'ข้อความเพิ่มเติม (ไม่บังคับ)',
                        alignLabelWithHint: true,
                        helperText: 'ลูกค้าจะเห็นข้อความนี้',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    if (widget.canPause) ...[
                      const SizedBox(height: 16),
                      _buildPause(),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: ElevatedButton(
                onPressed: _reason == null ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryDark,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(56),
                  textStyle: AppTypography.label1,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: Text(
                  _pausing
                      ? 'ปฏิเสธและพักร้าน ${_pauses[_pause]}'
                      : 'ยืนยันปฏิเสธออเดอร์',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'ปฏิเสธออเดอร์ #${widget.order.shortId}',
              style: AppTypography.heading4.copyWith(
                color: AppColors.semanticGrayNeutralFgHigh,
              ),
            ),
          ),
          IconButton(
            tooltip: 'ปิด',
            onPressed: () => Navigator.pop(context),
            style: IconButton.styleFrom(
              backgroundColor: AppColors.background,
              minimumSize: const Size(44, 44),
            ),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  Widget _buildPause() {
    const ink = Color(0xFF5F370E);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFDF0D9),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // On its own Material: the tile's ink would be hidden by the colour.
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _pausing,
              onChanged: (on) => setState(() => _pausing = on),
              activeTrackColor: AppColors.success,
              inactiveTrackColor: const Color(0xFF94A3B8),
              thumbColor: const WidgetStatePropertyAll(Colors.white),
              trackOutlineColor: const WidgetStatePropertyAll(
                Colors.transparent,
              ),
              title: Text(
                'พักรับออเดอร์ด้วย',
                style: AppTypography.label1.copyWith(
                  color: AppColors.semanticGrayNeutralFgHigh,
                ),
              ),
              subtitle: Text(
                'ออเดอร์ใหม่จะยังไม่เข้ามาระหว่างนี้',
                style: AppTypography.body3.copyWith(color: ink),
              ),
            ),
          ),
          if (_pausing) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF6D9A8),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  for (final MapEntry(key: length, value: label)
                      in _pauses.entries)
                    Expanded(child: _buildPauseLength(length, label)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'ร้านเปิดรับเองอีกครั้งเวลา '
              '${clockText(DateTime.now().add(_pause))}',
              style: AppTypography.label3.copyWith(color: ink),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPauseLength(Duration length, String label) {
    final selected = _pause == length;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _pause = length),
          child: SizedBox(
            height: 44,
            child: Center(
              child: Text(
                label,
                style: (selected ? AppTypography.label2 : AppTypography.body2)
                    .copyWith(color: AppColors.semanticGrayNeutralFgHigh),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReason(RejectReason reason) {
    final selected = _reason == reason;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _reason = reason),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.06)
                  : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? AppColors.primary : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: selected ? AppColors.primary : const Color(0xFF94A3B8),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    reason.label,
                    style: AppTypography.body2.copyWith(
                      color: AppColors.semanticGrayNeutralFgHigh,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Stops the note where the backend would cut it. It counts code points, and a
/// Thai character with its vowel and tone mark is up to three, so Flutter's own
/// limit (whole characters) would let the end be lost silently.
class _NoteLimit extends TextInputFormatter {
  const _NoteLimit();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final runes = newValue.text.runes;
    if (runes.length <= RejectReason.noteMaxLength) return newValue;
    final text = String.fromCharCodes(runes.take(RejectReason.noteMaxLength));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
