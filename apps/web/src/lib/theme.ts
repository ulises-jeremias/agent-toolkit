export const THEME_STORAGE_KEY = "atk-theme";

export type ThemeMode = "system" | "light" | "dark";
export type ResolvedTheme = "light" | "dark";

export const THEME_MODES: readonly ThemeMode[] = ["system", "light", "dark"];

export const THEME_COLORS: Record<ResolvedTheme, string> = {
  dark: "#0b0d12",
  light: "#fafaf8",
};

/**
 * Normalizes a persisted or user-supplied theme preference into a valid ThemeMode.
 */
export function parseThemeMode(raw: string | null | undefined): ThemeMode {
  if (raw === "light" || raw === "dark" || raw === "system") {
    return raw;
  }
  return "system";
}

/**
 * Resolves a ThemeMode and OS dark-mode signal into a concrete ResolvedTheme.
 */
export function resolveTheme(
  mode: ThemeMode,
  prefersDark: boolean,
): ResolvedTheme {
  if (mode === "system") {
    return prefersDark ? "dark" : "light";
  }
  return mode;
}

/**
 * Returns the browser theme-color hex value for the resolved theme.
 */
export function getThemeColor(theme: ResolvedTheme): string {
  return THEME_COLORS[theme];
}
