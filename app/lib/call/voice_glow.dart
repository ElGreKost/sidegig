// Who is speaking, as a soft glow rising from the bottom edge of the call screen. No labels needed:
//   idle      a low green-teal glow that breathes slowly
//   Claude    the same glow swells and flows sideways with Claude's output level (green and teal,
//             wide and rolling)
//   You       a tall narrow plume in cool blues that follows the microphone level
// The glow is drawn from blurred ovals whose centres sit on the bottom edge, so only the top half
// shows. Frames run only while the call is live; before and after it the glow rests.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

class VoiceGlow extends StatefulWidget {
  const VoiceGlow({
    super.key,
    required this.micLevel,
    required this.agentLevel,
    required this.agentSpeaking,
    this.muted = false,
    this.active = true,
    this.height = 260,
  });

  /// Sampled about ten times a second. 0 to 1.
  final double Function() micLevel;
  final double Function() agentLevel;
  final bool agentSpeaking;
  final bool muted;

  /// False before and after the call: the glow rests, nothing animates.
  final bool active;
  final double height;

  /// Claude's colours (the app's leaf green and a teal) and the person's (cool blues).
  static const claudeColors = [Garden.mint400, Color(0xFF35B9A5), Garden.mint300, Color(0xFF2E8B5B)];
  static const youColors = [Garden.azure400, Color(0xFF8FB8FF), Color(0xFF4FC3F7)];

  @override
  State<VoiceGlow> createState() => _VoiceGlowState();
}

class _VoiceGlowState extends State<VoiceGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(seconds: 12));
  Timer? _sample;
  double _micRaw = 0;
  double _agentRaw = 0;
  bool _youOn = false;
  bool _claudeOn = false;

  // Eased 0 to 1: how much each voice shows right now (never jumps).
  double _you = 0;
  double _claude = 0;
  double _level = 0;

  @override
  void initState() {
    super.initState();
    _anim.addListener(_ease);
    _syncActive();
  }

  @override
  void didUpdateWidget(VoiceGlow old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _syncActive();
  }

  void _syncActive() {
    _sample?.cancel();
    _sample = null;
    if (widget.active) {
      _sample = Timer.periodic(const Duration(milliseconds: 100), (_) => _read());
      if (!_anim.isAnimating) _anim.repeat();
    } else {
      _youOn = false;
      _claudeOn = false;
      _micRaw = 0;
      _agentRaw = 0;
      // Let the glow settle back to rest, then stop the frames.
      if (_you > 0.01 || _claude > 0.01) {
        if (!_anim.isAnimating) _anim.repeat();
      } else {
        _anim.stop();
      }
    }
  }

  void _read() {
    if (!mounted || !widget.active) return;
    _micRaw = _micRaw * 0.5 + widget.micLevel() * 0.5;
    _agentRaw = _agentRaw * 0.5 + widget.agentLevel() * 0.5;
    // Hysteresis, so a breath of noise does not flicker the glow.
    final claudeOn = widget.agentSpeaking || _agentRaw > (_claudeOn ? 0.05 : 0.12);
    final youOn = !widget.muted && !claudeOn && _micRaw > (_youOn ? 0.05 : 0.12);
    if (claudeOn != _claudeOn || youOn != _youOn) {
      setState(() {
        _claudeOn = claudeOn;
        _youOn = youOn;
      });
    }
  }

  void _ease() {
    final youTarget = _youOn ? 1.0 : 0.0;
    final claudeTarget = _claudeOn ? 1.0 : 0.0;
    final levelTarget = _youOn
        ? math.max(0.45, math.min(1.0, _micRaw * 1.5))
        : (_claudeOn ? math.max(0.5, math.min(1.0, _agentRaw * 1.5)) : 0.0);
    _you += (youTarget - _you) * 0.10;
    _claude += (claudeTarget - _claude) * 0.08;
    _level += (levelTarget - _level) * 0.15;
    if (!widget.active && _you < 0.01 && _claude < 0.01) {
      _you = 0;
      _claude = 0;
      _level = 0;
      _anim.stop();
    }
  }

  @override
  void dispose() {
    _sample?.cancel();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: !widget.active ? 'Not on a call' : (_claudeOn ? 'Claude is speaking' : (_youOn ? 'You are speaking' : 'Quiet')),
      child: IgnorePointer(
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: AnimatedBuilder(
            animation: _anim,
            builder: (context, _) => CustomPaint(
              painter: _GlowPainter(t: _anim.value * 12, you: _you, claude: _claude, level: _level, breathing: widget.active),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter({required this.t, required this.you, required this.claude, required this.level, required this.breathing});

  final double t; // seconds, wraps at 12 (every period below divides it)
  final double you;
  final double claude;
  final double level;
  final bool breathing;

  static double _wave(double t, double period, [double phase = 0]) => math.sin(2 * math.pi * t / period + phase);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final blur = MaskFilter.blur(BlurStyle.normal, math.max(24, h * 0.14));

    // Claude and the idle glow: four wide ovals along the edge. Slow breathing; with Claude's voice
    // they swell with the level and roll sideways.
    final rest = 0.20 + (breathing ? 0.035 * _wave(t, 6) : 0);
    final calm = 1 - you;
    for (var i = 0; i < 4; i++) {
      final phase = i * 1.6;
      final x = w * (0.14 + 0.24 * i) + _wave(t, 6.0 + (i % 2) * 2, phase) * w * (0.02 + 0.08 * claude);
      final swell = claude * (0.10 + 0.55 * level) * (0.7 + 0.3 * _wave(t, 3, phase));
      final ry = h * (rest + swell);
      final rx = w * (0.20 + 0.06 * claude);
      final color = VoiceGlow.claudeColors[i % VoiceGlow.claudeColors.length];
      final alpha = (0.30 + 0.32 * claude) * calm;
      if (alpha <= 0.01) continue;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, h), width: rx * 2, height: ry * 2),
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..blendMode = BlendMode.plus
          ..maskFilter = blur,
      );
    }

    // You: three narrow tall plumes in the middle, following the microphone.
    if (you > 0.01) {
      for (var i = 0; i < 3; i++) {
        final x = w * (0.5 + (i - 1) * 0.11) + _wave(t, 4, i * 2.0) * w * 0.015;
        final ry = h * (0.16 + 0.78 * you * level * (0.78 + 0.22 * _wave(t, 2, i * 1.3)));
        final rx = w * (0.075 + 0.015 * i.isEven.toDouble());
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, h), width: rx * 2, height: ry * 2),
          Paint()
            ..color = VoiceGlow.youColors[i].withValues(alpha: 0.78 * you)
            ..blendMode = BlendMode.plus
            ..maskFilter = blur,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.t != t || old.you != you || old.claude != claude || old.level != level || old.breathing != breathing;
}

extension on bool {
  double toDouble() => this ? 1.0 : 0.0;
}
