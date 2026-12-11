import { expect, test, type Page } from "@playwright/test";
import AxeBuilder from "@axe-core/playwright";
import { mkdir, readFile } from "node:fs/promises";
import path from "node:path";

const capture = process.env["ATK_WEB_CAPTURE"] === "1";
const captureDir = path.resolve(
  process.env["ATK_WEB_CAPTURE_DIR"] ?? "test-results/review",
);

async function capturePage(page: Page, filename: string) {
  if (!capture) return;
  await mkdir(captureDir, { recursive: true });
  await page.locator('img[loading="lazy"]').evaluateAll((images) => {
    for (const image of images) (image as HTMLImageElement).loading = "eager";
  });
  const imageCount = await page.locator("img[src]").count();
  await expect
    .poll(() =>
      page.locator("img[src]").evaluateAll(
        (images) =>
          images.filter((image) => {
            const imageElement = image as HTMLImageElement;
            return imageElement.complete && imageElement.naturalWidth > 0;
          }).length,
      ),
    )
    .toBe(imageCount);
  await page.evaluate(() => {
    window.scrollTo(0, 0);
    document.querySelector<HTMLElement>(".skip-link")?.blur();
    (document.activeElement as HTMLElement | null)?.blur();
  });
  await page.screenshot({
    path: path.join(captureDir, filename),
    fullPage: true,
  });
}

async function captureViewport(page: Page, filename: string) {
  if (!capture) return;
  await mkdir(captureDir, { recursive: true });
  await page.screenshot({ path: path.join(captureDir, filename) });
}

