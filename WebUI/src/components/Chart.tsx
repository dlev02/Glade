import { memo, useId, useMemo, useRef, useState, type ReactNode } from 'react'
import { number } from '../utils/format'
type Line = { values: number[]; colour: string }
type Props = Line & {
  lines?: Line[]
  height?: number
  domain?: [number, number]
  tip?: (index: number) => ReactNode
  bands?: string[]
  limit?: number
  unit?: string
  bars?: boolean
}
const noLines: Line[] = []

function mergeBands(bands: string[]) {
  const runs: { start: number; length: number; colour: string }[] = []
  for (let start = 0; start < bands.length;) {
    const colour = bands[start]
    let end = start + 1
    while (end < bands.length && bands[end] === colour) end++
    if (colour) runs.push({ start, length: end - start, colour })
    start = end
  }
  return runs
}

export const Chart = memo(function Chart({
  values,
  colour,
  lines = noLines,
  height = 58,
  domain,
  tip,
  bands,
  limit,
  unit = '',
  bars,
}: Props) {
  const id = useId().replace(/:/g, '')
  const min = domain?.[0], max = domain?.[1]
  const plot = useMemo(() => {
    const all = [{ values, colour }, ...lines]
    const v = all.flatMap(l => l.values).filter(Number.isFinite)
    if (!v.length) return null
    const low = min ?? Math.min(0, ...v)
    const high = max ?? Math.max(1, ...v) * 1.12
    const y = (n: number) =>
      height - 2 - Math.max(0, Math.min(1, (n - low) / (high - low || 1))) * (height - 5)
    const x = (i: number) => (600 * (i + (bars ? 0.5 : 0))) / Math.max(1, values.length - (bars ? 0 : 1))
    const svg = (
      <svg viewBox={'0 0 600 ' + height} preserveAspectRatio="none" width="100%" height={height}>
        <defs>
          <linearGradient id={id} x1="0" x2="0" y1="0" y2="1">
            <stop stopColor={colour} stopOpacity=".24" />
            <stop offset="1" stopColor={colour} stopOpacity=".015" />
          </linearGradient>
        </defs>
        {bands && mergeBands(bands).map(run => (
          <rect key={run.start} x={x(run.start)} height={height} fill={run.colour}
            width={600 * run.length / Math.max(1, bands.length - 1) + 0.2} opacity=".12" />
        ))}
        {height > 80 &&
          [0.25, 0.5, 0.75].map((t) => (
            <path key={t} d={'M0 ' + height * t + 'h600'} stroke="var(--border-subtle)" />
          ))}
        {limit != null && (
          <path d={'M0 ' + y(limit) + 'h600'} stroke="var(--text-tertiary)" strokeDasharray="5 5" />
        )}
        {bars
          ? values.map((n, i) => (
              <rect
                key={i}
                x={x(i) - 190 / values.length}
                width={380 / values.length}
                y={y(n)}
                height={height - y(n)}
                rx="4"
                fill={colour}
                opacity=".75"
              />
            ))
          : all.map((l, k) => {
              const d = path(l.values, x, y)
              return (
                <g key={k}>
                  {l.values.length === 1 && Number.isFinite(l.values[0]) && (
                    <path d={'M0 ' + y(l.values[0]) + 'h600'} stroke={l.colour} />
                  )}
                  {!k && values.length > 1 && values.every(Number.isFinite) && (
                    <path d={d + ' L600 ' + height + ' H0Z'} fill={'url(#' + id + ')'} />
                  )}
                  <path
                    d={d}
                    stroke={l.colour}
                    strokeWidth="1.8"
                    vectorEffect="non-scaling-stroke"
                    fill="none"
                  />
                </g>
              )
            })}
      </svg>
    )
    return { svg, x, y }
  }, [values, colour, lines, height, min, max, bands, limit, bars, id])
  if (!plot) return (
    <div className="chart flex items-center justify-center sub" style={{ height }}>
      Waiting for readings…
    </div>
  )
  return <Hover {...plot} height={height} tip={tip} values={values} unit={unit} bars={bars} colour={colour} />
})

type Scale = (n: number) => number
function path(values: number[], x: Scale, y: Scale) {
  let d = ''
  values.forEach((n, i) => {
    if (!Number.isFinite(n)) return
    if (!Number.isFinite(values[i - 1])) {
      d += ' M' + x(i) + ' ' + y(n)
      return
    }
    const mid = (x(i) + x(i - 1)) / 2
    d += ' C' + mid + ' ' + y(values[i - 1]) + ' ' + mid + ' ' + y(n) + ' ' + x(i) + ' ' + y(n)
  })
  return d
}

function Hover({ svg, x, y, values, colour, height, tip, unit, bars }: Props & {
  svg: ReactNode; x: Scale; y: Scale; height: number; unit: string
}) {
  const [hover, set] = useState<number>()
  const bounds = useRef<DOMRect | null>(null)
  const index = hover == null || !values.length ? undefined : Math.min(hover, values.length - 1)
  return (
    <div
      className="chart"
      style={{ height }}
      onMouseEnter={e => { bounds.current = e.currentTarget.getBoundingClientRect() }}
      onMouseLeave={() => set(undefined)}
      onMouseMove={e => {
        const r = bounds.current
        if (r?.width) set(Math.max(0, Math.floor(((e.clientX - r.left) / r.width) * values.length)))
      }}
    >
      {svg}
      {index != null && (
        <svg className="absolute inset-0 pointer-events-none" viewBox={'0 0 600 ' + height}
          preserveAspectRatio="none" width="100%" height={height}>
          {bars && (
            <rect x={x(index) - 190 / values.length} width={380 / values.length} y={y(values[index])}
              height={height - y(values[index])} rx="4" fill={colour} />
          )}
          <path d={'M' + x(index) + ' 0v' + height} stroke="var(--text-secondary)" strokeDasharray="3 3" />
        </svg>
      )}
      {index != null && (
        <div
          className="tip"
          style={{ left: x(index) / 6 + '%', transform: 'translateX(-' + x(index) / 6 + '%)' }}
        >
          {tip ? tip(index) : number(values[index]) + unit}
        </div>
      )}
    </div>
  )
}
