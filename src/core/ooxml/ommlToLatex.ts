import type { Element as XmlElement, Node as XmlNode } from '@xmldom/xmldom';

/**
 * Bidirectional converter between Word OMML (<m:oMath>) and LaTeX math syntax.
 */

const SYMBOL_MAP: Record<string, string> = {
  'α': '\\alpha',
  'β': '\\beta',
  'γ': '\\gamma',
  'δ': '\\delta',
  'ε': '\\epsilon',
  'θ': '\\theta',
  'λ': '\\lambda',
  'μ': '\\mu',
  'π': '\\pi',
  'σ': '\\sigma',
  'φ': '\\phi',
  'ω': '\\omega',
  'Δ': '\\Delta',
  'Σ': '\\Sigma',
  'Π': '\\Pi',
  'Ω': '\\Omega',
  '∑': '\\sum',
  '∫': '\\int',
  '∏': '\\prod',
  '≤': '\\le',
  '≥': '\\ge',
  '≠': '\\ne',
  '≈': '\\approx',
  '×': '\\times',
  '·': '\\cdot',
  '∞': '\\infty',
  '→': '\\to',
  '∈': '\\in',
};

const REVERSE_SYMBOL_MAP: Record<string, string> = Object.fromEntries(
  Object.entries(SYMBOL_MAP).map(([k, v]) => [v, k]),
);

function localName(node: XmlNode): string {
  const el = node as XmlElement;
  return el.localName || (el.nodeName ? el.nodeName.replace(/^.*:/, '') : '');
}

function childElements(node: XmlNode): XmlElement[] {
  const res: XmlElement[] = [];
  for (let i = 0; i < node.childNodes.length; i++) {
    const child = node.childNodes[i];
    if (child.nodeType === 1) {
      res.push(child as XmlElement);
    }
  }
  return res;
}

function findChild(node: XmlNode, name: string): XmlElement | undefined {
  return childElements(node).find((el) => localName(el) === name);
}

function getAttrVal(el: XmlElement | undefined): string {
  if (!el) return '';
  return el.getAttribute('m:val') || el.getAttribute('val') || '';
}

function convertTextSymbols(text: string): string {
  let out = '';
  for (const ch of text) {
    out += SYMBOL_MAP[ch] ? `${SYMBOL_MAP[ch]} ` : ch;
  }
  return out.trimEnd();
}

export function ommlNodeToLatex(node: XmlNode): string {
  const name = localName(node);

  if (name === 'oMathPara') {
    const parts = childElements(node)
      .filter((c) => localName(c) === 'oMath')
      .map((c) => ommlNodeToLatex(c));
    return parts.join(' \\\\ ');
  }

  if (name === 'oMath' || name === 'e' || name === 'num' || name === 'den' || name === 'sup' || name === 'sub' || name === 'deg') {
    return childElements(node).map((c) => ommlNodeToLatex(c)).join('');
  }

  if (name === 'r') {
    const tNodes = childElements(node).filter((c) => localName(c) === 't');
    const raw = tNodes.map((t) => t.textContent ?? '').join('');
    return convertTextSymbols(raw);
  }

  if (name === 't') {
    return convertTextSymbols(node.textContent ?? '');
  }

  if (name === 'f') {
    const num = findChild(node, 'num');
    const den = findChild(node, 'den');
    return `\\frac{${num ? ommlNodeToLatex(num) : ''}}{${den ? ommlNodeToLatex(den) : ''}}`;
  }

  if (name === 'sSup') {
    const e = findChild(node, 'e');
    const sup = findChild(node, 'sup');
    return `${e ? ommlNodeToLatex(e) : ''}^{${sup ? ommlNodeToLatex(sup) : ''}}`;
  }

  if (name === 'sSub') {
    const e = findChild(node, 'e');
    const sub = findChild(node, 'sub');
    return `${e ? ommlNodeToLatex(e) : ''}_{${sub ? ommlNodeToLatex(sub) : ''}}`;
  }

  if (name === 'sSubSup') {
    const e = findChild(node, 'e');
    const sub = findChild(node, 'sub');
    const sup = findChild(node, 'sup');
    return `${e ? ommlNodeToLatex(e) : ''}_{${sub ? ommlNodeToLatex(sub) : ''}}^{${sup ? ommlNodeToLatex(sup) : ''}}`;
  }

  if (name === 'rad') {
    const deg = findChild(node, 'deg');
    const e = findChild(node, 'e');
    const degText = deg ? ommlNodeToLatex(deg).trim() : '';
    const inner = e ? ommlNodeToLatex(e) : '';
    return degText ? `\\sqrt[${degText}]{${inner}}` : `\\sqrt{${inner}}`;
  }

  if (name === 'nary') {
    const pr = findChild(node, 'naryPr');
    const chr = getAttrVal(pr ? findChild(pr, 'chr') : undefined) || '∑';
    const op = SYMBOL_MAP[chr] || '\\sum';
    const sub = findChild(node, 'sub');
    const sup = findChild(node, 'sup');
    const e = findChild(node, 'e');
    const subStr = sub ? ommlNodeToLatex(sub).trim() : '';
    const supStr = sup ? ommlNodeToLatex(sup).trim() : '';
    return `${op}${subStr ? `_{${subStr}}` : ''}${supStr ? `^{${supStr}}` : ''} ${e ? ommlNodeToLatex(e) : ''}`.trim();
  }

  if (name === 'd') {
    const pr = findChild(node, 'dPr');
    const beg = getAttrVal(pr ? findChild(pr, 'begChr') : undefined) || '(';
    const end = getAttrVal(pr ? findChild(pr, 'endChr') : undefined) || ')';
    const inner = childElements(node)
      .filter((c) => localName(c) === 'e')
      .map((c) => ommlNodeToLatex(c))
      .join(', ');
    return `\\left${beg}${inner}\\right${end}`;
  }

  if (name === 'm') {
    const rows = childElements(node)
      .filter((c) => localName(c) === 'mr')
      .map((mr) =>
        childElements(mr)
          .filter((c) => localName(c) === 'e')
          .map((e) => ommlNodeToLatex(e))
          .join(' & '),
      );
    return `\\begin{bmatrix}${rows.join(' \\\\ ')}\\end{bmatrix}`;
  }

  // Fallback: recurse into children or read text
  const children = childElements(node);
  if (children.length > 0) {
    return children.map((c) => ommlNodeToLatex(c)).join('');
  }
  return convertTextSymbols(node.textContent ?? '');
}

