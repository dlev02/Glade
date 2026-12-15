import { Wind } from 'lucide-react'
import { glade, useGlade } from '../bridge/client'
import { AppIcon } from './UI'
export default function Suggestions({ battery = false }: { battery?: boolean }) {
  const { state, notify } = useGlade(battery ? ['battery', 'section'] : ['suggestions', 'section'])
  const items = battery ? state.battery.suggestions : state.suggestions
  if (!items.length) return null
  return (
    <section className="card">
      <div className="between">
        <h2>Suggestions</h2>
        {!battery && state.section === 'overview' && (
          <button onClick={() => glade.call('relief.open')}>
            <Wind />
            Free Up Memory…
          </button>
        )}
      </div>
      {items.map((s) => (
        <div className="row divided" key={s.id}>
          <AppIcon path={s.bundlePath} size={32} />
          <div className="grow">
            <h3>{s.actionable ? s.appName : s.title}</h3>
            <div className="sub">
              {s.reason}
              {!/\b(KB|MB|GB|TB)\b/i.test(s.reason) && s.facts && !s.reason.includes(s.facts)
                ? ' · ' + s.facts
                : ''}{' '}
              {s.caveat}
            </div>
          </div>
          {s.actionable && s.actionTitle && (
            <button
              onClick={async () =>
                notify((await glade.call('perf.performSuggestion', { id: s.id })).message)
              }
            >
              {s.actionTitle}
            </button>
          )}
        </div>
      ))}
    </section>
  )
}
