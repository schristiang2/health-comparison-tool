import { Controller } from "@hotwired/stimulus"
import { Chart, registerables } from "chart.js"

Chart.register(...registerables)

// Draws one line per source from JSON rendered by ComparisonsHelper#chart_data:
//
//   { compact: false, unit: "bpm", labels: ["Nov 3", ...],
//     datasets: [{ label: "WHOOP", source: "whoop", dashed: false, values: [52.1, null, ...] }] }
//
// Source colors come from the CSS custom properties (--whoop, --apple-health,
// --google-health) so the chart, legend and tables always match.
export default class extends Controller {
  static values = { config: Object }

  connect() {
    this.canvas = document.createElement("canvas")
    this.element.replaceChildren(this.canvas)
    this.chart = new Chart(this.canvas, this.chartConfig())
  }

  disconnect() {
    this.chart?.destroy()
    this.chart = null
    this.canvas?.remove()
    this.canvas = null
  }

  configValueChanged() {
    if (!this.chart) return

    this.chart.data = this.chartData()
    this.chart.update("none")
  }

  chartConfig() {
    const { compact, unit } = this.configValue
    const theme = this.theme()

    return {
      type: "line",
      data: this.chartData(),
      options: {
        animation: false,
        responsive: true,
        maintainAspectRatio: false,
        spanGaps: true,
        interaction: { mode: "index", intersect: false },
        elements: {
          line: { borderWidth: 2, tension: 0.25 },
          point: { radius: compact ? 0 : 2, hoverRadius: 4, hitRadius: 8 }
        },
        layout: { padding: compact ? 0 : { top: 4 } },
        plugins: {
          legend: { display: false },
          tooltip: {
            callbacks: {
              label: (context) => {
                const value = context.parsed.y
                if (value === null) return `${context.dataset.label}: no data`
                return `${context.dataset.label}: ${this.formatNumber(value)}${unit ? ` ${unit}` : ""}`
              }
            }
          }
        },
        scales: {
          x: {
            display: !compact,
            grid: { display: false },
            border: { color: theme.line },
            ticks: { color: theme.muted, maxRotation: 0, autoSkip: true, autoSkipPadding: 16 }
          },
          y: {
            display: !compact,
            grace: "5%",
            grid: { color: theme.line },
            border: { display: false },
            ticks: { color: theme.muted, maxTicksLimit: 6, callback: (value) => this.formatNumber(value) },
            title: { display: !compact && Boolean(unit), text: unit, color: theme.muted }
          }
        }
      }
    }
  }

  chartData() {
    const { labels, datasets } = this.configValue

    return {
      labels,
      datasets: datasets.map((dataset) => {
        const color = this.sourceColor(dataset.source)
        return {
          label: dataset.label,
          data: dataset.values,
          borderColor: color,
          backgroundColor: color,
          borderDash: dataset.dashed ? [6, 4] : []
        }
      })
    }
  }

  sourceColor(source) {
    const name = `--${source.replaceAll("_", "-")}`
    return getComputedStyle(this.element).getPropertyValue(name).trim() || "#6b6b66"
  }

  theme() {
    const style = getComputedStyle(this.element)
    return {
      line: style.getPropertyValue("--line").trim() || "#e2e2dc",
      muted: style.getPropertyValue("--muted").trim() || "#6b6b66"
    }
  }

  formatNumber(value) {
    return new Intl.NumberFormat(undefined, { maximumFractionDigits: 2 }).format(value)
  }
}
