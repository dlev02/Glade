import { glade, useGlade } from '../../bridge/client'
import { Group, Toggle } from './GeneralTab'
import { Folders } from './ProtectionTab'

export default function SearchTab() {
  const {
    state: {
      config: { index },
    },
  } = useGlade()
  return (
    <>
      <Group>
        <Toggle
          label="Search file contents"
          value={index.enabled}
          onChange={(enabled) =>
            glade.call('settings.updateConfig', { patch: { index: { enabled } } })
          }
        />
      </Group>
      <fieldset disabled={!index.enabled} className="disabled:opacity-60">
        <Folders />
        <Group>
          <Toggle
            label="Read text in images"
            value={index.readTextInImages}
            onChange={(readTextInImages) =>
              glade.call('settings.updateConfig', { patch: { index: { readTextInImages } } })
            }
          />
        </Group>
      </fieldset>
      <p className="sub mt-2">Everything stays on this Mac.</p>
    </>
  )
}
