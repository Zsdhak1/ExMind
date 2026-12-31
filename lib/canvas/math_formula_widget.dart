import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

// ==================== LaTeX AST ====================

sealed class _MathNode {
  const _MathNode();
}

final class _MathRow extends _MathNode {
  const _MathRow(this.items);
  final List<_MathNode> items;
}

final class _MathToken extends _MathNode {
  const _MathToken(
    this.text, {
    this.italic = false,
    this.bold = false,
    this.isOperator = false,
    this.isText = false,
    this.monospace = false,
  });

  final String text;
  final bool italic;
  final bool bold;
  final bool isOperator;
  final bool isText;
  final bool monospace;
}

final class _MathSpace extends _MathNode {
  const _MathSpace(this.emFactor);
  final double emFactor;
}

final class _MathFrac extends _MathNode {
  const _MathFrac(this.numerator, this.denominator, {this.showBar = true});
  final _MathNode numerator;
  final _MathNode denominator;
  final bool showBar;
}

final class _MathRoot extends _MathNode {
  const _MathRoot(this.radicand, {this.degree});
  final _MathNode radicand;
  final _MathNode? degree;
}

final class _MathScript extends _MathNode {
  const _MathScript({
    required this.base,
    this.sub,
    this.sup,
    this.limitsAboveBelow = false,
    this.isBigOp = false,
  });

  final _MathNode base;
  final _MathNode? sub;
  final _MathNode? sup;
  final bool limitsAboveBelow;
  final bool isBigOp;
}

final class _MathDelim extends _MathNode {
  const _MathDelim(this.left, this.inner, this.right);
  final String left;
  final _MathNode inner;
  final String right;
}

final class _MathAccent extends _MathNode {
  const _MathAccent(this.body, this.kind);
  final _MathNode body;
  final String kind;
}

final class _MathMatrix extends _MathNode {
  const _MathMatrix(this.rows, this.env);
  final List<List<_MathNode>> rows;
  final String env;
}

final class _MathBoxed extends _MathNode {
  const _MathBoxed(this.body);
  final _MathNode body;
}

// ==================== 符号表 ====================

const Map<String, String> _kLatexSymbols = <String, String>{
  'alpha': 'α',
  'beta': 'β',
  'gamma': 'γ',
  'delta': 'δ',
  'epsilon': 'ϵ',
  'varepsilon': 'ε',
  'zeta': 'ζ',
  'eta': 'η',
  'theta': 'θ',
  'vartheta': 'ϑ',
  'iota': 'ι',
  'kappa': 'κ',
  'lambda': 'λ',
  'mu': 'μ',
  'nu': 'ν',
  'xi': 'ξ',
  'pi': 'π',
  'varpi': 'ϖ',
  'rho': 'ρ',
  'varrho': 'ϱ',
  'sigma': 'σ',
  'varsigma': 'ς',
  'tau': 'τ',
  'upsilon': 'υ',
  'phi': 'ϕ',
  'varphi': 'φ',
  'chi': 'χ',
  'psi': 'ψ',
  'omega': 'ω',
  'Gamma': 'Γ',
  'Delta': 'Δ',
  'Theta': 'Θ',
  'Lambda': 'Λ',
  'Xi': 'Ξ',
  'Pi': 'Π',
  'Sigma': 'Σ',
  'Upsilon': 'Υ',
  'Phi': 'Φ',
  'Psi': 'Ψ',
  'Omega': 'Ω',
  'infty': '∞',
  'pm': '±',
  'mp': '∓',
  'times': '×',
  'div': '÷',
  'cdot': '·',
  'ast': '∗',
  'star': '⋆',
  'circ': '∘',
  'bullet': '•',
  'oplus': '⊕',
  'otimes': '⊗',
  'leq': '≤',
  'le': '≤',
  'geq': '≥',
  'ge': '≥',
  'neq': '≠',
  'ne': '≠',
  'approx': '≈',
  'equiv': '≡',
  'cong': '≅',
  'sim': '∼',
  'simeq': '≃',
  'propto': '∝',
  'll': '≪',
  'gg': '≫',
  'in': '∈',
  'notin': '∉',
  'ni': '∋',
  'subset': '⊂',
  'supset': '⊃',
  'subseteq': '⊆',
  'supseteq': '⊇',
  'cup': '∪',
  'cap': '∩',
  'emptyset': '∅',
  'varnothing': '∅',
  'forall': '∀',
  'exists': '∃',
  'nexists': '∄',
  'neg': '¬',
  'land': '∧',
  'lor': '∨',
  'perp': '⊥',
  'parallel': '∥',
  'partial': '∂',
  'nabla': '∇',
  'to': '→',
  'rightarrow': '→',
  'leftarrow': '←',
  'leftrightarrow': '↔',
  'Rightarrow': '⇒',
  'Leftarrow': '⇐',
  'Leftrightarrow': '⇔',
  'implies': '⇒',
  'iff': '⇔',
  'mapsto': '↦',
  'uparrow': '↑',
  'downarrow': '↓',
  'cdots': '⋯',
  'dots': '…',
  'ldots': '…',
  'vdots': '⋮',
  'ddots': '⋱',
  'ell': 'ℓ',
  'hbar': 'ℏ',
  'angle': '∠',
  'triangle': '△',
  'langle': '⟨',
  'rangle': '⟩',
  'lfloor': '⌊',
  'rfloor': '⌋',
  'lceil': '⌈',
  'rceil': '⌉',
  '{': '{',
  '}': '}',
  '|': '‖',
  '%': '%',
  '&': '&',
  '#': '#',
  '_': '_',
  r'$': r'$',
};

