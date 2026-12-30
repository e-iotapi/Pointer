// Auto-crawler over every route in test/app/route_contract.txt (personas from contracts/flows.toml).
//   npx playwright test -c crawler.config.mjs                    # local build + seeded emulators
//   CRAWL_ROUTES=/calendar,/stats npx playwright test -c crawler.config.mjs
//   E2E_BASE_URL=https://pointer-staging.web.app CRAWL_MODE=readonly npx playwright test -c crawler.config.mjs
// CRAWL_VIEWPORTS=desktop,mobile (default) or <w>x<h>. No web server of its own when E2E_BASE_URL is set.
import { existsSync } from 'node:fs';
import { defineConfig, devices } from '@playwright/test';

const CHROMIUM_PATH = '/opt/pw-browsers/chromium';
const remote = Boolean(process.env.E2E_BASE_URL);
// One emulator project (demo-pointer, seeded by the caller): route_params lookups read it.
process.env.E2E_WORKERS = '1';
// Firestore lookups (route_params.json `query`) go to staging with the test owner's token.
if (remote && /pointer-staging/.test(process.env.E2E_BASE_URL)) process.env.LIVE_MODE ??= 'staging';

export default defineConfig({
  testDir: '.',
  testMatch: 'crawler.spec.mjs',
  outputDir: './out/crawler-results',
  timeout: 120_000,
  fullyParallel: false,
  workers: 1,
  retries: 0,
  reporter: [['list'], ['json', { outputFile: './out/crawler-report.json' }]],
  use: {
    baseURL: process.env.E2E_BASE_URL ?? 'http://127.0.0.1:5050',
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
    launchOptions: existsSync(CHROMIUM_PATH) ? { executablePath: CHROMIUM_PATH } : {},
  },
  projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'] } }],
  webServer: remote ? undefined : {
    command: 'node serve.mjs',
    url: 'http://127.0.0.1:5050',
    reuseExistingServer: !process.env.CI,
    timeout: 30_000,
  },
});
