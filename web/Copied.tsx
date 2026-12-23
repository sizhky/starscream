// Selected text on a card copies itself as the mouse button comes up, and a rainbow runs around it for a moment.
// We draw the selection too. WebKit's own also fills the line ends and the list indent, so no outline can follow it.
import { useEffect, useState, type RefObject } from 'react';
import { createPortal, flushSync } from 'react-dom';
import { outline, type Box } from './desk.ts';

/** The text the user can select: the answer and the heading, but not the question form, whose fields have their own selection. */
const READABLE = '.desk-thread, .desk-sheet header > div';
const readable = (at: EventTarget | null) => at instanceof Element && !at.closest('.desk-form, button') && !!at.closest(READABLE);

/** Text without a place on the card: the form's own, the words of a formula for a screen reader, and a folded section. */
const UNSEEN = '.desk-form, .katex-mathml, details:not([open]) > :not(summary)';

/** The selected part of one text region, in the coordinates of its content, so it scrolls with the text. */
type Mark = { root: Element; d: string };

function marks(): Mark[] {
    const selection = window.getSelection();
    if (!selection?.rangeCount || selection.isCollapsed) return [];
    const range = selection.getRangeAt(0);
    return [...document.querySelectorAll(READABLE)].filter((root) => range.intersectsNode(root)).flatMap((root) => {
        // A wide code block and a section that is opening hide text, and hidden text gets no box.
        const clips = new Map<Element, DOMRect[]>([[root, []]]);
        const clipsOf = (el: Element): DOMRect[] => {
            const known = clips.get(el);
            if (known) return known;
            const above = clipsOf(el.parentElement!);
            const own = getComputedStyle(el).overflow === 'visible' ? above : [...above, el.getBoundingClientRect()];
            clips.set(el, own);
            return own;
        };
        const box = root.getBoundingClientRect(), dx = root.scrollLeft - box.x, dy = root.scrollTop - box.y, rects: Box[] = [];
        // The rects of the whole range also hold the boxes of paragraphs, which are wider than their text.
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            const parent = node.parentElement!;
            if (!range.intersectsNode(node) || !node.textContent?.trim() || parent.closest(UNSEEN)) continue;
            const part = document.createRange();
            part.selectNodeContents(node);
            if (node === range.startContainer) part.setStart(node, range.startOffset);
            if (node === range.endContainer) part.setEnd(node, range.endOffset);
            for (const r of part.getClientRects()) {
                let { left, top, right, bottom } = r;
                for (const c of clipsOf(parent)) [left, top, right, bottom] = [Math.max(left, c.left), Math.max(top, c.top), Math.min(right, c.right), Math.min(bottom, c.bottom)];
                rects.push({ x: left + dx, y: top + dy, w: right - left, h: bottom - top });
            }
        }
        const d = outline(rects);
        return d ? [{ root, d }] : [];
    });
}

const RAINBOW = ['#ff4d6d', '#ff9f1c', '#ffe14d', '#3ddc84', '#2ec4ff', '#8b5cff', '#ff4d6d'];

/** Draws the selection, and copies it as the button comes up. `selecting` is true until then, because the pointer may leave the card.
 *  It keeps its own state, so a drag draws no card again. */
export function Selected({ copy, selecting }: { copy: (text: string) => void; selecting: RefObject<boolean> }) {
    const [drawn, setDrawn] = useState<Mark[]>([]);
    const [flourish, setFlourish] = useState(0);  // Counts the copies; 0 is no rainbow.
    useEffect(() => {
        let changed = false, copies = 0;
        // A fold, a resize or a newer answer moves the text.
        const moved = new ResizeObserver(() => setDrawn(marks()));
        const draw = () => {
            const next = marks();
            setDrawn(next);
            moved.disconnect();
            for (const { root } of next) for (const el of [root, ...root.children]) if (el instanceof HTMLElement) moved.observe(el);
            return next;
        };
        const select = () => { changed = true; draw(); };
        const span = () => { const s = window.getSelection(); return s && [s.anchorNode, s.anchorOffset, s.focusNode, s.focusOffset]; };
        let before = span();
        const down = (e: PointerEvent) => {
            selecting.current = !e.button && readable(e.target);
            changed = false;
            before = span();
            setFlourish(0);
        };
        const cancel = () => { selecting.current = false; };
        const up = () => {
            if (!selecting.current) return;
            cancel();
            // A click on selected text drops the selection only after this event, and it selected nothing new.
            const now = span();
            if (!changed && now?.every((x, i) => x === before?.[i])) return;
            const text = window.getSelection()?.toString() ?? '';
            if (!text.trim()) return;
            flushSync(() => { draw(); setFlourish(++copies); });
            copy(text);
        };
        document.addEventListener('selectionchange', select);
        window.addEventListener('pointerdown', down);
        window.addEventListener('pointerup', up);
        window.addEventListener('pointercancel', cancel);
        return () => {
            moved.disconnect();
            document.removeEventListener('selectionchange', select);
            window.removeEventListener('pointerdown', down);
            window.removeEventListener('pointerup', up);
            window.removeEventListener('pointercancel', cancel);
        };
    }, [copy, selecting]);
    return <>
        {drawn.map(({ root, d }, i) => createPortal(<>
            <svg className="desk-selected" aria-hidden><path d={d} /></svg>
            {flourish > 0 && <svg key={flourish} className="desk-copied" aria-hidden onAnimationEnd={() => setFlourish(0)}>
                <linearGradient id={`desk-rainbow-${i}`} gradientUnits="userSpaceOnUse" x1={0} y1={0} x2={96} y2={48} spreadMethod="repeat">
                    {RAINBOW.map((c, n) => <stop key={n} offset={n / (RAINBOW.length - 1)} stopColor={c} />)}
                    {/* One period of the gradient along x, so the loop has no seam. */}
                    <animateTransform attributeName="gradientTransform" type="translate" from="0 0" to="120 0" dur="0.5s" repeatCount="indefinite" />
                </linearGradient>
                <path d={d} stroke={`url(#desk-rainbow-${i})`} />
            </svg>}
        </>, root, String(i)))}
        <span className="desk-said" role="status">{flourish > 0 ? 'Copied' : ''}</span>
    </>;
}
