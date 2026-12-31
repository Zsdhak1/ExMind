import 'package:exmind/services/ai_service.dart';
import 'package:exmind/services/rich_clipboard_service.dart';
import 'package:exmind/services/word_markdown_converter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WordMarkdownConverter OMML & CF_HTML', () {
    test('将 Word CF_HTML 中的行内与块级 OMML（含重复回退块过滤）转为 LaTeX', () {
      const wordHtml = '''
Version:0.9
StartHTML:00000097
EndHTML:00001200
<html>
<head><meta name="Generator" content="Microsoft Word 15"></head>
<body>
<!--StartFragment-->
<p class="MsoNormal">二次方程求根公式为：
<!--[if gte msEquation 12]><m:oMath><m:r><m:t>x</m:t></m:r><m:r><m:t>=</m:t></m:r><m:f><m:num><m:r><m:t>−b±</m:t></m:r><m:rad><m:radPr><m:degHide m:val="1"/></m:radPr><m:deg/><m:e><m:sSup><m:e><m:r><m:t>b</m:t></m:r></m:e><m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup><m:r><m:t>−4ac</m:t></m:r></m:e></m:rad></m:num><m:den><m:r><m:t>2a</m:t></m:r></m:den></m:f></m:oMath><![endif]--><![if !msEquation]>FALLBACK_DUP<![endif]>
</p>
<p class="MsoNormal">
<!--[if gte msEquation 12]><m:oMathPara><m:oMath><m:nary><m:naryPr><m:chr m:val="∫"/></m:naryPr><m:sub><m:r><m:t>0</m:t></m:r></m:sub><m:sup><m:r><m:t>∞</m:t></m:r></m:sup><m:e><m:sSup><m:e><m:r><m:t>e</m:t></m:r></m:e><m:sup><m:r><m:t>−x</m:t></m:r></m:sup></m:sSup><m:r><m:t>dx=1</m:t></m:r></m:e></m:nary></m:oMath></m:oMathPara><![endif]--><![if !msEquation]>FALLBACK_INT<![endif]>
</p>
<!--EndFragment-->
</body>
</html>
''';

      final result = WordMarkdownConverter.convert(
        const RichClipboardPayload(
          html: wordHtml,
          plainText: '二次方程求根公式为： x=(-b±√(b^2-4ac))/2a',
        ),
      );

      expect(result.converted, isTrue);
      expect(result.hasMath, isTrue);
      expect(result.markdown, isNot(contains('FALLBACK_DUP')));
      expect(result.markdown, isNot(contains('FALLBACK_INT')));
      expect(result.markdown, contains(r'\frac{-b \pm \sqrt{b^{2}-4ac}}{2a}'));
      expect(result.markdown, contains(r'\int_{0}^{\infty}'));
      expect(result.markdown, contains(r'$$'));
    });

    test('支持矩阵、分段函数、求和、极限、重音、希腊字母与黑板粗体 OMML', () {
      const matrixOmml = '''
<m:oMath><m:d><m:dPr><m:begChr m:val="["/><m:endChr m:val="]"/></m:dPr><m:e>
<m:m><m:mr><m:e><m:r><m:t>1</m:t></m:r></m:e><m:e><m:r><m:t>0</m:t></m:r></m:e></m:mr>
<m:mr><m:e><m:r><m:t>0</m:t></m:r></m:e><m:e><m:r><m:t>α</m:t></m:r></m:e></m:mr></m:m>
</m:e></m:d></m:oMath>
''';
      final matrixTex = WordMarkdownConverter.convertOmml(matrixOmml);
      expect(matrixTex, contains(r'\begin{bmatrix}'));
      expect(matrixTex, contains(r'0 & \alpha'));
      expect(matrixTex, contains(r'\end{bmatrix}'));

      const casesOmml = '''
<m:oMath><m:d><m:dPr><m:begChr m:val="{"/><m:endChr m:val=""/></m:dPr><m:e>
<m:eqArr><m:e><m:r><m:t>x, x≥0</m:t></m:r></m:e><m:e><m:r><m:t>-x, x&lt;0</m:t></m:r></m:e></m:eqArr>
</m:e></m:d></m:oMath>
''';
      final casesTex = WordMarkdownConverter.convertOmml(casesOmml);
      expect(casesTex, contains(r'\begin{cases}'));
      expect(casesTex, contains(r'\geq'));
      expect(casesTex, contains(r'\end{cases}'));

      const limSumOmml = '''
<m:oMath>
<m:limLow><m:e><m:r><m:t>lim</m:t></m:r></m:e><m:lim><m:r><m:t>x→0</m:t></m:r></m:lim></m:limLow>
<m:nary><m:naryPr><m:chr m:val="∑"/></m:naryPr><m:sub><m:r><m:t>i=1</m:t></m:r></m:sub><m:sup><m:r><m:t>n</m:t></m:r></m:sup><m:e><m:acc><m:accPr><m:chr m:val="\u0302"/></m:accPr><m:e><m:r><m:t>x</m:t></m:r></m:e></m:acc></m:e></m:nary>
<m:r><m:rPr><m:scr m:val="double-struck"/></m:rPr><m:t>R</m:t></m:r>
</m:oMath>
''';
      final limSumTex = WordMarkdownConverter.convertOmml(limSumOmml);
      expect(limSumTex, contains(r'\lim_{x \to 0}'));
      expect(limSumTex, contains(r'\sum_{i=1}^{n} \hat{x}'));
      expect(limSumTex, contains(r'\mathbb{R}'));
    });

    test('正确转换 Word 标题、MsoListParagraph 多级列表、表格与行内样式', () {
      const html = '''
<!--StartFragment-->
<p class="MsoHeading1">实验结论</p>
<p class="MsoNormal"><b>加粗</b>、<i>斜体</i>、<u>下划线</u>、<s>删除</s>、<span style="mso-highlight:yellow">高亮</span>、<a href="https://example.com">参考</a></p>
<p class="MsoListParagraph" style="mso-list:l0 level1 lfo1"><![if !supportLists]><span>· </span><![endif]><span>一级要点</span></p>
<p class="MsoListParagraph" style="mso-list:l0 level2 lfo1"><![if !supportLists]><span>o </span><![endif]><span>二级要点</span></p>
<p class="MsoListParagraph" style="mso-list:l1 level1 lfo2"><![if !supportLists]><span>1. </span><![endif]><span>步骤一</span></p>
<table><tr><th>指标</th><th>结果</th></tr><tr><td>精度</td><td>98.5%</td></tr></table>
<!--EndFragment-->
''';
      final result = WordMarkdownConverter.convertHtml(html);
      expect(result.converted, isTrue);
      expect(result.markdown, contains('# 实验结论'));
      expect(result.markdown, contains('**加粗**'));
      expect(result.markdown, contains('*斜体*'));
      expect(result.markdown, contains('<u>下划线</u>'));
      expect(result.markdown, contains('~~删除~~'));
      expect(result.markdown, contains('==高亮=='));
      expect(result.markdown, contains('[参考](https://example.com)'));
      expect(result.markdown, contains('- 一级要点'));
      expect(result.markdown, contains('  - 二级要点'));
      expect(result.markdown, contains('1. 步骤一'));
      expect(result.markdown, contains('| 指标 | 结果 |'));
      expect(result.markdown, contains('| --- | --- |'));
      expect(result.markdown, contains('| 精度 | 98.5% |'));
    });
  });

  group('MathML & Plain-Text UnicodeMath', () {
    test('支持 Presentation MathML 与 application/x-tex 注释提取', () {
      const mml = '''
<math xmlns="http://www.w3.org/1998/Math/MathML">
  <mfrac><msup><mi>x</mi><mn>2</mn></msup><msqrt><mi>y</mi></msqrt></mfrac>
</math>
''';
      final res = WordMarkdownConverter.convert(
        const RichClipboardPayload(mathml: mml),
      );
      expect(res.converted, isTrue);
      expect(res.hasMath, isTrue);
      expect(res.markdown, r'$\frac{x^{2}}{\sqrt{y}}$');

      const texMml = '''
<math><semantics><mrow><mi>E</mi></mrow><annotation encoding="application/x-tex">E=mc^2</annotation></semantics></math>
''';
      expect(WordMarkdownConverter.convertMathMl(texMml), 'E=mc^2');
    });

    test('支持 UnicodeMath 线性公式及 \\[...\\] / \\(...\\) 定界符兜底', () {
      final unicode = WordMarkdownConverter.convertPlainText(
        '∑_(i=1)^n▒i\nlim┬(x→0)⁡〖sin⁡x/x〗=1',
      );
      expect(unicode.converted, isTrue);
      expect(unicode.hasMath, isTrue);
      expect(unicode.markdown, contains(r'\sum_{i=1}^n'));
      expect(unicode.markdown, contains(r'\lim_{x \to 0}'));
      expect(unicode.markdown, contains(r'\sin'));

      final delims = WordMarkdownConverter.convertPlainText(
        r'行内公式 \(a^2 + b^2 = c^2\)，块级 \[x = \frac{1}{2}\]',
      );
      expect(delims.converted, isTrue);
      expect(delims.markdown, contains(r'$a^2 + b^2 = c^2$'));
      expect(delims.markdown, contains(r'$$'));
      expect(delims.markdown, contains(r'x = \frac{1}{2}'));
    });

    test('不误伤普通价格、IDE 语法高亮代码 HTML 与已有 Markdown', () {
      final price = WordMarkdownConverter.convertPlainText(
        '预算在 \$50 到 \$100 之间，预计下周采购。',
      );
      expect(price.converted, isFalse);

      final ideCode = WordMarkdownConverter.convert(
        const RichClipboardPayload(
          html: '<div style="font-family: Consolas; color: #fff;"><span>final a = 1;</span></div>',
          plainText: 'final a = 1;',
        ),
      );
      expect(ideCode.converted, isFalse);
      expect(ideCode.markdown, 'final a = 1;');

      final rawMd = WordMarkdownConverter.convert(
        const RichClipboardPayload(
          html: '<p># 标题</p><p>- 列表项</p>',
          plainText: '# 标题\n- 列表项',
        ),
      );
      expect(rawMd.converted, isFalse);
      expect(rawMd.markdown, '# 标题\n- 列表项');
    });

    test('parseMarkdownOutlineForPaste 将多行块级公式保留在同一个节点内', () {
      const md = '# 物理笔记\n\$\$\nE = mc^2\np = mv\n\$\$\n- 备注';
      final drafts = parseMarkdownOutlineForPaste(md);
      expect(drafts.length, 1);
      expect(drafts.first.children.length, 2);
      expect(drafts.first.children.first.title, '\$\$\nE = mc^2\np = mv\n\$\$');
    });
  });
}
