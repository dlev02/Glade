import { useId, useState, type ReactNode } from 'react'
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
export function Chart({
  values,
  colour,
  lines = [],
  height = 58,
  domain,
  tip,
  bands,
  limit,
  unit = '',
  bars,
}: Props) {
  const id = useId().replace(/:/g, '')
  const [hover, set] = useState<number>()
  const all = [{ values, colour }, ...lines]
  const v = all.flatMap((l) => l.values).filter(Number.isFinite)
  if (!v.length)
    return (
      <div className="chart flex items-center justify-center sub" style={{ height }}>
        Waiting for readings…
      </div>
    )
  const low = domain?.[0] ?? Math.min(0, ...v),
    high = domain?.[1] ?? Math.max(1, ...v) * 1.12
  const y = (n: number) =>
    height - 2 - Math.max(0, Math.min(1, (n - low) / (high - low || 1))) * (height - 5)
  const x = (i: number) => (600 * (i + (bars ? 0.5 : 0))) / Math.max(1, values.length - (bars ? 0 : 1))
  const index = hover == null ? undefined : Math.min(hover, values.length - 1)
  return (
    <div
      className="chart"
      style={{ height }}
      onMouseLeave={() => set(undefined)}
      onMouseMove={(e) => {
        const r = e.currentTarget.getBoundingClientRect()
        set(Math.max(0, Math.floor(((e.clientX - r.left) / r.width) * values.length)))
      }}
    >
      <svg viewBox={'0 0 600 ' + height} preserveAspectRatio="none" width="100%" height={height}>
        <defs>
          <linearGradient id={id} x1="0" x2="0" y1="0" y2="1">
            <stop stopColor={colour} stopOpacity=".24" />
            <stop offset="1" stopColor={colour} stopOpacity=".015" />
          </linearGradient>
        </defs>
        {bands?.map(
          (c, i) =>
            c && (
              <rect
                key={i}
                x={x(i)}
                width={600 / Math.max(1, bands.length - 1) + 0.2}
                height={height}
                fill={c}
                opacity=".12"
              />
            ),
        )}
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
                opacity={index === i ? 1 : 0.75}
              />
            ))
          : all.map((l, k) => {
              let d = ''
              l.values.forEach((n, i) => {
                if (!Number.isFinite(n)) return
                if (!Number.isFinite(l.values[i - 1])) {
                  d += ' M' + x(i) + ' ' + y(n)
                  return
                }
                const mid = (x(i) + x(i - 1)) / 2
                d +=
                  ' C' +
                  mid +
                  ' ' +
                  y(l.values[i - 1]) +
                  ' ' +
                  mid +
                  ' ' +
                  y(n) +
                  ' ' +
                  x(i) +
                  ' ' +
                  y(n)
              })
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
        {index != null && (
          <path
            d={'M' + x(index) + ' 0v' + height}
            stroke="var(--text-secondary)"
            strokeDasharray="3 3"
          />
        )}
      </svg>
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
