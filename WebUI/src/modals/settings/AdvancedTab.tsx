import { useEffect, useState } from 'react'
import { Copy, ExternalLink } from 'lucide-react'
import { glade, useGlade } from '../../bridge/client'
import { Group, Row, Toggle, useIntegrations } from './GeneralTab'

export function DiskAccess({ setup = false }: { setup?: boolean }) {
  const {
    state: {
      permissions: { hasFullDiskAccess },
    },
  } = useGlade()
  const [opened, setOpened] = useState(false)
  useEffect(() => {
    if (hasFullDiskAccess || !(setup || opened)) return
    const timer = window.setInterval(() => glade.call('system.refreshPermissions'), 2000)
    return () => window.clearInterval(timer)
  }, [hasFullDiskAccess, setup, opened])
  return (
    <Row
      label="Full Disk Access"
      detail={
        setup
          ? 'Lets Glade measure the Trash and app data.'
          : hasFullDiskAccess
            ? null
            : 'Some folders can’t be measured.'
      }
    >
      {hasFullDiskAccess ? (
        <span className="good">Allowed</span>
      ) : (
        <button
          onClick={() => {
            setOpened(true)
            void glade.call('system.openFullDiskAccess')
          }}
        >
          Open Settings
        </button>
      )}
    </Row>
  )
}

export function CommandLine({
  integration,
  setup = false,
}: {
  integration: ReturnType<typeof useIntegrations>
  setup?: boolean
}) {
  const { info, busy, change } = integration
  const tool = info?.commandLine
  return (
    <Row
      label="Command line tool"
      detail={
        setup && tool?.status === 'notInstalled'
          ? 'Use glade in Terminal and connect coding agents.'
          : (tool?.summary ?? 'Checking…')
      }
    >
      {(tool?.status === 'notInstalled' || tool?.status === 'otherCopy') && (
        <button disabled={busy} onClick={() => change(() => glade.call('settings.installCLI'))}>
          {tool.status === 'otherCopy' ? 'Update' : 'Install'}
        </button>
      )}
      {!setup && (tool?.status === 'installed' || tool?.status === 'otherCopy') && (
        <button disabled={busy} onClick={() => change(() => glade.call('settings.removeCLI'))}>
          Remove
        </button>
      )}
    </Row>
  )
}

export default function AdvancedTab() {
  const { open } = useGlade()
  const integration = useIntegrations()
  const { info, busy, change, problem } = integration
  return (
    <>
      {problem && (
        <p role="alert" className="danger mb-3">
          {problem}
        </p>
      )}
      <Group>
        <DiskAccess />
        <CommandLine integration={integration} />
      </Group>
      <Group title="Connect to agents">
        {!info && <Row label="Checking…" />}
        {info?.agents.map((agent) => (
          <div key={agent.id} className="pb-3">
            <Row label={agent.title} detail={agent.summary}>
              {agent.state === 'connected' ? (
                <button
                  disabled={busy}
                  onClick={() =>
                    change(() => glade.call('settings.disconnectAgent', { agent: agent.id }))
                  }
                >
                  Disconnect
                </button>
              ) : (
                agent.canConnect && (
                  <button
                    disabled={busy}
                    onClick={() =>
                      change(() => glade.call('settings.connectAgent', { agent: agent.id }))
                    }
                  >
                    {agent.state === 'connectedElsewhere' ? 'Reconnect' : 'Connect'}
                  </button>
                )
              )}
            </Row>
            <div className="row rounded-lg px-3 py-2 bg-(--bg-canvas) border border-(--border-subtle)">
              <code className="select-text grow overflow-x-auto whitespace-nowrap text-xs pb-1">
                {agent.commandLine}
              </code>
              <button
                className="icon shrink-0"
                title="Copy command"
                onClick={() => glade.call('system.copyText', { text: agent.commandLine })}
              >
                <Copy />
              </button>
            </div>
          </div>
        ))}
      </Group>
      <Group title="Troubleshooting">
        <div className="row flex-wrap py-3">
          <button onClick={() => glade.call('system.showLogsInFinder')}>Show Log in Finder</button>
          <button onClick={() => open('report')}>Report a Problem…</button>
        </div>
      </Group>
      {info && (
        <Group detail="Free and open source under GPL-3.0. © 2026 Drew Levinson">
          <Row label="Version" detail={info.appVersion + ' (' + info.appBuild + ')'}>
            {info.updaterAvailable && (
              <button onClick={() => glade.call('settings.checkForUpdates')}>
                Check for Updates…
              </button>
            )}
          </Row>
          {info.updaterAvailable && (
            <Toggle
              label="Check automatically"
              disabled={busy}
              value={info.updaterAutoCheck}
              onChange={(enabled) =>
                change(() => glade.call('settings.setAutoUpdates', { enabled }))
              }
            />
          )}
          <div className="py-2">
            <button
              className="plain -ml-[11px]"
              onClick={() => glade.call('system.openExternal', { url: info.repositoryURL })}
            >
              Glade on GitHub <ExternalLink />
            </button>
          </div>
        </Group>
      )}
    </>
  )
}
