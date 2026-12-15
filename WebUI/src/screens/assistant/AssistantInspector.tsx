import { useEffect, useRef, useState } from 'react'
import { ChevronRight, ShieldCheck } from 'lucide-react'
import { glade, useGlade, useGladeSelector } from '../../bridge/client'
import type { AssistantRunSummaryDTO } from '../../bridge/types'
import { number, shortDate, time } from '../../utils/format'

export function runDate(date: string) {
  return shortDate.format(new Date(date)) + ' · ' + time(date)
}

export default function AssistantInspector() {
  const { open } = useGlade([])
  const status = useGladeSelector(s => s.assistant.state.status)
  const previous = useRef(status)
  const [revision, refresh] = useState(0)
  useEffect(() => {
    if (previous.current === 'thinking' && (status === 'idle' || status === 'failed')) {
      refresh(value => value + 1)
    }
    previous.current = status
  }, [status])
  const [runs, setRuns] = useState<AssistantRunSummaryDTO[]>()
  const [problem, setProblem] = useState('')
  useEffect(() => {
    let active = true
    glade
      .call('assistant.listRuns')
      .then((result) => {
        if (!active) return
        setProblem('')
        setRuns(result.runs)
      })
      .catch((error) => {
        if (active) setProblem(error.message)
      })
    return () => {
      active = false
    }
  }, [revision])
  return (
    <>
      <div className="row sub mb-6">
        <ShieldCheck className="good" />
        Cloud AIs see names, sizes and dates only
      </div>
      <h2 className="mb-3">Sent</h2>
      {problem ? (
        <p role="alert" className="danger">
          {problem}
        </p>
      ) : !runs?.length ? (
        <p className="sub">{runs ? 'Nothing sent yet' : 'Loading…'}</p>
      ) : null}
      {runs?.map((run) => (
        <button
          className="plain w-full py-3! px-2! text-left"
          key={run.id}
          onClick={() => open('runDetail', run)}
        >
          <span className="grow min-w-0 grid gap-1">
            <span className="truncate first-letter:uppercase">{run.purpose}</span>
            <small className="truncate">
              {[run.providerName, run.model].filter(Boolean).join(' · ')}
            </small>
            <small>
              {runDate(run.date)} · {number(run.duration)} s
            </small>
            {run.error && <span className="danger">Failed</span>}
          </span>
          <ChevronRight className="muted" />
        </button>
      ))}
    </>
  )
}
