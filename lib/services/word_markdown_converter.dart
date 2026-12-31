import 'dart:math' as math;

import 'rich_clipboard_service.dart';

/// Word / 富文本 / 公式剪贴板转 Markdown 结果。
class WordConversionResult {
  const WordConversionResult({
    required this.markdown,
    required this.converted,
    required this.hasMath,
    this.sourceKind,
  });

  final String markdown;
  final bool converted;
  final bool hasMath;
  final String? sourceKind;
}

/// 轻量级零依赖 XML / HTML 节点模型。
class _DomNode {
  _DomNode({
    required this.tag,
    this.text = '',
    Map<String, String>? attrs,
    List<_DomNode>? children,
  })  : attrs = attrs ?? <String, String>{},
        children = children ?? <_DomNode>[];

  /// 文本节点 `tag == '#text'`，文档根 `tag == '#root'`。
  final String tag;
  final String text;
  final Map<String, String> attrs;
  final List<_DomNode> children;

  bool get isText => tag == '#text';

  String get localName {
    final idx = tag.indexOf(':');
    return (idx >= 0 ? tag.substring(idx + 1) : tag).toLowerCase();
  }

  String? attr(String name) {
    final lower = name.toLowerCase();
    for (final entry in attrs.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
      final colon = entry.key.indexOf(':');
      if (colon >= 0 &&
          entry.key.substring(colon + 1).toLowerCase() == lower) {
        return entry.value;
      }
    }
    return null;
  }

  _DomNode? firstChild(String local) {
    final lower = local.toLowerCase();
    for (final c in children) {
      if (!c.isText && c.localName == lower) return c;
    }
    return null;
  }

  List<_DomNode> childrenByLocal(String local) {
    final lower = local.toLowerCase();
    return children.where((c) => !c.isText && c.localName == lower).toList();
  }

  String get textContent {
    if (isText) return text;
    final buf = StringBuffer();
    for (final c in children) {
      buf.write(c.textContent);
    }
    return buf.toString();
  }

  bool hasDescendant(String local) {
    final lower = local.toLowerCase();
    for (final c in children) {
      if (c.isText) continue;
      if (c.localName == lower || c.hasDescendant(lower)) return true;
    }
    return false;
  }
}

const Set<String> _kVoidHtmlTags = <String>{
  'area',
  'base',
  'br',
  'col',
  'embed',
  'hr',
  'img',
  'input',
  'link',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
};

const Set<String> _kRawTextTags = <String>{
  'script',
  'style',
  'title',
  'xml',
};

const Map<String, String> _kNamedEntities = <String, String>{
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'ensp': ' ',
  'emsp': ' ',
  'thinsp': ' ',
  'zwnj': '',
  'zwj': '',
  'shy': '',
  'ndash': '–',
  'mdash': '—',
  'hellip': '…',
  'middot': '·',
  'bull': '•',
  'plusmn': '±',
  'times': '×',
  'divide': '÷',
  'minus': '−',
  'le': '≤',
  'ge': '≥',
  'ne': '≠',
  'equiv': '≡',
  'asymp': '≈',
  'infin': '∞',
  'sum': '∑',
  'prod': '∏',
  'int': '∫',
  'part': '∂',
  'nabla': '∇',
  'radic': '√',
  'prop': '∝',
  'forall': '∀',
  'exist': '∃',
  'isin': '∈',
  'notin': '∉',
  'sub': '⊂',
  'sup': '⊃',
  'sube': '⊆',
  'supe': '⊇',
  'cap': '∩',
  'cup': '∪',
  'and': '∧',
  'or': '∨',
  'not': '¬',
  'oplus': '⊕',
  'otimes': '⊗',
  'perp': '⊥',
  'rarr': '→',
  'larr': '←',
  'harr': '↔',
  'rArr': '⇒',
  'lArr': '⇐',
  'hArr': '⇔',
  'deg': '°',
  'prime': '′',
  'sup2': '²',
  'sup3': '³',
  'frac12': '½',
  'frac14': '¼',
  'frac34': '¾',
  'alpha': 'α',
  'beta': 'β',
  'gamma': 'γ',
  'delta': 'δ',
  'epsilon': 'ε',
  'zeta': 'ζ',
  'eta': 'η',
  'theta': 'θ',
  'iota': 'ι',
  'kappa': 'κ',
  'lambda': 'λ',
  'mu': 'μ',
  'nu': 'ν',
  'xi': 'ξ',
  'omicron': 'ο',
  'pi': 'π',
  'rho': 'ρ',
  'sigmaf': 'ς',
  'sigma': 'σ',
  'tau': 'τ',
  'upsilon': 'υ',
  'phi': 'φ',
  'chi': 'χ',
  'psi': 'ψ',
  'omega': 'ω',
  'Alpha': 'Α',
  'Beta': 'Β',
  'Gamma': 'Γ',
  'Delta': 'Δ',
  'Epsilon': 'Ε',
  'Zeta': 'Ζ',
  'Eta': 'Η',
  'Theta': 'Θ',
  'Iota': 'Ι',
  'Kappa': 'Κ',
  'Lambda': 'Λ',
  'Mu': 'Μ',
  'Nu': 'Ν',
  'Xi': 'Ξ',
  'Omicron': 'Ο',
  'Pi': 'Π',
  'Rho': 'Ρ',
  'Sigma': 'Σ',
  'Tau': 'Τ',
  'Upsilon': 'Υ',
  'Phi': 'Φ',
  'Chi': 'Χ',
  'Psi': 'Ψ',
  'Omega': 'Ω',
};

