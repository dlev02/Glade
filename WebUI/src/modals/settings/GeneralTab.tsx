import { useEffect, useState, type ReactNode } from 'react'
import { Check, Pipette } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import type { SystemIntegrationsDTO } from '../../bridge/types'
import { Segmented } from '../../components/UI'

export function Group({
  title,
  children,
  detail,
}: {
  title?: ReactNode
  children: ReactNode
  detail?: ReactNode
}) {
  return (
    <section className="mb-5 last:mb-0">
      {title && <h3 className="mb-2">{title}</h3>}
      <div className="rounded-xl border border-(--border-subtle) bg-(--bg-surface) px-4 divide-y divide-(--border-subtle)">
        {children}
      </div>
      {detail && <p className="sub mt-2 px-1">{detail}</p>}
    </section>
  )
}

export function Row({
  label,
  detail,
  children,
}: {
  label: ReactNode
  detail?: ReactNode
  children?: ReactNode
}) {
  return (
    <div className="row py-3">
      <div className="grow min-w-0 wrap-anywhere">
        {label}
        {detail && <div className="sub mt-0.5">{detail}</div>}
      </div>
      {children}
    </div>
  )
}

export function Toggle({
  label,
  value,
  onChange,
  disabled = false,
  detail,
  children,
}: {
  label: string
  value: boolean
  onChange: (next: boolean) => void
  disabled?: boolean
  detail?: ReactNode
  children?: ReactNode
}) {
  return (
    <Row label={label} detail={detail}>
      {children}
      <button
        role="switch"
        aria-label={label}
        aria-checked={value}
        disabled={disabled}
        onClick={() => onChange(!value)}
        className="w-8 shrink-0 min-h-0! h-[19px] p-0.5! border-none! rounded-full! justify-start! bg-(--border-strong)! aria-checked:bg-(--accent)!"
      >
        <span
          className={
            'block size-[15px] bg-white rounded-full shadow-sm transition-transform ' +
            (value ? 'translate-x-[13px]' : '')
          }
        />
      </button>
    </Row>
  )
}

let cachedIntegrations: SystemIntegrationsDTO | undefined

let expires = 0
let pending: Promise<SystemIntegrationsDTO> | undefined

function readIntegrations(refresh = false) {
  if (!refresh && cachedIntegrations && Date.now() < expires) return Promise.resolve(cachedIntegrations)
  if (!refresh && pending) return pending
  expires = 0
  const request = glade.call('settings.getSystemIntegrations')
  pending = request
  request.then(result => {
    if (pending !== request) return
    cachedIntegrations = result
    expires = Date.now() + 10_000
    pending = undefined
  }, () => {
    if (pending === request) pending = undefined
  })
  return request
}

export function useIntegrations() {
  const [info, setInfo] = useState<SystemIntegrationsDTO | undefined>(cachedIntegrations)
  const [problem, setProblem] = useState('')
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    let active = true
    readIntegrations()
      .then((result) => {
        if (active) setInfo(result)
      })
      .catch(error => { if (active) setProblem(error.message) })
    return () => {
      active = false
    }
  }, [])
  async function change(work: () => Promise<unknown>) {
    setBusy(true)
    setProblem('')
    try {
      await work()
      setInfo(await readIntegrations(true))
    } catch (error) {
      setProblem(String(error))
    } finally {
      setBusy(false)
    }
  }
  return { info, busy, problem, change }
}

export function LoginRow({
  integration,
  setup = false,
}: {
  integration: ReturnType<typeof useIntegrations>
  setup?: boolean
}) {
  const { info, busy, change } = integration
  const [notice, setNotice] = useState('')
  return (
    <Toggle
      label="Open at login"
      value={!!info?.loginItemEnabled}
      disabled={!info?.loginItemAvailable || busy}
      detail={
        notice ||
        (info && !info.loginItemAvailable
          ? 'Available in the installed app'
          : setup
            ? 'Keeps Glade in the menu bar.'
            : null)
      }
      onChange={(enabled) =>
        change(async () => {
          const result = await glade.call('settings.setOpenAtLogin', { enabled })
          setNotice(
            result.error ||
              (result.needsApproval
                ? 'Allow Glade in System Settings › General › Login Items.'
                : ''),
          )
        })
      }
    />
  )
}

const colours = {
  glade: '#0f8a5f',
  blue: '#3786ed',
  indigo: '#7172e5',
  purple: '#ab68ed',
  pink: '#ec5688',
  orange: '#f58b29',
  graphite: '#888890',
}

