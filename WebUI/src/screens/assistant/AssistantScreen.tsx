import { memo, useCallback, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import {
  ArrowUp,
  BatteryCharging,
  ChevronDown,
  Copy,
  Gauge,
  HardDrive,
  LayoutGrid,
  LoaderCircle,
  Pencil,
  ShieldCheck,
  Sparkles,
  Wifi,
  X,
} from 'lucide-react'
import Markdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import { glade, useGlade } from '../../bridge/client'
import type { ActionMode, AssistantMessageDTO } from '../../bridge/types'
import { Select, useMenu } from '../../components/UI'
import { time } from '../../utils/format'
import {
  actionLabels,
  EffortSelect,
  RefreshProviders,
  SignIn,
  updateAssistant,
} from '../../modals/settings/AssistantTab'
import {
  ActionPolicyCard,
  AdviceCard,
  LittleSnitchFileActions,
  RemovalProposalCard,
  SuggestedNoteBanner,
} from './MessageCards'

const starters = [
  [Gauge, 'Why is my Mac slow right now?'],
  [HardDrive, 'Free up 30 GB safely'],
  [LayoutGrid, "Which apps haven't I opened this year?"],
  [BatteryCharging, 'Is my battery healthy?'],
  [Wifi, 'Why does my Wi-Fi lag?'],
] as const

function NoAssistant() {
  const {
    state: { assistant },
    open,
  } = useGlade(['assistant'])
  return (
    <div className="stack items-center! text-center max-w-md m-auto">
      <Sparkles className="size-7! text-(--accent)" />
      <h2 className="text-[24px]!">Connect an AI</h2>
      <p className="sub text-sm!">
        Install Claude Code or Codex and sign in, or turn on Apple Intelligence in System Settings.
      </p>
      <div className="flex flex-wrap gap-2 justify-center">
        {assistant.providers
          .filter((provider) => provider.state === 'needsSignIn')
          .map((provider) => (
            <SignIn key={provider.id} provider={provider} named />
          ))}
        <RefreshProviders label="Check Again" />
        <button className="primary" onClick={() => open('settings', { tab: 'assistant' })}>
          Open Settings
        </button>
      </div>
    </div>
  )
}

function CodeBlock({ children }: { children?: ReactNode }) {
  const code = useRef<HTMLPreElement>(null)
  const { notify } = useGlade([])
  return (
    <div className="bg-(--bg-surface) border border-(--border-subtle) rounded-xl overflow-hidden">
      <div className="flex justify-end bg-(--bg-hover) px-2 py-1">
        <button
          className="plain"
          onClick={async () => {
            await glade.call('system.copyText', { text: code.current?.textContent ?? '' })
            notify('Copied')
          }}
        >
          <Copy />
          Copy
        </button>
      </div>
      <pre ref={code} className="p-4 overflow-x-auto text-[13px]">
        {children}
      </pre>
    </div>
  )
}

const AnswerText = memo(function AnswerText({ text }: { text: string }) {
  return (
    <div className="select-text text-[15px] leading-[1.7] space-y-3 [&_ul]:list-disc [&_ol]:list-decimal [&_ul]:pl-6 [&_ol]:pl-6 [&_li]:my-1 [&_h1]:text-xl [&_h1]:font-semibold [&_h3]:text-base! [&_blockquote]:pl-4 [&_blockquote]:border-l-2 [&_blockquote]:border-(--border-strong) [&_:not(pre)>code]:bg-(--bg-active) [&_:not(pre)>code]:rounded [&_:not(pre)>code]:px-1 [&_:not(pre)>code]:text-[13px] [&_table]:text-left [&_table]:whitespace-normal [&_td]:whitespace-normal [&_th]:whitespace-normal">
      <Markdown
        remarkPlugins={[remarkGfm]}
        components={{
          img: ({ alt }) => <span>{alt}</span>,
          a: ({ href, children }) =>
            href && /^https?:\/\//i.test(href) ? (
              <a
                className="underline underline-offset-3 text-(--accent)"
                href={href}
                onClick={(event) => {
                  event.preventDefault()
                  void glade.call('system.openExternal', { url: href })
                }}
              >
                {children}
              </a>
            ) : (
              <span>{children}</span>
            ),
          pre: CodeBlock,
          table: ({ children }) => (
            <div className="overflow-x-auto">
              <table>{children}</table>
            </div>
          ),
        }}
      >
        {text}
      </Markdown>
    </div>
  )
})

