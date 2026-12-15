import { useEffect, useState } from 'react'
import { ChevronRight, ShieldCheck } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { AssistantRunDTO } from '../../bridge/types'
import { number, time } from '../../utils/format'

export function runDate(date: string) {
  return (
    new Date(date).toLocaleDateString('en-GB', {
      day: 'numeric',
      month: 'short',
      year: 'numeric',
    }) +
    ' · ' +
    time(date)
  )
}

export default function AssistantInspector() {
  const {
    state: { assistant },
    open,
  } = useGlade()
  const [runs, setRuns] = useState<AssistantRunDTO[]>()
  const [problem, setProblem] = useState('')
  useEffect(() => {
    let active = true
    glade
      .call('assistant.loadRuns')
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
  }, [assistant.messages.length, assistant.state.status])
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
