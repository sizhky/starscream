// The card page: finished answers as cards on the right screen edge (Panels.swift loads it).
// The answer view, the question form and the editor are Sutragana's own source (vite.config.ts, @sutragana), so a fix there reaches the cards too.
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import remarkGfm from 'remark-gfm';
import remarkMath from 'remark-math';
import { AnswerPieces, CanvasCards, imageField, NO_STEPS } from '@sutragana/AnswerView.tsx';
import { QuestionCard, type Filled } from '@sutragana/AnswerControls.tsx';
import { askedQuestions, displayAnswer } from '@sutragana/answerBlocks.ts';
import { remarkCancelled, remarkSoftBreaks, remarkTodoTail } from '@sutragana/answerMarkdown.ts';
import { answersOf, BAND, bandFit, beat, cardAt, cardQuestions, cardKey, EDGES, glassHeight, GRIP, heading, INSET, lean, lookOf, openBox, PEEK, piles, resizeBox, restHeight, shareOf, stamp, START, type DeskCard, type Edge, type Look, type Placed, type Size } from './desk.ts';
import { CheckIcon, CloseIcon, RevealIcon } from '@sutragana/icons.tsx';
import { Selected } from './Copied.tsx';
import { useGlass, type Pane } from './glass.ts';
import { AlertIcon, QuestionIcon, ToolLogo } from './icons.tsx';
import { onDesk, sampleAct, samples } from './samples.ts';
import { ProseInput } from '@sutragana/LivePreviewEditor.tsx';
import { TREE_LOADED } from '@sutragana/Notes.tsx';
import { IMAGE_REF } from '@sutragana/mobileTree.ts';
import { detail, json, send, store, storedJson, viewProject } from '@sutragana/native.ts';
import { readingLine, wheelPx } from '@sutragana/readingLine.ts';

const PLUGINS = [remarkGfm, remarkCancelled, remarkTodoTail, remarkSoftBreaks, remarkMath];
const NO_BRANCHES = new Set<string>();
const POLL_MS = 3000, OPEN_MS = 120, CLOSE_MS = 300, TILT = 6, BEAT_S = 2.4, PREVIEW_MS = 4000;
const SEEN_KEY = 'starscream-seen';
/** One card size per monitor. The app names the monitor in ?monitor (Panels.swift). */
const PARAMS = new URLSearchParams(window.location.search);
const SIZE_KEY = 'starscream-size', MONITOR = PARAMS.get('monitor') || '1';
const savedSizes = () => storedJson<Record<string, Size>>(SIZE_KEY, {});
const KINDS = { completed: ['Finished', CheckIcon], input_needed: ['Needs you', QuestionIcon], failed: ['Failed', AlertIcon] } as const;
const TOOLS: Record<string, string> = { sutragana: 'Sutragana', 'claude-code': 'Claude Code', 'claude-desktop': 'Claude desktop', codex: 'Codex', 'codex-desktop': 'Codex desktop' };

type Shell = { webkit?: { messageHandlers?: { desk?: { postMessage: (m: unknown) => void } } } };
const shell = (window as unknown as Shell).webkit?.messageHandlers?.desk;
/** Only AppKit can bend and blur the apps behind the panel. */
const drawGlass = shell && ((panes: Pane[]) => shell.postMessage({ type: 'glass', panes }));
/** The panel seldom has the keyboard, and then WebKit refuses the page its clipboard. */
const copyText = (text: string) => { if (shell) shell.postMessage({ type: 'copy', text }); else void navigator.clipboard?.writeText(text).catch(() => {}); };

/** One action of the desk (StarscreamCore/Desk.swift); returns why it failed, or ''. */
const act = async (path: 'open' | 'reply' | 'decide', body: object) => {
    const res = await send(`/desk/${path}`, json('POST', body));
    return res.ok ? '' : detail(res, 'Starscream did not answer.');
};
/** The card as the desk finds it again. */
const named = (card: DeskCard) => ({ tool: card.tool, session: card.session, at: card.at });

