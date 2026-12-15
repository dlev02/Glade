import { useState } from 'react'
import { ArrowRight, Undo2 } from 'lucide-react'
import { glade } from '../../bridge/client'
import type { ReceiptDTO, ReceiptEntryDTO, RPC } from '../../bridge/types'
import { bytes, number, time } from '../../utils/format'
import { useHistorySelection } from './historySelection'

const outcomes = {
  deleted: ['Freed', 'good'],
  trashed: ['Moved to Trash', 'blue'],
  skipped: ['Skipped', 'warning'],
  failed: ['Failed', 'danger'],
  wouldRemove: ['Would remove', 'text-secondary'],
}

export function Outcome({ entry }: { entry: ReceiptEntryDTO }) {
  const [title, colour] = outcomes[entry.outcome]
  return <span className="pill" style={{ color: 'var(--' + colour + ')' }}>{title}</span>
}

export function PutBack({ receipt }: { receipt: ReceiptDTO }) {
  const [pending, setPending] = useState(false)
  const [result, setResult] = useState<RPC['history.putBack'][1]>()
  const [error, setError] = useState('')
  if (!receipt.trashedBytes) return null

  async function restore() {
    setPending(true)
    setError('')
    try {
      setResult(await glade.call('history.putBack', { receiptId: receipt.id }))
    } catch (problem) {
      setError(problem instanceof Error ? problem.message : 'Couldn’t put items back.')
    } finally {
      setPending(false)
    }
  }

  if (result) {
    return (
      <div role="status" className="sub tabular-nums">
        <p>{number(result.restored)} restored</p>
        {result.missing > 0 && <p className="warn">{number(result.missing)} no longer in the Trash</p>}
        {result.blocked > 0 && <p className="warn">{number(result.blocked)} blocked by an existing item</p>}
      </div>
    )
  }
  return (
    <div>
      <button disabled={pending} onClick={restore}><Undo2 />{pending ? 'Putting back…' : 'Put Back'}</button>
      {error && <p role="alert" className="danger mt-1">{error}</p>}
    </div>
  )
}

export default function HistoryInspector() {
  const { selected } = useHistorySelection()
  if (!selected) return <div className="empty">Select a clean to view its receipt</div>
  const date = new Date(selected.date).toLocaleDateString('en-GB', { dateStyle: 'long' })

  return (
    <div className="stack tabular-nums [overflow-wrap:anywhere]" key={selected.id}>
      <div>
        <h2>{date}</h2>
        <p className="sub">{time(selected.date)} · {selected.initiatorTitle}</p>
      </div>
      <section className="card">
        <p className="sub">Free space</p>
        <div className="row mt-1 mb-3">
          {bytes(selected.freeBefore)} <ArrowRight className="muted" /> <strong>{bytes(selected.freeAfter)}</strong>
        </div>
        <div className="divided">
          <div className="between"><span>Freed</span><strong>{bytes(selected.freedBytes)}</strong></div>
          <div className="between mt-1"><span>Moved to Trash</span><strong>{bytes(selected.trashedBytes)}</strong></div>
        </div>
        <PutBack receipt={selected} />
      </section>
      <section>
        <h3 className="mb-2">Receipt</h3>
        {selected.entries.map(entry => (
          <div className="divided" key={entry.id}>
            <div className="flex items-baseline justify-between gap-2">
              <strong>{entry.title}</strong>
              <span className="shrink-0">{bytes(entry.bytes)}</span>
            </div>
            <div className="between my-1">
              <span className="sub">{entry.categoryTitle}</span>
              <Outcome entry={entry} />
            </div>
            {entry.outcomeDetail && <p className="sub mb-1">{entry.outcomeDetail}</p>}
            {entry.paths.map(path => <p key={path} className="sub select-text">{path}</p>)}
          </div>
        ))}
      </section>
    </div>
  )
}
