import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/ui/page.dart';
import '../../core/ui/popups.dart';

const _title = 'Google Drive backup';
const _ok = Color(0xFF10B981);
const _bad = Color(0xFFEF4444);

/// Offered while no Google account is connected.
class BackupConnectView extends StatelessWidget {
  final VoidCallback onConnect;

  const BackupConnectView({super.key, required this.onConnect});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return PageScaffold(
      title: _title,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(44, 110, 44, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 76,
                  height: 76,
                  margin: const EdgeInsets.only(bottom: 18),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.soft,
                    shape: BoxShape.circle,
                  ),
                  child: HomeIcon(PageIcons.cloud, color: c.accent, size: 32),
                ),
              ),
              Text(
                'Secure cloud backup',
                textAlign: TextAlign.center,
                style: c.style(18, weight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                'Connect your Google Drive to back up your data automatically '
                'and keep it safe.',
                textAlign: TextAlign.center,
                style: c.style(14, color: c.mute),
              ),
              const SizedBox(height: 24),
              PopButton(label: 'Connect Google Drive', onTap: onConnect),
            ],
          ),
        ),
      ],
    );
  }
}

/// The connected account, when it was last backed up and how often it is.
class BackupView extends StatelessWidget {
  final String name, email, frequency;
  final String? photoUrl;
  final bool schedules, auto, wifiOnly, busy, failed;
  final DateTime? lastBackup;
  final VoidCallback onBackUp, onRestore, onDisconnect;
  final ValueChanged<bool> onAuto, onWifiOnly;
  final ValueChanged<String> onFrequency;

  const BackupView({
    super.key,
    required this.name,
    required this.email,
    this.photoUrl,
    required this.schedules,
    required this.auto,
    required this.frequency,
    required this.wifiOnly,
    required this.busy,
    required this.failed,
    required this.lastBackup,
    required this.onBackUp,
    required this.onAuto,
    required this.onFrequency,
    required this.onWifiOnly,
    required this.onRestore,
    required this.onDisconnect,
  });

  String get _status {
    if (busy) return 'Backing up…';
    if (failed) return 'Last backup failed';
    final at = lastBackup;
    if (at == null) return 'Not backed up yet';
    final now = DateTime.now();
    if (now.difference(at).inMinutes < 1) return 'Backed up just now';
    final days = DateUtils.dateOnly(
      now,
    ).difference(DateUtils.dateOnly(at)).inDays;
    final day = days == 0
        ? 'today'
        : days == 1
        ? 'yesterday'
        : DateFormat('d MMM yyyy').format(at);
    return 'Backed up $day, ${DateFormat.jm().format(at)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final bad = failed && !busy;

    return PageScaffold(
      title: _title,
      foot: GestureDetector(
        key: const ValueKey('backup-disconnect'),
        behavior: HitTestBehavior.opaque,
        onTap: onDisconnect,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
          child: Text(
            'Disconnect account',
            style: c.style(14, weight: FontWeight.w600, color: c.give),
          ),
        ),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 24),
          child: Column(
            children: [
              _Avatar(
                letter: (name.isEmpty ? email : name).characters.first
                    .toUpperCase(),
                photoUrl: photoUrl,
                busy: busy,
                ok: !busy && !failed && lastBackup != null,
                bad: bad,
              ),
              const SizedBox(height: 16),
              Text(
                name,
                textAlign: TextAlign.center,
                style: c.style(20, weight: FontWeight.w700, spacing: -0.3),
              ),
              Text(
                email,
                textAlign: TextAlign.center,
                style: c.style(13, color: c.mute),
              ),
              Container(
                margin: const EdgeInsets.only(top: 14),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: c.soft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  _status,
                  style: c.style(13, color: bad ? c.give : c.mute),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: PopButton(
            key: const ValueKey('backup-now'),
            label: busy
                ? 'Backing up…'
                : bad
                ? 'Try again'
                : 'Back up now',
            onTap: busy ? null : onBackUp,
          ),
        ),
        if (schedules) ...[
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: LedgerHeading('Automatic'),
          ),
          PopSwitch(
            key: const ValueKey('backup-auto'),
            title: 'Auto backup',
            about: 'Back up your data on a schedule',
            value: auto,
            onChanged: onAuto,
          ),
          if (auto) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: PopSegments<String>(
                values: const {
                  'daily': 'Daily',
                  'weekly': 'Weekly',
                  'monthly': 'Monthly',
                },
                selected: frequency,
                onChanged: onFrequency,
              ),
            ),
            PopSwitch(
              key: const ValueKey('backup-wifi'),
              title: 'Wi-Fi only',
              about: 'Back up only when on Wi-Fi',
              value: wifiOnly,
              onChanged: onWifiOnly,
            ),
          ],
        ] else
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Text(
              'Auto backup is only available on the mobile app.',
              textAlign: TextAlign.center,
              style: c.style(12, color: c.mute),
            ),
          ),
        PageGroup('Your backups', [
          PageRow(
            key: const ValueKey('backup-restore'),
            icon: PageIcons.restore,
            title: 'Restore from Drive',
            onTap: onRestore,
          ),
        ]),
      ],
    );
  }
}

/// The account's picture, in a ring that shows how the backup stands.
class _Avatar extends StatefulWidget {
  final String letter;
  final String? photoUrl;
  final bool busy, ok, bad;

  const _Avatar({
    required this.letter,
    required this.photoUrl,
    required this.busy,
    required this.ok,
    required this.bad,
  });

  @override
  State<_Avatar> createState() => _AvatarState();
}

class _AvatarState extends State<_Avatar> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.busy) _spin.repeat();
  }

  @override
  void didUpdateWidget(_Avatar old) {
    super.didUpdateWidget(old);
    if (widget.busy == old.busy) return;
    widget.busy ? _spin.repeat() : _spin.reset();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final initial = Text(
      widget.letter,
      style: c.style(34, weight: FontWeight.w600, color: c.accent),
    );
    final url = widget.photoUrl;

    return SizedBox(
      width: 104,
      height: 104,
      child: Stack(
        children: [
          Positioned.fill(
            child: RotationTransition(
              turns: _spin,
              child: CustomPaint(
                painter: _Ring(
                  color: widget.ok
                      ? _ok
                      : widget.bad
                      ? _bad
                      : c.line,
                  arc: widget.busy ? popBrand : null,
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: ClipOval(
                child: ColoredBox(
                  color: c.soft,
                  child: Center(
                    child: url == null
                        ? initial
                        : Image.network(
                            url,
                            width: 88,
                            height: 88,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => initial,
                          ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.ok || widget.bad)
            Positioned(
              right: 4,
              bottom: 4,
              child: Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: widget.bad ? _bad : _ok,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bg, width: 3),
                ),
                child: HomeIcon(
                  widget.bad ? 'M12 6v7M12 18h.01' : 'M5 12l5 5 9-10',
                  color: Colors.white,
                  size: 13,
                  stroke: 3.2,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Ring extends CustomPainter {
  final Color color;

  /// The quarter that goes round while backing up.
  final Color? arc;

  const _Ring({required this.color, required this.arc});

  @override
  void paint(Canvas canvas, Size size) {
    final circle = (Offset.zero & size).deflate(1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color;
    canvas.drawOval(circle, paint);
    if (arc != null) {
      canvas.drawArc(
        circle,
        -math.pi * 3 / 4,
        math.pi / 2,
        false,
        paint..color = arc!,
      );
    }
  }

  @override
  bool shouldRepaint(_Ring old) => old.color != color || old.arc != arc;
}