const Map<String, String> _kBigOps = <String, String>{
  'sum': '∑',
  'prod': '∏',
  'coprod': '∐',
  'int': '∫',
  'iint': '∬',
  'iiint': '∭',
  'oint': '∮',
  'bigcup': '⋃',
  'bigcap': '⋂',
  'bigvee': '⋁',
  'bigwedge': '⋀',
  'lim': 'lim',
  'limsup': 'lim sup',
  'liminf': 'lim inf',
  'max': 'max',
  'min': 'min',
  'sup': 'sup',
  'inf': 'inf',
};

const Set<String> _kTextBigOps = <String>{
  'lim',
  'limsup',
  'liminf',
  'max',
  'min',
  'sup',
  'inf',
};

const Set<String> _kMathFunctions = <String>{
  'sin',
  'cos',
  'tan',
  'cot',
  'sec',
  'csc',
  'arcsin',
  'arccos',
  'arctan',
  'sinh',
  'cosh',
  'tanh',
  'coth',
  'log',
  'ln',
  'lg',
  'exp',
  'det',
  'dim',
  'ker',
  'rank',
  'tr',
  'arg',
  'deg',
  'gcd',
  'mod',
  'Pr',
};

const Set<String> _kRelationOrBinaryOps = <String>{
  '+',
  '-',
  '=',
  '<',
  '>',
  '±',
  '∓',
  '×',
  '÷',
  '·',
  '≤',
  '≥',
  '≠',
  '≈',
  '≡',
  '≅',
  '∼',
  '∝',
  '∈',
  '∉',
  '⊂',
  '⊃',
  '⊆',
  '⊇',
  '∪',
  '∩',
  '→',
  '←',
  '↔',
  '⇒',
  '⇐',
  '⇔',
  '↦',
};

const Map<String, String> _kBlackboardMap = <String, String>{
  'R': 'ℝ',
  'N': 'ℕ',
  'Z': 'ℤ',
  'Q': 'ℚ',
  'C': 'ℂ',
  'P': 'ℙ',
  'E': '𝔼',
  'F': '𝔽',
  'H': 'ℍ',
};

// ==================== 递归下降 LaTeX 解析器 ====================

class _LatexParser {
  _LatexParser(this.input);

  final String input;
  int pos = 0;

  bool get isAtEnd => pos >= input.length;

  void skipSpaces() {
    while (pos < input.length &&
        (input[pos] == ' ' ||
            input[pos] == '\t' ||
            input[pos] == '\n' ||
            input[pos] == '\r')) {
      pos += 1;
    }
  }

  _MathNode parseExpression({Set<String> stopAt = const <String>{}}) {
    final items = <_MathNode>[];
    while (!isAtEnd) {
      skipSpaces();
      if (isAtEnd) break;
      final ch = input[pos];
      if (stopAt.contains(ch)) break;
      if (ch == '\\') {
        if (input.startsWith(r'\right', pos) && stopAt.contains(r'\right')) {
          break;
        }
        if (input.startsWith(r'\end', pos) && stopAt.contains(r'\end')) {
          break;
        }
        if (input.startsWith(r'\\', pos) && stopAt.contains(r'\\')) {
          break;
        }
      }
      final node = parseScriptedAtom();
      if (node != null) items.add(node);
    }
    return items.length == 1 ? items.first : _MathRow(items);
  }

  _MathNode? parseScriptedAtom() {
    final base = parseAtom();
    if (base == null) return null;

    _MathNode? sub;
    _MathNode? sup;
    while (!isAtEnd) {
      skipSpaces();
      if (isAtEnd) break;
      final ch = input[pos];
      if (ch == '_' && sub == null) {
        pos += 1;
        sub = parseGroupOrAtom();
      } else if (ch == '^' && sup == null) {
        pos += 1;
        sup = parseGroupOrAtom();
      } else {
        break;
      }
    }

    if (sub == null && sup == null) return base;
    final isBigOp = base is _MathScript && base.isBigOp;
    final limits = base is _MathScript && base.limitsAboveBelow;
    final coreBase = base is _MathScript ? base.base : base;
    return _MathScript(
      base: coreBase,
      sub: sub,
      sup: sup,
      isBigOp: isBigOp,
      limitsAboveBelow: limits,
    );
  }

  _MathNode parseGroupOrAtom() {
    skipSpaces();
    if (isAtEnd) return const _MathRow(<_MathNode>[]);
    if (input[pos] == '{') {
      pos += 1;
      final expr = parseExpression(stopAt: const <String>{'}'});
      if (!isAtEnd && input[pos] == '}') pos += 1;
      return expr;
    }
    return parseAtom() ?? const _MathRow(<_MathNode>[]);
  }

  String _parseBracketOptional() {
    skipSpaces();
    if (isAtEnd || input[pos] != '[') return '';
    pos += 1;
    final start = pos;
    var depth = 0;
    while (pos < input.length) {
      if (input[pos] == '[') depth += 1;
      if (input[pos] == ']') {
        if (depth == 0) break;
        depth -= 1;
      }
      pos += 1;
    }
    final out = input.substring(start, pos);
    if (!isAtEnd && input[pos] == ']') pos += 1;
    return out;
  }

