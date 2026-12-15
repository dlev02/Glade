import { useEffect, useState } from 'react'
import {
  ChevronDown,
  FolderSearch,
  Globe,
  HeartPulse,
  Layers,
  RotateCw,
  Stethoscope,
  Trash2,
  type LucideIcon,
} from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { DiskHealthDTO, MaintenanceKind, MaintenanceTaskDTO } from '../../bridge/types'
import { Modal, ProgressBar } from '../../components/UI'
import { ago, bytes, number } from '../../utils/format'

const icons: Record<MaintenanceKind, [LucideIcon, string]> = {
  diagnose: [Stethoscope, 'var(--accent)'],
  helpers: [RotateCw, 'var(--violet)'],
  dns: [Globe, 'var(--blue)'],
  spotlight: [FolderSearch, 'var(--warning)'],
  snapshots: [Layers, 'var(--teal)'],
  trash: [Trash2, 'var(--danger)'],
}
/// What the person is asked before a job that can't be taken back.
const questions: Partial<Record<MaintenanceKind, { title: string; body: string; button: string }>> = {
  snapshots: {
    title: 'Thin local snapshots?',
    body: 'macOS removes older Time Machine copies kept on this disk to give space back. Backups on other disks aren’t touched. This can’t be undone.',
    button: 'Thin Snapshots',
  },
  trash: {
    title: 'Empty the Trash?',
    body: 'Everything in the Trash is removed for good. This can’t be undone.',
    button: 'Empty Trash',
  },
}
const tone = { good: 'good', attention: 'warn', ready: '' } as const

function Badge({ Icon, tint }: { Icon: LucideIcon; tint: string }) {
  return (
    <span className="badge-icon" style={{ '--tint': tint } as React.CSSProperties}>
      <Icon />
    </span>
  )
}

/// "18.6 GB purgeable" as a figure and the words after it.
function Impact({ task }: { task: MaintenanceTaskDTO }) {
  // The Trash's badge already carries its size, to the same precision as the menu bar.
  const text = task.measure ?? (task.id === 'trash' && task.bytes ? task.badge + ' in the Trash' : '')
  if (!text) return null
  const [, figure, rest] = text.match(/^([\d.,]+(?:\s(?:B|KB|MB|GB|TB))?)\s+(.*)$/) ?? [null, text, '']
  return (
    <div className="impact">
      {figure}
      {rest && <small>{rest}</small>}
    </div>
  )
}

function TaskCard({
  task,
  busy,
  running,
  run,
}: {
  task: MaintenanceTaskDTO
  busy: boolean
  running: boolean
  run: (item?: string) => void
}) {
  const [Icon, tint] = icons[task.id]
  const [all, showAll] = useState(false)
  const items = all ? task.items : task.items.slice(0, 3)
  return (
    <section className="card upkeep-card">
      <div className="row">
        <Badge Icon={Icon} tint={tint} />
        <h3 className="grow min-w-0 truncate" title={task.title}>
          {task.title}
        </h3>
        <span className={'status ' + tone[task.state]}>{task.badge}</span>
      </div>
      <Impact task={task} />
      <p className="sub">{task.detail}</p>
      {items.length > 0 && (
        <div className="items">
          {items.map((item) => (
            <div key={item.id}>
              <div className="grow min-w-0">
                <b className="block truncate">{item.title}</b>
                <span className="sub block truncate" title={item.detail}>
                  {item.detail}
                </span>
              </div>
              {task.id === 'helpers' && task.items.length > 1 && (
                <button className="plain" disabled={busy} onClick={() => run(item.id)}>
                  Restart
                </button>
              )}
            </div>
          ))}
          {task.items.length > 3 && (
            <button className="plain sub px-0!" onClick={() => showAll(!all)}>
              {all ? 'Show fewer' : 'Show all ' + number(task.items.length)}
            </button>
          )}
        </div>
      )}
      <div className="foot">
        <small className="min-w-0">
          {task.lastRun ? (
            <>
              Last run {ago(task.lastRun)}
              {task.lastResult && <span className="block truncate" title={task.lastResult}>{task.lastResult}</span>}
            </>
          ) : (
            'Not run yet'
          )}
        </small>
        {task.action && (
          <button disabled={busy} onClick={() => run()}>
            {running ? 'Working…' : task.action}
          </button>
        )}
      </div>
    </section>
  )
}