const Answer = memo(function Answer({ message }: { message: AssistantMessageDTO }) {
  const { open, notify } = useGlade([])
  async function showRun() {
    const { runs } = await glade.call('assistant.listRuns')
    const runID = message.advice?.runID ?? message.proposal?.runID
    const run = runID
      ? runs.find((run) => run.id === runID)
      : runs
          .filter(
            (run) =>
              Date.parse(run.date) <= Date.parse(message.date) &&
              (!message.provider || run.provider === message.provider),
          )
          .sort((first, second) => Date.parse(second.date) - Date.parse(first.date))[0]
    if (run) open('runDetail', run)
    else notify('No saved request for this answer.')
  }
  return (
    <article className="space-y-3 wrap-anywhere">
      <div className="row sub">
        <Sparkles className="text-(--accent)" />
        {[message.providerCaption || message.providerName || 'Assistant', message.model]
          .filter(Boolean)
          .join(' · ')}
      </div>
      <AnswerText text={message.text || message.proposal?.answer || ''} />
      {message.advice && <AdviceCard advice={message.advice} text={message.text} />}
      {message.proposal && <RemovalProposalCard message={message} />}
      {message.actions && <ActionPolicyCard message={message} />}
      <SuggestedNoteBanner message={message} />
      <LittleSnitchFileActions message={message} />
      <div className="row sub -ml-1.5">
        <button
          className="icon"
          title="Copy message"
          onClick={() => glade.call('system.copyText', { text: message.text })}
        >
          <Copy />
        </button>
        <button className="plain px-1!" onClick={showRun}>
          What Was Sent
        </button>
        <time>{time(message.date)}</time>
      </div>
    </article>
  )
})

const Toolbar = memo(function Toolbar() {
  const {
    state: { assistant, config },
    open,
  } = useGlade(['assistant', 'config'])
  const ready = assistant.providers.filter((provider) => provider.state === 'ready')
  const active = ready.find((provider) => provider.id === assistant.activeProviderID) ?? ready[0]
  const menu = useMenu()
  const mode = config.assistant.actionMode
  return (
    <div className="flex flex-wrap items-center min-w-0 gap-1 sub">
      <button
        type="button"
        className="plain px-2!"
        title="Which AI answers"
        onClick={(event) =>
          menu.show(
            event,
            {
              ...Object.fromEntries(
                ready.map((provider) => [
                  provider.name,
                  () => glade.call('assistant.preferProvider', { id: provider.id }),
                ]),
              ),
              '---': () => {},
              'Assistant Settings…': () => open('settings', { tab: 'assistant' }),
            },
            { anchor: event.currentTarget, direction: 'up' },
          )
        }
      >
        {active.name}
        <ChevronDown className="size-3.5! opacity-70" />
      </button>
      {active.supportsEffort && <EffortSelect provider={active} compact />}
      <Select
        compact
        direction="up"
        align="left"
        label="Actions"
        icon={<ShieldCheck className={mode === 'ask' ? '' : 'warn'} />}
        value={mode}
        options={(Object.keys(actionLabels) as ActionMode[]).map((actionMode) => ({
          value: actionMode,
          label: actionLabels[actionMode],
        }))}
        onChange={(actionMode) => updateAssistant({ actionMode })}
      />
      {menu.popup}
    </div>
  )
})

const MessageList = memo(function MessageList({ busy, edit }: {
  busy: boolean
  edit: (message: AssistantMessageDTO) => void
}) {
  const { state: { assistant: { messages, state } } } = useGlade(['assistant'])
  const thinking = state.status === 'thinking'
  const thread = useRef<HTMLDivElement>(null)
  useLayoutEffect(() => {
    const list = thread.current
    if (list) list.scrollTop = list.scrollHeight
  }, [messages.length, thinking, messages.at(-1)?.id])

  return (
    <div
      ref={thread}
      className="min-h-0 flex-1 overflow-y-auto space-y-7 pt-3 pb-6 pr-2"
      role="log"
    >
      {messages.map((message) => {
        if (message.role === 'assistant') return <Answer message={message} key={message.id} />
        if (message.role === 'problem')
          return (
            <div
              key={message.id}
              role="alert"
              className="row sub border-l-2 pl-3 border-(--danger) select-text"
            >
              <i className="dot danger" />
              {message.text}
            </div>
          )
        return (
          <div key={message.id} className="group flex flex-col items-end">
            <div className="max-w-[85%] rounded-[20px] bg-(--bg-surface) border border-(--border-subtle) px-4 py-2.5 text-[15px] whitespace-pre-wrap wrap-anywhere select-text">
              {message.text}
            </div>
            <div className="row sub opacity-0 group-hover:opacity-100 group-focus-within:opacity-100 transition-opacity mt-1">
              {time(message.date)}
              <button
                className="icon"
                title="Copy message"
                onClick={() => glade.call('system.copyText', { text: message.text })}
              >
                <Copy />
              </button>
              <button className="plain" disabled={busy} onClick={() => edit(message)}>
                <Pencil />
                Edit
              </button>
            </div>
          </div>
        )
      })}
      {thinking && (
        <div role="status" className="row sub">
          <LoaderCircle className="animate-spin text-(--accent)" />
          {state.message || 'Thinking…'}
        </div>
      )}
    </div>
  )
})