  String _parseRawBraceGroup() {
    skipSpaces();
    if (isAtEnd) return '';
    if (input[pos] != '{') {
      final ch = input[pos];
      pos += 1;
      return ch;
    }
    pos += 1;
    final start = pos;
    var depth = 0;
    while (pos < input.length) {
      if (input[pos] == r'\' && pos + 1 < input.length) {
        pos += 2;
        continue;
      }
      if (input[pos] == '{') depth += 1;
      if (input[pos] == '}') {
        if (depth == 0) break;
        depth -= 1;
      }
      pos += 1;
    }
    final out = input.substring(start, pos);
    if (!isAtEnd && input[pos] == '}') pos += 1;
    return out;
  }

  _MathNode? parseAtom() {
    skipSpaces();
    if (isAtEnd) return null;
    final ch = input[pos];

    if (ch == '{') {
      pos += 1;
      final inner = parseExpression(stopAt: const <String>{'}'});
      if (!isAtEnd && input[pos] == '}') pos += 1;
      return inner;
    }

    if (ch == '\\') {
      return _parseCommand();
    }

    if (ch == '}') {
      pos += 1;
      return null;
    }

    pos += 1;
    if (RegExp(r'[0-9]').hasMatch(ch)) {
      final buf = StringBuffer(ch);
      while (!isAtEnd && RegExp(r'[0-9.]').hasMatch(input[pos])) {
        buf.write(input[pos]);
        pos += 1;
      }
      return _MathToken(buf.toString());
    }
    if (RegExp(r'[A-Za-z]').hasMatch(ch)) {
      return _MathToken(ch, italic: true);
    }
    if (ch == '-') {
      return const _MathToken('−', isOperator: true);
    }
    if (_kRelationOrBinaryOps.contains(ch)) {
      return _MathToken(ch, isOperator: true);
    }
    return _MathToken(ch);
  }

  String _parseDelimiter() {
    skipSpaces();
    if (isAtEnd) return '';
    if (input[pos] == '.') {
      pos += 1;
      return '';
    }
    if (input[pos] == '\\') {
      pos += 1;
      if (isAtEnd) return '';
      if (RegExp(r'[A-Za-z]').hasMatch(input[pos])) {
        final start = pos;
        while (!isAtEnd && RegExp(r'[A-Za-z]').hasMatch(input[pos])) {
          pos += 1;
        }
        final cmd = input.substring(start, pos);
        return _kLatexSymbols[cmd] ?? cmd;
      }
      final sym = input[pos];
      pos += 1;
      return _kLatexSymbols[sym] ?? sym;
    }
    final ch = input[pos];
    pos += 1;
    return ch;
  }

