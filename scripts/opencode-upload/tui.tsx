import { Plugin } from "@opencode/plugin/tui"
import { createSignal, For } from "solid-js"
import { statSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"

const prefix = "\x1b]99;i=ocupload;"
const frames = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"
const size = (n: number) => n >= 1e6 ? `${(n / 1e6).toFixed(1)} MB` : `${Math.ceil(n / 1000)} KB`

export default Plugin.define({
  id: "kitty-upload",
  setup(ctx) {
    const [rows, setRows] = createSignal<string[]>([])
    const jobs = new Map<string, {host: string, total: number, start: number, end?: number, result?: string}>()
    let timer: ReturnType<typeof setInterval> | undefined

    function refresh() {
      const now = Date.now()
      const lines: string[] = []
      for (const [id, job] of jobs) {
        if (!job.end && now - job.start > 65000) {
          job.end = now
          job.result = "failed"
        }
        if (job.end) {
          const ok = job.result === "done"
          if (now - job.end > (ok ? 1500 : 4000)) {
            jobs.delete(id)
            continue
          }
          lines.push(ok ? `✓ Image uploaded · ${size(job.total)} · ${((job.end-job.start)/1000).toFixed(1)}s`
                        : `✗ Image upload failed · ${job.host}`)
          continue
        }
        // The same SSH transfer creates this private file after connecting.
        const path = join(homedir(), ".cache", "opencode-mac-paste", `paste-${id}.png`)
        let bytes: number | undefined
        try { bytes = statSync(path).size } catch {}
        if (bytes === undefined) {
          lines.push(`${frames[Math.floor(now/100)%frames.length]} Connecting to ${job.host} · ${size(job.total)}`)
        } else {
          const ratio = Math.min(1, bytes / job.total)
          const n = Math.floor(ratio * 16)
          lines.push(`↑ ${job.host}  ${"█".repeat(n)}${"░".repeat(16-n)} ${Math.floor(ratio*100)}%  ${size(bytes)} / ${size(job.total)}`)
        }
      }
      setRows(lines)
      if (!jobs.size) {
        clearInterval(timer)
        timer = undefined
      }
    }

    function input(sequence: string) {
      if (!sequence.startsWith(prefix)) return false
      const match = /^([a-f0-9]{24});(lhcb-login|perlmutter-kzw);([1-9]\d{0,11}|done|failed)(?:\x07|\x1b\\)$/.exec(sequence.slice(prefix.length))
      if (!match) return true
      const [, id, host, value] = match
      if (value === "done" || value === "failed") {
        const job = jobs.get(id)
        if (job) { job.end = Date.now(); job.result = value }
      } else if (jobs.size < 16) {
        jobs.set(id, {host, total: Number(value), start: Date.now()})
      }
      refresh()
      if (jobs.size && !timer) timer = setInterval(refresh, 100)
      return true
    }

    const render = () => <For each={rows()}>{line =>
      <text fg={ctx.theme.text.base}>{line}</text>
    }</For>
    ctx.ui.slot({ append: "session.composer.top", render })
    ctx.ui.slot({ before: "home.footer", render })
    ctx.renderer.prependInputHandler(input)
    const ready = () => ctx.renderer.stdout.write("\x1b]1337;SetUserVar=oc_upload=MQ==\x07")
    ctx.renderer.on("focus", ready)
    ready()
    return () => {
      clearInterval(timer)
      ctx.renderer.off("focus", ready)
      ctx.renderer.removeInputHandler(input)
      ctx.renderer.stdout.write("\x1b]1337;SetUserVar=oc_upload=\x07")
    }
  },
})
