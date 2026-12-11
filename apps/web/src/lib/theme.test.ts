import { readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import {
  getThemeColor,
  parseThemeMode,
  resolveTheme,
  THEME_COLORS,
  THEME_MODES,
  THEME_STORAGE_KEY,
} from "./theme";

const webRoot = path.resolve(process.cwd());

describe("theme resolution", () => {
  it("defaults invalid or missing stored preferences to system", () => {
    expect(THEME_STORAGE_KEY).toBe("atk-theme");
    expect(THEME_MODES).toEqual(["system", "light", "dark"]);
    expect(parseThemeMode(null)).toBe("system");
    expect(parseThemeMode(undefined)).toBe("system");
    expect(parseThemeMode("")).toBe("system");
    expect(parseThemeMode("sepia")).toBe("system");
  });

  it("preserves valid theme modes", () => {
    expect(parseThemeMode("system")).toBe("system");
    expect(parseThemeMode("light")).toBe("light");
    expect(parseThemeMode("dark")).toBe("dark");
  });

  it("resolves system mode from prefers-color-scheme and honors explicit overrides", () => {
    expect(resolveTheme("system", true)).toBe("dark");
    expect(resolveTheme("system", false)).toBe("light");
    expect(resolveTheme("dark", false)).toBe("dark");
    expect(resolveTheme("dark", true)).toBe("dark");
    expect(resolveTheme("light", true)).toBe("light");
    expect(resolveTheme("light", false)).toBe("light");
  });

  it("returns matching theme-color tokens for light and dark palettes", () => {
    expect(getThemeColor("dark")).toBe(THEME_COLORS.dark);
    expect(getThemeColor("light")).toBe(THEME_COLORS.light);
    expect(THEME_COLORS.dark).toBe("#0b0d12");
    expect(THEME_COLORS.light).toBe("#fafaf8");
  });
});

describe("theme wiring in layout and styles", () => {
  it("embeds a zero-flash inline theme resolver in SiteLayout.astro", () => {
    const layout = readFileSync(
      path.join(webRoot, "src/layouts/SiteLayout.astro"),
      "utf8",
    );
    expect(layout).toContain("atk-theme");
    expect(layout).toContain("prefers-color-scheme: dark");
    expect(layout).toContain("dataset.theme");
    expect(layout).toContain("dataset.themeMode");
    expect(layout).toContain("<script is:inline>");
  });

  it("defines distinct light and dark architectural tokens in global.css", () => {
    const css = readFileSync(
      path.join(webRoot, "src/styles/global.css"),
      "utf8",
    );
    expect(css).toContain('[data-theme="dark"]');
    expect(css).toContain('[data-theme="light"]');
    expect(css).toContain("#0b0d12");
    expect(css).toContain("#fafaf8");
    expect(css).toContain("#0369a1");
    expect(css).toContain("#38bdf8");
  });
});