  _MathNode? _parseCommand() {
    pos += 1; // consume '\'
    if (isAtEnd) return null;

    if (!RegExp(r'[A-Za-z]').hasMatch(input[pos])) {
      final sym = input[pos];
      pos += 1;
      if (sym == ',') return const _MathSpace(0.18);
      if (sym == ';') return const _MathSpace(0.30);
      if (sym == ':') return const _MathSpace(0.24);
      if (sym == ' ') return const _MathSpace(0.26);
      if (sym == '!') return const _MathSpace(0.0);
      if (sym == '\\') return const _MathToken('\n');
      return _MathToken(_kLatexSymbols[sym] ?? sym);
    }

    final start = pos;
    while (!isAtEnd && RegExp(r'[A-Za-z]').hasMatch(input[pos])) {
      pos += 1;
    }
    final cmd = input.substring(start, pos);

    switch (cmd) {
      case 'frac':
      case 'dfrac':
      case 'tfrac':
      case 'cfrac':
        final num = parseGroupOrAtom();
        final den = parseGroupOrAtom();
        return _MathFrac(num, den, showBar: true);

      case 'binom':
      case 'dbinom':
      case 'tbinom':
        final top = parseGroupOrAtom();
        final bot = parseGroupOrAtom();
        return _MathDelim('(', _MathFrac(top, bot, showBar: false), ')');

      case 'sqrt':
        final degStr = _parseBracketOptional();
        final deg = degStr.isNotEmpty
            ? _LatexParser(degStr).parseExpression()
            : null;
        final body = parseGroupOrAtom();
        return _MathRoot(body, degree: deg);

      case 'left':
        final left = _parseDelimiter();
        final inner = parseExpression(stopAt: const <String>{r'\right'});
        var right = '';
        if (input.startsWith(r'\right', pos)) {
          pos += r'\right'.length;
          right = _parseDelimiter();
        }
        return _MathDelim(left, inner, right);

      case 'begin':
        final env = _parseRawBraceGroup().trim();
        final rows = <List<_MathNode>>[];
        var currentRow = <_MathNode>[];
        while (!isAtEnd) {
          skipSpaces();
          if (input.startsWith(r'\end', pos)) {
            pos += r'\end'.length;
            _parseRawBraceGroup();
            break;
          }
          final cell = parseExpression(
            stopAt: const <String>{'&', r'\\', r'\end'},
          );
          currentRow.add(cell);
          skipSpaces();
          if (!isAtEnd && input[pos] == '&') {
            pos += 1;
            continue;
          }
          if (input.startsWith(r'\\', pos)) {
            pos += 2;
            rows.add(currentRow);
            currentRow = <_MathNode>[];
            continue;
          }
          if (input.startsWith(r'\end', pos)) {
            pos += r'\end'.length;
            _parseRawBraceGroup();
            break;
          }
          break;
        }
        if (currentRow.isNotEmpty) rows.add(currentRow);
        return _MathMatrix(rows, env);

      case 'text':
      case 'textrm':
      case 'mbox':
        return _MathToken(_parseRawBraceGroup(), isText: true);

      case 'mathrm':
      case 'operatorname':
        return _MathToken(_parseRawBraceGroup());

      case 'mathbf':
      case 'boldsymbol':
      case 'bm':
        return _MathToken(_parseRawBraceGroup(), bold: true);

      case 'mathtt':
        return _MathToken(_parseRawBraceGroup(), monospace: true);

      case 'mathbb':
        final raw = _parseRawBraceGroup();
        final mapped = raw.split('').map((c) => _kBlackboardMap[c] ?? c).join();
        return _MathToken(mapped);

      case 'mathcal':
      case 'mathfrak':
        return _MathToken(_parseRawBraceGroup(), italic: true, bold: true);

      case 'hat':
      case 'bar':
      case 'overline':
      case 'underline':
      case 'vec':
      case 'tilde':
      case 'dot':
      case 'ddot':
      case 'overbrace':
      case 'underbrace':
        return _MathAccent(parseGroupOrAtom(), cmd);

      case 'overset':
        final over = parseGroupOrAtom();
        final body = parseGroupOrAtom();
        return _MathScript(base: body, sup: over, limitsAboveBelow: true);

      case 'underset':
        final under = parseGroupOrAtom();
        final body = parseGroupOrAtom();
        return _MathScript(base: body, sub: under, limitsAboveBelow: true);

      case 'boxed':
        return _MathBoxed(parseGroupOrAtom());

      case 'quad':
        return const _MathSpace(1.0);
      case 'qquad':
        return const _MathSpace(2.0);
      case 'enspace':
        return const _MathSpace(0.5);
      case 'thinspace':
        return const _MathSpace(0.18);

      case 'displaystyle':
      case 'textstyle':
      case 'limits':
      case 'nolimits':
      case 'big':
      case 'Big':
      case 'bigg':
      case 'Bigg':
        return parseAtom();

      default:
        final bigOp = _kBigOps[cmd];
        if (bigOp != null) {
          return _MathScript(
            base: _MathToken(bigOp),
            isBigOp: true,
            limitsAboveBelow: _kTextBigOps.contains(cmd) ||
                cmd == 'sum' ||
                cmd == 'prod' ||
                cmd == 'coprod' ||
                cmd == 'bigcup' ||
                cmd == 'bigcap' ||
                cmd == 'bigvee' ||
                cmd == 'bigwedge',
          );
        }
        if (_kMathFunctions.contains(cmd)) {
          return _MathToken(cmd);
        }
        final sym = _kLatexSymbols[cmd];
        if (sym != null) {
          return _MathToken(
            sym,
            italic: RegExp(r'^[α-ωϵϑϖϱςφ]$').hasMatch(sym),
            isOperator: _kRelationOrBinaryOps.contains(sym),
          );
        }
        return _MathToken(cmd);
    }
  }
}

/// 将 LaTeX 数学表达式解析为内部 AST（供测试与渲染复用）。
Object parseLatexMath(String source) => _LatexParser(source.trim()).parseExpression();

// ==================== 同步测量与 2D 渲染 ====================

