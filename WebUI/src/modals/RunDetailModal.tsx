import { useEffect, useState } from 'react'
import { Check, Copy } from 'lucide-react'
import { glade, useGlade } from '../bridge/client'
import type { AssistantRunDTO, AssistantRunSummaryDTO } from '../bridge/types'
import { Modal, Segmented } from '../components/UI'
import { runDate } from '../screens/assistant/AssistantInspector'
import { number } from '../utils/format'

export default function RunDetailModal() {
  const { payload, close } = useGlade([])
  const run = payload as AssistantRunSummaryDTO | AssistantRunDTO
  const [loaded, setLoaded] = useState<AssistantRunDTO>()
  const [problem, setProblem] = useState('')
  const details = 'prompt' in run ? run : loaded?.id === run.id ? loaded : undefined
  useEffect(() => {
    if ('prompt' in run) return
    let active = true
    setProblem('')
    glade.call('assistant.getRun', { id: run.id }).then(({ run }) => {
      if (!active) return
      if (run) setLoaded(run)
      else setProblem('This request is no longer available.')
    }).catch(error => {
      if (active) setProblem(error.message)
    })
    return () => { active = false }
  }, [run])
  const [part, setPart] = useState('Prompt')
  const [copied, setCopied] = useState('')
  const text = part === 'Prompt' ? details?.prompt : part === 'System' ? details?.system : details?.reply
  const figures = [
    run.providerName,
    run.model,
    number(run.duration) + ' s',
    run.inputTokens != null && number(run.inputTokens) + ' tokens in',
    run.outputTokens != null && number(run.outputTokens) + ' tokens out',
    run.costUSD != null && '$' + run.costUSD.toFixed(run.costUSD < 0.01 ? 4 : 2),
    run.proactive && 'Started by Glade',
  ]
  return (
    <Modal title="What Was Sent" close={close} width={760}>
      <div className="between">
        <h3 className="first-letter:uppercase">{run.purpose}</h3>
        <small>{runDate(run.date)}</small>
      </div>
      <div className="flex flex-wrap gap-2 mt-2 mb-5">
        {figures.map(
          (figure) =>
            figure && (
              <span key={figure} className="pill">
                {figure}
              </span>
            ),
        )}
      </div>
      {run.error && <p className="danger select-text mb-3">{run.error}</p>}
      {!!run.rejected.length && (
        <details className="warn mb-3">
          <summary>
            {run.rejected.length} {run.rejected.length === 1 ? 'suggestion' : 'suggestions'} refused
          </summary>
          {run.rejected.map((reason, index) => (
            <p key={index} className="select-text">
              {reason}
            </p>
          ))}
        </details>
      )}
      <div className="between">
        <Segmented options={['Prompt', 'Reply', 'System']} value={part} onChange={setPart} />
        <button
          disabled={!text}
          onClick={async () => {
            if (!text) return
            await glade.call('system.copyText', { text })
            setCopied(part)
          }}
        >
          {copied === part ? (
            <>
              <Check />
              Copied
            </>
          ) : (
            <>
              <Copy />
              Copy
            </>
          )}
        </button>
      </div>
      <pre
        key={part}
        className="mt-3 select-text whitespace-pre-wrap wrap-anywhere bg-(--bg-canvas) rounded-xl border border-(--border-subtle) p-4 h-[48vh] overflow-auto text-xs leading-relaxed"
      >
        {details ? text || '—' : problem || 'Loading…'}
      </pre>
    </Modal>
  )
}