function Composer() {
  const {
    state: { assistant },
    command,
    notify,
  } = useGlade(['assistant'])
  const [draft, setDraft] = useState('')
  const [editing, setEditing] = useState<string>()
  const [sending, setSending] = useState(false)
  const input = useRef<HTMLTextAreaElement>(null)
  const { messages, state } = assistant
  const thinking = state.status === 'thinking'
  const empty = !messages.length && !thinking
  const busy = thinking || sending
  useLayoutEffect(() => {
    const field = input.current
    if (!field) return
    field.style.height = 'auto'
    field.style.height = field.scrollHeight + 'px'
  }, [draft])
  useLayoutEffect(() => {
    if (command?.name === 'focusComposer') input.current?.focus()
  }, [command])
  const edit = useCallback((message?: AssistantMessageDTO) => {
    setEditing(message?.id)
    setDraft(message?.text ?? '')
    input.current?.focus()
  }, [])
  async function send(text: string) {
    const question = text.trim()
    if (!question || busy) return
    const messageId = editing
    setSending(true)
    edit()
    try {
      if (messageId) await glade.call('assistant.askEdited', { messageId, question })
      else await glade.call('assistant.ask', { question })
    } catch (error) {
      notify(String(error))
      if (!input.current?.value) {
        setDraft(question)
        setEditing(messageId)
      }
    } finally {
      setSending(false)
    }
  }
  return (
    <>
      {empty ? (
        <div className="text-center mb-8">
          <Sparkles className="mx-auto mb-5 size-7! text-(--accent)" />
          <h1 className="text-[30px] font-semibold tracking-[-0.9px] mb-6">Ask about this Mac</h1>
          <div className="flex flex-wrap justify-center gap-2">
            {starters.map(([Icon, question]) => (
              <button
                key={question}
                disabled={busy}
                onClick={() => send(question)}
                className="rounded-full! px-4! py-2! text-[13px]! font-normal! border-(--border-subtle)!"
              >
                <Icon className="sub" />
                {question}
              </button>
            ))}
          </div>
        </div>
      ) : (
        <MessageList busy={busy} edit={edit} />
      )}
      <div className="bg-(--bg-surface) rounded-[21px] p-3 border border-(--border-strong) focus-within:border-(--text-tertiary)">
        {editing && (
          <button className="mb-2 rounded-full!" onClick={() => edit()}>
            <X />
            Cancel Edit
          </button>
        )}
        <textarea
          ref={input}
          rows={1}
          value={draft}
          aria-label="Question"
          placeholder={empty ? 'Ask a question…' : 'Ask a follow-up…'}
          className="block resize-none w-full text-[15px] leading-6 max-h-[24vh] min-h-12 px-2 py-1 outline-none! select-text"
          onChange={(event) => setDraft(event.target.value)}
          onKeyDown={(event) => {
            if (event.nativeEvent.isComposing) return
            if (event.key === 'Escape' && editing) edit()
            if (event.key === 'Enter' && !event.shiftKey) {
              event.preventDefault()
              void send(draft)
            }
          }}
        />
        <div className="row justify-between mt-2">
          <Toolbar />
          <button
            className="primary rounded-full! size-8 shrink-0 p-0!"
            title="Send"
            disabled={busy || !draft.trim()}
            onClick={() => send(draft)}
          >
            <ArrowUp className="size-5!" />
          </button>
        </div>
      </div>
    </>
  )
}

export default function AssistantScreen() {
  const {
    state: { assistant },
  } = useGlade(['assistant'])
  return (
    <div className="max-w-[740px] mx-auto w-full flex flex-col justify-center h-[calc(100dvh-var(--chrome-h)-2*clamp(16px,2.5cqw,36px))]">
      {assistant.providers.some((provider) => provider.state === 'ready') ? (
        <Composer key={assistant.conversationID} />
      ) : (
        <NoAssistant />
      )}
    </div>
  )
}