/// 同步精确测量 LaTeX 公式在给定基础样式下的宽高（与 `MathFormulaWidget` 严格同源）。
Size measureMathFormula(
  String source, {
  required TextStyle baseStyle,
  bool displayMode = false,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final ast = _LatexParser(source.trim()).parseExpression();
  final fontSize = baseStyle.fontSize ?? 13.5;
  final effectiveStyle = baseStyle.copyWith(
    fontSize: displayMode ? fontSize * 1.08 : fontSize,
    height: 1.15,
  );
  return _measureMathNode(
    ast,
    style: effectiveStyle,
    displayMode: displayMode,
    textScaler: textScaler,
  );
}

Size _measureMathNode(
  _MathNode node, {
  required TextStyle style,
  required bool displayMode,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final fs = style.fontSize ?? 13.5;

  switch (node) {
    case _MathSpace():
      return Size(fs * node.emFactor, fs);

    case _MathToken():
      final tp = TextPainter(
        text: TextSpan(
          text: node.text,
          style: _tokenTextStyle(node, style),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      final pad = node.isOperator ? fs * 0.24 : 0.0;
      final size = Size(tp.width + pad * 2, tp.height);
      tp.dispose();
      return size;

    case _MathRow():
      var w = 0.0;
      var h = textScaler.scale(fs) * 1.1;
      for (final item in node.items) {
        final s = _measureMathNode(
          item,
          style: style,
          displayMode: displayMode,
          textScaler: textScaler,
        );
        w += s.width;
        h = math.max(h, s.height);
      }
      return Size(w, h);

    case _MathFrac():
      final subStyle = style.copyWith(fontSize: math.max(8.5, fs * (displayMode ? 0.86 : 0.74)));
      final numS = _measureMathNode(
        node.numerator,
        style: subStyle,
        displayMode: false,
        textScaler: textScaler,
      );
      final denS = _measureMathNode(
        node.denominator,
        style: subStyle,
        displayMode: false,
        textScaler: textScaler,
      );
      final gap = node.showBar ? 3.2 : 2.5;
      return Size(
        math.max(numS.width, denS.width) + 6.0,
        numS.height + denS.height + gap * 2 + (node.showBar ? 1.2 : 0.0),
      );

    case _MathRoot():
      final bodyS = _measureMathNode(
        node.radicand,
        style: style,
        displayMode: displayMode,
        textScaler: textScaler,
      );
      final degS = node.degree == null
          ? Size.zero
          : _measureMathNode(
              node.degree!,
              style: style.copyWith(fontSize: math.max(7.5, fs * 0.56)),
              displayMode: false,
              textScaler: textScaler,
            );
      final signW = math.max(10.0, fs * 0.72) + math.max(0.0, degS.width - 4.0);
      return Size(
        signW + bodyS.width + 4.0,
        math.max(
          bodyS.height + 4.5,
          textScaler.scale(fs) * 1.35 + (degS.height > 0 ? 3.0 : 0.0),
        ),
      );

    case _MathScript():
      final isStacked = node.limitsAboveBelow && displayMode;
      final baseStyle = node.isBigOp && !_kTextBigOps.contains((node.base as _MathToken?)?.text ?? '')
          ? style.copyWith(fontSize: fs * (displayMode ? 1.48 : 1.18))
          : style;
      final scriptStyle = style.copyWith(fontSize: math.max(8.0, fs * 0.68));
      final baseS = _measureMathNode(
        node.base,
        style: baseStyle,
        displayMode: displayMode,
        textScaler: textScaler,
      );
      final subS = node.sub == null
          ? Size.zero
          : _measureMathNode(
              node.sub!,
              style: scriptStyle,
              displayMode: false,
              textScaler: textScaler,
            );
      final supS = node.sup == null
          ? Size.zero
          : _measureMathNode(
              node.sup!,
              style: scriptStyle,
              displayMode: false,
              textScaler: textScaler,
            );

      if (isStacked) {
        final w = math.max(baseS.width, math.max(subS.width, supS.width)) + 2.0;
        final h = baseS.height +
            (node.sup != null ? supS.height + 1.5 : 0.0) +
            (node.sub != null ? subS.height + 1.5 : 0.0);
        return Size(w, h);
      }
      final sideW = math.max(subS.width, supS.width);
      final extraH = (node.sup != null ? supS.height * 0.45 : 0.0) +
          (node.sub != null ? subS.height * 0.35 : 0.0);
      return Size(baseS.width + sideW + 1.0, baseS.height + extraH);

    case _MathDelim():
      final innerS = _measureMathNode(
        node.inner,
        style: style,
        displayMode: displayMode,
        textScaler: textScaler,
      );
      final dw = (node.left.isNotEmpty ? _delimWidth(node.left, innerS.height) + 3.0 : 0.0) +
          (node.right.isNotEmpty ? _delimWidth(node.right, innerS.height) + 3.0 : 0.0);
      return Size(
        innerS.width + dw + 2.0,
        math.max(innerS.height, textScaler.scale(fs) * 1.2),
      );

    case _MathAccent():
      final bodyS = _measureMathNode(
        node.body,
        style: style,
        displayMode: displayMode,
        textScaler: textScaler,
      );
      final extra = (node.kind == 'overbrace' || node.kind == 'underbrace')
          ? textScaler.scale(8.0)
          : (node.kind == 'overline' ||
                  node.kind == 'bar' ||
                  node.kind == 'underline')
              ? 5.5
              : textScaler.scale(5.5);
      return Size(bodyS.width + 2.0, bodyS.height + extra);

    case _MathMatrix():
      final colWidths = <double>[];
      var totalH = 0.0;
      final isCases = node.env == 'cases';
      for (var r = 0; r < node.rows.length; r++) {
        var rowH = textScaler.scale(fs) * 1.1;
        for (var c = 0; c < node.rows[r].length; c++) {
          final cs = _measureMathNode(
            node.rows[r][c],
            style: style,
            displayMode: false,
            textScaler: textScaler,
          );
          if (c >= colWidths.length) {
            colWidths.add(cs.width);
          } else {
            colWidths[c] = math.max(colWidths[c], cs.width);
          }
          rowH = math.max(rowH, cs.height);
        }
        totalH += rowH + (r > 0 ? 4.0 : 0.0);
      }
      final colGap = isCases ? 10.0 : 12.0;
      final innerW = colWidths.fold(0.0, (a, b) => a + b) +
          math.max(0, colWidths.length - 1) * colGap;
      final delimW = switch (node.env) {
        'pmatrix' || 'bmatrix' || 'Bmatrix' || 'vmatrix' || 'Vmatrix' => 14.0,
        'cases' => 10.0,
        _ => 0.0,
      };
      return Size(
        innerW + delimW + 4.0,
        math.max(textScaler.scale(fs) * 1.2, totalH + 4.0),
      );

    case _MathBoxed():
      final bodyS = _measureMathNode(
        node.body,
        style: style,
        displayMode: displayMode,
        textScaler: textScaler,
      );
      return Size(bodyS.width + 10.0, bodyS.height + 8.0);
  }
}

TextStyle _tokenTextStyle(_MathToken node, TextStyle base) {
  return base.copyWith(
    fontStyle: node.italic ? FontStyle.italic : FontStyle.normal,
    fontWeight: node.bold ? FontWeight.w700 : base.fontWeight,
    fontFamily: node.monospace
        ? 'Consolas'
        : (node.isText ? base.fontFamily : 'Georgia'),
    fontFamilyFallback: node.monospace
        ? const <String>['Consolas', 'Courier New', 'monospace']
        : const <String>[
            'Cambria Math',
            'STIX Two Math',
            'Segoe UI Symbol',
            'Georgia',
            'Microsoft YaHei UI',
            'MiSans',
            'serif',
          ],
  );
}

double _delimWidth(String d, double height) {
  if (d == '|' || d == '‖') return d == '‖' ? 7.0 : 5.0;
  return math.max(6.0, math.min(12.0, height * 0.22));
}

/// 纯 Flutter 2D LaTeX 数学公式渲染组件（零外部包、支持明暗/反白主题与语义标签）。
class MathFormulaWidget extends StatelessWidget {
  const MathFormulaWidget({
    super.key,
    required this.source,
    required this.baseStyle,
    this.displayMode = false,
  });

  final String source;
  final TextStyle baseStyle;
  final bool displayMode;

  @override
  Widget build(BuildContext context) {
    final ast = _LatexParser(source.trim()).parseExpression();
    final fontSize = baseStyle.fontSize ?? 13.5;
    final textScaler = MediaQuery.textScalerOf(context);
    final effectiveStyle = baseStyle.copyWith(
      fontSize: displayMode ? fontSize * 1.08 : fontSize,
      height: 1.15,
    );
    return Semantics(
      label: source.trim(),
      child: _buildMathNode(
        ast,
        style: effectiveStyle,
        displayMode: displayMode,
        textScaler: textScaler,
      ),
    );
  }

  Widget _buildMathNode(
    _MathNode node, {
    required TextStyle style,
    required bool displayMode,
    required TextScaler textScaler,
  }) {
    final fs = style.fontSize ?? 13.5;
    final color = style.color ?? Colors.black;

    switch (node) {
      case _MathSpace():
        return SizedBox(width: fs * node.emFactor, height: 1);

      case _MathToken():
        final pad = node.isOperator ? fs * 0.24 : 0.0;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: Text(
            node.text,
            style: _tokenTextStyle(node, style),
            softWrap: false,
          ),
        );

      case _MathRow():
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (final item in node.items)
              _buildMathNode(
                item,
                style: style,
                displayMode: displayMode,
                textScaler: textScaler,
              ),
          ],
        );

      case _MathFrac():
        final subStyle = style.copyWith(
          fontSize: math.max(8.5, fs * (displayMode ? 0.86 : 0.74)),
        );
        final numS = _measureMathNode(
          node.numerator,
          style: subStyle,
          displayMode: false,
          textScaler: textScaler,
        );
        final denS = _measureMathNode(
          node.denominator,
          style: subStyle,
          displayMode: false,
          textScaler: textScaler,
        );
        final barW = math.max(numS.width, denS.width) + 4.0;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildMathNode(
                node.numerator,
                style: subStyle,
                displayMode: false,
                textScaler: textScaler,
              ),
              SizedBox(height: node.showBar ? 2.5 : 3.0),
              if (node.showBar)
                Container(
                  width: barW,
                  height: math.max(0.9, fs * 0.075),
                  color: color,
                ),
              SizedBox(height: node.showBar ? 2.5 : 2.0),
              _buildMathNode(
                node.denominator,
                style: subStyle,
                displayMode: false,
                textScaler: textScaler,
              ),
            ],
          ),
        );

      case _MathRoot():
        final bodyS = _measureMathNode(
          node.radicand,
          style: style,
          displayMode: displayMode,
          textScaler: textScaler,
        );
        final degStyle = style.copyWith(fontSize: math.max(7.5, fs * 0.56));
        final degS = node.degree == null
            ? Size.zero
            : _measureMathNode(
                node.degree!,
                style: degStyle,
                displayMode: false,
                textScaler: textScaler,
              );
        final radicalLead = math.max(10.0, fs * 0.72);
        final degShift = math.max(0.0, degS.width - 4.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            CustomPaint(
              painter: _RadicalPainter(
                color: color,
                strokeWidth: math.max(0.9, fs * 0.075),
                leadWidth: radicalLead + degShift,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  radicalLead + degShift + 1.5,
                  3.2,
                  2.5,
                  1.2,
                ),
                child: _buildMathNode(
                  node.radicand,
                  style: style,
                  displayMode: displayMode,
                  textScaler: textScaler,
                ),
              ),
            ),
            if (node.degree != null)
              Positioned(
                left: 0.5,
                top: math.max(0.0, bodyS.height * 0.14 - degS.height * 0.3),
                child: _buildMathNode(
                  node.degree!,
                  style: degStyle,
                  displayMode: false,
                  textScaler: textScaler,
                ),
              ),
          ],
        );

      case _MathScript():
        final isStacked = node.limitsAboveBelow && displayMode;
        final isTextOp = node.base is _MathToken &&
            _kTextBigOps.contains((node.base as _MathToken).text);
        final baseStyle = node.isBigOp && !isTextOp
            ? style.copyWith(fontSize: fs * (displayMode ? 1.48 : 1.18))
            : style;
        final scriptStyle = style.copyWith(fontSize: math.max(8.0, fs * 0.68));

        if (isStacked) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (node.sup != null) ...[
                  _buildMathNode(
                    node.sup!,
                    style: scriptStyle,
                    displayMode: false,
                    textScaler: textScaler,
                  ),
                  const SizedBox(height: 1.0),
                ],
                _buildMathNode(
                  node.base,
                  style: baseStyle,
                  displayMode: displayMode,
                  textScaler: textScaler,
                ),
                if (node.sub != null) ...[
                  const SizedBox(height: 1.0),
                  _buildMathNode(
                    node.sub!,
                    style: scriptStyle,
                    displayMode: false,
                    textScaler: textScaler,
                  ),
                ],
              ],
            ),
          );
        }

        final baseS = _measureMathNode(
          node.base,
          style: baseStyle,
          displayMode: displayMode,
          textScaler: textScaler,
        );
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _buildMathNode(
              node.base,
              style: baseStyle,
              displayMode: displayMode,
              textScaler: textScaler,
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (node.sup != null)
                  Transform.translate(
                    offset: Offset(0, -baseS.height * (node.sub != null ? 0.08 : 0.24)),
                    child: _buildMathNode(
                      node.sup!,
                      style: scriptStyle,
                      displayMode: false,
                      textScaler: textScaler,
                    ),
                  ),
                if (node.sup != null && node.sub != null)
                  SizedBox(height: math.max(1.0, baseS.height * 0.14)),
                if (node.sub != null)
                  Transform.translate(
                    offset: Offset(0, baseS.height * (node.sup != null ? 0.08 : 0.24)),
                    child: _buildMathNode(
                      node.sub!,
                      style: scriptStyle,
                      displayMode: false,
                      textScaler: textScaler,
                    ),
                  ),
              ],
            ),
          ],
        );

      case _MathDelim():
        final innerS = _measureMathNode(
          node.inner,
          style: style,
          displayMode: displayMode,
          textScaler: textScaler,
        );
        final h = math.max(innerS.height, textScaler.scale(fs) * 1.2);
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (node.left.isNotEmpty)
              _buildScaledDelim(node.left, h, color, math.max(0.9, fs * 0.075)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.0),
              child: _buildMathNode(
                node.inner,
                style: style,
                displayMode: displayMode,
                textScaler: textScaler,
              ),
            ),
            if (node.right.isNotEmpty)
              _buildScaledDelim(node.right, h, color, math.max(0.9, fs * 0.075)),
          ],
        );

      case _MathAccent():
        final isUnder = node.kind == 'underline' || node.kind == 'underbrace';
        final isOverline = node.kind == 'overline' || node.kind == 'bar';
        final glyph = switch (node.kind) {
          'hat' => '^',
          'vec' => '→',
          'tilde' => '~',
          'dot' => '·',
          'ddot' => '··',
          _ => '',
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (!isUnder && isOverline)
              Container(
                margin: const EdgeInsets.only(bottom: 1.0),
                height: math.max(0.9, fs * 0.075),
                width: math.max(
                  8.0,
                  _measureMathNode(
                    node.body,
                    style: style,
                    displayMode: displayMode,
                    textScaler: textScaler,
                  ).width,
                ),
                color: color,
              )
            else if (!isUnder && glyph.isNotEmpty)
              Transform.translate(
                offset: const Offset(0, 5.0),
                child: Text(
                  glyph,
                  style: style.copyWith(fontSize: math.max(8.0, fs * 0.7), height: 0.7),
                ),
              )
            else if (node.kind == 'overbrace')
              Text(
                '⏞',
                style: style.copyWith(fontSize: math.max(9.0, fs * 0.8), height: 0.7),
              ),
            _buildMathNode(
              node.body,
              style: style,
              displayMode: displayMode,
              textScaler: textScaler,
            ),
            if (node.kind == 'underline')
              Container(
                margin: const EdgeInsets.only(top: 1.0),
                height: math.max(0.9, fs * 0.075),
                width: math.max(
                  8.0,
                  _measureMathNode(
                    node.body,
                    style: style,
                    displayMode: displayMode,
                    textScaler: textScaler,
                  ).width,
                ),
                color: color,
              )
            else if (node.kind == 'underbrace')
              Text(
                '⏟',
                style: style.copyWith(fontSize: math.max(9.0, fs * 0.8), height: 0.7),
              ),
          ],
        );

      case _MathMatrix():
        final isCases = node.env == 'cases';
        final colGap = isCases ? 10.0 : 12.0;
        final colCount = node.rows.fold<int>(0, (m, r) => math.max(m, r.length));
        final grid = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              (isCases || node.env == 'aligned') ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            for (var r = 0; r < node.rows.length; r++) ...[
              if (r > 0) const SizedBox(height: 4.0),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (var c = 0; c < colCount; c++) ...[
                    if (c > 0) SizedBox(width: colGap),
                    if (c < node.rows[r].length)
                      _buildMathNode(
                        node.rows[r][c],
                        style: style,
                        displayMode: false,
                        textScaler: textScaler,
                      ),
                  ],
                ],
              ),
            ],
          ],
        );
        final (leftDelim, rightDelim) = switch (node.env) {
          'pmatrix' => ('(', ')'),
          'bmatrix' => ('[', ']'),
          'Bmatrix' => ('{', '}'),
          'vmatrix' => ('|', '|'),
          'Vmatrix' => ('‖', '‖'),
          'cases' => ('{', ''),
          _ => ('', ''),
        };
        if (leftDelim.isEmpty && rightDelim.isEmpty) return grid;
        final gridSize = _measureMathNode(
          _MathMatrix(node.rows, 'matrix'),
          style: style,
          displayMode: false,
          textScaler: textScaler,
        );
        final h = math.max(textScaler.scale(fs) * 1.4, gridSize.height);
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (leftDelim.isNotEmpty)
              _buildScaledDelim(leftDelim, h, color, math.max(0.95, fs * 0.075)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2.0, vertical: 2.0),
              child: grid,
            ),
            if (rightDelim.isNotEmpty)
              _buildScaledDelim(rightDelim, h, color, math.max(0.95, fs * 0.075)),
          ],
        );

      case _MathBoxed():
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 3.0),
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 1.0),
            borderRadius: BorderRadius.circular(2),
          ),
          child: _buildMathNode(
            node.body,
            style: style,
            displayMode: displayMode,
            textScaler: textScaler,
          ),
        );
    }
  }

  Widget _buildScaledDelim(
    String delim,
    double height,
    Color color,
    double strokeWidth,
  ) {
    final w = _delimWidth(delim, height);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: SizedBox(
        width: w,
        height: height,
        child: CustomPaint(
          painter: _DelimiterPainter(
            delim: delim,
            color: color,
            strokeWidth: strokeWidth,
          ),
        ),
      ),
    );
  }
}

