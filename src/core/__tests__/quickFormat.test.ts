import { describe, expect, it } from 'vitest';
import { applyQuickFormatEdit, QUICK_FORMAT_CATEGORIES } from '../quickFormat';

describe('quickFormat engine', () => {
  it('defines 6 Obsidian-style categories with actions', () => {
    expect(QUICK_FORMAT_CATEGORIES.map((c) => c.id)).toEqual([
      'format',
      'heading',
      'list',
      'block',
      'tableMath',
      'insert',
    ]);
    for (const cat of QUICK_FORMAT_CATEGORIES) {
      expect(cat.actions.length).toBeGreaterThan(0);
    }
  });

  it('wraps selection and unwraps when already wrapped in Markdown', () => {
    const wrapped = applyQuickFormatEdit('hello world', 6, 11, 'bold', 'markdown');
    expect(wrapped.text).toBe('hello **world**');
    expect(wrapped.selectionStart).toBe(8);
    expect(wrapped.selectionEnd).toBe(13);

    const unwrapped = applyQuickFormatEdit(
      wrapped.text,
      wrapped.selectionStart,
      wrapped.selectionEnd,
      'bold',
      'markdown',
    );
    expect(unwrapped.text).toBe('hello world');
    expect(unwrapped.selectionStart).toBe(6);
    expect(unwrapped.selectionEnd).toBe(11);
  });

  it('places caret inside empty inline pair when no text is selected', () => {
    const res = applyQuickFormatEdit('abc', 3, 3, 'inlineMath', 'markdown');
    expect(res.text).toBe('abc$$');
    expect(res.selectionStart).toBe(4);
    expect(res.selectionEnd).toBe(4);
  });

  it('toggles and replaces headings at line start in Markdown', () => {
    const h2 = applyQuickFormatEdit('Title\nNext', 2, 2, 'h2', 'markdown');
    expect(h2.text).toBe('## Title\nNext');

    const h3 = applyQuickFormatEdit(h2.text, 5, 5, 'h3', 'markdown');
    expect(h3.text).toBe('### Title\nNext');

    const toggledOff = applyQuickFormatEdit(h3.text, 5, 5, 'h3', 'markdown');
    expect(toggledOff.text).toBe('Title\nNext');
  });

  it('adapts inline, heading, and table syntax in LaTeX mode', () => {
    const bold = applyQuickFormatEdit('text', 0, 4, 'bold', 'latex');
    expect(bold.text).toBe('\\textbf{text}');

    const h2 = applyQuickFormatEdit('Intro', 0, 0, 'h2', 'latex');
    expect(h2.text).toBe('\\section{Intro}');

    const table = applyQuickFormatEdit('', 0, 0, 'tableGrid', 'latex', {
      rows: 2,
      cols: 3,
    });
    expect(table.text).toContain('\\begin{tabular}{lll}');
    expect(table.text).toContain('Col 1 & Col 2 & Col 3 \\\\');
  });

  it('generates Markdown table of exact requested dimensions', () => {
    const table = applyQuickFormatEdit('Before', 6, 6, 'tableGrid', 'markdown', {
      rows: 3,
      cols: 2,
    });
    expect(table.text).toBe(
      'Before\n| 列1 | 列2 |\n| --- | --- |\n|   |   |\n|   |   |',
    );
  });

  it('indents, outdents, and toggles list prefixes', () => {
    const bullet = applyQuickFormatEdit('a\nb', 0, 3, 'bulletList', 'markdown');
    expect(bullet.text).toBe('- a\n- b');

    const indented = applyQuickFormatEdit(bullet.text, 0, 7, 'indent', 'markdown');
    expect(indented.text).toBe('  - a\n  - b');

    const outdented = applyQuickFormatEdit(
      indented.text,
      0,
      11,
      'outdent',
      'markdown',
    );
    expect(outdented.text).toBe('- a\n- b');
  });
});
