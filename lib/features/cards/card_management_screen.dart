import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/database/database.dart';
import '../../core/providers/language_provider.dart';
import '../../core/ui/page.dart';
import 'card_face.dart';
import 'card_form_dialog.dart';
import 'card_utils.dart';
import '../../core/ui/popups.dart';

/// Settings → Card Management.
class CardManagementScreen extends StatefulWidget {
  const CardManagementScreen({super.key});

  @override
  State<CardManagementScreen> createState() => _CardManagementScreenState();
}

class _CardManagementScreenState extends State<CardManagementScreen> {
  static const _revealDuration = Duration(seconds: 20);

  final Set<String> _revealed = {};
  final Map<String, Timer> _revealTimers = {};
  String _filter = 'ALL';

  /// The card in the middle.
  int _at = 0;
  PageController? _pages;

  String _t(String key, [Map<String, String> values = const {}]) =>
      popText(context, key, values);

  @override
  void dispose() {
    for (final t in _revealTimers.values) {
      t.cancel();
    }
    _pages?.dispose();
    super.dispose();
  }

  void _toggleReveal(String id) {
    _revealTimers.remove(id)?.cancel();
    setState(() {
      if (_revealed.remove(id)) return;
      _revealed.add(id);
      // Hide the number again on its own.
      _revealTimers[id] = Timer(_revealDuration, () {
        if (mounted) setState(() => _revealed.remove(id));
      });
    });
  }

  void _hide(String id) {
    _revealTimers.remove(id)?.cancel();
    _revealed.remove(id);
  }

  Future<void> _copy(SavedCard card) async {
    // Digits only, so it pastes cleanly into other forms.
    await Clipboard.setData(ClipboardData(text: card.cardNumber));
    if (!mounted) return;
    _snack(_t('c_copied'));
  }

  void _snack(String message) => showToast(context, message, ToastKind.info);

  Future<void> _openForm([SavedCard? card]) async {
    final result = await showCardForm(context, card: card);
    if (!mounted || result == null) return;
    _snack(_t(result == 'added' ? 'c_added' : 'c_updated'));
  }

  Future<void> _setDefault(SavedCard card) async {
    final database = Provider.of<AppDatabase>(context, listen: false);
    await database.setDefaultSavedCard(card.id);
    if (mounted) _snack(_t('c_default_set'));
  }

  Future<void> _confirmDelete(SavedCard card) async {
    final database = Provider.of<AppDatabase>(context, listen: false);
    final confirmed = await askSheet<bool>(
      context,
      title: _t('c_delete_title'),
      text: _t('c_delete_text', {'name': card.name}),
      choices: [
        (value: true, label: _t('c_delete'), style: AskStyle.danger),
        (value: null, label: _t('p_cancel'), style: AskStyle.plain),
      ],
    );
    if (confirmed != true) return;
    _hide(card.id);
    await database.deleteSavedCard(card.id);
    if (mounted) _snack(_t('c_deleted'));
  }

  @override
  Widget build(BuildContext context) {
    final database = Provider.of<AppDatabase>(context, listen: false);
    Provider.of<LanguageProvider>(context);
    return StreamBuilder<List<SavedCard>>(
      stream: database.watchAllSavedCards(),
      builder: (context, snapshot) {
        final c = LedgerColors.of(context);
        final cards = snapshot.data;
        return PageScaffold(
          title: _t('c_title'),
          floating: FloatingActionButton(
            key: const ValueKey('card-add'),
            onPressed: () => _openForm(),
            tooltip: _t('c_add'),
            backgroundColor: popBrand,
            foregroundColor: Colors.white,
            elevation: 4,
            shape: const CircleBorder(),
            child: const HomeIcon(_addCard, color: Colors.white, size: 24),
          ),
          children: [
            if (snapshot.hasError)
              Padding(
                padding: const EdgeInsets.all(40),
                child: Text(
                  _t('c_failed'),
                  textAlign: TextAlign.center,
                  style: c.style(14, color: c.give),
                ),
              )
            else if (cards != null && cards.isEmpty)
              _empty(c)
            else if (cards != null)
              ..._content(c, cards),
          ],
        );
      },
    );
  }

  static const _addCard = 'M3 6h18v6M3 6v12h9M3 10h18M18 15v6M15 18h6';
  static const _eye =
      'M2 12c3-8 17-8 20 0-3 8-17 8-20 0M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6';

  Widget _empty(LedgerColors c) => Padding(
    padding: const EdgeInsets.fromLTRB(44, 110, 44, 0),
    child: Column(
      children: [
        Container(
          width: 76,
          height: 76,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.soft, shape: BoxShape.circle),
          child: HomeIcon(PageIcons.card, color: c.accent, size: 32),
        ),
        const SizedBox(height: 18),
        Text(_t('c_empty'), style: c.style(18, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
          _t('c_empty_about'),
          textAlign: TextAlign.center,
          style: c.style(14, color: c.mute),
        ),
      ],
    ),
  );

  /// Shows the cards of one type, from the first.
  void _pickType(String type) {
    for (final id in _revealed.toList()) {
      _hide(id);
    }
    setState(() {
      _filter = type;
      _at = 0;
    });
    if (_pages?.hasClients ?? false) _pages!.jumpToPage(0);
  }