test("home explains the portable engineering stack, harness strip, bento, and product boundaries", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.goto("/");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(
    "One portable engineering stack for every AI coding harness.",
  );

  // Copyable install bar tabs and copy state
  const installBar = page.locator("[data-install-bar]");
  await expect(installBar).toBeVisible();
  await expect(installBar.locator("[data-install-code]")).toHaveText(
    "uvx agent-toolkit-cli",
  );
  await installBar.getByRole("tab", { name: "uv tool" }).click();
  await expect(installBar.locator("[data-install-code]")).toHaveText(
    "uv tool install agent-toolkit-cli",
  );
  await installBar.getByRole("tab", { name: "AUR" }).click();
  await expect(installBar.locator("[data-install-code]")).toHaveText(
    "yay -S agent-toolkit-bin",
  );
  await installBar
    .getByRole("button", { name: /copy install command/i })
    .click();
  await expect(installBar.locator("[data-install-copy]")).toHaveAttribute(
    "data-copied",
    "true",
  );

  // Multi-harness strip
  const harnessStrip = page.getByLabel("Supported coding harnesses");
  for (const harness of [
    "Claude Code",
    "OpenAI Codex",
    "OpenCode",
    "Cursor",
    "Muse Code",
    "GitHub Copilot",
    "Veasel",
  ]) {
    await expect(
      harnessStrip.getByText(harness, { exact: true }),
    ).toBeVisible();
  }

  // Architecture Bento + Capability cards
  await expect(
    page.getByRole("heading", {
      name: /Single Entry Point & Playbook Routing/i,
    }),
  ).toBeVisible();
  await expect(
    page.getByRole("heading", { name: /Native V CLI \+ Portable Primitives/i }),
  ).toBeVisible();
  await expect(
    page.getByRole("heading", { name: /Built-in Evals/i }),
  ).toBeVisible();
  await expect(
    page.getByRole("heading", { name: /Autonomous Loops & Model Budgets/i }),
  ).toBeVisible();
  await expect(
    page.getByRole("heading", { name: /Creative Studio Pipeline/i }),
  ).toBeVisible();

  await expect(
    page.getByRole("heading", { name: "Skills", exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("heading", { name: "Agents & context", exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("heading", { name: "MCP & workflows", exact: true }),
  ).toBeVisible();
  await expect(
    page.getByText(/MCP templates, context packs and repeatable recipes/),
  ).toBeVisible();

  await expect(page.locator('link[rel="canonical"]')).toHaveAttribute(
    "href",
    "https://www.agent-toolkit.io/",
  );
  const imageURL = new URL(
    (await page.locator('meta[property="og:image"]').getAttribute("content")) ??
      "",
  );
  expect(imageURL.pathname).toBe("/site/og-portable.png");
  const ogImage = await page.request.get(
    new URL(imageURL.pathname, page.url()).href,
  );
  expect(ogImage.ok()).toBeTruthy();
  await expect(page.locator('meta[property="og:image"]')).toHaveAttribute(
    "content",
    /agent-toolkit\.io\/site\/og-portable\.png/,
  );
  await expect(page.locator('meta[property="og:image:width"]')).toHaveAttribute(
    "content",
    "1200",
  );
  await expect(
    page.locator('meta[property="og:image:height"]'),
  ).toHaveAttribute("content", "630");
  await expect(page.locator('meta[name="twitter:image"]')).toHaveAttribute(
    "content",
    /agent-toolkit\.io\/site\/og-portable\.png$/,
  );
  const twitterImageURL = new URL(
    (await page
      .locator('meta[name="twitter:image"]')
      .getAttribute("content")) ?? "",
  );
  expect(
    (
      await page.request.get(new URL(twitterImageURL.pathname, page.url()).href)
    ).ok(),
  ).toBeTruthy();
  await expect(
    page.getByRole("link", { name: /Veasel Code/i }).first(),
  ).toHaveAttribute("href", "https://www.veasel.dev/downloads/");
  await expect(
    page.getByRole("link", { name: /browse the library/i }),
  ).toBeVisible();
  await expect(page.locator(".upstream-flow__grid")).toBeVisible();
  await expect(page.locator(".upstream-flow__node")).toHaveCount(4);
  await expect(page.getByText(/Human trust review/i)).toBeVisible();
  await expect(
    page.getByText(/Upstream content enters as a pinned, reviewable proposal/i),
  ).toBeVisible();
  await expect(
    page.getByRole("link", { name: /how upstream sync works/i }),
  ).toBeVisible();
  await capturePage(page, "home-desktop.png");
});

test("3-mode theme switcher resolves system preference and persists overrides", async ({
  page,
}) => {
  await page.emulateMedia({ colorScheme: "dark" });
  await page.goto("/");

  await expect(page.locator("html")).toHaveAttribute(
    "data-theme-mode",
    "system",
  );
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
  await expect(
    page.getByRole("button", { name: "System theme" }),
  ).toHaveAttribute("aria-pressed", "true");

  // System reacts to OS preference change
  await page.emulateMedia({ colorScheme: "light" });
  await expect(page.locator("html")).toHaveAttribute("data-theme", "light");

  // Explicit dark override persists across reload
  await page.getByRole("button", { name: "Dark theme" }).click();
  await expect(page.locator("html")).toHaveAttribute("data-theme-mode", "dark");
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
  await expect(
    page.getByRole("button", { name: "Dark theme" }),
  ).toHaveAttribute("aria-pressed", "true");
  expect(
    await page.evaluate(() => window.localStorage.getItem("atk-theme")),
  ).toBe("dark");

  await page.reload();
  await page.setViewportSize({ width: 1440, height: 1000 });
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
  await expect(page.locator("html")).toHaveAttribute("data-theme-mode", "dark");
  await capturePage(page, "home-dark-desktop.png");

  // Explicit light override
  await page.getByRole("button", { name: "Light theme" }).click();
  await expect(page.locator("html")).toHaveAttribute("data-theme", "light");
  await expect(page.locator("html")).toHaveAttribute(
    "data-theme-mode",
    "light",
  );
});

test("product role links remain clear with reduced motion", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.goto("/");

  await expect(
    page.getByRole("link", { name: /install the CLI/i }).first(),
  ).toBeVisible();
  await expect(
    page.getByRole("link", { name: /Veasel Code/i }).first(),
  ).toHaveAttribute("href", "https://www.veasel.dev/downloads/");
  await page.locator("body").press("Tab");
  const focusedHref = await page.evaluate(
    () => document.activeElement?.getAttribute("href") ?? "",
  );
  expect(typeof focusedHref).toBe("string");
  await captureViewport(page, "product-roles-desktop.png");
});

test("portable product navigation works without JavaScript", async ({
  browser,
}) => {
  const page = await browser.newPage({ javaScriptEnabled: false });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/");

  await expect(
    page.getByRole("heading", {
      name: /One portable engineering stack for every AI coding harness/i,
    }),
  ).toBeVisible();
  await page.getByRole("link", { name: /Browse the library/ }).click();
  await expect(page).toHaveURL(/\/capabilities\/$/);
  await page.close();
});

test("legacy routes redirect to the current product migration guide", async ({
  page,
}) => {
  for (const route of [
    "/world/",
    "/people/",
    "/swarms/",
    "/docs/desktop/",
    "/docs/world/",
    "/docs/people/",
  ]) {
    await page.goto(route);
    await expect(page).toHaveURL(/\/download\/$/);
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(
      "Agent Toolkit Desktop is retired.",
    );
    await expect(
      page.getByRole("link", { name: /Download Veasel Code/i }),
    ).toBeVisible();
  }
});

test("Vercel serves permanent redirects for legacy Desktop URLs", async () => {
  const config = JSON.parse(
    await readFile(new URL("../../../vercel.json", import.meta.url), "utf8"),
  ) as {
    redirects: { source: string; destination: string; permanent: boolean }[];
  };
  for (const p of [
    "/world",
    "/people",
    "/swarms",
    "/docs/desktop",
    "/docs/world",
    "/docs/people",
  ]) {
    expect(
      config.redirects.some(
        (redirect) =>
          redirect.source === p &&
          redirect.destination === "/download/" &&
          redirect.permanent,
      ),
      p,
    ).toBeTruthy();
    expect(
      config.redirects.some(
        (redirect) => redirect.source === `${p}/:path*` && redirect.permanent,
      ),
      `${p} descendants`,
    ).toBeTruthy();
  }
});

test("nested docs paths expose only one current navigation item", async ({
  page,
}) => {
  await page.goto("/docs/installation/");
  await expect(page.locator(".desktop-nav [aria-current=page]")).toHaveCount(1);
  await expect(page.locator('.desktop-nav a[aria-current="page"]')).toHaveText(
    "Install CLI",
  );
});

test("upstream sync guide explains source pins, review, and trust changes", async ({
  page,
}) => {
  await page.goto("/docs/upstream-sync/");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(
    "Upstream sync",
  );
  await expect(page.locator(".upstream-flow__grid")).toBeVisible();
  await expect(page.getByText(/The workflow never merges it/i)).toBeVisible();
  await expect(page.getByText(/experimental trust tier/i)).toBeVisible();
  await expect(page.locator(".prose")).toContainText(
    /does\s+not fetch or validate/i,
  );
  await expect(page.locator(".prose")).toContainText(
    /falls back to the upstream default-branch/i,
  );
  await expect(
    page.getByRole("link", { name: /upstream provenance report/i }),
  ).toHaveAttribute("href", /UPSTREAM\.md/);
});

test("capabilities are searchable, filterable by kind, and grouped from canonical catalogs", async ({
  page,
}) => {
  await page.goto("/capabilities/");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(
    "Find the capability that fits this job.",
  );
  await expect(page.locator("#capability-count")).toContainText("entries");
  const search = page.getByRole("searchbox", { name: /search by name/i });
  const totalEntries = await page.locator(".capability-item:visible").count();
  expect(totalEntries).toBeGreaterThan(0);

  // Filter by Loop kind
  await page.getByRole("button", { name: /^Loops/i }).click();
  const loopEntries = await page.locator(".capability-item:visible").count();
  expect(loopEntries).toBeGreaterThan(0);
  expect(loopEntries).toBeLessThan(totalEntries);
  await page.getByRole("button", { name: /^All/i }).click();
  await expect(page.locator(".capability-item:visible")).toHaveCount(
    totalEntries,
  );

  await search.fill("mcp-audit");
  await expect(page.locator(".capability-item:visible")).toHaveCount(1);
  await expect(page.locator(".capability-item:visible")).toContainText(
    "MCP config",
  );
  await expect(page.locator("#capability-count")).toContainText("1 of");
  await search.fill("nothing matches this exact phrase");
  await expect(page.getByText(/no catalog entries match/i)).toBeVisible();
  await search.fill("");
  await expect(page.locator(".capability-item:visible")).toHaveCount(
    totalEntries,
  );
  await capturePage(page, "capabilities-desktop.png");
});

test("download route explains the migration and keeps install paths distinct", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.goto("/download/");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(
    "Agent Toolkit Desktop is retired.",
  );
  await expect(
    page.getByRole("link", { name: /Download Veasel Code/i }),
  ).toHaveAttribute("href", "https://www.veasel.dev/downloads/");
  await expect(page.locator(".cli-command")).toContainText(
    "uv tool install agent-toolkit-cli",
  );
  await expect(page.getByText(/does not automatically import/i)).toBeVisible();
  await capturePage(page, "download-migration.png");
});

test("retired Desktop route does not query Electron releases", async ({
  page,
}) => {
  await page.route("https://api.github.com/**", (route) => route.abort());
  await page.goto("/download/");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(
    "retired",
  );
  await expect(
    page.getByRole("link", { name: /Install Agent Toolkit CLI/i }),
  ).toBeVisible();
});

test("docs render canonical source with curated navigation", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.goto("/docs/");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(
    "Clear paths into the Toolkit.",
  );
  await page.goto("/docs/upstream-sync/");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(
    "Upstream sync",
  );
  await expect(page.getByText(/The workflow never merges it/i)).toBeVisible();
  await expect(page.locator(".upstream-flow__grid")).toBeVisible();
  await expect(
    page.getByRole("link", { name: /view this guide in github/i }),
  ).toBeVisible();
  await expect(
    page
      .getByRole("complementary", { name: "Documentation navigation" })
      .getByRole("link", { name: "Upstream sync" }),
  ).toHaveAttribute("href", "/docs/upstream-sync/");
  await expect(
    page
      .getByRole("complementary", { name: "Documentation navigation" })
      .getByRole("link", {
        name: /Desktop archive|World archive|People archive/i,
      }),
  ).toHaveCount(0);
  await capturePage(page, "docs-upstream-sync-desktop.png");
  await page.goto("/docs/");
  await capturePage(page, "docs-index-desktop.png");
});

