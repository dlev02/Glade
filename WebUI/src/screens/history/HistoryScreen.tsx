import { useEffect, useMemo, useRef } from 'react'
import { History, Trash2 } from 'lucide-react'
import type { ReceiptDTO } from '../../bridge/types'
import { bytes, number, time } from '../../utils/format'
import { selectReceipt, useHistorySelection } from './historySelection'

const weekday = new Intl.DateTimeFormat('en-GB', { weekday: 'long', day: 'numeric', month: 'long' })
const fullDate = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'long', year: 'numeric' })

function dayTitle(date: Date) {
  const today = new Date()
  if (date.toDateString() === today.toDateString()) return 'Today'
  const yesterday = new Date(today)
  yesterday.setDate(today.getDate() - 1)
  if (date.toDateString() === yesterday.toDateString()) return 'Yesterday'
  return (date.getFullYear() === today.getFullYear() ? weekday : fullDate).format(date)
}

export default function HistoryScreen() {
  const { receipts, selected } = useHistorySelection()
  const current = useRef<HTMLButtonElement>(null)
  const keyboard = useRef(false)

  useEffect(() => {
    current.current?.scrollIntoView({ block: 'nearest' })
    if (keyboard.current) current.current?.focus({ preventScroll: true })
    keyboard.current = false
  }, [selected?.id])

  useEffect(() => {
    function move(event: KeyboardEvent) {
      if (!selected || (event.key !== 'ArrowDown' && event.key !== 'ArrowUp')) return
      if (event.target !== document.body && event.target !== current.current) return
      if (document.querySelector('dialog[open]')) return
      event.preventDefault()
      const offset = event.key === 'ArrowDown' ? 1 : -1
      const next = receipts[receipts.indexOf(selected) + offset]
      if (!next) return
      keyboard.current = true
      selectReceipt(next.id)
    }
    window.addEventListener('keydown', move)
    return () => window.removeEventListener('keydown', move)
  }, [receipts, selected])

  const { days, freed, trashed } = useMemo(() => {
    const days = new Map<string, ReceiptDTO[]>()
    let freed = 0
    let trashed = 0
    for (const receipt of receipts) {
      const day = dayTitle(new Date(receipt.date))
      if (!days.has(day)) days.set(day, [])
      days.get(day)?.push(receipt)
      freed += receipt.freedBytes
      trashed += receipt.trashedBytes
    }
    return { days, freed, trashed }
  }, [receipts])

  if (!selected) {
    return <div className="card empty"><History className="mx-auto mb-2" />Nothing cleaned yet</div>
  }

  return (
    <div className="stack tabular-nums">
      <section className="card">
        <div className="flex flex-wrap items-baseline gap-2">
          <span className="hero">{bytes(freed)}</span>
          <span>freed in {number(receipts.length)} {receipts.length === 1 ? 'clean' : 'cleans'}</span>
        </div>
        {trashed > 0 && <div className="row sub mt-3"><Trash2 />{bytes(trashed)} moved to the Trash</div>}
      </section>
      {Array.from(days, ([day, entries]) => (
        <section key={day}>
          <h3 className="mb-2 px-1">{day}</h3>
          <div className="overflow-hidden rounded-xl border border-(--border-subtle) bg-(--bg-surface)">
            {entries.map((receipt, index) => {
              const active = receipt.id === selected.id
              const count = receipt.entries.length
              return (
                <button
                  key={receipt.id}
                  ref={active ? current : undefined}
                  className="plain w-full"
                  style={{
                    padding: '12px 15px',
                    borderRadius: 0,
                    borderTop: index > 0 ? '1px solid var(--border-subtle)' : 'none',
                    background: active ? 'var(--accent-soft)' : undefined,
                    boxShadow: active ? 'inset 3px 0 var(--accent)' : undefined,
                    gap: 14,
                  }}
                  aria-current={active || undefined}
                  tabIndex={active ? 0 : -1}
                  onClick={() => {
                    selectReceipt(receipt.id)
                    if (!document.querySelector('.shell.inspect')) {
                      window.__gladeDispatch?.({ type: 'command', name: 'toggleInspector' })
                    }
                  }}
                >
                  <time className="sub">{time(receipt.date)}</time>
                  <span className="min-w-0 grow text-left">
                    <strong className="block truncate text-[13px]">{receipt.initiatorTitle}</strong>
                    <span className="sub">{number(count)} {count === 1 ? 'item' : 'items'}</span>
                  </span>
                  <span className="text-right">
                    <strong className="block text-[13px]">{bytes(receipt.freedBytes)} freed</strong>
                    {receipt.trashedBytes > 0 && <span className="sub">{bytes(receipt.trashedBytes)} to the Trash</span>}
                  </span>
                </button>
              )
            })}
          </div>
        </section>
      ))}
    </div>
  )
}