  List<Widget> _content(LedgerColors c, List<SavedCard> cards) {
    int count(String type) => cards.where((x) => x.cardType == type).length;
    // A type whose cards were all deleted falls back to "All".
    final filter = _filter == 'ALL' || count(_filter) > 0 ? _filter : 'ALL';
    final shown = [
      for (final card in cards)
        if (filter == 'ALL' || card.cardType == filter) card,
    ];
    final at = _at.clamp(0, shown.length - 1);
    final card = shown[at];

    Widget tag(String type, String label, int n) {
      final on = filter == type;
      return Semantics(
        selected: on,
        child: LedgerTap(
          key: ValueKey('card-type-$type'),
          color: on ? popBrand : c.soft,
          radius: BorderRadius.circular(99),
          onTap: () => _pickType(type),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              '$label · $n',
              style: c.style(
                13,
                weight: FontWeight.w600,
                color: on ? Colors.white : c.mute,
              ),
            ),
          ),
        ),
      );
    }

    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            tag('ALL', _t('c_all'), cards.length),
            for (final type in CardTypes.all)
              if (count(type) > 0)
                tag(type, CardTypes.label(type), count(type)),
          ],
        ),
      ),
      _deck(shown, at),
      if (shown.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < shown.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: i == at ? 18 : 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: i == at ? popBrand : c.line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
            ],
          ),
        ),
      ..._about(c, card),
    ];
  }

  Widget _deck(List<SavedCard> shown, int at) => LayoutBuilder(
    builder: (context, box) {
      // 28 of space at each side, and 12 between neighbouring cards.
      final wide = box.maxWidth - 56;
      final part = (wide + 12) / box.maxWidth;
      if (_pages == null || (_pages!.viewportFraction - part).abs() > 0.001) {
        _pages?.dispose();
        _pages = PageController(viewportFraction: part, initialPage: at);
      }
      return SizedBox(
        height: wide / 1.586 + 24,
        child: PageView.builder(
          key: const ValueKey('card-deck'),
          controller: _pages,
          clipBehavior: Clip.none,
          itemCount: shown.length,
          onPageChanged: (i) {
            for (final id in _revealed.toList()) {
              _hide(id);
            }
            setState(() => _at = i);
          },
          itemBuilder: (context, i) {
            final card = shown[i];
            return GestureDetector(
              onTap: () => _pages!.animateToPage(
                i,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
              ),
              child: AnimatedScale(
                scale: i == at ? 1 : .94,
                duration: const Duration(milliseconds: 250),
                child: AnimatedOpacity(
                  opacity: i == at ? 1 : .55,
                  duration: const Duration(milliseconds: 250),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: CardFace(
                        name: card.name,
                        issuer: card.issuer,
                        cardType: card.cardType,
                        network: card.network,
                        cardNumber: card.cardNumber,
                        expiry: card.expiry,
                        holderName: card.holderName,
                        tone: card.colorTone,
                        isDefault: card.isDefault,
                        revealed: _revealed.contains(card.id),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    },
  );

  List<Widget> _about(LedgerColors c, SavedCard card) {
    final status = CardExpiry.status(card.expiry);
    final revealed = _revealed.contains(card.id);

    Widget action(
      String key,
      String icon,
      String label,
      VoidCallback onTap, {
      Color? color,
    }) => SizedBox(
      width: 56,
      child: GestureDetector(
        key: ValueKey('card-$key'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Semantics(
          button: true,
          child: Column(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.soft,
                  shape: BoxShape.circle,
                ),
                child: HomeIcon(icon, color: color ?? c.text),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.visible,
                softWrap: false,
                style: c.style(12, color: c.mute),
              ),
            ],
          ),
        ),
      ),
    );

    Widget row(String title, {String? about, Widget? end}) => Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: c.style(15, weight: FontWeight.w500)),
                if (about != null)
                  Text(about, style: c.style(12, color: c.mute)),
              ],
            ),
          ),
          if (end != null) ...[const SizedBox(width: 14), end],
        ],
      ),
    );

    Widget value(String text) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 180),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: c.style(13, color: c.mute),
      ),
    );

    return [
      if (status != ExpiryStatus.ok)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: Text(
            _t(status == ExpiryStatus.expired ? 'c_expired' : 'c_expiring'),
            textAlign: TextAlign.center,
            style: c.style(
              13,
              weight: FontWeight.w600,
              color: status == ExpiryStatus.expired ? c.give : c.warn,
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
        // Shrinks together on a very narrow screen.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              action(
                'show',
                _eye,
                _t(revealed ? 'c_hide' : 'c_show'),
                () => _toggleReveal(card.id),
              ),
              const SizedBox(width: 26),
              action('copy', PopIcons.copy, _t('c_copy'), () => _copy(card)),
              const SizedBox(width: 26),
              action(
                'edit',
                PopIcons.edit,
                _t('c_edit'),
                () => _openForm(card),
              ),
              const SizedBox(width: 26),
              action(
                'delete',
                PopIcons.trash,
                _t('c_delete'),
                () => _confirmDelete(card),
                color: c.give,
              ),
            ],
          ),
        ),
      ),
      PageGroup(_t('c_details'), [
        row(_t('c_name'), end: value(card.name)),
        row(_t('c_network'), end: value(CardNetworks.label(card.network))),
        if (card.isDefault)
          row(
            _t('c_default'),
            about: _t('c_default_about'),
            end: Text(
              '✓',
              style: c.style(15, weight: FontWeight.w700, color: c.accent),
            ),
          )
        else
          PageRow(
            key: const ValueKey('card-default'),
            icon: PopIcons.star,
            title: _t('c_set_default'),
            mark: null,
            onTap: () => _setDefault(card),
          ),
      ]),
    ];
  }
}