/** Runs one action on a card. `words` is what the user wrote: a failed action puts it back in the reply box. A question form keeps its own answers. */
type Act = (card: DeskCard, action: () => Promise<string>, words?: string) => void;
/** What one monitor's page tells the others, so a card leaves, stops glowing or holds the same draft on all of them at once. */
type News = { gone: string } | { back: string } | { seen: string[] } | { draft: string; text: string } | { form: string; filled?: Filled } | { todos: true };
/** The answer, and what the user can do on an open card: decide, answer, retry or reply. Questions follow the answer in its scroller, so a long
 *  answer and a long form each get the whole height. */
function Body({ card, asks, draft, onDraft, filled, onFilled, onAct, busy, error }: {
    card: DeskCard; asks: boolean; draft: string; onDraft: (text: string) => void; filled?: Filled; onFilled: (filled: Filled) => void; onAct: Act; busy: boolean; error: string;
}) {
    const { ask } = card, text = draft.trim(), app = TOOLS[card.tool] ?? card.tool;
    const decide = (choice: string, more = {}) => onAct(card, () => act('decide', { id: ask!.id, choice, ...more }));
    const say = (words: string, branch = !!card.replied, keep = words) => onAct(card, () => act(card.can.includes('draft') ? 'open' : 'reply', { ...named(card), text: words, branch }), keep);
    const canSay = card.can.includes('reply') || card.can.includes('draft');
    const asked = ask ? cardQuestions(ask.questions ?? []) : canSay && card.event !== 'failed' ? askedQuestions(card.answer) : [];
    const box = (placeholder: string, onEnter?: () => void) => (
        <ProseInput value={draft} placeholder={placeholder} ariaLabel={placeholder} onChange={onDraft} {...imageField}
            onKeyDown={(e) => { if (onEnter && e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) { e.preventDefault(); if (text && !busy) onEnter(); } }} />
    );
    return <>
        <Answer card={card} asks={asks} form={asked.length > 0 && <div className="desk-form" aria-busy={busy}>
            <QuestionCard key={stamp(card)} filled={filled} onFilled={onFilled} submitLabel="Send Answers" questions={asked}
                onSubmit={(words, lines, notes) => ask?.questions ? decide('allow', { answers: answersOf(ask.questions, lines, notes) }) : say(words, undefined, '')} />
        </div>} />
        {((ask && !ask.questions) || (!ask && canSay && !asked.length)) && <div className="desk-form" aria-busy={busy}>
            {ask && <div className="desk-compose stacked">
                {box('Why not, or what to do instead. Sent with Deny…')}
                <div className="desk-actions">
                    <button type="button" onClick={() => decide('elsewhere')}>Ask in {app}</button>
                    <button type="button" onClick={() => decide('deny', { message: text })}>Deny</button>
                    <button type="button" className="primary" disabled={!!text} title={text ? 'Clear the note to allow' : undefined} onClick={() => decide('allow')}>Allow Once</button>
                </div>
            </div>}
            {!ask && <div className="desk-compose">
                {box(`Reply to ${card.model ?? app}…`, () => say(text))}
                <div className="desk-actions">
                    {card.event === 'failed' && card.tool === 'sutragana' && <button type="button" onClick={() => say(card.question, !!card.turn, draft)}>Retry</button>}
                    <button type="button" className="primary" disabled={!text} onClick={() => say(text)}>{card.can.includes('draft') ? `Fill In ${app}` : 'Reply'}</button>
                </div>
            </div>}
        </div>}
        {error && <p className="desk-error" role="alert">{error}</p>}
    </>;
}

/** Whether the user answered anything on a question form. Opening another question is not an answer. */
const begun = (f?: Filled) => !!f && (f.picks.some((p) => p.length > 0) || f.others.some(Boolean) || !!f.notes.trim());

