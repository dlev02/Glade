import { glade, useGlade } from '../bridge/client'
import { Group, LoginRow, Row, useIntegrations } from './settings/GeneralTab'
import { CommandLine, DiskAccess } from './settings/AdvancedTab'
import { Notifications } from './settings/AlertsTab'
import { RefreshProviders } from './settings/AssistantTab'
import { Modal } from '../components/UI'

export default function SetupModal() {
  const {
    state: {
      assistant: { providers },
    },
    close,
  } = useGlade()
  const integration = useIntegrations()
  const ready = providers
    .filter((provider) => provider.state === 'ready')
    .map((provider) => provider.name)
  const pending = providers.find((provider) => provider.state === 'needsSignIn')
  const summary = ready.length
    ? new Intl.ListFormat('en-GB').format(ready) +
      (ready.length === 1 ? ' is ready.' : ' are ready.')
    : pending
      ? 'Sign in to ' + pending.name + '. ' + (pending.stateDetail ?? '')
      : 'Install Claude Code or Codex, or turn on Apple Intelligence in System Settings.'
  async function finish() {
    await glade.call('settings.finishSetup')
    close()
  }
  return (
    <Modal width={560} title="Set Up Glade" close={finish}>
      <div className="relative">
        <img
          alt=""
          src="glade-app://icon?app=glade&size=128"
          className="absolute right-11 -top-[51px] size-10"
        />
        <Group title="Access">
          <DiskAccess setup />
          <Notifications setup />
          <Row label="Connect an AI" detail={summary}>
            <RefreshProviders label="Check Again" />
          </Row>
        </Group>
        <Group title="Optional" detail={integration.problem}>
          <LoginRow integration={integration} setup />
          <CommandLine integration={integration} setup />
        </Group>
      </div>
      <footer>
        <button className="primary" onClick={finish}>
          Done
        </button>
      </footer>
    </Modal>
  )
}
