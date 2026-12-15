import { useState } from 'react'
import { glade, useGlade } from '../../bridge/client'
import type { ConfigSectionDTO } from '../../bridge/types'
import { Select } from '../../components/UI'
import { ago, percent } from '../../utils/format'
import { Group, Row, Toggle } from './GeneralTab'
import { Confirm } from './ProtectionTab'

const batteryAlerts = [
  ['batteryPastLimitAlerts', 'Charged past the limit'],
  ['chargeLimitOffAlerts', 'Charge limit turned off'],
  ['batteryHotAlerts', 'Hot while charging'],
  ['batteryHealthAlerts', 'Health below 80%'],
  ['awakeOnBatteryAlerts', 'Kept awake on battery for an hour'],
  ['sleepDrainAlerts', 'Large drain while asleep'],
] as const

export function Notifications({ setup = false }: { setup?: boolean }) {
  const {
    state: { permissions },
  } = useGlade()
  const [denied, setDenied] = useState(false)
  return (
    <Row label="Notifications" detail={setup ? 'For low space and a struggling Mac.' : null}>
      {permissions.notificationsAllowed ? (
        <span className="good">Allowed</span>
      ) : denied ? (
        <button onClick={() => glade.call('system.openNotificationSettings')}>
          {setup ? 'Open Settings' : 'Open Notification Settings'}
        </button>
      ) : (
        <button
          onClick={async () =>
            setDenied(!(await glade.call('system.requestNotifications')).allowed)
          }
        >
          {setup ? 'Allow' : 'Allow Notifications'}
        </button>
      )}
    </Row>
  )
}

function Threshold({
  title,
  value,
  options,
  format,
  disabled,
  change,
}: {
  title: string
  value: number
  options: number[]
  format: (amount: number) => string
  disabled?: boolean
  change: (amount: number) => void
}) {
  return (
    <Select
      label={title}
      align="right"
      disabled={disabled}
      value={String(value)}
      options={Array.from(new Set([...options, value]))
        .sort((first, second) => first - second)
        .map((amount) => ({ value: String(amount), label: format(amount) }))}
      onChange={(next) => change(Number(next))}
    />
  )
}

export default function AlertsTab() {
  const {
    state: {
      config: { automation },
      battery,
    },
  } = useGlade()
  const [confirm, setConfirm] = useState(false)
  function update(automation: Partial<ConfigSectionDTO['automation']>) {
    return glade.call('settings.updateConfig', { patch: { automation } })
  }
  function care(scheduledCare: Partial<ConfigSectionDTO['automation']['scheduledCare']>) {
    return glade.call('settings.updateConfig', { patch: { automation: { scheduledCare } } })
  }
  return (
    <>
      <Group>
        <Toggle
          label="Alerts"
          value={automation.enabled}
          onChange={(enabled) => update({ enabled })}
        />
        <Notifications />
      </Group>
      <fieldset disabled={!automation.enabled}>
        <Group title="Storage">
          <Toggle
            label="Free space below"
            value={automation.storageAlerts}
            onChange={(storageAlerts) => update({ storageAlerts })}
          >
            <fieldset disabled={!automation.storageAlerts}>
              <Threshold
                title="Free space threshold"
                disabled={!automation.enabled || !automation.storageAlerts}
                options={[5, 10, 15, 20, 30, 50, 75, 100, 150, 200]}
                value={automation.storageFreeGB}
                format={(amount) => amount + ' GB'}
                change={(storageFreeGB) => update({ storageFreeGB })}
              />
            </fieldset>
          </Toggle>
          <Toggle
            label="Clear caches automatically (Careful)"
            disabled={!automation.storageAlerts}
            value={automation.autoCleanOnLowStorage}
            onChange={(enabled) =>
              enabled ? setConfirm(true) : update({ autoCleanOnLowStorage: false })
            }
          />
          {confirm && automation.storageAlerts && (
            <Confirm
              action="Clear Automatically"
              cancel={() => setConfirm(false)}
              confirm={() => {
                setConfirm(false)
                void update({ autoCleanOnLowStorage: true })
              }}
            >
              When space runs low, Glade will run the Careful clean without asking. Only things that
              rebuild themselves are removed.
            </Confirm>
          )}
        </Group>
        <Group
          title="Scheduled scan"
          detail={
            automation.scheduledCare.schedule === 'off' ? null : 'A scheduled scan only looks. Nothing is removed.'
          }
        >
          <Row
            label="Look for things to clear"
            detail={
              automation.scheduledCare.schedule !== 'off' && automation.scheduledCare.lastScheduledScan
                ? 'Last scanned ' + ago(automation.scheduledCare.lastScheduledScan)
                : null
            }
          >
            <Select
              label="Scheduled scan"
              align="right"
              disabled={!automation.enabled}
              value={automation.scheduledCare.schedule}
              options={[
                { value: 'off', label: 'Never' },
                { value: 'weekly', label: 'Every week' },
                { value: 'monthly', label: 'Every month' },
              ]}
              onChange={(schedule) => care({ schedule })}
            />
          </Row>
          <Row label="Tell me when it finds at least">
            <Threshold
              title="Smallest amount worth a notification"
              disabled={!automation.enabled || automation.scheduledCare.schedule === 'off'}
              options={[1, 2, 5, 10, 20, 50]}
              value={automation.scheduledCare.notifyMinGB}
              format={(amount) => amount + ' GB'}
              change={(notifyMinGB) => care({ notifyMinGB })}
            />
          </Row>
        </Group>
        <Group title="Performance">
          <Toggle
            label="Memory pressure"
            value={automation.memoryAlerts}
            onChange={(memoryAlerts) => update({ memoryAlerts })}
          />
          {(['cpu', 'gpu'] as const).map((kind) => {
            const title = kind === 'cpu' ? 'Processor' : 'Graphics'
            const enabled = automation[`${kind}Alerts`]
            return (
              <Toggle
                key={kind}
                label={title + ' above'}
                value={enabled}
                onChange={(value) => update({ [kind + 'Alerts']: value })}
              >
                <fieldset className="row" disabled={!enabled}>
                  <Threshold
                    title={title + ' threshold'}
                    disabled={!automation.enabled || !enabled}
                    value={automation[`${kind}Percent`]}
                    options={[50, 60, 70, 80, 90, 95, 100]}
                    format={percent}
                    change={(value) => update({ [kind + 'Percent']: value })}
                  />
                  <small>for</small>
                  <Threshold
                    title={title + ' duration'}
                    disabled={!automation.enabled || !enabled}
                    value={automation[`${kind}Minutes`]}
                    options={[1, 2, 5, 10, 15, 30, 60]}
                    format={(amount) => amount + ' min'}
                    change={(value) => update({ [kind + 'Minutes']: value })}
                  />
                </fieldset>
              </Toggle>
            )
          })}
        </Group>
        {battery.hasBattery && (
          <Group title="Battery">
            {batteryAlerts.map(([key, label]) => (
              <Toggle
                key={key}
                label={label}
                value={automation[key]}
                onChange={(enabled) => update({ [key]: enabled })}
              />
            ))}
          </Group>
        )}
        <Group>
          <Row label="Don’t repeat an alert for">
            <Threshold
              title="Don’t repeat an alert for"
              value={automation.quietMinutes}
              options={[15, 60, 360, 1440]}
              format={(amount) =>
                new Map([
                  [60, '1 hour'],
                  [360, '6 hours'],
                  [1440, '1 day'],
                ]).get(amount) ?? amount + ' min'
              }
              change={(quietMinutes) => update({ quietMinutes })}
            />
          </Row>
        </Group>
      </fieldset>
    </>
  )
}
