import { useEffect, useState } from 'react'
import { glade, useGlade } from '../bridge/client'
import { Modal } from '../components/UI'

export default function ReportModal() {
  const { close } = useGlade([])
  const [includeNames, setIncludeNames] = useState(false)
  const [text, setText] = useState('')
  const [saving, setSaving] = useState(false)
  const [saved, setSaved] = useState<string>()
  const [problem, setProblem] = useState<string>()
  useEffect(() => {
    let active = true
    glade
      .call('report.build', { includeNames })
      .then((result) => {
        if (active) setText(result.text)
      })
      .catch((error) => {
        if (active) setProblem(error.message)
      })
    return () => {
      active = false
    }
  }, [includeNames])
  async function save() {
    setSaving(true)
    setProblem(undefined)
    setSaved(undefined)
    try {
      const result = await glade.call('report.save', { text })
      setSaved(result.filename)
      setProblem(result.error)
    } catch (error) {
      setProblem(String(error))
    } finally {
      setSaving(false)
    }
  }
  return (
    <Modal
      title="Report a Problem"
      width={640}
      close={close}
      footer={
        <footer>
          <button onClick={close}>Cancel</button>
          <button disabled={!text || saving} onClick={save}>
            Save to Desktop
          </button>
          <button className="primary" onClick={() => glade.call('report.openIssue')}>
            Open GitHub Issue
          </button>
        </footer>
      }
    >
      <label className="row">
        <input
          type="checkbox"
          disabled={saving}
          checked={includeNames}
          onChange={(event) => {
            setText('')
            setSaved(undefined)
            setProblem(undefined)
            setIncludeNames(event.target.checked)
          }}
        />
        Include file and folder names
      </label>
      <pre className="my-4 select-text whitespace-pre-wrap wrap-anywhere bg-(--bg-canvas) rounded-xl border border-(--border-subtle) p-4 h-[45vh] overflow-auto text-xs leading-relaxed">
        {text || (problem ? '' : 'Preparing report…')}
      </pre>
      {problem && (
        <p role="alert" className="danger">
          {problem}
        </p>
      )}
      {saved && (
        <p role="status" className="good">
          Saved to the Desktop as “{saved}”
        </p>
      )}
    </Modal>
  )
}
