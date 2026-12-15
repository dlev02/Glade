import { useGlade, useGladeSelector } from '../bridge/client'
import { bytes, percent } from '../utils/format'
import { useState } from 'react'
export function opensUsage(id: string) {
  return id === 'macos' || id === 'personal' || id === 'other'
}
export function colour(id: string) {
  return 'var(--' + id + ',var(--border-strong))'
}
export default function StorageBar({ mini = false }: { mini?: boolean }) {
  const { state, navigate, open } = useGlade(['storageSegments'])
  const total = useGladeSelector(s => s.snapshot?.disk.totalBytes || 1)
  const [active, set] = useState('')
  const choose = (id: string) => (opensUsage(id) ? open('usage') : navigate('storage'))
  return (
    <>
      <div className={'storageBar ' + (mini ? 'mini' : '')} onMouseLeave={() => set('')}>
        {state.storageSegments.map((s) => {
          const style = {
            width: (s.bytes / total) * 100 + '%',
            background: colour(s.id),
            opacity: active && active !== s.id ? 0.52 : 1,
          }
          return mini ? (
            <i key={s.id} style={style} />
          ) : (
            <button
              aria-label={s.title}
              style={style}
              key={s.id}
              onClick={() => choose(s.id)}
              onMouseEnter={() => set(s.id)}
            >
              {active === s.id && (
                <span className="tip">
                  {s.title} · {bytes(s.bytes)} · {percent((s.bytes / total) * 100)}
                </span>
              )}
            </button>
          )
        })}
      </div>
      {!mini && (
        <div className="legend">
          {state.storageSegments.map((s) => (
            <button
              key={s.id}
              className="plain"
              onMouseEnter={() => set(s.id)}
              onMouseLeave={() => set('')}
              onClick={() => choose(s.id)}
            >
              <i style={{ background: colour(s.id) }} />
              <div>
                {s.title}
                <div className="sub">{bytes(s.bytes)}</div>
              </div>
            </button>
          ))}
        </div>
      )}
    </>
  )
}
