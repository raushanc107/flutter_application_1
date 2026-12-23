import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database.dart';
import '../../core/ui/popups.dart';
import 'card_face.dart';
import 'card_utils.dart';

/// Answers 'added' or 'updated', or null when closed.
Future<String?> showCardForm(BuildContext context, {SavedCard? card}) =>
    showLedgerSheet<String>(
      context,
      (_) => CardFormDialog(card: card),
      framed: true,
    );

/// Add a new card, or edit [card] when provided.
class CardFormDialog extends StatefulWidget {
  const CardFormDialog({super.key, this.card});

  final SavedCard? card;

  @override
  State<CardFormDialog> createState() => _CardFormDialogState();
}

class _CardFormDialogState extends State<CardFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _issuer;
  late final TextEditingController _number;
  late final TextEditingController _expiry;
  late final TextEditingController _holder;
  late String _type;
  late String _network;
  late String _tone;
  late bool _isDefault;
  final _issuerFocus = FocusNode();
  final _numberFocus = FocusNode();
  final _expiryFocus = FocusNode();
  final _holderFocus = FocusNode();
  bool _saving = false;

  /// Set once Add card has been tapped, to show what is missing.
  bool _tried = false;

  bool get _isEditing => widget.card != null;

  @override
  void initState() {
    super.initState();
    final c = widget.card;
    _name = TextEditingController(text: c?.name ?? '');
    _issuer = TextEditingController(text: c?.issuer ?? '');
    _number = TextEditingController(
      text: c == null ? '' : CardNumbers.format(c.cardNumber),
    );
    _expiry = TextEditingController(text: c?.expiry ?? '');
    _holder = TextEditingController(text: c?.holderName ?? '');
    _type = c?.cardType ?? CardTypes.debit;
    _network = c?.network ?? CardNetworks.visa;
    _tone = c?.colorTone ?? CardTones.keys.first;
    _isDefault = c?.isDefault ?? false;
    for (final controller in [_name, _issuer, _number, _expiry, _holder]) {
      controller.addListener(_refreshPreview);
    }
  }

  void _refreshPreview() => setState(() {});

  @override
  void dispose() {
    for (final controller in [_name, _issuer, _number, _expiry, _holder]) {
      controller.dispose();
    }
    for (final node in [
      _issuerFocus,
      _numberFocus,
      _expiryFocus,
      _holderFocus,
    ]) {
      node.dispose();
    }
    super.dispose();
  }

  /// What is wrong with the first field that needs fixing.
  String? get _problem {
    if (_name.text.trim().isEmpty) return 'Give this card a name';
    if (_issuer.text.trim().isEmpty) return 'Enter the bank or issuer';
    if (!CardNumbers.isValidLength(_number.text)) return 'Enter 13–19 digits';
    if (!CardExpiry.isValid(_expiry.text)) return 'Use MM/YY';
    if (_holder.text.trim().isEmpty) return 'Enter the name on card';
    return null;
  }

  Widget _padded(Widget child, [double top = 10]) =>
      Padding(padding: EdgeInsets.fromLTRB(20, top, 20, 0), child: child);

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);

    return PopScaffold(
      title: _isEditing ? 'Edit card' : 'Add card',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_tried && _problem != null) ...[
            PopError(_problem),
            const SizedBox(height: 4),
          ],
          SizedBox(
            width: double.infinity,
            child: PopButton(
              key: const ValueKey('card-save'),
              label: _isEditing ? 'Save' : 'Add card',
              onTap: _saving ? null : _submit,
            ),
          ),
        ],
      ),
      children: [
        _padded(
          CardFace(
            name: _name.text.trim(),
            issuer: _issuer.text.trim(),
            cardType: _type,
            network: _network,
            cardNumber: _number.text,
            expiry: _expiry.text,
            holderName: _holder.text.trim(),
            tone: _tone,
            isDefault: _isDefault,
          ),
          12,
        ),
        _padded(
          PopField(
            key: const ValueKey('card-name'),
            controller: _name,
            hint: 'Card name, e.g. Everyday spends',
            capitalization: TextCapitalization.sentences,
            action: TextInputAction.next,
            maxLength: 28,
          ),
          12,
        ),
        _padded(
          PopField(
            key: const ValueKey('card-issuer'),
            controller: _issuer,
            focusNode: _issuerFocus,
            hint: 'Bank / issuer, e.g. HDFC Bank',
            capitalization: TextCapitalization.words,
            action: TextInputAction.next,
            maxLength: 30,
          ),
        ),
        _padded(
          PopTags<String>(
            values: {for (final t in CardTypes.all) t: CardTypes.label(t)},
            selected: _type,
            onChanged: (v) => setState(() => _type = v),
          ),
        ),
        _padded(
          PopField(
            key: const ValueKey('card-number'),
            controller: _number,
            focusNode: _numberFocus,
            hint: 'Card number',
            keyboard: TextInputType.number,
            action: TextInputAction.next,
            private: true,
            formatters: [CardNumberInputFormatter()],
            onChanged: (v) {
              final guess = CardNetworks.detect(CardNumbers.digitsOnly(v));
              if (guess != null && guess != _network) {
                setState(() => _network = guess);
              }
            },
          ),
        ),
        _padded(
          Row(
            children: [
              Expanded(
                child: PopField(
                  key: const ValueKey('card-expiry'),
                  controller: _expiry,
                  focusNode: _expiryFocus,
                  hint: 'MM/YY',
                  keyboard: TextInputType.number,
                  action: TextInputAction.next,
                  private: true,
                  formatters: [ExpiryInputFormatter()],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PopField(
                  key: const ValueKey('card-holder'),
                  controller: _holder,
                  focusNode: _holderFocus,
                  hint: 'Name on card',
                  capitalization: TextCapitalization.words,
                  action: TextInputAction.done,
                  maxLength: 26,
                ),
              ),
            ],
          ),
        ),
        _padded(
          PopTags<String>(
            values: {
              for (final n in CardNetworks.all) n: CardNetworks.label(n),
            },
            selected: _network,
            onChanged: (v) => setState(() => _network = v),
          ),
        ),
        _padded(
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tone in CardTones.keys)
                _Swatch(
                  colors: CardTones.colors(tone),
                  selected: _tone == tone,
                  label: tone,
                  onTap: () => setState(() => _tone = tone),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        PopSwitch(
          title: 'Set as default',
          about: 'Shown first in your list',
          value: _isDefault,
          onChanged: (v) => setState(() => _isDefault = v),
        ),
        _padded(
          Text(
            'Only the last 4 digits show on your card. Tap the eye to reveal '
            'the full number. CVV and PIN are never asked for or stored.',
            style: c.style(12, color: c.mute),
          ),
          0,
        ),
      ],
    );
  }

  Future<void> _submit() async {
    if (_problem != null) {
      setState(() => _tried = true);
      return;
    }
    setState(() => _saving = true);
    final database = Provider.of<AppDatabase>(context, listen: false);
    final existing = widget.card;

    try {
      await database.saveCard(
        SavedCardsCompanion(
          id: drift.Value(existing?.id ?? const Uuid().v4()),
          name: drift.Value(_name.text.trim()),
          issuer: drift.Value(_issuer.text.trim()),
          cardType: drift.Value(_type),
          network: drift.Value(_network),
          cardNumber: drift.Value(CardNumbers.digitsOnly(_number.text)),
          expiry: drift.Value(_expiry.text),
          holderName: drift.Value(_holder.text.trim()),
          colorTone: drift.Value(_tone),
          isDefault: drift.Value(_isDefault),
        ),
      );
      if (mounted) Navigator.pop(context, _isEditing ? 'updated' : 'added');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, 'Could not save card: $e', ToastKind.error);
    }
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.colors,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final List<Color> colors;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$label colour',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? const Color(0xFF818CF8) : Colors.transparent,
              width: 2,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