function DiskCard({ disk }: { disk: DiskHealthDTO }) {
  const facts = [
    ['Life used', disk.percentUsed != null && number(disk.percentUsed, 0) + '%'],
    ['Spare capacity', disk.availableSpare != null && number(disk.availableSpare, 0) + '%'],
    ['Temperature', disk.temperatureC != null && number(disk.temperatureC, 0) + ' °C'],
    ['Powered on', disk.powerOnHours != null && number(disk.powerOnHours, 0) + ' hours'],
  ].filter((fact): fact is [string, string] => !!fact[1])
  const state = disk.status === 'failing' ? 'danger' : disk.isWorn ? 'warn' : disk.status === 'verified' ? 'good' : ''
  return (
    <section className="card upkeep-card">
      <div className="row">
        <Badge Icon={HeartPulse} tint="var(--good)" />
        <h3 className="grow">Disk Health</h3>
        <span className={'status ' + state}>{disk.label}</span>
      </div>
      <p className="sub">{disk.summary}</p>
      {facts.length > 0 && (
        <div className="items">
          {facts.map(([name, value]) => (
            <div key={name}>
              <span className="grow sub">{name}</span>
              <b>{value}</b>
            </div>
          ))}
        </div>
      )}
      <div className="foot">
        <small className="truncate">{[disk.model, disk.interface].filter(Boolean).join(' · ')}</small>
      </div>
    </section>
  )
}

export default function MaintenanceTab({ ask }: { ask?: MaintenanceKind }) {
  const {
    state: { upkeep: u },
    notify,
  } = useGlade(['upkeep'])
  const diagnosis = u.tasks.find((t) => t.id === 'diagnose')
  const [expanded, expand] = useState<boolean>()
  const [confirm, setConfirm] = useState<MaintenanceKind | undefined>(ask)
  useEffect(() => setConfirm(ask), [ask])
  useEffect(() => {
    // Check when the tab opens, unless it was checked in the last few minutes.
    const age = u.checkedAt ? Date.now() - Date.parse(u.checkedAt) : Infinity
    if (!u.checked || age > 5 * 60_000) void glade.call('maintenance.refresh')
  }, [])
  const busy = !!u.running
  async function run(task: MaintenanceKind, item?: string) {
    notify((await glade.call('maintenance.run', item ? { task, item } : { task })).message)
  }
  function start(task: MaintenanceTaskDTO, item?: string) {
    if (task.confirms) setConfirm(task.id)
    else void run(task.id, item)
  }
  const open = expanded ?? diagnosis?.state === 'attention'
  const question = confirm && questions[confirm]
  const asked = u.tasks.find((t) => t.id === confirm)
  return (
    <>
      <section className="card">
        <div className="row">
          <Badge Icon={Stethoscope} tint="var(--accent)" />
          <div className="grow min-w-0">
            <h2>Mac Diagnosis</h2>
            <small>
              {u.checking ? 'Checking this Mac…' : u.checkedAt ? 'Checked ' + ago(u.checkedAt) : 'Not checked yet'}
            </small>
          </div>
          {diagnosis && <span className={'status ' + tone[diagnosis.state]}>{diagnosis.badge}</span>}
          <button disabled={u.checking || busy} onClick={() => run('diagnose')}>
            {u.checked ? 'Diagnose Again' : 'Diagnose'}
          </button>
          {diagnosis && diagnosis.items.length > 0 && (
            <button
              className="icon"
              title={open ? 'Hide what was found' : 'Show what was found'}
              aria-expanded={open}
              onClick={() => expand(!open)}
            >
              <ChevronDown className={open ? 'rotate-180' : ''} />
            </button>
          )}
        </div>
        {u.checking && <ProgressBar className="mt-4" label="Checking this Mac" />}
        {diagnosis && !diagnosis.items.length && !u.checking && (
          <p className="sub divided mt-4">{diagnosis.detail}</p>
        )}
        {open && diagnosis && diagnosis.items.length > 0 && (
          <div className="mt-4">
            {diagnosis.items.map((item) => (
              <div key={item.id} className="divided row items-start!">
                <i className="dot warn mt-1.5" />
                <div className="min-w-0">
                  <b>{item.title}</b>
                  <p className="sub">{item.detail}</p>
                </div>
              </div>
            ))}
          </div>
        )}
      </section>
      <div className="upkeep-grid">
        {u.tasks
          .filter((task) => task.id !== 'diagnose')
          .map((task) => (
            <TaskCard
              key={task.id}
              task={task}
              busy={busy || u.checking}
              running={u.running === task.id}
              run={(item) => start(task, item)}
            />
          ))}
        {u.diskHealth && <DiskCard disk={u.diskHealth} />}
      </div>
      {question && (
        <Modal title={question.title} close={() => setConfirm(undefined)} width={420}>
          <p>{question.body}</p>
          {asked?.measure || asked?.bytes ? (
            <p className="sub mt-2">{asked.measure ?? bytes(asked.bytes) + ' in the Trash'}</p>
          ) : null}
          <footer>
            <button data-focus onClick={() => setConfirm(undefined)}>
              Cancel
            </button>
            <button
              className={confirm === 'trash' ? 'danger' : 'primary'}
              onClick={() => {
                const task = confirm
                setConfirm(undefined)
                void run(task)
              }}
            >
              {question.button}
            </button>
          </footer>
        </Modal>
      )}
    </>
  )
}
