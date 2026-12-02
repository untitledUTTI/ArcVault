import { describe, expect, it } from 'vitest';
import { OPEN_SOURCE_PROJECTS } from '../openSourceLicenses';

describe('openSourceLicenses', () => {
  it('contains unique valid entries covering Tauri plugins, fonts, and skills', () => {
    expect(OPEN_SOURCE_PROJECTS.length).toBeGreaterThanOrEqual(25);
    const ids = new Set<string>();
    for (const item of OPEN_SOURCE_PROJECTS) {
      expect(item.id.trim().length).toBeGreaterThan(0);
      expect(ids.has(item.id)).toBe(false);
      ids.add(item.id);
      expect(item.name.trim().length).toBeGreaterThan(0);
      expect(item.author.trim().length).toBeGreaterThan(0);
      expect(item.license.trim().length).toBeGreaterThan(0);
      expect(item.descriptionZh.trim().length).toBeGreaterThan(0);
      expect(item.descriptionEn.trim().length).toBeGreaterThan(0);
      expect(item.url).toMatch(/^https:\/\//);
    }

    expect(ids.has('tauri-plugins')).toBe(true);
    expect(ids.has('google-fonts-cjk')).toBe(true);
    expect(ids.has('stop-slop')).toBe(true);
    expect(ids.has('definitely-typed')).toBe(true);
  });
});