function escapeXml(str: string): string {
  return str
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

function readBracedGroup(src: string, idx: number): { content: string; nextIdx: number } {
  if (src[idx] !== '{') {
    return { content: src[idx] ?? '', nextIdx: idx + 1 };
  }
  let depth = 0;
  let i = idx;
  while (i < src.length) {
    if (src[i] === '{') depth++;
    else if (src[i] === '}') {
      depth--;
      if (depth === 0) {
        return { content: src.slice(idx + 1, i), nextIdx: i + 1 };
      }
    }
    i++;
  }
  return { content: src.slice(idx + 1), nextIdx: src.length };
}

const NARY_CMD_MAP: Record<string, string> = {
  '\\sum': '∑',
  '\\int': '∫',
  '\\prod': '∏',
};

function readSubAndSup(s: string, startIdx: number): { sub?: string; sup?: string; nextIdx: number } {
  let i = startIdx;
  let sub: string | undefined;
  let sup: string | undefined;

  for (let pass = 0; pass < 2; pass++) {
    let k = i;
    while (k < s.length && s[k] === ' ') k++;
    if (s[k] === '_' && sub === undefined) {
      const grp = readBracedGroup(s, k + 1);
      sub = grp.content;
      i = grp.nextIdx;
    } else if (s[k] === '^' && sup === undefined) {
      const grp = readBracedGroup(s, k + 1);
      sup = grp.content;
      i = grp.nextIdx;
    } else {
      break;
    }
  }
  return { sub, sup, nextIdx: i };
}

function readSingleOperand(s: string, startIdx: number): { operand: string; nextIdx: number } {
  let i = startIdx;
  while (i < s.length && s[i] === ' ') i++;
  if (i >= s.length) return { operand: '', nextIdx: startIdx };

  const start = i;
  if (s[i] === '{') {
    const grp = readBracedGroup(s, i);
    i = grp.nextIdx;
  } else if (s.startsWith('\\frac', i)) {
    i += 5;
    while (s[i] === ' ') i++;
    i = readBracedGroup(s, i).nextIdx;
    while (s[i] === ' ') i++;
    i = readBracedGroup(s, i).nextIdx;
  } else if (s.startsWith('\\sqrt', i)) {
    i += 5;
    if (s[i] === '[') {
      const close = s.indexOf(']', i);
      if (close > i) i = close + 1;
    }
    i = readBracedGroup(s, i).nextIdx;
  } else if (s[i] === '\\') {
    const m = s.slice(i).match(/^\\[a-zA-Z]+/);
    i += m ? m[0].length : 1;
  } else if (!'+-=<>'.includes(s[i])) {
    i += 1;
  } else {
    return { operand: '', nextIdx: startIdx };
  }

  // Attach trailing _{...} / ^{...} scripts belonging to this base operand
  const scripts = readSubAndSup(s, i);
  i = scripts.nextIdx;
  return { operand: s.slice(start, i), nextIdx: i };
}

function latexBodyToOmmlInner(latex: string): string {
  let out = '';
  let i = 0;
  const s = latex.trim();

  while (i < s.length) {
    if (s.startsWith('\\frac', i)) {
      i += 5;
      while (s[i] === ' ') i++;
      const num = readBracedGroup(s, i);
      i = num.nextIdx;
      while (s[i] === ' ') i++;
      const den = readBracedGroup(s, i);
      i = den.nextIdx;
      out += `<m:f><m:num>${latexBodyToOmmlInner(num.content)}</m:num><m:den>${latexBodyToOmmlInner(den.content)}</m:den></m:f>`;
      continue;
    }

    if (s.startsWith('\\sqrt', i)) {
      i += 5;
      let degXml = '<m:deg/>';
      if (s[i] === '[') {
        const close = s.indexOf(']', i);
        if (close > i) {
          degXml = `<m:deg>${latexBodyToOmmlInner(s.slice(i + 1, close))}</m:deg>`;
          i = close + 1;
        }
      }
      const inner = readBracedGroup(s, i);
      i = inner.nextIdx;
      out += `<m:rad>${degXml}<m:e>${latexBodyToOmmlInner(inner.content)}</m:e></m:rad>`;
      continue;
    }

    if (s[i] === '\\') {
      const match = s.slice(i).match(/^\\[a-zA-Z]+/);
      if (match) {
        const cmd = match[0];
        if (NARY_CMD_MAP[cmd]) {
          i += cmd.length;
          const scripts = readSubAndSup(s, i);
          i = scripts.nextIdx;
          const op = readSingleOperand(s, i);
          i = op.nextIdx;
          const subTag = scripts.sub !== undefined ? `<m:sub>${latexBodyToOmmlInner(scripts.sub)}</m:sub>` : '<m:sub/>';
          const supTag = scripts.sup !== undefined ? `<m:sup>${latexBodyToOmmlInner(scripts.sup)}</m:sup>` : '<m:sup/>';
          const eTag = op.operand ? `<m:e>${latexBodyToOmmlInner(op.operand)}</m:e>` : '<m:e/>';
          out += `<m:nary><m:naryPr><m:chr m:val="${escapeXml(NARY_CMD_MAP[cmd])}"/></m:naryPr>${subTag}${supTag}${eTag}</m:nary>`;
          continue;
        }
        i += cmd.length;
        const sym = REVERSE_SYMBOL_MAP[cmd] ?? cmd;
        out += `<m:r><m:t>${escapeXml(sym)}</m:t></m:r>`;
        continue;
      }
    }

    // Handle base^{sup}, base_{sub}, or base_{sub}^{sup}
    if (i + 1 < s.length && (s[i + 1] === '^' || s[i + 1] === '_')) {
      const base = s[i];
      const scripts = readSubAndSup(s, i + 1);
      i = scripts.nextIdx;
      if (scripts.sub !== undefined && scripts.sup !== undefined) {
        out += `<m:sSubSup><m:e><m:r><m:t>${escapeXml(base)}</m:t></m:r></m:e><m:sub>${latexBodyToOmmlInner(scripts.sub)}</m:sub><m:sup>${latexBodyToOmmlInner(scripts.sup)}</m:sup></m:sSubSup>`;
      } else if (scripts.sup !== undefined) {
        out += `<m:sSup><m:e><m:r><m:t>${escapeXml(base)}</m:t></m:r></m:e><m:sup>${latexBodyToOmmlInner(scripts.sup)}</m:sup></m:sSup>`;
      } else if (scripts.sub !== undefined) {
        out += `<m:sSub><m:e><m:r><m:t>${escapeXml(base)}</m:t></m:r></m:e><m:sub>${latexBodyToOmmlInner(scripts.sub)}</m:sub></m:sSub>`;
      }
      continue;
    }

    // Collect plain characters run
    let j = i;
    while (
      j < s.length &&
      s[j] !== '\\' &&
      !(j + 1 < s.length && (s[j + 1] === '^' || s[j + 1] === '_'))
    ) {
      j++;
    }
    const chunk = s.slice(i, j);
    if (chunk) {
      out += `<m:r><m:t xml:space="preserve">${escapeXml(chunk)}</m:t></m:r>`;
    }
    i = j;
  }

  return out || `<m:r><m:t>${escapeXml(s)}</m:t></m:r>`;
}

export function latexToOmmlXml(latex: string, displayMode = false): string {
  const inner = `<m:oMath xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math">${latexBodyToOmmlInner(latex)}</m:oMath>`;
  if (displayMode) {
    return `<m:oMathPara xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math">${inner}</m:oMathPara>`;
  }
  return inner;
}