const Map<String, String> _kUnicodeToLatex = <String, String>{
  'α': r'\alpha',
  'β': r'\beta',
  'γ': r'\gamma',
  'δ': r'\delta',
  'ε': r'\varepsilon',
  'ϵ': r'\epsilon',
  'ζ': r'\zeta',
  'η': r'\eta',
  'θ': r'\theta',
  'ϑ': r'\vartheta',
  'ι': r'\iota',
  'κ': r'\kappa',
  'λ': r'\lambda',
  'μ': r'\mu',
  'ν': r'\nu',
  'ξ': r'\xi',
  'π': r'\pi',
  'ϖ': r'\varpi',
  'ρ': r'\rho',
  'ϱ': r'\varrho',
  'ς': r'\varsigma',
  'σ': r'\sigma',
  'τ': r'\tau',
  'υ': r'\upsilon',
  'φ': r'\varphi',
  'ϕ': r'\phi',
  'χ': r'\chi',
  'ψ': r'\psi',
  'ω': r'\omega',
  'Γ': r'\Gamma',
  'Δ': r'\Delta',
  'Θ': r'\Theta',
  'Λ': r'\Lambda',
  'Ξ': r'\Xi',
  'Π': r'\Pi',
  'Σ': r'\Sigma',
  'Υ': r'\Upsilon',
  'Φ': r'\Phi',
  'Ψ': r'\Psi',
  'Ω': r'\Omega',
  '∞': r'\infty',
  '±': r'\pm',
  '∓': r'\mp',
  '×': r'\times',
  '÷': r'\div',
  '·': r'\cdot',
  '⋅': r'\cdot',
  '∗': r'\ast',
  '⋆': r'\star',
  '∘': r'\circ',
  '∙': r'\bullet',
  '−': '-',
  '–': '-',
  '≤': r'\leq',
  '≥': r'\geq',
  '≠': r'\neq',
  '≈': r'\approx',
  '≡': r'\equiv',
  '≅': r'\cong',
  '∼': r'\sim',
  '≃': r'\simeq',
  '∝': r'\propto',
  '≪': r'\ll',
  '≫': r'\gg',
  '∈': r'\in',
  '∉': r'\notin',
  '∋': r'\ni',
  '⊂': r'\subset',
  '⊃': r'\supset',
  '⊆': r'\subseteq',
  '⊇': r'\supseteq',
  '∪': r'\cup',
  '∩': r'\cap',
  '∅': r'\emptyset',
  '∀': r'\forall',
  '∃': r'\exists',
  '∄': r'\nexists',
  '¬': r'\neg',
  '∧': r'\land',
  '∨': r'\lor',
  '⊕': r'\oplus',
  '⊗': r'\otimes',
  '⊥': r'\perp',
  '∥': r'\parallel',
  '∂': r'\partial',
  '∇': r'\nabla',
  '∑': r'\sum',
  '∏': r'\prod',
  '∐': r'\coprod',
  '∫': r'\int',
  '∬': r'\iint',
  '∭': r'\iiint',
  '∮': r'\oint',
  '⋃': r'\bigcup',
  '⋂': r'\bigcap',
  '⋁': r'\bigvee',
  '⋀': r'\bigwedge',
  '→': r'\to',
  '←': r'\leftarrow',
  '↔': r'\leftrightarrow',
  '⇒': r'\Rightarrow',
  '⇐': r'\Leftarrow',
  '⇔': r'\Leftrightarrow',
  '↦': r'\mapsto',
  '↑': r'\uparrow',
  '↓': r'\downarrow',
  '⋯': r'\cdots',
  '…': r'\dots',
  '⋮': r'\vdots',
  '⋱': r'\ddots',
  '°': r'^\circ',
  '′': "'",
  '″': "''",
  'ℓ': r'\ell',
  'ℏ': r'\hbar',
  'ℝ': r'\mathbb{R}',
  'ℕ': r'\mathbb{N}',
  'ℤ': r'\mathbb{Z}',
  'ℚ': r'\mathbb{Q}',
  'ℂ': r'\mathbb{C}',
  '𝒫': r'\mathcal{P}',
  'ℒ': r'\mathcal{L}',
  'ℱ': r'\mathcal{F}',
  '⟨': r'\langle',
  '⟩': r'\rangle',
  '⌊': r'\lfloor',
  '⌋': r'\rfloor',
  '⌈': r'\lceil',
  '⌉': r'\rceil',
  '⁡': '', // Function application invisible char (U+2061)
  '⁢': '', // Invisible times (U+2062)
  '⁣': '', // Invisible separator (U+2063)
  '⁤': '', // Invisible plus (U+2064)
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
  'lim',
  'limsup',
  'liminf',
  'max',
  'min',
  'sup',
  'inf',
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

const Map<String, String> _kAccentMap = <String, String>{
  '\u0302': r'\hat',
  '^': r'\hat',
  '\u0304': r'\bar',
  '\u00AF': r'\bar',
  '\u203E': r'\bar',
  '\u0303': r'\tilde',
  '~': r'\tilde',
  '\u0307': r'\dot',
  '\u0308': r'\ddot',
  '\u20D7': r'\vec',
  '\u2192': r'\vec',
  '\u0306': r'\breve',
  '\u0301': r'\acute',
  '\u0300': r'\grave',
  '\u030C': r'\check',
};

/// 将 Microsoft Word / WPS / LibreOffice / 浏览器剪贴板中的 HTML、OMML、MathML
/// 及纯文本 UnicodeMath 自动转换为干净的 Markdown 与 LaTeX 公式（`$...$` / `$$...$$`）。
class WordMarkdownConverter {
  const WordMarkdownConverter._();

  /// 主入口：根据富剪贴板载荷自动择优转换。
  static WordConversionResult convert(RichClipboardPayload payload) {
    final plain = payload.plainText ?? '';

    if (payload.hasHtml) {
      final htmlResult = convertHtml(payload.html!, fallbackPlainText: plain);
      if (htmlResult.converted) return htmlResult;
    }

    if (payload.hasMathMl) {
      final latex = convertMathMl(payload.mathml!);
      if (latex.isNotEmpty) {
        final wrapped = _shouldDisplayLatex(latex) ? '\$\$\n$latex\n\$\$' : '\$$latex\$';
        return WordConversionResult(
          markdown: wrapped,
          converted: true,
          hasMath: true,
          sourceKind: 'mathml',
        );
      }
    }

    if (payload.hasPlainText) {
      return convertPlainText(plain);
    }

    return WordConversionResult(
      markdown: plain,
      converted: false,
      hasMath: false,
    );
  }

  /// 将 HTML（含 Word `CF_HTML` 片段与内嵌 OMML/MathML）转换为 Markdown。
  static WordConversionResult convertHtml(
    String rawHtml, {
    String fallbackPlainText = '',
  }) {
    final fragment = _extractCfHtmlFragment(rawHtml);
    final lower = rawHtml.toLowerCase();
    final isOfficeDoc = lower.contains('urn:schemas-microsoft-com:office:word') ||
        lower.contains('msonormal') ||
        lower.contains('msolistparagraph') ||
        lower.contains('msequation') ||
        lower.contains('<m:omath') ||
        lower.contains('microsoft word') ||
        lower.contains('wps office') ||
        lower.contains('libreoffice');
    final hasMathXml = lower.contains('<m:omath') ||
        lower.contains('<omath') ||
        lower.contains('<math') ||
        lower.contains('m:omathpara');
    final hasRichSemantic = RegExp(
      r'<(h[1-6]|table|ul|ol|strong|b|em|i|u|del|s|strike|mark|blockquote|pre|sup|sub|a\s[^>]*href)\b',
      caseSensitive: false,
    ).hasMatch(fragment);

    // 保护 IDE 语法高亮代码复制：纯 <div style="font-family: Consolas..."> 且无 Word/公式/语义标签时保持原文。
    final looksLikeIdeCode = !isOfficeDoc &&
        !hasMathXml &&
        !hasRichSemantic &&
        RegExp(
          r'font-family\s*:\s*[^;"<>]*(consolas|monospace|courier|fira code|jetbrains)',
          caseSensitive: false,
        ).hasMatch(fragment);
    if (looksLikeIdeCode) {
      return WordConversionResult(
        markdown: fallbackPlainText,
        converted: false,
        hasMath: false,
      );
    }

    // 如果没有 Word/公式特征，且纯文本本身已经是手写 Markdown，保持原文避免重复包裹。
    if (!isOfficeDoc && !hasMathXml && _looksLikeRawMarkdown(fallbackPlainText)) {
      return WordConversionResult(
        markdown: fallbackPlainText,
        converted: false,
        hasMath: false,
      );
    }

    if (!isOfficeDoc && !hasMathXml && !hasRichSemantic) {
      return WordConversionResult(
        markdown: fallbackPlainText,
        converted: false,
        hasMath: false,
      );
    }

    final preprocessed = _preprocessWordHtml(fragment);
    final root = _parseXmlOrHtml(preprocessed, isXml: false);
    final ctx = _HtmlToMdContext();
    final md = _cleanupMarkdown(_renderBlocks(root.children, ctx));
    if (md.trim().isEmpty) {
      return WordConversionResult(
        markdown: fallbackPlainText,
        converted: false,
        hasMath: false,
      );
    }

    // 检查是否真正带来了结构/格式/公式变化，防止普通纯文本网页段落无谓触发 toast。
    final normalizedPlain = fallbackPlainText.replaceAll('\r\n', '\n').trim();
    final meaningfulChange = ctx.hasMath ||
        ctx.hasFormatting ||
        (normalizedPlain.isNotEmpty && md.trim() != normalizedPlain);
    if (!meaningfulChange && !isOfficeDoc) {
      return WordConversionResult(
        markdown: fallbackPlainText,
        converted: false,
        hasMath: false,
      );
    }

    return WordConversionResult(
      markdown: md,
      converted: meaningfulChange || isOfficeDoc,
      hasMath: ctx.hasMath,
      sourceKind: ctx.hasMath
          ? 'word_math'
          : (isOfficeDoc ? 'word_html' : 'rich_html'),
    );
  }

  /// 将 OMML XML（`<m:oMath>` / `<m:oMathPara>`）转换为 LaTeX 字符串。
  static String convertOmml(String ommlXml) {
    final root = _parseXmlOrHtml(ommlXml, isXml: true);
    final node = _findFirstByLocal(root, 'omathpara') ??
        _findFirstByLocal(root, 'omath') ??
        root;
    return _normalizeLatex(_ommlToLatex(node));
  }

  /// 将 MathML XML（`<math>`）转换为 LaTeX 字符串。
  static String convertMathMl(String mathmlXml) {
    final root = _parseXmlOrHtml(mathmlXml, isXml: true);
    final mathNode = _findFirstByLocal(root, 'math') ?? root;

    // 优先提取内嵌 LaTeX 注释
    final texAnnotation = _findTexAnnotation(mathNode);
    if (texAnnotation != null && texAnnotation.trim().isNotEmpty) {
      return _normalizeLatex(texAnnotation);
    }
    final alt = mathNode.attr('alttext');
    if (alt != null && alt.trim().isNotEmpty && _looksLikeLatexBody(alt)) {
      return _normalizeLatex(alt);
    }

    return _normalizeLatex(_mathMlToLatex(mathNode));
  }

  /// 纯文本兜底：规范化 `\[...\]` / `\(...\)` 以及 Word UnicodeMath 线性公式。
  static WordConversionResult convertPlainText(String rawText) {
    final normalized = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (normalized.trim().isEmpty) {
      return WordConversionResult(
        markdown: rawText,
        converted: false,
        hasMath: false,
      );
    }

    var changed = false;
    var hasMath = false;

    // 保护已有代码围栏与行内代码，不对其做公式改写
    final lines = normalized.split('\n');
    final outLines = <String>[];
    var inFence = false;
    var inDisplayMath = false;

    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      if (trimmed.startsWith('```')) {
        inFence = !inFence;
        outLines.add(line);
        i += 1;
        continue;
      }
      if (inFence) {
        outLines.add(line);
        i += 1;
        continue;
      }
      if (trimmed == r'$$' || trimmed == r'$$') {
        inDisplayMath = !inDisplayMath;
        outLines.add(line);
        i += 1;
        continue;
      }
      if (inDisplayMath) {
        outLines.add(line);
        i += 1;
        continue;
      }

      // 多行 \[ ... \] 块级公式
      if (trimmed.startsWith(r'\[') && !trimmed.contains(r'\]')) {
        final buf = <String>[trimmed.substring(2)];
        var j = i + 1;
        var foundEnd = false;
        while (j < lines.length) {
          final l = lines[j].trim();
          final endIdx = l.indexOf(r'\]');
          if (endIdx >= 0) {
            buf.add(l.substring(0, endIdx));
            foundEnd = true;
            j += 1;
            break;
          }
          buf.add(l);
          j += 1;
        }
        if (foundEnd) {
          final body = buf.join('\n').trim();
          outLines.add(r'$$');
          outLines.add(body);
          outLines.add(r'$$');
          changed = true;
          hasMath = true;
          i = j;
          continue;
        }
      }

      var processed = line;

      // 单行 \[ ... \] 与 \( ... \)
      processed = processed.replaceAllMapped(
        RegExp(r'\\\[(.+?)\\\]'),
        (m) {
          changed = true;
          hasMath = true;
          final body = m.group(1)!.trim();
          return '\$\$\n$body\n\$\$';
        },
      );
      processed = processed.replaceAllMapped(
        RegExp(r'\\\((.+?)\\\)'),
        (m) {
          changed = true;
          hasMath = true;
          return '\$${m.group(1)!.trim()}\$';
        },
      );

      // Word UnicodeMath 线性公式检测（仅对含 Office 公式控制符或典型独立数学表达式的行转换）
      if (!processed.contains(r'$') &&
          !processed.contains('`') &&
          _shouldConvertUnicodeMathLine(processed)) {
        final latex = _convertUnicodeMathToLatex(processed.trim());
        if (latex.isNotEmpty) {
          final isDisplay = _shouldDisplayLatex(latex) ||
              processed.trim().startsWith('∫') ||
              processed.trim().startsWith('∑') ||
              processed.trim().startsWith('∏') ||
              processed.trim().startsWith('lim');
          processed = isDisplay ? '\$\$\n$latex\n\$\$' : '\$$latex\$';
          changed = true;
          hasMath = true;
        }
      }

      outLines.add(processed);
      i += 1;
    }

    if (!changed) {
      return WordConversionResult(
        markdown: rawText,
        converted: false,
        hasMath: false,
      );
    }

    return WordConversionResult(
      markdown: _cleanupMarkdown(outLines.join('\n')),
      converted: true,
      hasMath: hasMath,
      sourceKind: hasMath ? 'plain_math' : 'plain_text',
    );
  }

  // ==================== CF_HTML 预处理 ====================

  static String _extractCfHtmlFragment(String raw) {
    const startMarker = '<!--StartFragment-->';
    const endMarker = '<!--EndFragment-->';
    final sIdx = raw.indexOf(startMarker);
    final eIdx = raw.lastIndexOf(endMarker);
    if (sIdx >= 0 && eIdx > sIdx) {
      return raw.substring(sIdx + startMarker.length, eIdx);
    }

    // 回退处理仅有 StartHTML 头部的情况
    final headerEnd = RegExp(r'(?:^|\r?\n)<(html|!doctype|body|p|div|table|h[1-6]|m:)',
            caseSensitive: false)
        .firstMatch(raw);
    if (headerEnd != null && raw.startsWith('Version:')) {
      return raw.substring(headerEnd.start).trimLeft();
    }
    return raw;
  }

  static String _preprocessWordHtml(String html) {
    var out = html;

    // 1. 移除 Word 为公式生成的重复回退块（![if !msEquation]...![endif]）
    out = out.replaceAll(
      RegExp(
        r'<!\[if\s+!msEquation\]>[\s\S]*?<!\[endif\]>',
        caseSensitive: false,
      ),
      '',
    );
    out = out.replaceAll(
      RegExp(
        r'<!--\[if\s+!msEquation\]-->[\s\S]*?<!--\[endif\]-->',
        caseSensitive: false,
      ),
      '',
    );

    // 2. 解包 Word 条件注释中的 OMML 公式（<!--[if gte msEquation 12]>...<![endif]-->）
    out = out.replaceAllMapped(
      RegExp(
        r'<!--\[if\s+[^\]]*msEquation[^\]]*\]>([\s\S]*?)<!\[endif\]-->',
        caseSensitive: false,
      ),
      (m) => m.group(1)!,
    );
    out = out.replaceAllMapped(
      RegExp(
        r'<!--\[if\s+[^\]]*msEquation[^\]]*\]-->([\s\S]*?)<!--\[endif\]-->',
        caseSensitive: false,
      ),
      (m) => m.group(1)!,
    );

    // 3. 将 Word supportLists 项目符号注释标记转换为可识别占位属性，防止重复输出符号
    out = out.replaceAllMapped(
      RegExp(
        r'<!\[if\s+!supportLists\]>([\s\S]*?)<!\[endif\]>',
        caseSensitive: false,
      ),
      (m) {
        final marker = _stripTags(m.group(1)!).trim();
        final escaped = marker
            .replaceAll('&', '&amp;')
            .replaceAll('"', '&quot;')
            .replaceAll('<', '&lt;')
            .replaceAll('>', '&gt;');
        return '<span data-word-list-marker="$escaped"></span>';
      },
    );
    out = out.replaceAllMapped(
      RegExp(
        r'<!--\[if\s+!supportLists\]-->([\s\S]*?)<!--\[endif\]-->',
        caseSensitive: false,
      ),
      (m) {
        final marker = _stripTags(m.group(1)!).trim();
        final escaped = marker
            .replaceAll('&', '&amp;')
            .replaceAll('"', '&quot;')
            .replaceAll('<', '&lt;')
            .replaceAll('>', '&gt;');
        return '<span data-word-list-marker="$escaped"></span>';
      },
    );

    // 4. 清理其余 HTML 注释与 <o:p> 空段落标签
    out = out.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
    out = out.replaceAll(RegExp(r'</?o:p\b[^>]*>', caseSensitive: false), '');
    out = out.replaceAll(
      RegExp(r'<!\[[^\]]*\]>', caseSensitive: false),
      '',
    );

    return out;
  }

  static String _stripTags(String html) {
    return _decodeEntities(html.replaceAll(RegExp(r'<[^>]+>'), ' '));
  }

  // ==================== HTML → Markdown ====================

  static String _renderBlocks(List<_DomNode> nodes, _HtmlToMdContext ctx) {
    final blocks = <String>[];
    final inlineBuf = StringBuffer();

    void flushInline() {
      final text = _normalizeInlineSpaces(inlineBuf.toString());
      inlineBuf.clear();
      if (text.isNotEmpty) {
        blocks.add(text);
      }
    }

    for (final node in nodes) {
      if (node.isText) {
        inlineBuf.write(node.text);
        continue;
      }

      final local = node.localName;
      if (_kRawTextTags.contains(local)) continue;

      if (local == 'omathpara') {
        flushInline();
        final latex = _normalizeLatex(_ommlToLatex(node));
        if (latex.isNotEmpty) {
          ctx.hasMath = true;
          ctx.hasFormatting = true;
          blocks.add('\$\$\n$latex\n\$\$');
        }
        continue;
      }

      if (local == 'math' && node.attr('display')?.toLowerCase() == 'block') {
        flushInline();
        final latex = _normalizeLatex(_mathMlToLatex(node));
        if (latex.isNotEmpty) {
          ctx.hasMath = true;
          ctx.hasFormatting = true;
          blocks.add('\$\$\n$latex\n\$\$');
        }
        continue;
      }

      if (local == 'html' || local == 'body' || local == 'div' ||
          local == 'section' || local == 'article' || local == 'main' ||
          local == 'header' || local == 'footer' || local == 'span' &&
          _containsBlockChild(node)) {
        flushInline();
        final inner = _renderBlocks(node.children, ctx);
        if (inner.trim().isNotEmpty) blocks.add(inner);
        continue;
      }

      if (local == 'p') {
        flushInline();
        final pResult = _renderParagraph(node, ctx);
        if (pResult.isNotEmpty) blocks.add(pResult);
        continue;
      }

      if (RegExp(r'^h[1-6]$').hasMatch(local)) {
        flushInline();
        final level = int.parse(local.substring(1));
        final content = _normalizeInlineSpaces(_renderInlines(node.children, ctx));
        if (content.isNotEmpty) {
          ctx.hasFormatting = true;
          blocks.add('${'#' * level} $content');
        }
        continue;
      }

      if (local == 'ul' || local == 'ol') {
        flushInline();
        final listMd = _renderHtmlList(node, ordered: local == 'ol', depth: 0, ctx: ctx);
        if (listMd.isNotEmpty) {
          ctx.hasFormatting = true;
          blocks.add(listMd);
        }
        continue;
      }

      if (local == 'table') {
        flushInline();
        final tableMd = _renderTable(node, ctx);
        if (tableMd.isNotEmpty) {
          ctx.hasFormatting = true;
          blocks.add(tableMd);
        }
        continue;
      }

      if (local == 'blockquote') {
        flushInline();
        final inner = _renderBlocks(node.children, ctx);
        if (inner.trim().isNotEmpty) {
          ctx.hasFormatting = true;
          final quoted = inner
              .split('\n')
              .map((l) => l.trim().isEmpty ? '>' : '> $l')
              .join('\n');
          blocks.add(quoted);
        }
        continue;
      }

      if (local == 'pre') {
        flushInline();
        final codeText = node.textContent.replaceAll('\r\n', '\n').trimRight();
        if (codeText.trim().isNotEmpty) {
          ctx.hasFormatting = true;
          blocks.add('```\n$codeText\n```');
        }
        continue;
      }

      if (local == 'hr') {
        flushInline();
        ctx.hasFormatting = true;
        blocks.add('---');
        continue;
      }

      if (local == 'br') {
        flushInline();
        continue;
      }

      inlineBuf.write(_renderInlineNode(node, ctx));
    }

    flushInline();
    return blocks.join('\n\n');
  }

  static bool _containsBlockChild(_DomNode node) {
    const blockNames = <String>{
      'p',
      'div',
      'table',
      'ul',
      'ol',
      'pre',
      'blockquote',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
      'omathpara',
    };
    return node.children.any((c) => !c.isText && blockNames.contains(c.localName));
  }

  static String _renderParagraph(_DomNode node, _HtmlToMdContext ctx) {
    final cls = (node.attr('class') ?? '').toLowerCase();
    final style = (node.attr('style') ?? '').toLowerCase();

    // 若整段仅含单个 <m:oMath> / <m:oMathPara> 或 block <math>，作为独立公式块输出
    final nonEmpty = node.children.where((c) {
      if (c.isText) return c.text.trim().isNotEmpty;
      return !_kRawTextTags.contains(c.localName) &&
          c.attr('data-word-list-marker') == null;
    }).toList();
    if (nonEmpty.length == 1 && !nonEmpty.first.isText) {
      final only = nonEmpty.first.localName;
      if (only == 'omathpara' || only == 'omath') {
        final latex = _normalizeLatex(_ommlToLatex(nonEmpty.first));
        if (latex.isNotEmpty) {
          ctx.hasMath = true;
          ctx.hasFormatting = true;
          return '\$\$\n$latex\n\$\$';
        }
      }
      if (only == 'math') {
        final latex = _normalizeLatex(_mathMlToLatex(nonEmpty.first));
        if (latex.isNotEmpty) {
          ctx.hasMath = true;
          ctx.hasFormatting = true;
          return '\$\$\n$latex\n\$\$';
        }
      }
    }

    // 识别 Word 标题样式类名（MsoTitle / MsoHeading1..6）
    if (cls.contains('msotitle')) {
      final content = _normalizeInlineSpaces(_renderInlines(node.children, ctx));
      if (content.isNotEmpty) {
        ctx.hasFormatting = true;
        return '# $content';
      }
    }
    final headingCls = RegExp(r'msoheading([1-6])').firstMatch(cls);
    if (headingCls != null) {
      final level = int.parse(headingCls.group(1)!);
      final content = _normalizeInlineSpaces(_renderInlines(node.children, ctx));
      if (content.isNotEmpty) {
        ctx.hasFormatting = true;
        return '${'#' * level} $content';
      }
    }

    // 识别 Word MsoListParagraph 列表项
    final listMatch = RegExp(r'mso-list\s*:\s*[^;"]*level([1-9])').firstMatch(style);
    final markerNode = _findFirstWithAttr(node, 'data-word-list-marker');
    if (cls.contains('msolistparagraph') || listMatch != null || markerNode != null) {
      final level = listMatch != null ? int.parse(listMatch.group(1)!) - 1 : 0;
      final markerText = (markerNode?.attr('data-word-list-marker') ?? '').trim();
      final isOrdered = RegExp(
        r'^(?:\(?\d+[.)、]|\(?[a-zA-Z][.)]|[ivxIVX]+[.)]|[一二三四五六七八九十]+、)',
      ).hasMatch(markerText);
      final body = _normalizeInlineSpaces(_renderInlines(node.children, ctx));
      if (body.isNotEmpty) {
        ctx.hasFormatting = true;
        final indent = '  ' * math.max(0, level);
        final prefix = isOrdered
            ? (RegExp(r'^\d+[.)]').hasMatch(markerText)
                ? '${RegExp(r'^\d+').firstMatch(markerText)!.group(0)!}. '
                : '1. ')
            : '- ';
        return '$indent$prefix$body';
      }
      return '';
    }

    final raw = _renderInlines(node.children, ctx);
    return raw
        .split('\n')
        .map(_normalizeInlineSpaces)
        .where((l) => l.isNotEmpty)
        .join('\n');
  }

  static String _renderHtmlList(
    _DomNode listNode, {
    required bool ordered,
    required int depth,
    required _HtmlToMdContext ctx,
  }) {
    final lines = <String>[];
    var index = 1;
    final indent = '  ' * depth;
    for (final child in listNode.children) {
      if (child.isText || child.localName != 'li') continue;
      final inlineNodes = <_DomNode>[];
      final subLists = <_DomNode>[];
      for (final c in child.children) {
        if (!c.isText && (c.localName == 'ul' || c.localName == 'ol')) {
          subLists.add(c);
        } else {
          inlineNodes.add(c);
        }
      }
      final text = _normalizeInlineSpaces(_renderInlines(inlineNodes, ctx));
      if (text.isNotEmpty) {
        lines.add('$indent${ordered ? '${index++}.' : '-'} $text');
      }
      for (final sub in subLists) {
        final subMd = _renderHtmlList(
          sub,
          ordered: sub.localName == 'ol',
          depth: depth + 1,
          ctx: ctx,
        );
        if (subMd.isNotEmpty) lines.add(subMd);
      }
    }
    return lines.join('\n');
  }

  static String _renderTable(_DomNode tableNode, _HtmlToMdContext ctx) {
    final rowNodes = <_DomNode>[];
    void collectRows(_DomNode n) {
      for (final c in n.children) {
        if (c.isText) continue;
        if (c.localName == 'tr') {
          rowNodes.add(c);
        } else if (c.localName == 'thead' ||
            c.localName == 'tbody' ||
            c.localName == 'tfoot') {
          collectRows(c);
        }
      }
    }

    collectRows(tableNode);
    if (rowNodes.isEmpty) return '';

    final rows = <List<String>>[];
    var colCount = 0;
    for (final tr in rowNodes) {
      final cells = <String>[];
      for (final c in tr.children) {
        if (c.isText || (c.localName != 'td' && c.localName != 'th')) continue;
        final cellText = _normalizeInlineSpaces(_renderInlines(c.children, ctx))
            .replaceAll('\n', ' ')
            .replaceAll('|', r'\|');
        cells.add(cellText);
      }
      if (cells.isNotEmpty) {
        colCount = math.max(colCount, cells.length);
        rows.add(cells);
      }
    }
    if (rows.isEmpty || colCount == 0) return '';

    List<String> padRow(List<String> row) {
      if (row.length >= colCount) return row;
      return <String>[...row, ...List<String>.filled(colCount - row.length, '')];
    }

    final header = padRow(rows.first);
    final buf = StringBuffer();
    buf.writeln('| ${header.join(' | ')} |');
    buf.writeln('| ${List<String>.filled(colCount, '---').join(' | ')} |');
    for (var i = 1; i < rows.length; i++) {
      buf.writeln('| ${padRow(rows[i]).join(' | ')} |');
    }
    return buf.toString().trimRight();
  }

  static String _renderInlines(List<_DomNode> nodes, _HtmlToMdContext ctx) {
    final buf = StringBuffer();
    for (final node in nodes) {
      buf.write(_renderInlineNode(node, ctx));
    }
    return buf.toString();
  }

  static String _renderInlineNode(_DomNode node, _HtmlToMdContext ctx) {
    if (node.isText) return node.text;
    final local = node.localName;
    if (_kRawTextTags.contains(local)) return '';
    if (node.attr('data-word-list-marker') != null) return '';

    if (local == 'omathpara') {
      final latex = _normalizeLatex(_ommlToLatex(node));
      if (latex.isEmpty) return '';
      ctx.hasMath = true;
      ctx.hasFormatting = true;
      return '\n\$\$\n$latex\n\$\$\n';
    }
    if (local == 'omath') {
      final latex = _normalizeLatex(_ommlToLatex(node));
      if (latex.isEmpty) return '';
      ctx.hasMath = true;
      ctx.hasFormatting = true;
      return '\$$latex\$';
    }
    if (local == 'math') {
      final latex = _normalizeLatex(_mathMlToLatex(node));
      if (latex.isEmpty) return '';
      ctx.hasMath = true;
      ctx.hasFormatting = true;
      final isDisplay = node.attr('display')?.toLowerCase() == 'block';
      return isDisplay ? '\n\$\$\n$latex\n\$\$\n' : '\$$latex\$';
    }
    if (local == 'br') return '\n';
    if (local == 'img') {
      final alt = (node.attr('alt') ?? '').trim();
      return alt.isNotEmpty ? alt : '';
    }

    final inner = _renderInlines(node.children, ctx);
    if (inner.isEmpty) return '';

    final style = (node.attr('style') ?? '').toLowerCase();
    var result = inner;

    if (local == 'a') {
      final href = (node.attr('href') ?? '').trim();
      if (href.isNotEmpty &&
          (href.startsWith('http://') ||
              href.startsWith('https://') ||
              href.startsWith('mailto:'))) {
        ctx.hasFormatting = true;
        return '[$result]($href)';
      }
      return result;
    }

    if (local == 'code') {
      ctx.hasFormatting = true;
      final escaped = result.replaceAll('`', r'\`');
      return '`$escaped`';
    }

    if (local == 'sup') {
      final t = result.trim();
      if (t.isNotEmpty) {
        ctx.hasFormatting = true;
        ctx.hasMath = true;
        return '\$^{$t}\$';
      }
      return result;
    }
    if (local == 'sub') {
      final t = result.trim();
      if (t.isNotEmpty) {
        ctx.hasFormatting = true;
        ctx.hasMath = true;
        return '\$_{$t}\$';
      }
      return result;
    }

    final isBold = local == 'b' ||
        local == 'strong' ||
        RegExp(r'font-weight\s*:\s*(bold|bolder|[6-9]00)').hasMatch(style);
    final isItalic = local == 'i' ||
        local == 'em' ||
        RegExp(r'font-style\s*:\s*italic').hasMatch(style);
    final isStrike = local == 's' ||
        local == 'del' ||
        local == 'strike' ||
        style.contains('line-through');
    final isUnderline = local == 'u' ||
        RegExp(r'text-decoration[^;]*underline').hasMatch(style);
    final isHighlight = local == 'mark' ||
        style.contains('mso-highlight') ||
        (style.contains('background') &&
            RegExp(r'(yellow|#ff(?:f|e)|#fef|lime|aqua|cyan)').hasMatch(style));

    if (isBold && result.trim().isNotEmpty) {
      ctx.hasFormatting = true;
      result = _wrapPreservingEdges(result, '**', '**');
    }
    if (isItalic && result.trim().isNotEmpty) {
      ctx.hasFormatting = true;
      result = _wrapPreservingEdges(result, '*', '*');
    }
    if (isStrike && result.trim().isNotEmpty) {
      ctx.hasFormatting = true;
      result = _wrapPreservingEdges(result, '~~', '~~');
    }
    if (isUnderline && result.trim().isNotEmpty) {
      ctx.hasFormatting = true;
      result = _wrapPreservingEdges(result, '<u>', '</u>');
    }
    if (isHighlight && result.trim().isNotEmpty) {
      ctx.hasFormatting = true;
      result = _wrapPreservingEdges(result, '==', '==');
    }

    return result;
  }

  static String _wrapPreservingEdges(String text, String open, String close) {
    final match = RegExp(r'^(\s*)([\s\S]*?)(\s*)$').firstMatch(text);
    if (match == null) return '$open$text$close';
    final lead = match.group(1)!;
    final core = match.group(2)!;
    final trail = match.group(3)!;
    if (core.isEmpty) return text;
    return '$lead$open$core$close$trail';
  }

  // ==================== OMML → LaTeX ====================

  static String _ommlToLatex(_DomNode node) {
    if (node.isText) return _convertMathText(node.text);
    final local = node.localName;

    switch (local) {
      case 'omathpara':
        final parts = <String>[];
        for (final c in node.children) {
          if (c.isText || c.localName == 'omathparapr') continue;
          final s = _ommlToLatex(c).trim();
          if (s.isNotEmpty) parts.add(s);
        }
        return parts.join(r' \\ ');

      case 'omath':
      case 'e':
      case 'num':
      case 'den':
      case 'deg':
      case 'sub':
      case 'sup':
      case 'lim':
      case 'fname':
        return node.children.map(_ommlToLatex).join();

      case 'r':
        final rPr = node.firstChild('rpr');
        final scr = rPr?.firstChild('scr')?.attr('val')?.toLowerCase();
        final sty = rPr?.firstChild('sty')?.attr('val')?.toLowerCase();
        final rawText = node.children
            .where((c) => !c.isText && c.localName == 't')
            .map((c) => c.textContent)
            .join();
        if (rawText.isEmpty) return '';
        final converted = _convertMathText(rawText);
        if (scr == 'double-struck') return '\\mathbb{$converted}';
        if (scr == 'script') return '\\mathcal{$converted}';
        if (scr == 'fraktur') return '\\mathfrak{$converted}';
        if (sty == 'b' || sty == 'bi') return '\\mathbf{$converted}';
        if (sty == 'p' && RegExp(r'^[A-Za-z]+$').hasMatch(rawText)) {
          return '\\mathrm{$rawText}';
        }
        return converted;

      case 'f':
        final fPr = node.firstChild('fpr');
        final fType = fPr?.firstChild('type')?.attr('val')?.toLowerCase();
        final num = _ommlChildLatex(node, 'num');
        final den = _ommlChildLatex(node, 'den');
        if (fType == 'nobar') return '\\binom{$num}{$den}';
        if (fType == 'lin' || fType == 'skw') return '$num/$den';
        return '\\frac{$num}{$den}';

      case 'rad':
        final deg = _ommlChildLatex(node, 'deg').trim();
        final body = _ommlChildLatex(node, 'e');
        if (deg.isEmpty) return '\\sqrt{$body}';
        return '\\sqrt[$deg]{$body}';

      case 'ssup':
        final base = _wrapScriptBase(_ommlChildLatex(node, 'e'));
        final sup = _ommlChildLatex(node, 'sup');
        return '$base^{$sup}';

      case 'ssub':
        final base = _wrapScriptBase(_ommlChildLatex(node, 'e'));
        final sub = _ommlChildLatex(node, 'sub');
        return '${base}_{$sub}';

      case 'ssubsup':
        final base = _wrapScriptBase(_ommlChildLatex(node, 'e'));
        final sub = _ommlChildLatex(node, 'sub');
        final sup = _ommlChildLatex(node, 'sup');
        return '${base}_{$sub}^{$sup}';

      case 'spre':
        final sub = _ommlChildLatex(node, 'sub').trim();
        final sup = _ommlChildLatex(node, 'sup').trim();
        final body = _ommlChildLatex(node, 'e');
        final pre = StringBuffer('{');
        pre.write('}');
        if (sub.isNotEmpty) pre.write('_{$sub}');
        if (sup.isNotEmpty) pre.write('^{$sup}');
        return '${pre.toString()}$body';

      case 'nary':
        final nPr = node.firstChild('narypr');
        final chr = nPr?.firstChild('chr')?.attr('val') ?? '∫';
        final op = _kUnicodeToLatex[chr] ?? chr;
        final sub = _ommlChildLatex(node, 'sub').trim();
        final sup = _ommlChildLatex(node, 'sup').trim();
        final body = _ommlChildLatex(node, 'e').trim();
        final buf = StringBuffer(op);
        if (sub.isNotEmpty) buf.write('_{$sub}');
        if (sup.isNotEmpty) buf.write('^{$sup}');
        if (body.isNotEmpty) buf.write(' $body');
        return buf.toString();

      case 'd':
        final dPr = node.firstChild('dpr');
        final beg = dPr?.firstChild('begchr')?.attr('val') ?? '(';
        final end = dPr?.firstChild('endchr')?.attr('val') ?? ')';
        final sep = dPr?.firstChild('sepchr')?.attr('val') ?? '|';
        final elements = node.childrenByLocal('e');

        // 矩阵与分段函数环境识别
        if (elements.length == 1) {
          final mNode = elements.first.firstChild('m');
          if (mNode != null) {
            final env = _matrixEnvForDelimiters(beg, end);
            if (env != null) {
              return _ommlMatrixToLatex(mNode, env);
            }
          }
          final eqArr = elements.first.firstChild('eqarr');
          if (eqArr != null && beg == '{' && end.isEmpty) {
            return _ommlEqArrToLatex(eqArr, 'cases');
          }
        }

        final inner = elements.map(_ommlToLatex).join(' ${_latexDelim(sep)} ');
        final left = beg.isEmpty ? r'\left.' : '\\left${_latexDelim(beg)}';
        final right = end.isEmpty ? r'\right.' : '\\right${_latexDelim(end)}';
        return '$left $inner $right';

      case 'func':
        final fname = _ommlChildLatex(node, 'fname').trim();
        final body = _ommlChildLatex(node, 'e');
        final formattedName = _formatFunctionName(fname);
        return '$formattedName $body';

      case 'limlow':
        final body = _ommlChildLatex(node, 'e').trim();
        final lim = _ommlChildLatex(node, 'lim').trim();
        if (body == 'lim' || body == r'\lim') {
          return '\\lim_{$lim}';
        }
        return '\\underset{$lim}{$body}';

      case 'limupp':
        final body = _ommlChildLatex(node, 'e').trim();
        final lim = _ommlChildLatex(node, 'lim').trim();
        return '\\overset{$lim}{$body}';

      case 'acc':
        final accPr = node.firstChild('accpr');
        final chr = accPr?.firstChild('chr')?.attr('val') ?? '\u0302';
        final cmd = _kAccentMap[chr] ?? r'\hat';
        final body = _ommlChildLatex(node, 'e');
        return '$cmd{$body}';

      case 'bar':
        final barPr = node.firstChild('barpr');
        final pos = barPr?.firstChild('pos')?.attr('val')?.toLowerCase();
        final body = _ommlChildLatex(node, 'e');
        return pos == 'bot' ? '\\underline{$body}' : '\\overline{$body}';

      case 'groupchr':
        final gPr = node.firstChild('groupchrpr');
        final chr = gPr?.firstChild('chr')?.attr('val') ?? '\u23DF';
        final pos = gPr?.firstChild('pos')?.attr('val')?.toLowerCase();
        final body = _ommlChildLatex(node, 'e');
        if (chr == '\u23DE' || pos == 'top') return '\\overbrace{$body}';
        return '\\underbrace{$body}';

      case 'm':
        return _ommlMatrixToLatex(node, 'matrix');

      case 'eqarr':
        return _ommlEqArrToLatex(node, 'aligned');

      case 'borderbox':
        return '\\boxed{${_ommlChildLatex(node, 'e')}}';

      case 'box':
        return _ommlChildLatex(node, 'e');

      case 'omathpr':
      case 'omathparapr':
      case 'fpr':
      case 'radpr':
      case 'narypr':
      case 'dpr':
      case 'accpr':
      case 'barpr':
      case 'groupchrpr':
      case 'mpr':
      case 'rpr':
      case 'ctrlpr':
      case 'argpr':
      case 'sSubPr':
      case 'sSupPr':
      case 'sSubSupPr':
      case 'sPrePr':
      case 'funcpr':
      case 'eqarrpr':
      case 'limlowpr':
      case 'limupppr':
      case 'borderboxpr':
      case 'boxpr':
        return '';

      default:
        return node.children.map(_ommlToLatex).join();
    }
  }

  static String _ommlChildLatex(_DomNode parent, String childLocal) {
    final child = parent.firstChild(childLocal);
    if (child == null) return '';
    return _ommlToLatex(child);
  }

  static String _ommlMatrixToLatex(_DomNode mNode, String env) {
    final rows = <String>[];
    for (final mr in mNode.childrenByLocal('mr')) {
      final cells = mr.childrenByLocal('e').map((e) => _ommlToLatex(e).trim());
      rows.add(cells.join(' & '));
    }
    return '\\begin{$env}\n${rows.join(r' \\ ' '\n')}\n\\end{$env}';
  }

  static String _ommlEqArrToLatex(_DomNode eqNode, String env) {
    final rows = eqNode
        .childrenByLocal('e')
        .map((e) => _ommlToLatex(e).trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return '\\begin{$env}\n${rows.join(r' \\ ' '\n')}\n\\end{$env}';
  }

  static String? _matrixEnvForDelimiters(String beg, String end) {
    if (beg == '(' && end == ')') return 'pmatrix';
    if (beg == '[' && end == ']') return 'bmatrix';
    if (beg == '{' && end == '}') return 'Bmatrix';
    if (beg == '|' && end == '|') return 'vmatrix';
    if ((beg == '‖' || beg == r'\|') && (end == '‖' || end == r'\|')) {
      return 'Vmatrix';
    }
    if (beg == '{' && end.isEmpty) return 'cases';
    return null;
  }

  static String _latexDelim(String d) {
    return switch (d) {
      '{' => r'\{',
      '}' => r'\}',
      '‖' => r'\|',
      '⟨' => r'\langle',
      '⟩' => r'\rangle',
      '⌊' => r'\lfloor',
      '⌋' => r'\rfloor',
      '⌈' => r'\lceil',
      '⌉' => r'\rceil',
      _ => d,
    };
  }

  static String _formatFunctionName(String name) {
    final plain = name.replaceAll(r'\mathrm{', '').replaceAll('}', '').trim();
    if (_kMathFunctions.contains(plain)) return '\\$plain';
    return name;
  }

  // ==================== MathML → LaTeX ====================

  static String _mathMlToLatex(_DomNode node) {
    if (node.isText) return _convertMathText(node.text);
    final local = node.localName;

    switch (local) {
      case 'math':
      case 'mrow':
      case 'mstyle':
      case 'mpadded':
      case 'semantics':
        final parts = <String>[];
        for (final c in node.children) {
          if (!c.isText &&
              (c.localName == 'annotation' || c.localName == 'annotation-xml')) {
            continue;
          }
          parts.add(_mathMlToLatex(c));
        }
        return parts.join();

      case 'mi':
        final txt = node.textContent.trim();
        if (txt.isEmpty) return '';
        final mapped = _convertMathText(txt);
        if (_kMathFunctions.contains(txt)) return '\\$txt';
        return mapped;

      case 'mn':
        return node.textContent.trim();

      case 'mo':
        return _convertMathText(node.textContent.trim());

      case 'mtext':
        final txt = node.textContent.trim();
        return txt.isEmpty ? '' : '\\text{$txt}';

      case 'mspace':
        return r'\,';

      case 'mfrac':
        final kids = _elementKids(node);
        if (kids.length >= 2) {
          final num = _mathMlToLatex(kids[0]);
          final den = _mathMlToLatex(kids[1]);
          final lt = node.attr('linethickness');
          if (lt == '0' || lt == '0px') return '\\binom{$num}{$den}';
          return '\\frac{$num}{$den}';
        }
        return kids.map(_mathMlToLatex).join();

      case 'msqrt':
        return '\\sqrt{${node.children.map(_mathMlToLatex).join()}}';

      case 'mroot':
        final kids = _elementKids(node);
        if (kids.length >= 2) {
          return '\\sqrt[${_mathMlToLatex(kids[1])}]{${_mathMlToLatex(kids[0])}}';
        }
        return '\\sqrt{${kids.map(_mathMlToLatex).join()}}';

      case 'msup':
        final kids = _elementKids(node);
        if (kids.length >= 2) {
          return '${_wrapScriptBase(_mathMlToLatex(kids[0]))}^{${_mathMlToLatex(kids[1])}}';
        }
        return kids.map(_mathMlToLatex).join();

      case 'msub':
        final kids = _elementKids(node);
        if (kids.length >= 2) {
          return '${_wrapScriptBase(_mathMlToLatex(kids[0]))}_{${_mathMlToLatex(kids[1])}}';
        }
        return kids.map(_mathMlToLatex).join();

      case 'msubsup':
        final kids = _elementKids(node);
        if (kids.length >= 3) {
          return '${_wrapScriptBase(_mathMlToLatex(kids[0]))}_{${_mathMlToLatex(kids[1])}}^{${_mathMlToLatex(kids[2])}}';
        }
        return kids.map(_mathMlToLatex).join();

      case 'munder':
        final kids = _elementKids(node);
        if (kids.length >= 2) {
          final base = _mathMlToLatex(kids[0]).trim();
          final under = _mathMlToLatex(kids[1]).trim();
          if (base == r'\lim' || base == 'lim' || base == r'\sum' || base == r'\prod' || base == r'\int') {
            return '${base}_{$under}';
          }
          return '\\underset{$under}{$base}';
        }
        return kids.map(_mathMlToLatex).join();

      case 'mover':
        final kids = _elementKids(node);
        if (kids.length >= 2) {
          final base = _mathMlToLatex(kids[0]).trim();
          final over = _mathMlToLatex(kids[1]).trim();
          final acc = _kAccentMap[over];
          if (acc != null) return '$acc{$base}';
          if (base == r'\sum' || base == r'\prod' || base == r'\int') {
            return '$base^{$over}';
          }
          return '\\overset{$over}{$base}';
        }
        return kids.map(_mathMlToLatex).join();

      case 'munderover':
        final kids = _elementKids(node);
        if (kids.length >= 3) {
          final base = _mathMlToLatex(kids[0]).trim();
          final under = _mathMlToLatex(kids[1]).trim();
          final over = _mathMlToLatex(kids[2]).trim();
          return '${base}_{$under}^{$over}';
        }
        return kids.map(_mathMlToLatex).join();

      case 'mfenced':
        final open = node.attr('open') ?? '(';
        final close = node.attr('close') ?? ')';
        final sep = node.attr('separators') ?? ',';
        final kids = _elementKids(node);
        if (kids.length == 1 && kids.first.localName == 'mtable') {
          final env = _matrixEnvForDelimiters(open, close);
          if (env != null) return _mathMlTableToLatex(kids.first, env);
        }
        final body = kids.map(_mathMlToLatex).join('$sep ');
        return '\\left${_latexDelim(open)} $body \\right${_latexDelim(close)}';

      case 'mtable':
        return _mathMlTableToLatex(node, 'matrix');

      default:
        return node.children.map(_mathMlToLatex).join();
    }
  }

  static String _mathMlTableToLatex(_DomNode tableNode, String env) {
    final rows = <String>[];
    for (final mtr in tableNode.childrenByLocal('mtr')) {
      final cells = mtr.childrenByLocal('mtd').map((mtd) => _mathMlToLatex(mtd).trim());
      rows.add(cells.join(' & '));
    }
    return '\\begin{$env}\n${rows.join(r' \\ ' '\n')}\n\\end{$env}';
  }

  static List<_DomNode> _elementKids(_DomNode node) {
    return node.children.where((c) => !c.isText).toList();
  }

  static String? _findTexAnnotation(_DomNode node) {
    for (final c in node.children) {
      if (c.isText) continue;
      if (c.localName == 'annotation') {
        final enc = (c.attr('encoding') ?? '').toLowerCase();
        if (enc.contains('tex')) return c.textContent;
      }
      final nested = _findTexAnnotation(c);
      if (nested != null) return nested;
    }
    return null;
  }

  // ==================== UnicodeMath 线性公式兜底 ====================

  static bool _shouldConvertUnicodeMathLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return false;
    // 含 Word 专用线性公式控制符时直接转换
    if (RegExp(r'[▒〖〗┬┴⁡■█⁄]').hasMatch(trimmed)) return true;
    // 排除明显自然语言句子（包含大量中文且不含典型数学结构）
    final cjkCount = RegExp(r'[\u4e00-\u9fff]').allMatches(trimmed).length;
    if (cjkCount > 2) return false;
    // 典型独立公式特征：积分/求和/连乘/极限/根式分式/上标下标
    return RegExp(
      r'^(?:[∫∬∭∮∑∏∐]\s*[_^]|lim\s*[_(\[]|√\s*\(|[^\s]+=.*(?:√|\^|\/|±|≤|≥|∞|∑|∫))',
    ).hasMatch(trimmed);
  }

  static String _convertUnicodeMathToLatex(String input) {
    var s = input
        .replaceAll('⁡', ' ')
        .replaceAll('⁢', '')
        .replaceAll('⁄', '/')
        .replaceAll('〖', '{')
        .replaceAll('〗', '}');

    // 处理 lim┬(x→0) / ∑_(i=1)^n▒ 风格
    s = s.replaceAll('┬', '_').replaceAll('┴', '^').replaceAll('▒', ' ');

    // 转换符号为 LaTeX
    s = _convertMathText(s);

    // √(expr) -> \sqrt{expr}
    s = _replaceDelimitedPrefix(s, '√', (inner) => '\\sqrt{$inner}');

    // 将简单括弧分式 (a)/(b) 或 token/token 转换为 \frac{a}{b}
    s = s.replaceAllMapped(
      RegExp(r'\(([^()]+)\)\s*/\s*\(([^()]+)\)'),
      (m) => '\\frac{${m.group(1)!.trim()}}{${m.group(2)!.trim()}}',
    );
    s = s.replaceAllMapped(
      RegExp(r'\(([^()]+)\)\s*/\s*([A-Za-z0-9]+)'),
      (m) => '\\frac{${m.group(1)!.trim()}}{${m.group(2)!.trim()}}',
    );

    // 规范化 _(expr) -> _{expr} 与 ^(expr) -> ^{expr}
    s = _replaceDelimitedPrefix(s, '_', (inner) => '_{$inner}');
    s = _replaceDelimitedPrefix(s, '^', (inner) => '^{$inner}');

    // 确保已知函数带反斜杠
    for (final fn in _kMathFunctions) {
      s = s.replaceAllMapped(
        RegExp('(?<![\\\\A-Za-z])$fn(?![A-Za-z])'),
        (m) => '\\$fn',
      );
    }

    return _normalizeLatex(s);
  }

  static String _replaceDelimitedPrefix(
    String input,
    String prefix,
    String Function(String inner) builder,
  ) {
    final buf = StringBuffer();
    var i = 0;
    while (i < input.length) {
      if (input.startsWith(prefix, i) &&
          i + prefix.length < input.length &&
          input[i + prefix.length] == '(') {
        final start = i + prefix.length;
        var depth = 0;
        var j = start;
        while (j < input.length) {
          if (input[j] == '(') depth += 1;
          if (input[j] == ')') {
            depth -= 1;
            if (depth == 0) break;
          }
          j += 1;
        }
        if (depth == 0 && j < input.length) {
          buf.write(builder(input.substring(start + 1, j)));
          i = j + 1;
          continue;
        }
      }
      buf.write(input[i]);
      i += 1;
    }
    return buf.toString();
  }

  // ==================== 通用文本/LaTeX 辅助 ====================

  static String _convertMathText(String raw) {
    final buf = StringBuffer();
    for (final rune in raw.runes) {
      final ch = String.fromCharCode(rune);
      final mapped = _kUnicodeToLatex[ch];
      if (mapped != null) {
        if (mapped.startsWith(r'\') &&
            buf.isNotEmpty &&
            RegExp(r'[A-Za-z]$').hasMatch(buf.toString())) {
          buf.write(' ');
        }
        buf.write(mapped);
        if (mapped.startsWith(r'\')) {
          buf.write(' ');
        }
      } else {
        buf.write(ch);
      }
    }
    return buf.toString();
  }

  static String _wrapScriptBase(String base) {
    final t = base.trim();
    if (t.isEmpty) return '{}';
    if (t.length == 1) return t;
    if (t.startsWith('{') && t.endsWith('}')) return t;
    if (RegExp(r'^\\[A-Za-z]+$').hasMatch(t)) return t;
    return '{$t}';
  }

  static String _normalizeLatex(String latex) {
    return latex
        .replaceAllMapped(RegExp(r'\s+([_^])'), (m) => m.group(1)!)
        .replaceAllMapped(RegExp(r'([\\][A-Za-z]+)\s+\{'), (m) => '${m.group(1)!}{')
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .replaceAllMapped(RegExp(r'\s+([,.;:!?])'), (m) => m.group(1)!)
        .trim();
  }

  static bool _shouldDisplayLatex(String latex) {
    return latex.contains(r'\begin{') ||
        latex.contains(r'\\') ||
        latex.length > 48;
  }

  static bool _looksLikeLatexBody(String text) {
    return text.contains(r'\') || text.contains('^') || text.contains('_');
  }

  static bool _looksLikeRawMarkdown(String plainText) {
    final trimmed = plainText.trim();
    if (trimmed.isEmpty) return false;
    return RegExp(
      r'(^|\n)(#{1,6}\s+|```|\$\$|[-*+]\s+\[[ xX]\]\s+|\|.+\|\s*\n\s*\|[-:| ]+\|)',
    ).hasMatch(trimmed);
  }

  static String _normalizeInlineSpaces(String text) {
    return text
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'[ \t\r]+'), ' ')
        .trim();
  }

  static String _cleanupMarkdown(String md) {
    return md
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'[ \t]+\n'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static _DomNode? _findFirstByLocal(_DomNode node, String local) {
    final target = local.toLowerCase();
    for (final c in node.children) {
      if (c.isText) continue;
      if (c.localName == target) return c;
      final nested = _findFirstByLocal(c, target);
      if (nested != null) return nested;
    }
    return null;
  }

  static _DomNode? _findFirstWithAttr(_DomNode node, String attrName) {
    for (final c in node.children) {
      if (c.isText) continue;
      if (c.attr(attrName) != null) return c;
      final nested = _findFirstWithAttr(c, attrName);
      if (nested != null) return nested;
    }
    return null;
  }

  // ==================== 轻量级 XML/HTML 解析器 ====================

  static _DomNode _parseXmlOrHtml(String input, {required bool isXml}) {
    final root = _DomNode(tag: '#root');
    final stack = <_DomNode>[root];
    final len = input.length;
    var i = 0;

    while (i < len) {
      final lt = input.indexOf('<', i);
      if (lt < 0) {
        final rawText = input.substring(i);
        if (rawText.isNotEmpty) {
          stack.last.children.add(_DomNode(tag: '#text', text: _decodeEntities(rawText)));
        }
        break;
      }

      if (lt > i) {
        final rawText = input.substring(i, lt);
        stack.last.children.add(_DomNode(tag: '#text', text: _decodeEntities(rawText)));
      }

      // 注释 <!-- ... -->
      if (input.startsWith('<!--', lt)) {
        final end = input.indexOf('-->', lt + 4);
        i = end >= 0 ? end + 3 : len;
        continue;
      }
      // 处理指令 / 声明 <?...?> 或 <!...>
      if (input.startsWith('<?', lt) || input.startsWith('<!', lt)) {
        final end = input.indexOf('>', lt + 2);
        i = end >= 0 ? end + 1 : len;
        continue;
      }

      final gt = _findTagEnd(input, lt + 1);
      if (gt < 0) {
        stack.last.children.add(_DomNode(tag: '#text', text: _decodeEntities(input.substring(lt))));
        break;
      }

      var rawTag = input.substring(lt + 1, gt).trim();
      i = gt + 1;
      if (rawTag.isEmpty) continue;

      if (rawTag.startsWith('/')) {
        final closeName = rawTag.substring(1).trim().toLowerCase();
        for (var s = stack.length - 1; s >= 1; s--) {
          final current = stack[s];
          if (current.tag.toLowerCase() == closeName ||
              current.localName == _localOf(closeName)) {
            stack.removeRange(s, stack.length);
            break;
          }
        }
        continue;
      }

      var selfClosing = false;
      if (rawTag.endsWith('/')) {
        selfClosing = true;
        rawTag = rawTag.substring(0, rawTag.length - 1).trim();
      }

      final parsed = _parseTagHeader(rawTag);
      if (parsed.tag.isEmpty) continue;
      final node = _DomNode(tag: parsed.tag, attrs: parsed.attrs);
      stack.last.children.add(node);

      if (!isXml && _kRawTextTags.contains(node.localName) && !selfClosing) {
        final closeRe = RegExp('</\\s*${RegExp.escape(parsed.tag)}\\s*>',
            caseSensitive: false);
        final closeMatch = closeRe.firstMatch(input.substring(i));
        if (closeMatch != null) {
          i += closeMatch.end;
        }
        continue;
      }

      final isVoid = !isXml && _kVoidHtmlTags.contains(node.localName);
      if (!selfClosing && !isVoid) {
        stack.add(node);
      }
    }

    return root;
  }

  static int _findTagEnd(String input, int start) {
    String? quote;
    for (var i = start; i < input.length; i++) {
      final ch = input[i];
      if (quote != null) {
        if (ch == quote) quote = null;
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch == '>') {
        return i;
      }
    }
    return -1;
  }

  static ({String tag, Map<String, String> attrs}) _parseTagHeader(String header) {
    final len = header.length;
    var i = 0;
    while (i < len && !_isSpace(header[i])) {
      i += 1;
    }
    final tag = header.substring(0, i);
    final attrs = <String, String>{};

    while (i < len) {
      while (i < len && _isSpace(header[i])) {
        i += 1;
      }
      if (i >= len) break;
      final nameStart = i;
      while (i < len && !_isSpace(header[i]) && header[i] != '=') {
        i += 1;
      }
      final name = header.substring(nameStart, i);
      while (i < len && _isSpace(header[i])) {
        i += 1;
      }
      if (i < len && header[i] == '=') {
        i += 1;
        while (i < len && _isSpace(header[i])) {
          i += 1;
        }
        if (i < len && (header[i] == '"' || header[i] == "'")) {
          final q = header[i];
          i += 1;
          final valStart = i;
          while (i < len && header[i] != q) {
            i += 1;
          }
          attrs[name] = _decodeEntities(header.substring(valStart, i));
          if (i < len) i += 1;
        } else {
          final valStart = i;
          while (i < len && !_isSpace(header[i])) {
            i += 1;
          }
          attrs[name] = _decodeEntities(header.substring(valStart, i));
        }
      } else if (name.isNotEmpty) {
        attrs[name] = '';
      }
    }

    return (tag: tag, attrs: attrs);
  }

  static bool _isSpace(String ch) =>
      ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == '\f';

  static String _localOf(String name) {
    final idx = name.indexOf(':');
    return idx >= 0 ? name.substring(idx + 1) : name;
  }

  static String _decodeEntities(String input) {
    if (!input.contains('&')) return input;
    return input.replaceAllMapped(
      RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[A-Za-z][A-Za-z0-9]*);'),
      (m) {
        final ent = m.group(1)!;
        if (ent.startsWith('#x') || ent.startsWith('#X')) {
          final code = int.tryParse(ent.substring(2), radix: 16);
          if (code != null && code > 0 && code <= 0x10FFFF) {
            return String.fromCharCode(code);
          }
        } else if (ent.startsWith('#')) {
          final code = int.tryParse(ent.substring(1));
          if (code != null && code > 0 && code <= 0x10FFFF) {
            return String.fromCharCode(code);
          }
        } else {
          final named = _kNamedEntities[ent] ?? _kNamedEntities[ent.toLowerCase()];
          if (named != null) return named;
        }
        return m.group(0)!;
      },
    );
  }
}

class _HtmlToMdContext {
  bool hasMath = false;
  bool hasFormatting = false;
}
