// Captures README screenshots of a running Health Comparison Tool instance.
//
//   BASE_URL=http://localhost:3000 APP_USERNAME=admin APP_PASSWORD=secret \
//     node script/screenshots.mjs
//
// Needs the `playwright` package and its Chromium build:
//
//   npm install --no-save playwright@1.65.2
//   npx playwright install --with-deps chromium
//
// Exits non-zero if any page answers with a non-200 status, logs a console
// error, throws, or fails to load a resource, so broken pages fail CI instead
// of ending up in the README.
import { mkdir } from "node:fs/promises"
import path from "node:path"
import { chromium } from "playwright"

const BASE_URL = process.env.BASE_URL ?? "http://localhost:3000"
const OUTPUT_DIR = process.env.OUTPUT_DIR ?? "docs/screenshots"
const USERNAME = process.env.APP_USERNAME ?? "admin"
const PASSWORD = process.env.APP_PASSWORD ?? ""
const TIMEOUT_MS = 30_000
// Optional: use an installed Chrome/Chromium instead of Playwright's build.
const EXECUTABLE_PATH = process.env.CHROMIUM_PATH || undefined

const PAGES = [
  { name: "dashboard", path: "/?range=90" },
  { name: "compare-resting-heart-rate", path: "/compare/resting_heart_rate" },
  { name: "compare-hrv", path: "/compare/hrv" },
  { name: "compare-sleep", path: "/compare/sleep" },
  { name: "compare-steps", path: "/compare/steps" },
  { name: "sources", path: "/connections" },
  { name: "imports", path: "/imports" }
]

// Browsers ask for /favicon.ico on their own; the app has none.
const IGNORED_URLS = [/\/favicon\.ico$/]
const ignored = (url) => IGNORED_URLS.some((pattern) => pattern.test(url))

async function capture(context, { name, path: pagePath }) {
  const page = await context.newPage()
  const problems = []

  page.on("console", (message) => {
    if (message.type() !== "error") return
    const url = message.location()?.url ?? ""
    if (ignored(url)) return
    problems.push(`console error: ${message.text()}${url ? ` (${url})` : ""}`)
  })
  page.on("pageerror", (error) => problems.push(`uncaught exception: ${error.stack || error.message}`))
  page.on("requestfailed", (request) => {
    if (ignored(request.url())) return
    problems.push(`request failed: ${request.url()} (${request.failure()?.errorText})`)
  })
  page.on("response", (response) => {
    if (response.status() >= 400 && !ignored(response.url())) {
      problems.push(`HTTP ${response.status()}: ${response.url()}`)
    }
  })

  try {
    const response = await page.goto(new URL(pagePath, BASE_URL).toString(), { waitUntil: "networkidle" })
    const status = response?.status()
    if (status !== 200) problems.push(`page returned HTTP ${status ?? "no response"}`)

    await waitForCharts(page)
    await page.evaluate(() => document.fonts.ready)
    // Two frames so the last chart draw and layout have reached the screen.
    await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))))

    const file = path.join(OUTPUT_DIR, `${name}.png`)
    await page.screenshot({ path: file, fullPage: true, animations: "disabled", caret: "hide" })
    console.log(`${problems.length ? "✗" : "✓"} ${pagePath} → ${file}`)
  } catch (error) {
    problems.push(`capture failed: ${error.message}`)
    console.log(`✗ ${pagePath}`)
  } finally {
    await page.close()
  }

  return problems.map((problem) => `${pagePath}: ${problem}`)
}

// Each chart element (data-controller="chart") replaces its contents with a
// <canvas> when the Stimulus controller connects and Chart.js draws into it.
// Animations are off in chart_controller.js, so a sized canvas is a finished
// chart. Pages without charts pass straight through.
async function waitForCharts(page) {
  await page.waitForFunction(
    () => {
      const charts = [...document.querySelectorAll('[data-controller~="chart"]')]
      return charts.every((element) => {
        const canvas = element.querySelector("canvas")
        return canvas && canvas.width > 0 && canvas.height > 0
      })
    },
    null,
    { timeout: TIMEOUT_MS }
  )
}

async function main() {
  await mkdir(OUTPUT_DIR, { recursive: true })

  const browser = await chromium.launch({ executablePath: EXECUTABLE_PATH })
  const context = await browser.newContext({
    viewport: { width: 1440, height: 900 },
    deviceScaleFactor: 2,
    colorScheme: "light",
    reducedMotion: "reduce",
    locale: "en-US",
    timezoneId: "America/New_York",
    httpCredentials: { username: USERNAME, password: PASSWORD, send: "always" }
  })
  context.setDefaultTimeout(TIMEOUT_MS)

  const problems = []
  try {
    for (const entry of PAGES) problems.push(...(await capture(context, entry)))
  } finally {
    await browser.close()
  }

  if (problems.length) {
    console.error(`\n${problems.length} problem(s):`)
    for (const problem of problems) console.error(`  - ${problem}`)
    process.exit(1)
  }
  console.log(`\nSaved ${PAGES.length} screenshots to ${OUTPUT_DIR}/`)
}

main().catch((error) => {
  console.error(error)
  process.exit(1)
})