class _RadicalPainter extends CustomPainter {
  const _RadicalPainter({
    required this.color,
    required this.strokeWidth,
    required this.leadWidth,
  });

  final Color color;
  final double strokeWidth;
  final double leadWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final topY = 1.6;
    final botY = size.height - 1.5;
    final midX = math.max(3.5, leadWidth - 4.0);
    final tickStartX = math.max(0.5, midX - 6.0);
    final path = Path()
      ..moveTo(tickStartX, topY + (botY - topY) * 0.56)
      ..lineTo(tickStartX + 2.4, topY + (botY - topY) * 0.50)
      ..lineTo(midX - 1.0, botY)
      ..lineTo(leadWidth, topY)
      ..lineTo(size.width - 0.5, topY);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _RadicalPainter old) =>
      old.color != color ||
      old.strokeWidth != strokeWidth ||
      old.leadWidth != leadWidth;
}

class _DelimiterPainter extends CustomPainter {
  const _DelimiterPainter({
    required this.delim,
    required this.color,
    required this.strokeWidth,
  });

  final String delim;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;
    const pad = 1.0;

    switch (delim) {
      case '(':
        final path = Path()
          ..moveTo(w - pad, pad)
          ..quadraticBezierTo(pad, h * 0.5, w - pad, h - pad);
        canvas.drawPath(path, paint);
      case ')':
        final path = Path()
          ..moveTo(pad, pad)
          ..quadraticBezierTo(w - pad, h * 0.5, pad, h - pad);
        canvas.drawPath(path, paint);
      case '[':
        final path = Path()
          ..moveTo(w - pad, pad)
          ..lineTo(pad + 1.0, pad)
          ..lineTo(pad + 1.0, h - pad)
          ..lineTo(w - pad, h - pad);
        canvas.drawPath(path, paint);
      case ']':
        final path = Path()
          ..moveTo(pad, pad)
          ..lineTo(w - pad - 1.0, pad)
          ..lineTo(w - pad - 1.0, h - pad)
          ..lineTo(pad, h - pad);
        canvas.drawPath(path, paint);
      case '{':
        final cx = w * 0.55;
        final path = Path()
          ..moveTo(w - pad, pad)
          ..quadraticBezierTo(cx, pad, cx, h * 0.25)
          ..lineTo(cx, h * 0.42)
          ..quadraticBezierTo(cx, h * 0.5, pad, h * 0.5)
          ..quadraticBezierTo(cx, h * 0.5, cx, h * 0.58)
          ..lineTo(cx, h * 0.75)
          ..quadraticBezierTo(cx, h - pad, w - pad, h - pad);
        canvas.drawPath(path, paint);
      case '}':
        final cx = w * 0.45;
        final path = Path()
          ..moveTo(pad, pad)
          ..quadraticBezierTo(cx, pad, cx, h * 0.25)
          ..lineTo(cx, h * 0.42)
          ..quadraticBezierTo(cx, h * 0.5, w - pad, h * 0.5)
          ..quadraticBezierTo(cx, h * 0.5, cx, h * 0.58)
          ..lineTo(cx, h * 0.75)
          ..quadraticBezierTo(cx, h - pad, pad, h - pad);
        canvas.drawPath(path, paint);
      case '|':
        canvas.drawLine(Offset(w / 2, pad), Offset(w / 2, h - pad), paint);
      case '‖':
        canvas.drawLine(Offset(w * 0.32, pad), Offset(w * 0.32, h - pad), paint);
        canvas.drawLine(Offset(w * 0.68, pad), Offset(w * 0.68, h - pad), paint);
      default:
        final tp = TextPainter(
          text: TextSpan(
            text: delim,
            style: TextStyle(color: color, fontSize: math.min(h * 0.9, 18.0)),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset((w - tp.width) / 2, (h - tp.height) / 2));
        tp.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _DelimiterPainter old) =>
      old.delim != delim ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}