/** A question as a card shows it. The card keeps the image paths, because Retry sends them again.
 *  shownQuestion('see [Image: /a.png]') → 'see [IMAGE]' */
const shownQuestion = (question: string) => question.replace(new RegExp(IMAGE_REF, 'g'), '[IMAGE]');

/** What happened, the question turned to read upwards, and the app's logo. `onCut` hears whether the band has room for the whole question. */
function Band({ word, Glyph, question, tool, app, fit: { run, logo }, onCut }: {
    word: string; Glyph: typeof CheckIcon; question: string; tool: string; app: string; fit: ReturnType<typeof bandFit>; onCut?: (cut: boolean) => void;
}) {
    const words = useRef<HTMLElement>(null);
    useLayoutEffect(() => { const el = words.current; if (el) onCut?.(el.scrollHeight > el.clientHeight + 2); }, [question, run, onCut]);
    return <div className={`desk-band${logo === 'beside' ? ' short' : ''}`} title={word}><Glyph className="desk-kind" /><span style={{ width: run }}><i ref={words}>{question}</i></span>
        <ToolLogo tool={tool} className="desk-logo" role="img" aria-label={app} /></div>;
}

/** When each card on the desk pulses. A card keeps its delay for as long as it lies there, so its pulse never jumps. */
const beats = new Map<string, { phase: number; delay: string }>();
function timeBeats(placed: Placed[]) {
    const keys = placed.map((p) => cardKey(p.card));
    for (const key of beats.keys()) if (!keys.includes(key)) beats.delete(key);
    keys.forEach((key, i) => {
        if (beats.has(key)) return;
        const phase = beat(beats.get(keys[i - 1])?.phase, beats.get(keys[i + 1])?.phase);
        beats.set(key, { phase, delay: `${-((performance.now() / 1000 + phase * BEAT_S) % BEAT_S)}s` });
    });
    return new Map(beats);
}

function Answer({ card, asks, form }: { card: DeskCard; asks: boolean; form: ReactNode }) {
    const text = card.ask ? card.ask.text ?? '' : displayAnswer(card.answer);
    const thread = useRef<HTMLDivElement>(null), end = useRef<HTMLDivElement>(null);
    const [below, setBelow] = useState(false);  // The questions are out of sight, so a button leads to them.
    const hasForm = !!form;
    // Sutragana's own todo boxes save to this canvas and turn. Another tool's answer has no place to save a tick, so its boxes stay still.
    const canvas = card.tool === 'sutragana' && card.event !== 'failed' && card.turn && !card.sample ? card.session : null;
    const todos = useMemo(() => ({ remarkPlugins: PLUGINS, branchedTurns: NO_BRANCHES, canvasId: canvas, project: card.project_id || 'library' }), [canvas, card.project_id]);
    useEffect(() => {
        if (!hasForm || !end.current) return;
        const seen = new IntersectionObserver(([e]) => setBelow(!e.isIntersecting), { root: thread.current, rootMargin: '0px 0px -70px' });
        seen.observe(end.current);
        return () => seen.disconnect();
    }, [hasForm]);
    // The wheel moves the reading line, as in Sutragana's hypertree.
    useEffect(() => {
        const box = thread.current, reading = readingLine();
        if (!box) return;
        const wheel = (e: WheelEvent) => {
            if (e.ctrlKey || !e.cancelable || Math.abs(e.deltaX) > Math.abs(e.deltaY)) return;
            if ((e.target as Element).closest('.desk-form')) return;  // Over the questions the text only scrolls.
            const question = (e.target as Element).closest('.desk-question');
            if (question && question.scrollHeight > question.clientHeight) return;  // A long question scrolls by itself.
            e.preventDefault();
            reading.press(box);
            reading.cursor(box, wheelPx(e, box));
        };
        box.addEventListener('wheel', wheel, { passive: false });
        return () => box.removeEventListener('wheel', wheel);
    }, []);
    return (
        <div className="desk-tile">
            <div className="desk-thread" ref={thread}>
                {asks && <div className="desk-question">{shownQuestion(card.question)}</div>}
                {card.ask?.name && <p className="desk-wants">Wants to use <b>{card.ask.name}</b></p>}
                {text && <CanvasCards.Provider value={todos}><div className="answer" {...(canvas && { 'data-note-msg': card.turn, 'data-note-part': 'answer' })}>
                    <AnswerPieces text={text} steps={NO_STEPS} remarkPlugins={PLUGINS} foldHeadings="first-open" />
                </div></CanvasCards.Provider>}
                {form && <div ref={end}>{form}</div>}
            </div>
            {hasForm && below && <button type="button" className="desk-jump"
                onClick={() => thread.current?.scrollTo({ top: end.current!.offsetTop - 14, behavior: 'smooth' })}>Go to Questions</button>}
        </div>
    );
}

