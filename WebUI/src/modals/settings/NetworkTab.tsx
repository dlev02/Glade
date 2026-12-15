import { useState } from 'react'
import { glade, useGlade } from '../../bridge/client'
import type { ConfigSectionDTO } from '../../bridge/types'
import { Select } from '../../components/UI'
import { Group, Row, Toggle } from './GeneralTab'

export default function NetworkTab() {
  const {
    state: {
      config: { network },
    },
  } = useGlade()
  const [draft, setDraft] = useState(network.internetHost)
  const internetHost = draft.trim()
  const valid = /^(?!-)[\p{L}\p{N}.:-]{1,253}$/u.test(internetHost)
  function update(network: Partial<ConfigSectionDTO['network']>) {
    return glade.call('settings.updateConfig', { patch: { network } })
  }
  return (
    <>
      <Group>
        <Toggle
          label="Show Network and count data used"
          value={network.enabled}
          onChange={(enabled) => update({ enabled })}
        />
        <Toggle
          label="Read the router’s status"
          value={network.readRouter}
          disabled={!network.enabled}
          onChange={(readRouter) => update({ readRouter })}
        />
      </Group>
      <fieldset disabled={!network.enabled} className="disabled:opacity-60">
        <Group>
          <Row label="Internet latency host">
            <form
              className="row"
              onSubmit={(event) => {
                event.preventDefault()
                if (valid) void update({ internetHost })
              }}
            >
              <input
                aria-label="Internet latency host"
                aria-invalid={!valid}
                spellCheck={false}
                value={draft}
                onChange={(event) => setDraft(event.target.value)}
              />
              <button disabled={!valid || internetHost === network.internetHost}>Save</button>
            </form>
          </Row>
          {!valid && (
            <p className="warn py-2">Enter a host name or IP address without a scheme or path.</p>
          )}
        </Group>
        <Group detail="A speed test uses hundreds of megabytes, or gigabytes on a fast line.">
          <Row label="Speed test length">
            <Select
              label="Speed test length"
              align="right"
              value={String(network.testSeconds)}
              options={[10, 15, 20, 30].map((seconds) => ({
                value: String(seconds),
                label: seconds + ' seconds',
              }))}
              onChange={(next) => update({ testSeconds: Number(next) })}
            />
          </Row>
          <Toggle
            label="Let agents test speed on a hotspot"
            value={network.agentTestsWhenLimited}
            onChange={(agentTestsWhenLimited) => update({ agentTestsWhenLimited })}
          />
        </Group>
      </fieldset>
    </>
  )
}