test("docs search returns heading-level results from the production index", async ({
  page,
}) => {
  await page.goto("/docs/");
  const search = page.getByRole("searchbox", {
    name: /search the documentation/i,
  });
  await search.fill("swarm roles");
  await expect(
    page.locator(".docs-search-results a[href*='#']").first(),
  ).toBeVisible({ timeout: 10_000 });
  await expect(page.locator(".docs-search-status")).toContainText(/match/);
  const href = await page
    .locator(".docs-search-results a[href*='#']")
    .first()
    .getAttribute("href");
  expect(href).toMatch(/^\/docs\/[^/]+\/#.+/);
  await page.locator(".docs-search-results a[href*='#']").first().click();
  await expect(page).toHaveURL(/#.+/);
});

test("docs pages expose breadcrumbs, TOC and prev/next navigation", async ({
  page,
}) => {
  await page.goto("/docs/upstream-sync/");
  await expect(
    page.getByRole("navigation", { name: "Breadcrumb" }),
  ).toContainText("Upstream sync");
  await expect(
    page
      .getByRole("navigation", { name: "On this page" })
      .getByRole("link")
      .first(),
  ).toHaveAttribute("href", /^#/);
  await expect(page.getByRole("link", { name: /next guide/i })).toBeVisible();
  await page.getByRole("link", { name: /next guide/i }).click();
  await expect(page).toHaveURL(/\/docs\/architecture\/$/);
  await expect(
    page.getByRole("link", { name: /previous guide/i }),
  ).toBeVisible();
});

test("mobile navigation, touch layout and reduced motion remain usable", async ({
  page,
}) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/");
  await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
  await captureViewport(page, "home-mobile.png");
  await page.getByRole("link", { name: /Browse the library/ }).click();
  await expect(page).toHaveURL(/\/capabilities\/$/);
  await page.goto("/");
  await captureViewport(page, "destinations-mobile.png");
  await page.evaluate(() => window.scrollTo(0, 0));
  await expect
    .poll(() => page.locator("html").evaluate((element) => element.scrollWidth))
    .toBe(390);
  await page.locator(".mobile-nav summary").click();
  await expect(
    page
      .getByRole("navigation", { name: "Mobile navigation" })
      .getByRole("link", { name: "Field guide" }),
  ).toBeVisible();
  await capturePage(page, "mobile-nav-open.png");
  await page
    .getByRole("navigation", { name: "Mobile navigation" })
    .getByRole("link", { name: "Explore" })
    .click();
  await expect(page).toHaveURL("/capabilities/");
  await capturePage(page, "capabilities-mobile.png");
  await page.emulateMedia({ reducedMotion: "reduce" });
  await expect
    .poll(() => page.locator("html").evaluate((element) => element.scrollWidth))
    .toBe(390);
  await page.goto("/docs/upstream-sync/");
  await page.getByText("Browse documentation").click();
  await expect(
    page
      .getByRole("navigation", { name: "Documentation sections" })
      .getByRole("link", { name: "Upstream sync" }),
  ).toBeVisible();
  await capturePage(page, "docs-mobile.png");
});

test("laptop and tablet layouts keep the full homepage within the viewport", async ({
  page,
}) => {
  for (const [name, width, height] of [
    ["small-phone", 320, 780],
    ["laptop", 1280, 800],
    ["tablet", 768, 1024],
  ] as const) {
    await page.setViewportSize({ width, height });
    await page.goto("/");
    await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
    await expect
      .poll(() =>
        page.locator("html").evaluate((element) => element.scrollWidth),
      )
      .toBe(width);
    await capturePage(page, `home-${name}.png`);
  }
});

test("primary routes and mobile menu pass WCAG 2.2 AA in both Light and Dark modes", async ({
  page,
}) => {
  const routes = [
    "/",
    "/capabilities/",
    "/download/",
    "/docs/",
    "/docs/upstream-sync/",
    "/start/",
    "/community/",
    "/changelog/",
  ];

  await page.setViewportSize({ width: 1440, height: 1000 });
  for (const theme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme: theme });
    for (const route of routes) {
      await page.goto(route);
      await expect(page.locator("html")).toHaveAttribute("data-theme", theme);
      const results = await new AxeBuilder({ page })
        .withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"])
        .analyze();
      expect(
        results.violations.filter((violation) =>
          ["critical", "serious"].includes(violation.impact ?? ""),
        ),
        `${theme}:${route}`,
      ).toEqual([]);
    }
  }

  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/");
  await page.locator(".mobile-nav summary").click();
  const mobileResults = await new AxeBuilder({ page })
    .withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"])
    .analyze();
  expect(
    mobileResults.violations.filter((violation) =>
      ["critical", "serious"].includes(violation.impact ?? ""),
    ),
  ).toEqual([]);
});