export function Desk() {
    const [real, setReal] = useState<DeskCard[]>([]);
    const [tests, setTests] = useState<DeskCard[]>([]);  // On the desk while the settings window is open.
    const cards = useMemo(() => [...real, ...tests], [real, tests]);
    const [gone, setGone] = useState<string[]>([]);
    const [seen, setSeen] = useState<string[]>(() => storedJson(SEEN_KEY, []));
    const [open, setOpen] = useState<string | null>(null);
    const [look, setLook] = useState(() => lookOf(PARAMS.get('look')));
    const [share, setShare] = useState(() => shareOf(PARAMS.get('height')));  // A closed card's part of the screen height.
    const [size, setSize] = useState({ w: window.innerWidth, h: window.innerHeight });
    const [cardSize, setCardSize] = useState<Size>(() => savedSizes()[MONITOR] ?? START);
    const [top, setTop] = useState<number | null>(null);  // Where a resize left the open card.
    const [sizing, setSizing] = useState(false);
    const [menu, setMenu] = useState(false);  // A todo's status menu (Sutragana, TodoStatus.tsx) is open.
    const [cut, setCut] = useState(false);
    const [drafts, setDrafts] = useState<Record<string, string>>({});  // By card: a reply half written survives a newer answer.
    const [forms, setForms] = useState<Record<string, Filled | undefined>>({});  // By stamp: a newer answer asks other questions.
    const [errors, setErrors] = useState<Record<string, string>>({});
    const [busy, setBusy] = useState<string | null>(null);
    const latest = useRef<DeskCard[]>([]);
    useLayoutEffect(() => { latest.current = cards; }, [cards]);

    const channel = useRef<BroadcastChannel | null>(null);
    const reload = useRef(() => {});
    const hear = useCallback((news: News) => {
        if ('todos' in news) reload.current();
        else if ('seen' in news) setSeen(news.seen);
        else if ('draft' in news) setDrafts((all) => ({ ...all, [news.draft]: news.text }));
        else if ('form' in news) setForms((all) => ({ ...all, [news.form]: news.filled }));
        else if ('gone' in news) setGone((all) => all.includes(news.gone) ? all : [...all, news.gone]);
        else setGone((all) => all.filter((x) => x !== news.back));
    }, []);
    useEffect(() => {
        const open = channel.current = new BroadcastChannel('starscream');
        open.onmessage = (e) => hear(e.data);
        return () => { channel.current = null; open.close(); };
    }, [hear]);
    /** Changes the desk on this monitor and on the others. */
    const tell = useCallback((news: News) => { hear(news); channel.current?.postMessage(news); }, [hear]);

    /** A card with work that the user has not sent. Only the user takes it off the desk. */
    const unsent = useRef<(card: DeskCard) => boolean>(() => false);
    useLayoutEffect(() => { unsent.current = (card) => !!drafts[cardKey(card)]?.trim() || begun(forms[stamp(card)]); }, [drafts, forms]);
    const clear = useCallback((card: DeskCard) => { tell({ draft: cardKey(card), text: '' }); tell({ form: stamp(card) }); }, [tell]);

    /** Takes a reply off the desk. A refused delete puts the card back. */
    const dismiss = useCallback(async (card: DeskCard) => {
        const id = stamp(card);
        tell({ gone: id });
        if (card.sample) return;
        const res = await send(`/desk?${new URLSearchParams({ tool: card.tool, session: card.session, at: card.at })}`, { method: 'DELETE' });
        if (!res.ok) tell({ back: id });
    }, [tell]);
    useEffect(() => {
        let timer = 0, last = '', ended = false;
        const poll = async () => {
            clearTimeout(timer);
            const res = await send('/desk', { cache: 'no-store' });
            const text = res.ok ? await res.text().catch(() => last) : last;  // A restarting backend keeps the cards.
            if (ended) return;
            if (text && text !== last) {
                last = text;
                setReal(JSON.parse(text));
            }
            clearTimeout(timer);  // A saved todo starts a poll of its own.
            timer = window.setTimeout(poll, POLL_MS);
        };
        reload.current = () => void poll();
        void poll();
        return () => { ended = true; clearTimeout(timer); };
    }, []);
    // Sutragana's todo code asks for a new tree after each write, and keeps its own mark on the box until the tree is drawn.
    useEffect(() => { window.dispatchEvent(new CustomEvent(TREE_LOADED)); }, [real]);
    useEffect(() => {
        const saved = () => tell({ todos: true });
        window.addEventListener('refreshTree', saved);
        return () => window.removeEventListener('refreshTree', saved);
    }, [tell]);
    // The menu is not a part of the card. It may reach past the card's edge, and its filter needs the keyboard.
    useEffect(() => {
        const look = new MutationObserver(() => setMenu(!!document.querySelector('.status-menu')));
        look.observe(document.body, { childList: true, subtree: true });
        return () => look.disconnect();
    }, []);
    useEffect(() => { if (menu) shell?.postMessage({ type: 'type' }); }, [menu]);

    const shown = useMemo(() => onDesk(cards, gone), [cards, gone]);
    const rest = restHeight(size.h, share);
    const laid = useMemo(() => piles(shown, size.h, rest), [shown, size.h, rest]);
    const placed = useMemo(() => laid.flatMap((p) => p.cards), [laid]);
    const timed = useMemo(() => timeBeats(placed), [placed]);
    const opened = placed.find((p) => cardKey(p.card) === open);
    const openY = opened?.y;
    const box = useMemo(() => openY === undefined ? null : openBox(openY, size.w, size.h, cardSize, top), [openY, size, cardSize, top]);

    // Only the open card takes the mouse, so a closed card never blocks the scrollbar under it.
    // Its grips lie half outside it, and a resize may take the pointer anywhere on the panel.
    const whole = sizing || menu, held = whole ? null : box;
    useEffect(() => {
        shell?.postMessage({ type: 'hot', box: whole ? { x: 0, y: 0, ...size } : held && { x: held.x - GRIP, y: held.y - GRIP, w: held.w + 2 * GRIP, h: held.h + 2 * GRIP } });
    }, [held, whole, size]);
    const root = useGlass(look === 'glass', drawGlass);
    const selecting = useRef(false);

    /** Opens a card, or none. The card it closes was read, so it stops glowing; a question glows until it is answered. */
    const shownKey = useRef<string | null>(null);
    const preview = useRef(0);  // The timer of a card that a new look opened. The user did not open it, so it stays unread.
    const show = useCallback((next: string | null) => {
        clearTimeout(preview.current);
        preview.current = 0;
        const read = shownKey.current !== next && latest.current.find((c) => cardKey(c) === shownKey.current);
        shownKey.current = next;
        setOpen(next);
        setTop(null);
        if (!read || read.event === 'input_needed') return;
        const live = new Set(latest.current.map(stamp));
        const kept = [...new Set([...storedJson<string[]>(SEEN_KEY, []).filter((s) => live.has(s)), stamp(read)])];
        store.set(SEEN_KEY, JSON.stringify(kept));
        tell({ seen: kept });
    }, [tell]);

    // The app reports the pointer, because macOS sends no moves to a panel that lets clicks through.
    const point = useRef<(p: { x: number; y: number } | null) => void>(() => {});
    const aim = useRef<{ key: string | null; timer: number }>({ key: null, timer: 0 });
    useLayoutEffect(() => {
        point.current = (p) => {
            if (whole || selecting.current) return;
            const key = cardAt(p, placed, open, box, size.w);
            // A card stays open while the user types in it, wherever the pointer goes.
            if (open && key !== open && document.hasFocus() && document.activeElement?.closest('.desk-form [contenteditable="true"]')) return;
            if (preview.current) {
                if (!key) return;  // The pointer is still in the settings window.
                if (key === open) show(key);  // The pointer reached the card, so it stays open as any other.
            }
            if (key === aim.current.key) return;
            clearTimeout(aim.current.timer);
            aim.current = { key, timer: key === open ? 0 : window.setTimeout(() => show(key), key ? OPEN_MS : CLOSE_MS) };
        };
    }, [placed, open, box, size.w, show, whole, selecting]);
    /** Draws every card in the look that the user chose. */
    const restyle = useRef<(next: Look) => void>(() => {});
    /** A closed card shows little of a look or its frost, so the newest one slides out for a moment. */
    const slideOut = useRef(() => {});
    useLayoutEffect(() => {
        restyle.current = (next) => {
            if (next === look) return;  // The app repeats the look when the page is ready.
            setLook(next);
            slideOut.current();
        };
        slideOut.current = () => {
            const newest = placed.reduce<DeskCard | null>((a, { card }) => a && a.at >= card.at ? a : card, null);
            if (!newest || (open && !preview.current)) return;
            clearTimeout(preview.current);
            if (!preview.current) setOpen(cardKey(newest));
            preview.current = window.setTimeout(() => show(null), PREVIEW_MS);
        };
    }, [look, placed, open, show]);
    /** Puts the test cards on the desk, or takes them off. `at` is when the settings window opened. */
    const test = useCallback((at: string | null) => {
        setTests(at ? samples(at) : []);
        setDrafts((all) => Object.fromEntries(Object.entries(all).filter(([key]) => !key.includes(':sample-'))));
        if (!at && shownKey.current?.includes(':sample-')) { aim.current.key = null; show(null); }
    }, [show]);
    useEffect(() => {
        const moved = (e: Event) => point.current((e as CustomEvent).detail);
        const tested = (e: Event) => test((e as CustomEvent).detail);
        const styled = (e: Event) => restyle.current(lookOf((e as CustomEvent).detail));
        const frosted = () => slideOut.current();
        const grown = (e: Event) => setShare(shareOf((e as CustomEvent).detail));
        const escape = (e: KeyboardEvent) => { if (e.key === 'Escape') { aim.current.key = null; show(null); } };
        const mouse = (e: PointerEvent) => point.current({ x: e.clientX, y: e.clientY });
        const resized = () => setSize({ w: window.innerWidth, h: window.innerHeight });
        window.addEventListener('starscream:pointer', moved);
        window.addEventListener('starscream:look', styled);
        window.addEventListener('starscream:frost', frosted);
        window.addEventListener('starscream:height', grown);
        window.addEventListener('starscream:tests', tested);
        window.addEventListener('keydown', escape);
        window.addEventListener('resize', resized);
        if (!shell) window.addEventListener('pointermove', mouse);
        shell?.postMessage({ type: 'ready' });
        return () => {
            window.removeEventListener('starscream:pointer', moved);
            window.removeEventListener('starscream:look', styled);
            window.removeEventListener('starscream:frost', frosted);
            window.removeEventListener('starscream:height', grown);
            window.removeEventListener('starscream:tests', tested);
            window.removeEventListener('keydown', escape);
            window.removeEventListener('resize', resized);
            window.removeEventListener('pointermove', mouse);
        };
    }, [show, test]);

    /** Every card takes the new size, and this monitor keeps it. */
    const saveSize = (next: Size) => {
        setCardSize(next);
        store.set(SIZE_KEY, JSON.stringify({ ...savedSizes(), [MONITOR]: next }));
    };
    const resize = (e: React.PointerEvent<HTMLElement>, edge: Edge) => {
        if (!box || e.button) return;
        e.preventDefault();
        const grip = e.currentTarget, x = e.clientX, y = e.clientY;
        let next = box;
        grip.setPointerCapture(e.pointerId);
        setSizing(true);
        grip.onpointermove = (m) => {
            next = resizeBox(box, edge, m.clientX - x, m.clientY - y, size.w, size.h);
            setTop(next.y);
            setCardSize({ w: next.w, h: next.h });
        };
        grip.onpointerup = grip.onpointercancel = () => {
            grip.onpointermove = grip.onpointerup = grip.onpointercancel = null;
            setSizing(false);
            if (next !== box) saveSize({ w: next.w, h: next.h });
        };
    };
    const close = () => { aim.current.key = null; show(null); };
    /** Runs one action. A reply or a jump can take seconds, so its card leaves first and comes back only with a reason why it failed.
     *  A decision takes milliseconds, so its card waits for the result and keeps the form as the user filled it. */
    const run: Act = async (card, live, words = '') => {
        const action = card.sample ? () => sampleAct(card) : live;
        const key = cardKey(card), id = stamp(card);
        if (card.ask) {
            if (busy) return;
            setBusy(key);
            const error = await action();
            setBusy(null);
            setErrors((all) => ({ ...all, [id]: error }));
            if (error) return;
            clear(card);
            if (shownKey.current === key) close();
            return tell({ gone: id });
        }
        close();
        tell({ gone: id });
        setErrors((all) => ({ ...all, [id]: '' }));
        tell({ draft: key, text: '' });
        const error = await action();
        if (!error) { tell({ form: id }); return void dismiss(card); }
        setErrors((all) => ({ ...all, [id]: error }));
        if (words) tell({ draft: key, text: words });
        tell({ back: id });
    };
    const visit = (card: DeskCard) => {
        if (!card.can.includes('open')) return;
        const go = () => card.sample ? sampleAct(card) : act('open', named(card));
        // An ask or unsent work still waits after the jump, so its card stays.
        if (card.ask || unsent.current(card)) void go().then((error) => setErrors((all) => ({ ...all, [stamp(card)]: error })));
        else void run(card, go);
    };

    const lying = placed.map(({ card, y, end }, i) => {
        const key = cardKey(card), isOpen = key === open && !!box;
        const over = placed.slice(0, i).filter((p) => p !== opened).at(-1);  // The card that covers the top of this one.
        const glass = look === 'glass' && !isOpen ? glassHeight(rest, over && end - over.end) : undefined;
        const fit = isOpen ? bandFit(box.h, box.h) : bandFit(end - y, rest);
        const style = {
            '--y': `${isOpen ? box.y : end - (glass?.low ?? rest)}px`, '--tilt': `${lean(card.session) * TILT}deg`, '--model': card.colour || '#8a6a32', '--beat': timed.get(key)?.delay, '--shows': `${fit.shows}px`, '--under': `${glass?.under ?? 0}px`,
            // The open card lies under the others, so it does not cover their bands.
            width: openBox(y, size.w, size.h, cardSize).w, height: isOpen ? box.h : glass?.low, zIndex: isOpen ? 0 : placed.length - i,
        } as React.CSSProperties;
        return { card, key, isOpen, fit, style, state: `${isOpen ? ' open' : ''}${isOpen && sizing ? ' sizing' : ''}` };
    });

    return (
        <div ref={root} className="desk" data-look={look} data-shell={shell ? '' : undefined} style={{ '--band': `${BAND}px`, '--inset': `${INSET}px`, '--peek': `${PEEK}px`, '--rest': `${rest}px` } as React.CSSProperties}>
            {/* Every glow lies under every card, so none falls on a neighbour. */}
            <div className="desk-glows">{lying.map(({ key, state, style }) => <div key={key} className={`desk-glow${state}`} style={style} />)}</div>
            {lying.map(({ card, key, isOpen, fit, style, state }) => {
                const error = errors[stamp(card)] ?? '';
                const app = TOOLS[card.tool] ?? card.tool, head = heading(card, app);
                const [word, Glyph] = error ? ['Action failed', AlertIcon] as const : KINDS[card.event];
                if (isOpen) viewProject(card.tool === 'sutragana' ? card.project_id || 'library' : 'starscream');  // Its images load from there, and an image the user pastes goes there.
                return (
                    <article key={key} data-pane={key} data-event={error ? 'failed' : card.event} aria-label={`${card.project}, ${card.title}: ${word}`}
                        className={`desk-card${state}${!error && (card.read || seen.includes(stamp(card))) ? ' seen' : ''}`}
                        style={style}>
                        <div className="desk-paper">
                            <Band word={word} Glyph={Glyph} question={shownQuestion(card.question)} tool={card.tool} app={app} fit={fit} onCut={isOpen ? setCut : undefined} />
                            {isOpen && <div className="desk-sheet">
                                <header>
                                    <div>
                                        <h3 title={card.title}>{head.title}</h3>
                                        <p><i className="desk-model" />{[card.model ?? 'Unknown model', ...head.place].join(' · ')}</p>
                                    </div>
                                    {card.can.includes('open') && <button type="button" aria-label={`Open ${card.title}`} title="Open" onClick={() => visit(card)}><RevealIcon /></button>}
                                    <button type="button" aria-label={card.ask ? `Ask in ${app}` : `Dismiss ${card.title}`} title={card.ask ? `Ask in ${app}` : 'Dismiss'}
                                        onClick={() => { if (card.ask) run(card, () => act('decide', { id: card.ask!.id, choice: 'elsewhere' })); else { show(null); clear(card); void dismiss(card); } }}><CloseIcon /></button>
                                </header>
                                <div className="desk-body" onPointerDown={(e) => { if ((e.target as Element).closest('.desk-form')) shell?.postMessage({ type: 'type' }); }}>
                                    <Body card={card} asks={cut} draft={drafts[key] ?? ''} onDraft={(text) => { if (text !== (drafts[key] ?? '')) tell({ draft: key, text }); }}
                                        filled={forms[stamp(card)]} onFilled={(filled) => tell({ form: stamp(card), filled })} onAct={run} busy={busy === key} error={error} />
                                </div>
                            </div>}
                        </div>
                        {isOpen && EDGES.map((edge) => <div key={edge} className="desk-grip" data-edge={edge} title="Drag to resize every card. Double-click to reset."
                            onPointerDown={(e) => resize(e, edge)} onDoubleClick={() => { setTop(null); saveSize(START); }} />)}
                        {isOpen && sizing && box && <output className="desk-size">{Math.round(box.w)} × {Math.round(box.h)}</output>}
                    </article>
                );
            })}
            {/* After the cards, so that the glass of a chip lies on theirs. */}
            {laid.map((pile) => {
                // A long name would lie on the words of the open card, so beside that card it ends at the card's edge.
                const beside = box && pile.y < box.y + box.h && pile.y + 20 > box.y;
                return (
                    <div key={pile.project} className="desk-chip" data-pane={pile.project} style={{ transform: `translateY(${pile.y}px)`, maxWidth: beside ? size.w - box.x - box.w - 4 : undefined }} title={pile.project}>
                        <span>{pile.project}</span> {pile.cards.length}
                    </div>
                );
            })}
            <Selected copy={copyText} selecting={selecting} />
        </div>
    );
}