export default function GeneralTab() {
  const {
    state: { appearance, config, batteryTitle },
  } = useGlade(['appearance', 'config', 'batteryTitle'])
  const integration = useIntegrations()
  const [hex, setHex] = useState(appearance.customAccent)
  useEffect(() => setHex(appearance.customAccent), [appearance.customAccent])
  const valid = /^#[a-f\d]{6}$/i.test(hex)
  function custom(customAccent: string) {
    setHex(customAccent)
    return glade.call('settings.updateAppearance', { accent: 'custom', customAccent })
  }
  return (
    <>
      <Group>
        <div className="py-3">
          <h3 className="mb-3">Appearance</h3>
          <div className="grid grid-cols-3 gap-4">
            {(['system', 'light', 'dark'] as const).map((mode) => (
              <button
                key={mode}
                aria-pressed={appearance.mode === mode}
                onClick={() => glade.call('settings.updateAppearance', { mode })}
                className="flex-col p-1! pb-2! capitalize border-transparent! aria-pressed:border-(--accent)! aria-pressed:bg-(--accent-soft)!"
              >
                <span className="flex w-full h-16 rounded-md overflow-hidden border border-(--border-subtle)">
                  {(mode === 'system' ? ['light', 'dark'] : [mode]).map((theme) => (
                    <span key={theme} data-theme={theme} className="flex flex-1 bg-(--bg-canvas)">
                      <span className="w-1/4 bg-(--bg-sidebar) border-r border-(--border-subtle) p-1">
                        <span
                          className="block h-1.5 rounded"
                          style={{ background: 'var(--preview-accent, var(--accent))' }}
                        />
                      </span>
                      <span className="flex-1 p-2">
                        <span className="block h-1 w-2/3 bg-(--text-secondary) rounded" />
                        <span className="block mt-2 h-7 bg-(--bg-surface) rounded border border-(--border-subtle)" />
                      </span>
                    </span>
                  ))}
                </span>
                {mode}
              </button>
            ))}
          </div>
        </div>
        <Row label="Accent">
          <div className="flex gap-3 flex-wrap">
            {Object.entries({ ...colours, custom: appearance.customAccent }).map(
              ([accent, colour]) => {
                const lightSwatch =
                  /^#[a-f0-9]{6}$/i.test(colour) &&
                  [1, 3, 5]
                    .map((i, idx) => parseInt(colour.slice(i, i + 2), 16) * [0.299, 0.587, 0.114][idx])
                    .reduce((a, b) => a + b, 0) > 148
                return (
                  <button
                    key={accent}
                    className={
                      'rounded-full! p-0! min-h-0! size-6 aria-pressed:ring-2 aria-pressed:ring-offset-2 ring-offset-(--bg-surface) ' +
                      (lightSwatch ? 'text-[#101012]!' : 'text-white!')
                    }
                    style={{ background: colour, '--tw-ring-color': colour } as React.CSSProperties}
                    title={accent[0].toUpperCase() + accent.slice(1)}
                    aria-pressed={accent === appearance.accent}
                    onClick={() => glade.call('settings.updateAppearance', { accent })}
                  >
                    {appearance.accent === accent ? (
                      <Check />
                    ) : accent === 'custom' ? (
                      <Pipette />
                    ) : null}
                  </button>
                )
              },
            )}
          </div>
        </Row>
        {appearance.accent === 'custom' && (
          <Row label="Custom colour">
            <input
              type="color"
              className="p-0.5! w-9"
              aria-label="Custom colour"
              value={appearance.customAccent}
              onChange={(event) => custom(event.target.value)}
            />
            <input
              aria-label="Hex colour"
              className="w-24"
              value={hex}
              aria-invalid={!valid}
              maxLength={7}
              onChange={(event) => setHex(event.target.value)}
              onBlur={() => (valid ? custom(hex) : setHex(appearance.customAccent))}
              onKeyDown={(event) => {
                if (event.key === 'Enter') event.currentTarget.blur()
              }}
            />
          </Row>
        )}
      </Group>
      <Group detail={integration.problem}>
        <LoginRow integration={integration} />
        <Toggle
          label="Show free space in the menu bar"
          value={appearance.menuBarShowsFreeSpace}
          onChange={(menuBarShowsFreeSpace) =>
            glade.call('settings.updateAppearance', { menuBarShowsFreeSpace })
          }
        />
        <Row label={batteryTitle + ' detail'}>
          <Segmented
            options={['simple', 'technical']}
            value={config.battery.detail}
            onChange={(detail) =>
              glade.call('settings.updateConfig', { patch: { battery: { detail } } })
            }
          />
        </Row>
      </Group>
      <Group title="Storage">
        <Row label="Clean level">
          <Segmented
            options={['careful', 'balanced', 'aggressive']}
            value={config.level}
            onChange={(level) => glade.call('settings.updateConfig', { patch: { level } })}
          />
        </Row>
        <Toggle
          label="Use the Trash where possible"
          value={config.trashEverything}
          onChange={(trashEverything) =>
            glade.call('settings.updateConfig', { patch: { trashEverything } })
          }
        />
      </Group>
    </>
  )
}
